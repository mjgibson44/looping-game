import Foundation
import Testing
@testable import LoopingGame

struct SpaceshipDefenseTests {
    nonisolated private static let difficulties: [Double] = [0.2, 0.36, 0.52, 0.68, 0.84, 1]  // one per tier

    private func puzzle(seed: UInt64, difficulty: Double) -> SpaceshipDefensePuzzle {
        var rng = SeededRNG(seed: seed)
        return SpaceshipDefenseGenerator.make(difficulty: difficulty, rng: &rng)
    }

    // MARK: - Generator

    @Test func generatorIsDeterministic() {
        #expect(puzzle(seed: 42, difficulty: 0.35) == puzzle(seed: 42, difficulty: 0.35))
        #expect(puzzle(seed: 42, difficulty: 0.35) != puzzle(seed: 43, difficulty: 0.35))
    }

    @Test func tierTableMatchesSpec() {
        let rows = Tier.allCases.map { SpaceshipDefenseGenerator.settings(for: $0) }
        #expect(rows.map(\.count) == [7, 8, 9, 10, 10, 10])
        #expect(rows.map(\.speed) == [0.45, 0.52, 0.6, 0.68, 0.75, 0.82])
        #expect(rows.map(\.baseGap) == [0.5, 0.45, 0.4, 0.35, 0.32, 0.3])
        #expect(rows.map(\.radius) == [0.078, 0.072, 0.066, 0.06, 0.056, 0.052])
        for tier in Tier.allCases {
            let p = puzzle(seed: 1, difficulty: tier.difficulty)
            #expect(p.count == rows[tier.rawValue - 1].count)
            #expect(p.spawns.allSatisfy { $0.speed == rows[tier.rawValue - 1].speed && $0.radius == rows[tier.rawValue - 1].radius })
        }
    }

    @Test(arguments: difficulties)
    func spawnScheduleIsSurvivable(difficulty: Double) {
        for seed in UInt64(0)..<600 {
            let p = puzzle(seed: seed, difficulty: difficulty)
            #expect((7...10).contains(p.count))
            #expect(p.spawns.first!.time >= SpaceshipDefenseGenerator.leadIn)
            for spawn in p.spawns {
                #expect(spawn.aim >= 0 && spawn.aim < 1)
                #expect(spawn.speed > 0)
                // The first asteroid must be reachable from the starting heading (up) with time to spare.
            }
            // Any asteroid can be reached from any heading before it lands (the field can be cleared
            // early, which brings the next one in while the ship points anywhere).
            for spawn in p.spawns {
                #expect(p.arrivalTime(of: spawn) - spawn.time >= p.requiredGap(from: 0, to: 0.5))
            }
            for i in 1..<p.count {
                let a = p.spawns[i - 1], b = p.spawns[i]
                #expect(b.time > a.time, "spawns are staggered")
                // Arrivals keep spawn order and are separated by at least the time needed to swing the
                // slider across, wait for the next shot and let the bullet fly the full range.
                let gap = p.arrivalTime(of: b) - p.arrivalTime(of: a)
                #expect(gap >= p.requiredGap(from: a.aim, to: b.aim) - 1e-9, "seed \(seed) d \(difficulty) i \(i)")
                #expect(SpaceshipDefensePuzzle.circularDistance(a.aim, b.aim) >= SpaceshipDefensePuzzle.minSeparation - 1e-9)
            }
        }
    }

    @Test func roundLengthIsReasonable() {
        for seed in UInt64(0)..<200 {
            let p = puzzle(seed: seed, difficulty: Tier.one.difficulty)
            let lastSpawn = p.spawns.last!.time
            #expect(lastSpawn > 2 && lastSpawn < 10, "last spawn at \(lastSpawn)")
        }
    }

    // MARK: - Model

    private func singleAsteroid(aim: Double, time: Double = 0, radius: Double = 0.09, speed: Double = 0.2) -> SpaceshipDefensePuzzle {
        SpaceshipDefensePuzzle(
            spawns: [.init(time: time, aim: aim, speed: speed, radius: radius, shape: [1, 1, 1], spin: 0)],
            fireInterval: 0.35, bulletSpeed: 2.2, bulletRange: 0.95
        )
    }

