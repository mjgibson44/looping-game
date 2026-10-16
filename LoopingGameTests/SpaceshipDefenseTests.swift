import Foundation
import Testing
@testable import LoopingGame

struct SpaceshipDefenseTests {
    nonisolated private static let difficulties: [Double] = [0, 0.35, 0.55, 0.75, 1]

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
        #expect(rows.map(\.count) == [8, 10, 12, 14])
        #expect(rows.map(\.speed) == [0.45, 0.52, 0.6, 0.68])
        #expect(rows.map(\.baseGap) == [0.5, 0.45, 0.4, 0.35])
        #expect(rows.map(\.radius) == [0.078, 0.072, 0.066, 0.06])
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
            #expect((8...14).contains(p.count))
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
            let p = puzzle(seed: seed, difficulty: 0.35)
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

    @Test func botFinishesQuickly() {
        for tier in Tier.allCases {
            var total = 0.0
            for seed in UInt64(0)..<100 {
                total += playWithBot(puzzle(seed: seed, difficulty: tier.difficulty)).time
            }
            let average = total / 100
            print("Spaceship Defense tier \(tier.rawValue) bot average \(average)s")
            if tier == .one { #expect(average < 8) }
        }
    }

    @Test func idleShipLoses() {
        for seed in UInt64(0)..<50 {
            var model = SpaceshipDefenseModel(puzzle: puzzle(seed: seed, difficulty: 0.35))
            while model.outcome == .playing && model.time < 60 { model.step(dt: 1.0 / 120) }
            #expect(model.outcome == .lost)
        }
    }
}
