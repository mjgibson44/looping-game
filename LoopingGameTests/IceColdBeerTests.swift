import Foundation
import Testing
@testable import LoopingGame

struct IceColdBeerTests {
    nonisolated private static let difficulties: [Double] = [0.2, 0.36, 0.52, 0.68, 0.84, 1.0]
    private let dt = 1.0 / 120

    private func puzzle(seed: UInt64, difficulty: Double) -> IceColdBeerPuzzle {
        var rng = SeededRNG(seed: seed)
        return IceColdBeerGenerator.make(difficulty: difficulty, rng: &rng)
    }

    private typealias Point = IceColdBeerPuzzle.Point

    private func handmade(holes: [Point] = [], target: Point = .init(x: 0.5, y: 1.15), startX: Double = 0.5) -> IceColdBeerPuzzle {
        IceColdBeerPuzzle(holes: holes, target: target, startX: startX, gravity: 3.0, clearance: 0.03)
    }

    // MARK: - Generator

    @Test func generatorIsDeterministic() {
        #expect(puzzle(seed: 7, difficulty: 0.35) == puzzle(seed: 7, difficulty: 0.35))
        #expect(puzzle(seed: 7, difficulty: 0.35) != puzzle(seed: 8, difficulty: 0.35))
    }

    @Test func tierTableMatchesSpec() {
        let rows = Tier.allCases.map { IceColdBeerGenerator.settings(for: $0) }
        #expect(rows.map(\.holeCount) == [10, 12, 14, 16, 18, 20])
        #expect(rows.map(\.blockers) == [1, 2, 2, 3, 3, 4])
        #expect(rows.map(\.clearance) == [0.050, 0.046, 0.042, 0.038, 0.034, 0.031])
        #expect(rows.map(\.minSpacing) == [0.20, 0.19, 0.18, 0.17, 0.16, 0.15])
        #expect(IceColdBeerPuzzle.friction == 1.5)
        #expect(Self.difficulties == Tier.allCases.map(\.difficulty))
        // The ball handles the same at every tier; only the board changes.
        for tier in Tier.allCases {
            #expect(puzzle(seed: 3, difficulty: tier.difficulty).gravity == IceColdBeerGenerator.gravity)
        }
    }

    @Test(arguments: difficulties)
    func boardsAreValidAndSolvable(difficulty: Double) {
        let settings = IceColdBeerGenerator.settings(difficulty: difficulty)
        let expectedCount = settings.holeCount
        let spacing = settings.minSpacing
        for seed in UInt64(0)..<200 {
            let p = puzzle(seed: seed, difficulty: difficulty)
            #expect(p.holes.count == expectedCount, "seed \(seed)")
            #expect(IceColdBeerPuzzle.targetBand.contains(p.target.y))
            #expect((0.1...0.9).contains(p.target.x))
            let all = p.holes + [p.target]
            for i in all.indices {
                #expect((0...IceColdBeerPuzzle.width).contains(all[i].x))
                #expect(all[i].y <= IceColdBeerPuzzle.height)
                for j in all.indices where j > i {
                    #expect(all[i].distance(to: all[j]) >= spacing - 1e-9)
                }
            }
            #expect(p.holes.allSatisfy { $0.y >= IceColdBeerPuzzle.holeFloor })
            #expect(IceColdBeerGenerator.path(for: p) != nil, "no corridor for seed \(seed) d \(difficulty)")

            // The bonus hole: about halfway up, spaced like a hole, and on a corridor of its own.
            guard let bonus = p.bonus else {
                Issue.record("no bonus hole for seed \(seed) d \(difficulty)")
                continue
            }
            #expect(IceColdBeerPuzzle.bonusBand.contains(bonus.y))
            #expect((0.1...0.9).contains(bonus.x))
            #expect(all.allSatisfy { $0.distance(to: bonus) >= spacing - 1e-9 })
            #expect(IceColdBeerGenerator.path(for: p, from: p.start, to: bonus) != nil)
            #expect(IceColdBeerGenerator.path(for: p, from: bonus, to: p.target) != nil)
        }
    }

    @Test func pathRespectsClearance() {
        for seed in UInt64(0)..<100 {
            let p = puzzle(seed: seed, difficulty: 1)
            let path = IceColdBeerGenerator.path(for: p)!
            let keepOut = IceColdBeerPuzzle.captureRadius + p.clearance
            for point in path.dropLast() {
                #expect(p.holes.allSatisfy { $0.distance(to: point) >= keepOut - 1e-9 })
            }
            #expect(path.first == p.start)
            #expect(path.last == p.target)
        }
    }

    @Test func pathCheckDetectsABlockedBoard() {
        // A wall of holes across the whole board below the target.
        let wall = stride(from: 0.0, through: 1.0, by: 0.08).map { Point(x: $0, y: 0.6) }
        #expect(IceColdBeerGenerator.path(for: handmade(holes: wall)) == nil)
        #expect(IceColdBeerGenerator.path(for: handmade()) != nil)
    }

