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

    /// Plays `model` with the scripted player until it's won or lost, `limit` seconds pass, or (in
    /// Infinite) `boards` lit holes are sunk. It plans a fresh route on every new board.
    private func runBot(
        _ start: IceColdBeerModel, viaBonus: Bool = false, limit: Double = 30, boards: Int = .max,
        watch: (IceColdBeerModel) -> Void = { _ in }
    ) -> IceColdBeerModel {
        var model = start
        var board = -1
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
        func clamp(_ v: Double, _ limit: Double) -> Double { min(max(v, -limit), limit) }

        let tau = 0.05
        while model.outcome == .playing && model.time < limit && model.score < boards {
            if model.boardIndex != board {
                board = model.boardIndex
                plan(model.puzzle)
            }
            let puzzle = model.puzzle
            let gEff = puzzle.gravity * IceColdBeerPuzzle.rollingFactor
            let ball = model.ball
            if ball.distance(to: carrot(at: s)) < 0.03 { s = min(lengths.last!, s + 0.85 * dt) }
            let goal = carrot(at: s)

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
            watch(model)
        }
        return model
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
    private static let infinite = MiniGameRules(bonuses: false, infinite: true)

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
                if model.outcome == .playing, model.boardTime > IceColdBeerGenerator.fireDelay {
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

    // MARK: - Infinite

    @Test func infiniteSinkingTheLitHoleDealsTheNextBoard() {
        let seed: UInt64 = 5
        let first = IceColdBeerGenerator.board(seed: seed, index: 0, tier: .three, withBonus: false)
        var model = IceColdBeerModel(puzzle: first, rules: Self.infinite, seed: seed)
        model = runBot(model, boards: 1)
        #expect(model.outcome == .playing)
        #expect(model.score == 1)
        #expect(model.sinking > 0)
        #expect(model.boardIndex == 0)
        // The ball rests in the hole for a beat, then a fresh board starts from the bottom.
        let sunkAt = model.time
        while model.sinking > 0 { model.step(dt: dt, left: 1, right: -1) }
        #expect(model.time - sunkAt >= IceColdBeerModel.sinkBeat - dt)
        #expect(model.boardIndex == 1)
        #expect(model.puzzle != first)
        #expect(model.puzzle == IceColdBeerGenerator.board(seed: seed, index: 1, tier: model.currentTier, withBonus: false))
        #expect(model.puzzle.bonus == nil)
        #expect(model.leftY == IceColdBeerPuzzle.barMin && model.rightY == IceColdBeerPuzzle.barMin)
        #expect(model.ballX == model.puzzle.startX && model.ballVX == 0)
        #expect(model.fireY == IceColdBeerGenerator.fireStart)
        #expect(model.boardTime == 0)
    }

    @Test func infiniteBoardSeedsAreDeterministicAndDistinct() {
        #expect(IceColdBeerGenerator.boardSeed(9, index: 0) == 9)
        let seeds = (0..<200).map { IceColdBeerGenerator.boardSeed(9, index: $0) }
        #expect(Set(seeds).count == seeds.count)
        #expect(seeds == (0..<200).map { IceColdBeerGenerator.boardSeed(9, index: $0) })
        #expect(IceColdBeerGenerator.boardSeed(10, index: 3) != IceColdBeerGenerator.boardSeed(9, index: 3))
    }

    /// Boards get more holes as the ramp steps up, and the fire climbs a little faster.
    @Test func infiniteBoardsFollowTheRamp() {
        for seed in UInt64(0)..<8 {
            let first = IceColdBeerGenerator.board(seed: seed, index: 0, tier: .three, withBonus: false)
            let model = runBot(IceColdBeerModel(puzzle: first, rules: Self.infinite, seed: seed), limit: 600, boards: 12)
            #expect(model.outcome == .playing, "seed \(seed) lost \(String(describing: model.loss)) on board \(model.boardIndex)")
            #expect(model.score == 12)
            #expect(model.time > 40)
            // The last board was dealt well after 30s, at tier 6.
            #expect(model.puzzle.holes.count == IceColdBeerGenerator.settings(for: .six).holeCount)
            print("IceColdBeer infinite seed \(seed): 12 boards in \(model.time)s")
        }
        // The pace follows the ramp over the whole run, not per board.
        let first = IceColdBeerGenerator.board(seed: 1, index: 0, tier: .three, withBonus: false)
        var tiers: [Tier] = []
        _ = runBot(IceColdBeerModel(puzzle: first, rules: Self.infinite, seed: 1), limit: 45) { model in
            #expect(model.currentTier == InfiniteRamp.tier(at: model.time))
            if tiers.last != model.currentTier { tiers.append(model.currentTier) }
        }
        #expect(tiers == [.three, .four, .five, .six])
        // Outside Infinite it's the round's tier throughout.
        var hardcore = IceColdBeerModel(puzzle: handmade(), rules: Self.hardcore, tier: .four)
        for _ in 0..<(120 * 3) { hardcore.step(dt: dt, left: 1, right: 1) }
        #expect(hardcore.currentTier == .four)
    }

    @Test func infiniteNeverWinsAndLosesToTheFire() {
        var model = IceColdBeerModel(puzzle: handmade(), rules: Self.infinite)
        while model.outcome == .playing && model.time < 60 { model.step(dt: dt, left: 0, right: 0) }
        #expect(model.outcome == .lost)
        #expect(model.loss == .burned)
        #expect(model.score == 0)
    }
}