    @Test func asteroidHittingShipLoses() {
        // Ship faces up (aim 0), the asteroid comes from below and nobody turns.
        var model = SpaceshipDefenseModel(puzzle: singleAsteroid(aim: 0.5))
        var steps = 0
        while model.outcome == .playing && steps < 120 * 20 {
            model.step(dt: 1.0 / 120)
            steps += 1
        }
        #expect(model.outcome == .lost)
        #expect(model.destroyed == 0)
        let expected = SpaceshipDefensePuzzle.travelDistance(radius: 0.09) / 0.2
        #expect(abs(model.time - expected) < 0.02)
    }

    @Test func noCollisionBeforeContact() {
        var model = SpaceshipDefenseModel(puzzle: singleAsteroid(aim: 0.5))
        let contact = SpaceshipDefensePuzzle.travelDistance(radius: 0.09) / 0.2
        while model.time < contact - 0.05 { model.step(dt: 1.0 / 120) }
        #expect(model.outcome == .playing)
        #expect(model.asteroids.count == 1)
    }

    @Test func aimedGunDestroysAsteroidAndWins() {
        var model = SpaceshipDefenseModel(puzzle: singleAsteroid(aim: 0.3))
        model.setAim(0.3)
        var steps = 0
        while model.outcome == .playing && steps < 120 * 20 {
            model.step(dt: 1.0 / 120)
            steps += 1
        }
        #expect(model.outcome == .won)
        #expect(model.destroyed == 1)
        #expect(model.time < 2)
        #expect(!model.explosions.isEmpty)
    }

    @Test func bulletsHaveFiniteRange() {
        // Aim at an empty direction: bullets must vanish once they leave the range.
        var model = SpaceshipDefenseModel(puzzle: singleAsteroid(aim: 0.5, time: 100))
        for _ in 0..<(120 * 3) { model.step(dt: 1.0 / 120) }
        let maxAlive = Int((0.95 / 2.2) / 0.35) + 1
        #expect(model.bullets.count <= maxAlive)
        #expect(model.bullets.allSatisfy { hypot($0.x, $0.y) <= 0.95 })
    }

    @Test func slightlyOffAimStillHitsButFarOffMisses() {
        // Within the hit tolerance near the rim.
        var near = SpaceshipDefenseModel(puzzle: singleAsteroid(aim: 0.3))
        near.setAim(0.3 + 0.01)  // 3.6°
        for _ in 0..<(120 * 2) { near.step(dt: 1.0 / 120) }
        #expect(near.destroyed == 1)

        var far = SpaceshipDefenseModel(puzzle: singleAsteroid(aim: 0.3))
        far.setAim(0.3 + 0.12)  // 43°
        for _ in 0..<(120 * 2) { far.step(dt: 1.0 / 120) }
        #expect(far.destroyed == 0)
    }

    @Test func aimWrapsAndFreezesAfterOutcome() {
        var model = SpaceshipDefenseModel(puzzle: singleAsteroid(aim: 0.5))
        model.setAim(1.25)
        #expect(abs(model.aim - 0.25) < 1e-9)
        model.turn(by: -0.5)
        #expect(abs(model.aim - 0.75) < 1e-9)
        for _ in 0..<10 { model.turn(by: 0.3) }  // keep spinning round
        #expect(abs(model.aim - 0.75) < 1e-9)
        model.setAim(0)
        while model.outcome == .playing { model.step(dt: 1.0 / 120) }
        model.turn(by: 0.2)
        #expect(model.aim == 0)
    }

    @Test func clearingTheFieldBringsTheNextAsteroidForward() {
        let p = SpaceshipDefensePuzzle(
            spawns: [
                .init(time: 0, aim: 0, speed: 0.2, radius: 0.09, shape: [1], spin: 0),
                .init(time: 4, aim: 0, speed: 0.2, radius: 0.09, shape: [1], spin: 0),
            ],
            fireInterval: 0.2, bulletSpeed: 3, bulletRange: 0.95
        )
        var model = SpaceshipDefenseModel(puzzle: p)
        while model.destroyed == 0 { model.step(dt: 1.0 / 120) }
        let killedAt = model.time
        #expect(killedAt < 1)
        while model.spawned < 2 { model.step(dt: 1.0 / 120) }
        #expect(model.time - killedAt <= SpaceshipDefenseModel.clearedFieldBeat + 0.03)
    }