    // MARK: - Physics

    /// The ball keeps some momentum but stays catchable: a level bar settles it within a couple of
    /// seconds and a counter-tilt sends it back within a second.
    @Test func ballHasLittleInertia() {
        let board = IceColdBeerPuzzle(
            holes: [], target: .init(x: 0.5, y: 1.15), startX: 0.3, gravity: IceColdBeerGenerator.gravity, clearance: 0.03
        )
        var model = IceColdBeerModel(puzzle: board)
        for _ in 0..<72 { model.step(dt: dt, left: 1, right: 0) }
        let speed = model.ballVX
        #expect(speed > 0.1)

        var coasting = model
        let from = coasting.ballX
        // Level the bar again (lower the left end back down), then let it roll out.
        while coasting.leftY > coasting.rightY + 1e-6 { coasting.step(dt: dt, left: -1, right: 0) }
        for _ in 0..<240 { coasting.step(dt: dt, left: 0, right: 0) }
        print("IceColdBeer coast \(coasting.ballX - from) from speed \(speed)")
        #expect(abs(coasting.ballVX) < 0.03, "settles within a couple of seconds")
        #expect(coasting.ballX - from < 0.5)

        var reversing = model
        var frames = 0
        while reversing.ballVX > 0 && frames < 600 {
            reversing.step(dt: dt, left: -1, right: 1)
            frames += 1
        }
        print("IceColdBeer reversal \(Double(frames) * dt)s")
        #expect(Double(frames) * dt < 1.0)
    }

    @Test func levelBarKeepsBallStill() {
        var model = IceColdBeerModel(puzzle: handmade())
        for _ in 0..<240 { model.step(dt: dt, left: 0, right: 0) }
        #expect(model.ballX == 0.5)
        #expect(model.outcome == .playing)
    }

    @Test func ballRollsTowardTheLowEnd() {
        var raisedLeft = IceColdBeerModel(puzzle: handmade())
        for _ in 0..<30 { raisedLeft.step(dt: dt, left: 1, right: 0) }
        #expect(raisedLeft.tilt < 0)
        #expect(raisedLeft.ballX > 0.5)
        #expect(raisedLeft.ballVX > 0)

        var raisedRight = IceColdBeerModel(puzzle: handmade())
        for _ in 0..<30 { raisedRight.step(dt: dt, left: 0, right: 1) }
        #expect(raisedRight.tilt > 0)
        #expect(raisedRight.ballX < 0.5)
        #expect(raisedRight.ballVX < 0)
    }

    @Test func steeperTiltAcceleratesFaster() {
        func speed(after stick: Double) -> Double {
            var model = IceColdBeerModel(puzzle: handmade())
            for _ in 0..<60 { model.step(dt: dt, left: 0, right: stick) }
            return abs(model.ballVX)
        }
        #expect(speed(after: 1) > speed(after: 0.5))
        #expect(speed(after: 0.5) > speed(after: 0.2))
    }

    @Test func tiltAndRailsAreClamped() {
        var model = IceColdBeerModel(puzzle: handmade(startX: 0.95))
        for _ in 0..<600 { model.step(dt: dt, left: 1, right: -1) }
        #expect(model.leftY - model.rightY <= IceColdBeerPuzzle.maxTilt + 1e-9)
        #expect(model.rightY >= IceColdBeerPuzzle.barMin)

        var high = IceColdBeerModel(puzzle: handmade(target: .init(x: 0.1, y: 1.15), startX: 0.5))
        // Raise both ends together for longer than it takes to reach the top.
        for _ in 0..<(120 * 5) { high.step(dt: dt, left: 1, right: 1) }
        #expect(high.leftY <= IceColdBeerPuzzle.barMax)
        #expect(high.rightY <= IceColdBeerPuzzle.barMax)
        #expect(high.outcome == .playing)
    }

    @Test func rollingOffEitherEndLoses() {
        var left = IceColdBeerModel(puzzle: handmade())
        while left.outcome == .playing && left.time < 10 { left.step(dt: dt, left: 0, right: 1) }
        #expect(left.outcome == .lost)
        #expect(left.loss == .offLeft)

        var right = IceColdBeerModel(puzzle: handmade())
        while right.outcome == .playing && right.time < 10 { right.step(dt: dt, left: 1, right: 0) }
        #expect(right.outcome == .lost)
        #expect(right.loss == .offRight)
    }

    @Test func fallingIntoAHoleLoses() {
        let hole = Point(x: 0.5, y: 0.5)
        var model = IceColdBeerModel(puzzle: handmade(holes: [hole]))
        var lastSafeY = model.ballY
        while model.outcome == .playing && model.time < 10 {
            lastSafeY = model.ballY
            model.step(dt: dt, left: 1, right: 1)
        }
        #expect(model.outcome == .lost)
        #expect(model.loss == .hole(0))
        // It only drops once the centre is inside hole radius minus the tolerance.
        #expect(hole.y - lastSafeY >= IceColdBeerPuzzle.captureRadius - 1e-9)
        #expect(hole.y - model.ballY < IceColdBeerPuzzle.captureRadius)
    }

