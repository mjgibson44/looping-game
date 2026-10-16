import Foundation
import Testing
@testable import LoopingGame

struct IceColdBeerTests {
    nonisolated private static let difficulties: [Double] = [0, 0.35, 0.55, 0.75, 1]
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
        #expect(rows.map(\.holeCount) == [15, 18, 21, 23])
        #expect(rows.map(\.blockers) == [2, 3, 4, 4])
        #expect(rows.map(\.clearance) == [0.040, 0.036, 0.032, 0.029])
        #expect(rows.map(\.minSpacing) == [0.17, 0.16, 0.15, 0.14])
        #expect(IceColdBeerPuzzle.friction == 0.4)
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
        for seed in UInt64(0)..<600 {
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
        }
    }

    @Test func pathRespectsClearance() {
        for seed in UInt64(0)..<200 {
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

    @Test func modelFreezesAfterOutcome() {
        var model = IceColdBeerModel(puzzle: handmade(target: .init(x: 0.5, y: 0.3)))
        while model.outcome == .playing { model.step(dt: dt, left: 1, right: 1) }
        let snapshot = (model.leftY, model.rightY, model.time)
        model.step(dt: dt, left: -1, right: 1)
        #expect(model.leftY == snapshot.0 && model.rightY == snapshot.1 && model.time == snapshot.2)
    }

    // MARK: - Scripted player

    /// Follows the generator's corridor with a "carrot" that only advances while the ball keeps
    /// up. Tilts the bar around the ball to steer x and lifts the bar to steer y.
    private func runBot(_ puzzle: IceColdBeerPuzzle) -> IceColdBeerModel {
        let path = IceColdBeerGenerator.path(for: puzzle)!
        var lengths = [0.0]
        for i in 1..<path.count { lengths.append(lengths[i - 1] + path[i].distance(to: path[i - 1])) }
        func carrot(at s: Double) -> Point {
            guard let i = lengths.firstIndex(where: { $0 >= s }), i > 0 else { return s <= 0 ? path[0] : path.last! }
            let f = (s - lengths[i - 1]) / max(lengths[i] - lengths[i - 1], 1e-9)
            return Point(x: Double.lerp(path[i - 1].x, path[i].x, f), y: Double.lerp(path[i - 1].y, path[i].y, f))
        }
        func clamp(_ v: Double, _ limit: Double) -> Double { min(max(v, -limit), limit) }

        var model = IceColdBeerModel(puzzle: puzzle)
        var s = 0.0
        let tau = 0.05
        let gEff = puzzle.gravity * IceColdBeerPuzzle.rollingFactor
        while model.outcome == .playing && model.time < 240 {
            let ball = model.ball
            if ball.distance(to: carrot(at: s)) < 0.02 { s = min(lengths.last!, s + 0.6 * dt) }
            let goal = carrot(at: s)

            let vxWanted = clamp(4 * (goal.x - ball.x), 0.3)
            let axWanted = 6 * (vxWanted - model.ballVX)
            let slope = clamp(-(axWanted + IceColdBeerPuzzle.friction * model.ballVX) / gEff, 0.2)
            let vyWanted = clamp(5 * (goal.y - ball.y), 0.35)
            let pivot = ball.y + vyWanted * tau
            let leftWanted = pivot - slope * ball.x
            let rightWanted = pivot + slope * (IceColdBeerPuzzle.width - ball.x)

            func stick(_ wanted: Double, _ current: Double) -> Double {
                let rate = clamp((wanted - current) / (IceColdBeerPuzzle.endSpeed * tau), 1)
                return rate >= 0 ? rate.squareRoot() : -(-rate).squareRoot()
            }
            model.step(dt: dt, left: stick(leftWanted, model.leftY), right: stick(rightWanted, model.rightY))
        }
        return model
    }

    @Test(arguments: difficulties)
    func scriptedPlayerSinksTheLitHole(difficulty: Double) {
        var times: [Double] = []
        for seed in UInt64(0)..<150 {
            let model = runBot(puzzle(seed: seed, difficulty: difficulty))
            #expect(model.outcome == .won, "seed \(seed) d \(difficulty) loss \(String(describing: model.loss)) t \(model.time)")
            times.append(model.time)
        }
        times.sort()
        print("IceColdBeer bot d=\(difficulty) median \(times[times.count / 2])s max \(times.last!)s")
    }
}