    // MARK: - Scripted player

    /// Aims at the nearest asteroid, turning the shorter way round no faster than a quick swipe (540°/s).
    private func playWithBot(_ puzzle: SpaceshipDefensePuzzle, turnRate: Double = SpaceshipDefensePuzzle.assumedTurnRate) -> SpaceshipDefenseModel {
        var model = SpaceshipDefenseModel(puzzle: puzzle)
        let dt = 1.0 / 120
        var steps = 0
        while model.outcome == .playing && steps < 120 * 120 {
            if let target = model.asteroids.min(by: { $0.distance < $1.distance }) {
                var delta = (target.aim - model.aim).truncatingRemainder(dividingBy: 1)
                if delta > 0.5 { delta -= 1 }
                if delta < -0.5 { delta += 1 }
                let maxMove = turnRate * dt
                model.turn(by: min(max(delta, -maxMove), maxMove))
            }
            model.step(dt: dt)
            steps += 1
        }
        return model
    }

    @Test(arguments: difficulties)
    func nearestThreatBotWins(difficulty: Double) {
        for seed in UInt64(0)..<300 {
            let model = playWithBot(puzzle(seed: seed, difficulty: difficulty))
            #expect(model.outcome == .won, "seed \(seed) difficulty \(difficulty)")
            #expect(model.destroyed == model.puzzle.count)
        }
    }

    @Test func botFinishesInsideTheReward() {
        // The asteroids set the pace, so a competent defence must take at most the reward less 3s.
        let budget = SpaceshipDefenseGame.descriptor.reward - 3
        for tier in Tier.allCases {
            var total = 0.0, longest = 0.0
            for seed in UInt64(0)..<200 {
                let time = playWithBot(puzzle(seed: seed, difficulty: tier.difficulty)).time
                total += time
                longest = max(longest, time)
            }
            print("Spaceship Defense tier \(tier.rawValue) bot average \(total / 200)s, longest \(longest)s")
            #expect(longest <= budget, "tier \(tier.rawValue) longest \(longest)s")
        }
    }

    // MARK: - Bonus rock

    @Test(arguments: difficulties)
    func everyRoundHasAnEarlyBonusRockThatNeverThreatensTheShip(difficulty: Double) {
        for seed in UInt64(0)..<300 {
            let p = puzzle(seed: seed, difficulty: difficulty)
            let bonus = try! #require(p.bonus)
            #expect((1...p.count / 2).contains(bonus.appearsWith))
            let corner = SpaceshipDefensePuzzle.circularDistance(bonus.aim, 0.125) <= 0.03 + 1e-9
                || SpaceshipDefensePuzzle.circularDistance(bonus.aim, 0.875) <= 0.03 + 1e-9
            #expect(corner, "seed \(seed)")
            for age in stride(from: 0.0, through: SpaceshipDefensePuzzle.bonusDuration, by: 0.05) {
                let pos = try! #require(p.bonusPosition(age: age))
                #expect(hypot(pos.x, pos.y) >= SpaceshipDefensePuzzle.bonusDistance - 1e-9)
                #expect(pos.y < 0.2, "stays up in the corner")
            }
            // It starts and ends just outside the rim, so it floats in and out.
            let start = p.bonusPosition(age: 0)!
            #expect(hypot(start.x, start.y) > SpaceshipDefensePuzzle.playRadius)
        }
    }

    /// One slow asteroid from below, so there's plenty of time, and a bonus rock top right.
    private func bonusOnly() -> SpaceshipDefensePuzzle {
        SpaceshipDefensePuzzle(
            spawns: [.init(time: 0, aim: 0.5, speed: 0.05, radius: 0.08, shape: [1], spin: 0)],
            bonus: .init(appearsWith: 0, aim: 0.125, direction: 1, shape: [1, 1, 1]),
            fireInterval: SpaceshipDefenseGenerator.fireInterval,
            bulletSpeed: SpaceshipDefenseGenerator.bulletSpeed,
            bulletRange: SpaceshipDefenseGenerator.bulletRange
        )
    }