    @Test func passingBesideAHoleIsSafe() {
        // The ball's centre passes just outside the capture circle (it overlaps the hole visually).
        let hole = Point(x: 0.5 + IceColdBeerPuzzle.captureRadius + 0.004, y: 0.5)
        var model = IceColdBeerModel(puzzle: handmade(holes: [hole], target: .init(x: 0.5, y: 0.9)))
        while model.outcome == .playing && model.time < 10 { model.step(dt: dt, left: 1, right: 1) }
        #expect(model.outcome == .won)
    }

    @Test func reachingTheLitHoleWins() {
        var model = IceColdBeerModel(puzzle: handmade(target: .init(x: 0.5, y: 1.15)))
        while model.outcome == .playing && model.time < 10 { model.step(dt: dt, left: 1, right: 1) }
        #expect(model.outcome == .won)
        #expect(model.loss == nil)
        // Both ends at full speed: barMin → target height.
        #expect(abs(model.time - (1.15 - IceColdBeerPuzzle.captureRadius - IceColdBeerPuzzle.barMin) / IceColdBeerPuzzle.endSpeed) < 0.05)
    }

    @Test func rollingIntoTheBonusHoleAwardsItOnceAndCarriesOn() {
        var p = handmade(target: .init(x: 0.5, y: 1.15))
        p.bonus = Point(x: 0.5, y: 0.65)
        var model = IceColdBeerModel(puzzle: p)
        var collectedAt: Double?
        while model.outcome == .playing && model.time < 10 {
            model.step(dt: dt, left: 1, right: 1)
            if model.bonusCollected && collectedAt == nil { collectedAt = model.ballY }
        }
        #expect(model.bonusCollected)
        #expect(abs((collectedAt ?? 0) - (0.65 - IceColdBeerPuzzle.captureRadius)) < 0.01)
        #expect(model.outcome == .won)
    }

    @Test func missingTheBonusHoleCostsNothing() {
        var p = handmade(target: .init(x: 0.5, y: 1.15))
        p.bonus = Point(x: 0.2, y: 0.65)
        var model = IceColdBeerModel(puzzle: p)
        while model.outcome == .playing && model.time < 10 { model.step(dt: dt, left: 1, right: 1) }
        #expect(!model.bonusCollected)
        #expect(model.outcome == .won)
    }

    @Test func modelFreezesAfterOutcome() {
        var model = IceColdBeerModel(puzzle: handmade(target: .init(x: 0.5, y: 0.3)))
        while model.outcome == .playing { model.step(dt: dt, left: 1, right: 1) }
        let snapshot = (model.leftY, model.rightY, model.time)
        model.step(dt: dt, left: -1, right: 1)
        #expect(model.leftY == snapshot.0 && model.rightY == snapshot.1 && model.time == snapshot.2)
    }

    // MARK: - Scripted player

    /// Pulls the corridor's grid staircase taut: from each point, skips ahead to the farthest point
    /// still in a straight, clear line, the way a player steers diagonally rather than in steps.
    private func smoothed(_ path: [Point], _ puzzle: IceColdBeerPuzzle) -> [Point] {
        let keepOut = IceColdBeerPuzzle.captureRadius + puzzle.clearance
        func clear(_ a: Point, _ b: Point) -> Bool {
            let samples = max(1, Int(a.distance(to: b) / 0.01))
            return (0...samples).allSatisfy { k in
                let f = Double(k) / Double(samples)
                let p = Point(x: Double.lerp(a.x, b.x, f), y: Double.lerp(a.y, b.y, f))
                return puzzle.holes.allSatisfy { $0.distance(to: p) >= keepOut }
            }
        }
        var result = [path[0]]
        var i = 0
        while i < path.count - 1 {
            var j = path.count - 1
            while j > i + 1 && !clear(path[i], path[j]) { j -= 1 }
            result.append(path[j])
            i = j
        }
        return result
    }

    /// Follows the generator's corridor with a "carrot" that only advances while the ball keeps
    /// up. Tilts the bar around the ball to steer x and lifts the bar to steer y.
    private func runBot(_ puzzle: IceColdBeerPuzzle, viaBonus: Bool = false) -> IceColdBeerModel {
        runBot(IceColdBeerModel(puzzle: puzzle), viaBonus: viaBonus)
    }