    @Test func shootingTheBonusRockEarnsTheBonusOnce() {
        var model = SpaceshipDefenseModel(puzzle: bonusOnly())
        let flight = SpaceshipDefensePuzzle.bonusDistance / model.puzzle.bulletSpeed
        for _ in 0..<(120 * 3) {
            // Lead the rock: aim where it will be when a bullet gets there.
            if let age = model.bonusAge, let lead = model.puzzle.bonusPosition(age: age + flight) {
                model.setAim(atan2(lead.x, -lead.y) / (2 * Double.pi))
            }
            model.step(dt: 1.0 / 120)
            if model.bonusEarned { break }
        }
        #expect(model.bonusEarned)
        #expect(model.bonusPosition == nil, "a hit rock is gone")
        #expect(model.destroyed == 0, "the bonus rock isn't one of the asteroids")
        #expect(model.outcome == .playing)
    }

    @Test func missedBonusRockLeavesWithoutCost() {
        var model = SpaceshipDefenseModel(puzzle: bonusOnly())
        model.setAim(0.3)  // away from both the rock and the slow asteroid
        model.step(dt: 1.0 / 120)
        #expect(model.bonusPosition != nil)
        while model.time < SpaceshipDefensePuzzle.bonusDuration + 0.1 { model.step(dt: 1.0 / 120) }
        #expect(model.bonusPosition == nil)
        #expect(!model.bonusEarned)
        #expect(model.outcome == .playing)
        // It never comes back.
        for _ in 0..<(120 * 3) { model.step(dt: 1.0 / 120) }
        #expect(model.bonusPosition == nil)
    }

    @Test func idleShipLoses() {
        for seed in UInt64(0)..<50 {
            var model = SpaceshipDefenseModel(puzzle: puzzle(seed: seed, difficulty: 0.35))
            while model.outcome == .playing && model.time < 60 { model.step(dt: 1.0 / 120) }
            #expect(model.outcome == .lost)
        }
    }

    // MARK: - Rules without bonuses

    @Test(arguments: difficulties)
    func noBonusRockWithoutBonuses(difficulty: Double) {
        for seed in UInt64(0)..<100 {
            var rng = SeededRNG(seed: seed)
            let plain = SpaceshipDefenseGenerator.make(difficulty: difficulty, rng: &rng, bonuses: false)
            #expect(plain.bonus == nil)
            #expect(plain.bonusPosition(age: 0.5) == nil)
            #expect(plain.spawns == puzzle(seed: seed, difficulty: difficulty).spawns, "same asteroids")
        }
    }

    // MARK: - Infinite

    /// Plays an endless round with the nearest-threat bot for up to `seconds` of play.
    private func playEndless(seed: UInt64, seconds: Double, turnRate: Double) -> SpaceshipDefenseModel {
        var model = SpaceshipDefenseModel(endlessSeed: seed)
        let dt = 1.0 / 120
        while model.outcome == .playing && model.time < seconds {
            if let target = model.asteroids.min(by: { $0.distance < $1.distance }) {
                var delta = (target.aim - model.aim).truncatingRemainder(dividingBy: 1)
                if delta > 0.5 { delta -= 1 }
                if delta < -0.5 { delta += 1 }
                let maxMove = turnRate * dt
                model.turn(by: min(max(delta, -maxMove), maxMove))
            }
            model.step(dt: dt)
        }
        return model
    }

    /// Every arrival in an endless stream generated `elapsed(index)` seconds in comes at least
    /// `requiredGap` plus that moment's margin after the one before, and every asteroid is on the
    /// field long enough to be reached from any heading (the cleared-field skip-ahead can bring one
    /// in anywhere).
    private func checkEndlessStream(seed: UInt64, count: Int, elapsed: (Int) -> Double) {
        var rng = SeededRNG(seed: seed)
        var spawns: [SpaceshipDefensePuzzle.Spawn] = []
        let p = SpaceshipDefenseGenerator.endlessPuzzle()
        for index in 0..<count {
            let at = elapsed(index)
            let (settings, margin) = SpaceshipDefenseGenerator.endlessSettings(at: at)
            let next = SpaceshipDefenseGenerator.nextEndlessSpawn(after: spawns.last, elapsed: at, rng: &rng)
            #expect(next.speed == settings.speed && next.radius == settings.radius)
            #expect(p.arrivalTime(of: next) - next.time >= p.requiredGap(from: 0, to: 0.5), "seed \(seed) at \(at)s")
            if let previous = spawns.last {
                #expect(next.time > previous.time)
                let gap = p.arrivalTime(of: next) - p.arrivalTime(of: previous)
                #expect(gap >= p.requiredGap(from: previous.aim, to: next.aim) + margin - 1e-9, "seed \(seed) at \(at)s")
                #expect(SpaceshipDefensePuzzle.circularDistance(previous.aim, next.aim) >= SpaceshipDefensePuzzle.minSeparation - 1e-9)
            } else {
                #expect(next.time == SpaceshipDefenseGenerator.leadIn)
            }
            spawns.append(next)
        }
    }

    @Test func endlessScheduleIsSurvivableAcrossTiers() {
        // Through the tiers, past tier 6 and on past the ceiling (130s).
        for seed in UInt64(0)..<100 {
            checkEndlessStream(seed: seed, count: 400) { Double($0) * 0.5 }
        }
    }

    @Test(arguments: Array(3...20))
    func endlessIsSurvivableAtEveryLevel(level: Int) {
        // A long stream held at one level, from tier 3 to well past the ceiling (level 16, 130s).
        let elapsed = Double(level - InfiniteRamp.startTier.rawValue) * InfiniteRamp.stepSeconds
        #expect(InfiniteRamp.level(at: elapsed) == level)
        let (settings, margin) = SpaceshipDefenseGenerator.endlessSettings(at: elapsed)
        #expect(margin >= 0)
        #expect(settings.speed <= SpaceshipDefenseGenerator.maxEndlessSpeed)
        #expect(settings.radius >= SpaceshipDefenseGenerator.minEndlessRadius)
        for seed in UInt64(0)..<40 {
            checkEndlessStream(seed: seed, count: 150) { _ in elapsed }
        }
    }

    @Test func endlessSettingsFollowTheTiersThenKeepGettingHarder() {
        // Up to tier 6 (30s): the tier's own row and margin, as before.
        for elapsed in stride(from: 0.0, through: 30, by: 0.5) {
            let tier = InfiniteRamp.tier(at: elapsed)
            let (settings, margin) = SpaceshipDefenseGenerator.endlessSettings(at: elapsed)
            #expect(settings == SpaceshipDefenseGenerator.settings(for: tier))
            #expect(margin == SpaceshipDefenseGenerator.endlessMargin(for: tier))
        }
        // Past it: faster, smaller and closer together at 30s, 60s and 120s.
        let at = [30.0, 60, 120].map { SpaceshipDefenseGenerator.endlessSettings(at: $0) }
        #expect(at[0].settings.speed < at[1].settings.speed && at[1].settings.speed < at[2].settings.speed)
        #expect(at[0].settings.radius > at[1].settings.radius && at[1].settings.radius > at[2].settings.radius)
        #expect(at[0].margin > at[1].margin && at[1].margin > at[2].margin)
        // Never easier from one moment to the next.
        var last = SpaceshipDefenseGenerator.endlessSettings(at: 0)
        for elapsed in stride(from: 0.25, through: 300, by: 0.25) {
            let now = SpaceshipDefenseGenerator.endlessSettings(at: elapsed)
            #expect(now.settings.speed >= last.settings.speed && now.settings.radius <= last.settings.radius)
            #expect(now.margin <= last.margin)
            last = now
        }
        // The ceiling: everything tops out at 130s and holds from there.
        let ceiling = SpaceshipDefenseGenerator.endlessSettings(at: 130)
        #expect(ceiling.settings.speed == SpaceshipDefenseGenerator.maxEndlessSpeed)
        #expect(ceiling.settings.radius == SpaceshipDefenseGenerator.minEndlessRadius)
        #expect(abs(ceiling.margin) < 1e-9)
        #expect(SpaceshipDefenseGenerator.endlessSettings(at: 125).margin > 0)
        #expect(SpaceshipDefenseGenerator.endlessSettings(at: 1000) == ceiling)
    }