    /// Plays `model` with the scripted player until it's won or lost, or `limit` seconds pass.
    private func runBot(
        _ start: IceColdBeerModel, viaBonus: Bool = false, limit: Double = 30,
        watch: (IceColdBeerModel) -> Void = { _ in }
    ) -> IceColdBeerModel {
        var model = start
        var path: [Point] = []
        var lengths = [0.0]
        var s = 0.0
        func plan(_ puzzle: IceColdBeerPuzzle) {
            path = smoothed(IceColdBeerGenerator.path(for: puzzle)!, puzzle)
            if viaBonus, let bonus = puzzle.bonus {
                path = smoothed(IceColdBeerGenerator.path(for: puzzle, from: puzzle.start, to: bonus)!, puzzle)
                    + smoothed(IceColdBeerGenerator.path(for: puzzle, from: bonus, to: puzzle.target)!, puzzle).dropFirst()
            }
            lengths = [0.0]
            for i in 1..<path.count { lengths.append(lengths[i - 1] + path[i].distance(to: path[i - 1])) }
            s = 0
        }
        func carrot(at s: Double) -> Point {
            guard let i = lengths.firstIndex(where: { $0 >= s }), i > 0 else { return s <= 0 ? path[0] : path.last! }
            let f = (s - lengths[i - 1]) / max(lengths[i] - lengths[i - 1], 1e-9)
            return Point(x: Double.lerp(path[i - 1].x, path[i].x, f), y: Double.lerp(path[i - 1].y, path[i].y, f))
        }
        plan(model.puzzle)
        while model.outcome == .playing && model.time < limit {
            if model.ball.distance(to: carrot(at: s)) < 0.03 { s = min(lengths.last!, s + 0.85 * dt) }
            steer(&model, toward: carrot(at: s))
            watch(model)
        }
        return model
    }

    /// One step of the scripted player: tilts the bar around the ball to steer x toward `goal` and
    /// lifts the bar to steer y.
    private func steer(_ model: inout IceColdBeerModel, toward goal: Point) {
        func clamp(_ v: Double, _ limit: Double) -> Double { min(max(v, -limit), limit) }
        let tau = 0.05
        let gEff = model.puzzle.gravity * IceColdBeerPuzzle.rollingFactor
        let ball = model.ball
        let vxWanted = clamp(4 * (goal.x - ball.x), 0.35)
        let axWanted = 6 * (vxWanted - model.ballVX)
        let slope = clamp(-(axWanted + IceColdBeerPuzzle.friction * model.ballVX) / gEff, 0.25)
        let vyWanted = clamp(5 * (goal.y - ball.y), 0.47)
        let pivot = ball.y + vyWanted * tau
        let leftWanted = pivot - slope * ball.x
        let rightWanted = pivot + slope * (IceColdBeerPuzzle.width - ball.x)

        func stick(_ wanted: Double, _ current: Double) -> Double {
            let rate = clamp((wanted - current) / (IceColdBeerPuzzle.endSpeed * tau), 1)
            return rate >= 0 ? rate.squareRoot() : -(-rate).squareRoot()
        }
        model.step(dt: dt, left: stick(leftWanted, model.leftY), right: stick(rightWanted, model.rightY))
    }

    /// A careful scripted player wins every board. The game's own pace (the bar rising to the target
    /// at full speed) is a fraction of the reward; the careful player's typical win leaves 3s of it
    /// and even its slowest fits inside it.
    @Test(arguments: difficulties)
    func scriptedPlayerSinksTheLitHole(difficulty: Double) {
        let reward = IceColdBeerGame.descriptor.reward
        var times: [Double] = []
        for seed in UInt64(0)..<100 {
            let p = puzzle(seed: seed, difficulty: difficulty)
            let model = runBot(p)
            #expect(model.outcome == .won, "seed \(seed) d \(difficulty) loss \(String(describing: model.loss)) t \(model.time)")
            times.append(model.time)
            #expect((p.target.y - IceColdBeerPuzzle.barMin) / IceColdBeerPuzzle.endSpeed <= reward - 3)
        }
        times.sort()
        print("IceColdBeer bot d=\(difficulty) median \(times[times.count / 2])s p90 \(times[times.count * 9 / 10])s max \(times.last!)s")
        #expect(times[times.count / 2] <= reward - 3)
        #expect(times.last! <= reward - 1)
    }

    /// The bonus is a real option: the same player detouring through it collects it and still wins.
    @Test(arguments: difficulties)
    func scriptedPlayerCanTakeTheBonus(difficulty: Double) {
        var wins = 0
        let seeds = 60
        for seed in UInt64(0)..<UInt64(seeds) {
            let model = runBot(puzzle(seed: seed, difficulty: difficulty), viaBonus: true)
            if model.outcome == .won && model.bonusCollected { wins += 1 }
        }
        print("IceColdBeer bonus bot d=\(difficulty) \(wins)/\(seeds)")
        #expect(wins >= seeds * 9 / 10)
    }

    // MARK: - No bonuses

    private static let noBonuses = MiniGameRules(bonuses: false)
    private static let hardcore = MiniGameRules(bonuses: false, hardcore: true)

    @Test(arguments: difficulties)
    func boardsWithoutBonusAreValidAndSolvable(difficulty: Double) {
        let settings = IceColdBeerGenerator.settings(difficulty: difficulty)
        for seed in UInt64(0)..<200 {
            var rng = SeededRNG(seed: seed)
            let p = IceColdBeerGenerator.make(difficulty: difficulty, rng: &rng, withBonus: false)
            #expect(p.bonus == nil)
            #expect(p.holes.count == settings.holeCount, "seed \(seed)")
            #expect(IceColdBeerGenerator.path(for: p) != nil, "no corridor for seed \(seed) d \(difficulty)")
        }
    }

    @Test func standardRulesHaveNoFire() {
        var model = IceColdBeerModel(puzzle: handmade(), rules: Self.noBonuses)
        for _ in 0..<(120 * 30) { model.step(dt: dt, left: 0, right: 0) }
        #expect(!model.hasFire)
        #expect(model.outcome == .playing)
        #expect(model.fireY == IceColdBeerGenerator.fireStart)
    }

    // MARK: - Fire

    @Test(arguments: Tier.allCases)
    func fireBurnsABallThatStaysDown(tier: Tier) {
        var model = IceColdBeerModel(puzzle: handmade(), rules: Self.hardcore, tier: tier)
        var lastFire = model.fireY
        while model.outcome == .playing && model.time < 30 {
            model.step(dt: dt, left: 0, right: 0)
            // Nothing for the delay, then a steady climb.
            if model.time <= IceColdBeerGenerator.fireDelay { #expect(model.fireY == IceColdBeerGenerator.fireStart) }
            #expect(model.fireY >= lastFire)
            lastFire = model.fireY
        }
        #expect(model.outcome == .lost)
        #expect(model.loss == .burned)
        let ballBottom = IceColdBeerPuzzle.barMin - IceColdBeerPuzzle.ballRadius
        let expected = IceColdBeerGenerator.fireTime(toReach: ballBottom, tier: tier)
        #expect(abs(model.time - expected) < 2 * dt)
        // A beat to get going: it isn't instant.
        #expect(model.time >= 2)
    }

    /// The fire hurries the player without racing them: it doesn't reach the lit hole's band before
    /// the round's reward in seconds at any tier, and a ball held at the top outlasts it for longer.
    @Test(arguments: Tier.allCases)
    func fireLeavesTimeToReachTheTarget(tier: Tier) {
        let reward = IceColdBeerGame.descriptor.reward
        let band = IceColdBeerPuzzle.targetBand.lowerBound - IceColdBeerPuzzle.captureRadius - IceColdBeerPuzzle.ballRadius
        let reaches = IceColdBeerGenerator.fireTime(toReach: band, tier: tier)
        print("IceColdBeer fire tier \(tier.rawValue) reaches the target band after \(reaches)s")
        #expect(reaches >= reward)
        if tier != .one {
            let easier = Tier(rawValue: tier.rawValue - 1)!
            #expect(IceColdBeerGenerator.fireRate(for: tier) > IceColdBeerGenerator.fireRate(for: easier))
        }
    }

    /// The same careful player as above wins every board with the fire chasing it, at every tier.
    @Test(arguments: Tier.allCases)
    func scriptedPlayerOutrunsTheFire(tier: Tier) {
        let rate = IceColdBeerGenerator.fireRate(for: tier)
        // The least slack the bot had: how many seconds the fire was from catching the ball.
        var slack = Double.infinity
        var times: [Double] = []
        for seed in UInt64(0)..<100 {
            var rng = SeededRNG(seed: seed)
            let p = IceColdBeerGenerator.make(difficulty: tier.difficulty, rng: &rng, withBonus: false)
            let model = runBot(IceColdBeerModel(puzzle: p, rules: Self.hardcore, tier: tier)) { model in
                if model.outcome == .playing, model.time > IceColdBeerGenerator.fireDelay {
                    slack = min(slack, (model.ballY - IceColdBeerPuzzle.ballRadius - model.fireY) / rate)
                }
            }
            #expect(model.outcome == .won, "seed \(seed) tier \(tier.rawValue) loss \(String(describing: model.loss)) t \(model.time)")
            times.append(model.time)
        }
        times.sort()
        print("IceColdBeer fire bot tier \(tier.rawValue) median \(times[50])s max \(times.last!)s least slack \(slack)s")
        #expect(slack > 1.5)
    }

    // MARK: - Infinite (endless climb)

    private func laidOut(seed: UInt64, bands: Int) -> IceColdBeerClimb {
        var climb = IceColdBeerClimb(seed: seed)
        climb.layOut(through: Double(bands) * IceColdBeerClimb.bandHeight)
        return climb
    }

    @Test func climbIsDeterministicPerSeed() {
        let a = laidOut(seed: 9, bands: 30)
        #expect(a == laidOut(seed: 9, bands: 30))
        #expect(a.bands != laidOut(seed: 10, bands: 30).bands)
        // Laying out in steps, dropping bands as it goes, deals the same bands as all at once.
        var stepped = IceColdBeerClimb(seed: 9)
        var seen: [IceColdBeerBand] = []
        var y = 0.0
        while stepped.count < 30 {
            y += 0.37
            stepped.layOut(through: y)
            for band in stepped.bands where !seen.contains(where: { $0.index == band.index }) { seen.append(band) }
            stepped.drop(below: y - 1)
        }
        #expect(seen == a.bands)
        // The whole game is deterministic too: the same sticks give the same run.
        func play(_ seed: UInt64) -> IceColdBeerModel {
            var model = IceColdBeerModel(climbSeed: seed)
            for i in 0..<(120 * 6) { model.step(dt: dt, left: i % 240 < 120 ? 0.8 : 0.3, right: 0.6) }
            return model
        }
        let first = play(4), second = play(4)
        #expect(first.ball == second.ball && first.fireY == second.fireY && first.cameraY == second.cameraY)
        #expect(first.holes == second.holes)
    }

    /// Every band leaves a corridor clear of every hole near it, carrying on from the band below.
    @Test func climbCorridorsAreClearAndJoinUp() {
        for seed in UInt64(0)..<200 {
            let climb = laidOut(seed: seed, bands: 40)
            let bands = climb.bands
            #expect(bands.count == 40)
            #expect(bands[0].corridor[0] == Point(x: climb.startX, y: 0))
            #expect(bands[0].holes.allSatisfy { $0.y >= IceColdBeerPuzzle.holeFloor })
            for (k, band) in bands.enumerated() {
                #expect(band.index == k)
                #expect(band.corridor.first!.y == band.y0 && band.corridor.last!.y == band.y1)
                #expect(band.corridor.allSatisfy { IceColdBeerClimb.corridorX.contains($0.x) })
                if k > 0 { #expect(band.corridor.first == bands[k - 1].corridor.last) }
                #expect(band.holes.allSatisfy { (band.y0..<band.y1).contains($0.y) && (0.06...0.94).contains($0.x) })
                // Clear of the corridor through this band and those beside it.
                let route = bands[max(0, k - 1)...min(bands.count - 1, k + 1)].flatMap(\.corridor)
                for hole in band.holes {
                    for i in route.indices.dropFirst() {
                        let d = IceColdBeerClimb.distance(hole, toSegment: route[i - 1], route[i])
                        #expect(d >= band.keepOut, "seed \(seed) band \(k)")
                    }
                }
                // Spaced at the level's spacing, across the join too.
                let spacing = IceColdBeerGenerator.climbSettings(level: band.level).minSpacing
                let neighbours = band.holes + (k > 0 ? bands[k - 1].holes : [])
                for (i, hole) in band.holes.enumerated() {
                    for (j, other) in neighbours.enumerated() where j != i {
                        #expect(hole.distance(to: other) >= spacing - 1e-9)
                    }
                }
            }
        }
    }

    /// A long climb, far past the densest levels, is passable from the start to the top, across every
    /// join (a grid search over the stitched bands).
    @Test func longClimbIsConnected() {
        for seed in UInt64(0)..<16 {
            let climb = laidOut(seed: seed, bands: 72)
            #expect(climb.bands.last!.level > 25)
            let start = Point(x: climb.startX, y: IceColdBeerPuzzle.barMin)
            let top = climb.bands.last!.corridor.last!
            #expect(IceColdBeerClimb.path(through: climb.bands, from: start, to: top) != nil, "seed \(seed)")
        }
        // The check does catch a blocked joint.
        var climb = laidOut(seed: 1, bands: 4)
        let wall = IceColdBeerBand(
            index: 2, y0: 1.0, y1: 1.5, level: 6, clearance: 0.031,
            holes: stride(from: 0.0, through: 1.0, by: 0.08).map { Point(x: $0, y: 1.02) }, corridor: []
        )
        let bands = climb.bands.map { $0.index == 2 ? wall : $0 }
        #expect(IceColdBeerClimb.path(through: bands, from: Point(x: climb.startX, y: 0.06), to: bands.last!.corridor.last!) == nil)
        climb.drop(below: 100)
        #expect(climb.bands.isEmpty)
    }

    /// Bands go up a level every `levelHeight`, from level 3, with no top, and keep getting denser past
    /// the tiers' level 6 until spacing and clearance reach their floors.
    @Test func climbGetsDenserWithHeight() {
        let climbs = (UInt64(0)..<40).map { laidOut(seed: $0, bands: 40) }
        let bands = climbs[0].bands
        #expect(bands.first!.level == IceColdBeerClimb.startLevel)
        #expect(bands.map(\.level) == bands.map { IceColdBeerClimb.level(atHeight: $0.y0) })
        #expect(bands.map(\.level) == bands.map(\.level).sorted())
        #expect(bands.last!.level == IceColdBeerClimb.startLevel + Int(bands.last!.y0 / IceColdBeerClimb.levelHeight))
        func averageHoles(_ level: Int) -> Double {
            let matching = climbs.flatMap(\.bands).filter { $0.level == level && $0.index > 0 }
            return Double(matching.map(\.holes.count).reduce(0, +)) / Double(matching.count)
        }
        let averages = [3, 5, 7, 9, 11].map(averageHoles)
        print("IceColdBeer climb holes per band by level 3, 5, 7, 9, 11: \(averages)")
        #expect(averages == averages.sorted())
        #expect(averages.last! > averages.first! + 3)

        // The tiers up to level 6, then more holes, tighter, down to floors.
        #expect(IceColdBeerGenerator.climbSettings(level: 4) == IceColdBeerGenerator.settings(for: .four))
        #expect(IceColdBeerGenerator.climbSettings(level: 6) == IceColdBeerGenerator.settings(for: .six))
        let seven = IceColdBeerGenerator.climbSettings(level: 7)
        #expect(seven.holeCount > IceColdBeerGenerator.settings(for: .six).holeCount)
        #expect(seven.minSpacing < IceColdBeerGenerator.settings(for: .six).minSpacing)
        let far = IceColdBeerGenerator.climbSettings(level: 100)
        #expect(far.minSpacing == 0.11 && far.clearance == 0.022)
    }

    /// Follows the corridor up with the same careful player as the normal game, adding each band's
    /// corridor to its route as it's laid out.
    private func climbBot(
        _ start: IceColdBeerModel, limit: Double, slack: Double = 0.03, speed: Double = 0.85,
        watch: (IceColdBeerModel, IceColdBeerModel) -> Void = { _, _ in }
    ) -> IceColdBeerModel {
        var model = start
        var path = [model.ball]
        var lengths = [0.0]
        var added = -1
        var s = 0.0
        func extend() {
            for band in model.climb!.bands where band.index > added {
                for point in band.corridor.dropFirst() {
                    lengths.append(lengths.last! + point.distance(to: path.last!))
                    path.append(point)
                }
                added = band.index
            }
        }
        func carrot(at s: Double) -> Point {
            guard let i = lengths.firstIndex(where: { $0 >= s }), i > 0 else { return s <= 0 ? path[0] : path.last! }
            let f = (s - lengths[i - 1]) / max(lengths[i] - lengths[i - 1], 1e-9)
            return Point(x: Double.lerp(path[i - 1].x, path[i].x, f), y: Double.lerp(path[i - 1].y, path[i].y, f))
        }
        while model.outcome == .playing && model.time < limit {
            extend()
            if model.ball.distance(to: carrot(at: s)) < slack { s = min(lengths.last!, s + speed * dt) }
            let before = model
            steer(&model, toward: carrot(at: s))
            watch(before, model)
        }
        return model
    }

    /// A brisk scripted climber gets well up the endless board, the score is the best height in tenths,
    /// and the camera keeps the ball in the lower middle of the view, scrolling smoothly.
    @Test func scriptedClimberGetsWellUp() {
        var scores: [Int] = []
        for seed in UInt64(0)..<24 {
            var lastScore = 0
            var maxCameraStep = 0.0
            var framing: [Double] = []
            let model = climbBot(IceColdBeerModel(climbSeed: seed), limit: 90, slack: 0.05, speed: 1.2) { before, after in
                // The score only grows, and it's the best height climbed so far.
                #expect(after.score >= lastScore)
                lastScore = after.score
                let expected = Int(((after.bestHeight - IceColdBeerPuzzle.barMin) / 0.1 + 1e-9).rounded(.down))
                #expect(after.score == expected)
                #expect(after.bestHeight >= after.ballY - 1e-12)
                // Smooth: the camera never moves faster than the bar can.
                maxCameraStep = max(maxCameraStep, abs(after.cameraY - before.cameraY))
                #expect(after.cameraY >= 0)
                if after.outcome == .playing, after.cameraY > 0.05 {
                    framing.append((after.ballY - after.cameraY) / IceColdBeerModel.viewHeight)
                }
            }
            #expect(model.outcome != .won)
            #expect(maxCameraStep <= IceColdBeerPuzzle.endSpeed * dt * 1.5, "seed \(seed)")
            framing.sort()
            if !framing.isEmpty {
                // Mostly within the follow band, and never near an edge.
                #expect(framing.first! > 0.1 && framing.last! < 0.75, "seed \(seed) framing \(framing.first!)...\(framing.last!)")
                let median = framing[framing.count / 2]
                #expect((0.3...0.55).contains(median), "seed \(seed) median framing \(median)")
            }
            scores.append(model.score)
            print("IceColdBeer climb seed \(seed): score \(model.score) at \(model.time)s, \(String(describing: model.loss))")
        }
        scores.sort()
        print("IceColdBeer climb bot scores: median \(scores[scores.count / 2]) min \(scores.first!) max \(scores.last!)")
        // The fire starts faster than a careful player climbs and keeps speeding up, so this player
        // moves along briskly; it still gets well up, but no run lasts.
        #expect(scores[scores.count / 2] >= 60)
        #expect(scores.first! >= 30)
    }

    /// The fire hurries to catch a climber that gets far ahead of it, and settles back to its pace.
    @Test func fireCatchesUpWhenFarBelow() {
        #expect(IceColdBeerGenerator.catchUp(gap: IceColdBeerGenerator.catchUpGap) == 0)
        #expect(IceColdBeerGenerator.catchUp(gap: 0.3) == 0)
        #expect(IceColdBeerGenerator.catchUp(gap: IceColdBeerGenerator.catchUpGap + 0.5) > 0.3)

        var engaged = 0
        var widest = 0.0
        // A level bar raised flat out climbs far faster than the fire until it meets a hole.
        for seed in UInt64(0)..<30 {
            var model = IceColdBeerModel(climbSeed: seed)
            while model.outcome == .playing && model.time < 30 {
                let before = model
                model.step(dt: dt, left: 1, right: 1)
                let after = model
                guard after.outcome == .playing, before.time > IceColdBeerGenerator.fireDelay else { continue }
                let gap = before.ballY - IceColdBeerPuzzle.ballRadius - before.fireY
                let rise = (after.fireY - before.fireY) / dt
                let base = IceColdBeerGenerator.climbFireRate(time: after.time)
                // (The fire waits `fireDelay` at the start, so a flat-out climb gets a head start first.)
                if before.time > IceColdBeerGenerator.fireDelay + 4 { widest = max(widest, gap) }
                if gap > IceColdBeerGenerator.catchUpGap + 0.05 {
                    engaged += 1
                    #expect(rise > base + 0.03)
                } else if gap < IceColdBeerGenerator.catchUpGap - 0.02 {
                    // (The model measures the gap after this step's bar move, so allow a little.)
                    #expect(abs(rise - base) < 1e-6)
                }
            }
        }
        print("IceColdBeer fire catch-up engaged \(engaged) steps, widest gap \(widest)")
        #expect(engaged > 0)
        // Even flat out (0.5/s) the fire stays within about a view below.
        #expect(widest < IceColdBeerGenerator.catchUpGap + (IceColdBeerPuzzle.endSpeed - IceColdBeerGenerator.climbFireStart) / IceColdBeerGenerator.catchUpGain + 0.05)
    }

    @Test func idleBarBurnsInInfinite() {
        var model = IceColdBeerModel(climbSeed: 3)
        #expect(model.hasFire && model.infinite)
        while model.outcome == .playing && model.time < 60 { model.step(dt: dt, left: 0, right: 0) }
        #expect(model.outcome == .lost)
        #expect(model.loss == .burned)
        #expect(model.score == 0)
        #expect(model.cameraY == 0)
        let ballBottom = IceColdBeerPuzzle.barMin - IceColdBeerPuzzle.ballRadius
        let rising = (ballBottom - IceColdBeerGenerator.fireStart) / IceColdBeerGenerator.climbFireStart
        #expect(abs(model.time - (IceColdBeerGenerator.fireDelay + rising)) < 0.05)
    }

    /// Infinite has no lit hole and no top: raising the bar flat out climbs past the normal board's top
    /// until something stops it, and it never wins.
    @Test func infiniteNeverWins() {
        for seed in UInt64(0)..<30 {
            var model = IceColdBeerModel(climbSeed: seed)
            while model.outcome == .playing && model.time < 60 { model.step(dt: dt, left: 1, right: 1) }
            #expect(model.outcome == .lost)
            #expect(model.loss != nil)
            if case .hole = model.loss { #expect(model.sunkHole != nil) }
        }
        // A level bar raised flat out goes straight up past the normal board's top limit.
        var model = IceColdBeerModel(climbSeed: 0)
        let start = model.ballX
        while model.outcome == .playing && model.time < 60 { model.step(dt: dt, left: 1, right: 1) }
        #expect(model.ballX == start)
        if case .hole = model.loss {} else { Issue.record("expected a hole, got \(String(describing: model.loss))") }
    }

    /// Infinite's fire starts faster than any tier's and keeps speeding up with no limit; outside
    /// Infinite it's the round's tier.
    @Test func infiniteFireKeepsSpeedingUp() {
        let start = IceColdBeerGenerator.climbFireRate(time: 0)
        #expect(start == IceColdBeerGenerator.climbFireStart)
        #expect(start > IceColdBeerGenerator.fireRate(for: .six))
        let rates = [0.0, 30, 60, 120, 600].map { IceColdBeerGenerator.climbFireRate(time: $0) }
        #expect(rates == rates.sorted() && Set(rates).count == rates.count)
        #expect(IceColdBeerGenerator.climbFireRate(time: 600) > IceColdBeerPuzzle.endSpeed)
        var hardcore = IceColdBeerModel(puzzle: handmade(), rules: Self.hardcore, tier: .four)
        for _ in 0..<(120 * 3) { hardcore.step(dt: dt, left: 1, right: 1) }
        #expect(hardcore.currentTier == .four)
        #expect(!hardcore.infinite)
    }
}