    @Test func endlessSpawnRateKeepsRising() {
        // Asteroids a second in a long stream held at 30s, 60s and 120s, over many seeds.
        func rate(at elapsed: Double) -> Double {
            var total = 0.0
            for seed in UInt64(0)..<40 {
                var rng = SeededRNG(seed: seed)
                var spawns: [SpaceshipDefensePuzzle.Spawn] = []
                for _ in 0..<200 {
                    spawns.append(SpaceshipDefenseGenerator.nextEndlessSpawn(after: spawns.last, elapsed: elapsed, rng: &rng))
                }
                total += Double(spawns.count - 1) / (spawns.last!.time - spawns.first!.time)
            }
            return total / 40
        }
        let rates = [30.0, 60, 120].map(rate)
        print("Spaceship Defense infinite asteroids a second at 30s, 60s, 120s: \(rates)")
        #expect(rates[0] < rates[1] && rates[1] < rates[2])
        // An endurance test, not a flood: about one a second at tier 6, rising to well under two.
        #expect(rates[0] > 0.8 && rates[0] < 1.1)
        #expect(rates[2] > 1.1 && rates[2] < 1.6)
    }

    @Test func endlessNeverWinsAndKeepsComing() {
        // A quick-reacting defender a third slower than the assumed turn rate (360°/s) holds out for
        // three minutes, past the ceiling at 130s: the hardest stream is still survivable.
        for seed in UInt64(0)..<40 {
            let model = playEndless(seed: seed, seconds: 180, turnRate: 1.0)
            #expect(model.outcome == .playing, "seed \(seed) lost at \(model.time)s")
            #expect(model.destroyed > 150, "seed \(seed) destroyed \(model.destroyed)")
            #expect(model.endlessTier == .six)
            #expect(model.puzzle.bonus == nil)
            // Asteroids that appeared after the ceiling move at the top speed.
            #expect(model.asteroids.allSatisfy { $0.speed == SpaceshipDefenseGenerator.maxEndlessSpeed })
        }
    }

    /// A defender closer to a person: it turns at 360°/s, only reacts to each asteroid 0.15...0.45s
    /// after it appears (varying per asteroid) and aims up to 3.6° off.
    private func playEndlessLikeAPerson(seed: UInt64, seconds: Double) -> SpaceshipDefenseModel {
        var model = SpaceshipDefenseModel(endlessSeed: seed)
        let dt = 1.0 / 120
        func quirks(_ id: Int) -> (reaction: Double, error: Double) {
            var rng = SeededRNG(seed: seed &* 7919 &+ UInt64(id))
            return (Double.lerp(0.15, 0.45, rng.unit()), Double.lerp(-0.01, 0.01, rng.unit()))
        }
        while model.outcome == .playing && model.time < seconds {
            let seen = model.asteroids.filter {
                (SpaceshipDefensePuzzle.playRadius + $0.radius - $0.distance) / $0.speed >= quirks($0.id).reaction
            }
            if let target = seen.min(by: { $0.distance < $1.distance }) {
                var delta = (target.aim + quirks(target.id).error - model.aim).truncatingRemainder(dividingBy: 1)
                if delta > 0.5 { delta -= 1 }
                if delta < -0.5 { delta += 1 }
                let maxMove = 1.0 * dt
                model.turn(by: min(max(delta, -maxMove), maxMove))
            }
            model.step(dt: dt)
        }
        return model
    }

    @Test func endlessRunsLastWellPastTierSixButEnd() {
        var times: [Double] = []
        for seed in UInt64(0)..<30 {
            let model = playEndlessLikeAPerson(seed: seed, seconds: 600)
            #expect(model.outcome == .lost, "seed \(seed) still going at \(model.time)s")
            #expect(model.time > 50, "seed \(seed) lost at \(model.time)s, near tier 6")
            times.append(model.time)
        }
        times.sort()
        print("Spaceship Defense infinite person-like defender lasts \(times.first!)s to \(times.last!)s, median \(times[15])s")
    }

    @Test func endlessStartsAtTierThreeAndIsDeterministic() {
        let a = playEndless(seed: 5, seconds: 20, turnRate: 1.2)
        let b = playEndless(seed: 5, seconds: 20, turnRate: 1.2)
        #expect(a.puzzle == b.puzzle && a.destroyed == b.destroyed)
        let three = SpaceshipDefenseGenerator.settings(for: .three)
        #expect(a.puzzle.spawns.first!.speed == three.speed)
        #expect(a.puzzle.spawns != playEndless(seed: 6, seconds: 20, turnRate: 1.2).puzzle.spawns)
    }

    @Test func endlessIdleShipLoses() {
        var model = SpaceshipDefenseModel(endlessSeed: 3)
        while model.outcome == .playing && model.time < 60 { model.step(dt: 1.0 / 120) }
        #expect(model.outcome == .lost)
        #expect(model.time < 10)
    }

    // MARK: - Points duel

    @Test func shotQualityRunsFromSpawnToShip() {
        let r = 0.07
        #expect(SpaceshipDefenseModel.closerScoresMore)
        #expect(abs(SpaceshipDefenseModel.shotQuality(distance: SpaceshipDefensePuzzle.shipRadius + r, radius: r) - 1) < 1e-12)
        #expect(abs(SpaceshipDefenseModel.shotQuality(distance: SpaceshipDefensePuzzle.playRadius + r, radius: r)) < 1e-12)
        let middle = SpaceshipDefensePuzzle.playRadius + r - SpaceshipDefensePuzzle.travelDistance(radius: r) / 2
        #expect(abs(SpaceshipDefenseModel.shotQuality(distance: middle, radius: r) - 0.5) < 1e-12)
        #expect(SpaceshipDefenseModel.shotQuality(distance: 5, radius: r) == 0)
        #expect(SpaceshipDefenseModel.shotQuality(distance: 0, radius: r) == 1)
    }

    /// Plays one asteroid from aim 0.3, pointing away from it until it is `holdUntil` from the ship.
    private func shootSingle(holdUntil distance: Double) -> SpaceshipDefenseModel {
        var model = SpaceshipDefenseModel(puzzle: singleAsteroid(aim: 0.3))
        model.setAim(0.8)
        var steps = 0
        while model.outcome == .playing && steps < 120 * 20 {
            if let rock = model.asteroids.first, rock.distance <= distance { model.setAim(0.3) }
            model.step(dt: 1.0 / 120)
            steps += 1
        }
        return model
    }

    @Test func lettingAnAsteroidComeCloserScoresMore() {
        let early = shootSingle(holdUntil: 10)
        let late = shootSingle(holdUntil: 0.4)
        #expect(early.outcome == .won && late.outcome == .won)
        #expect(early.shotQualities.count == 1 && late.shotQualities.count == 1)
        #expect(early.quality < 0.3, "shot near the rim: \(early.quality)")
        #expect(late.quality > 0.7, "shot close in: \(late.quality)")
        #expect(early.quality == early.shotQualities[0])
    }

    @Test(arguments: difficulties)
    func botWinQualityIsTheAverageShot(difficulty: Double) {
        for seed in UInt64(0)..<50 {
            let model = playWithBot(puzzle(seed: seed, difficulty: difficulty))
            #expect(model.outcome == .won)
            #expect(model.shotQualities.count == model.puzzle.count)
            #expect(model.shotQualities.allSatisfy { (0...1).contains($0) })
            let mean = model.shotQualities.reduce(0, +) / Double(model.puzzle.count)
            #expect(abs(model.quality - mean) < 1e-12)
        }
    }

    @Test func lossQualityIsTheShareDestroyed() {
        // The first comes from above, where the ship points; the second from below is never faced.
        let p = SpaceshipDefensePuzzle(
            spawns: [
                .init(time: 0, aim: 0, speed: 0.2, radius: 0.09, shape: [1], spin: 0),
                .init(time: 0.5, aim: 0.5, speed: 0.2, radius: 0.09, shape: [1], spin: 0),
                .init(time: 30, aim: 0.25, speed: 0.2, radius: 0.09, shape: [1], spin: 0),
            ],
            fireInterval: 0.2, bulletSpeed: 3, bulletRange: 0.95
        )
        var model = SpaceshipDefenseModel(puzzle: p)
        while model.outcome == .playing && model.time < 20 { model.step(dt: 1.0 / 120) }
        #expect(model.outcome == .lost)
        #expect(model.destroyed == 1)
        #expect(abs(model.quality - 1.0 / 3) < 1e-12)
    }
}
