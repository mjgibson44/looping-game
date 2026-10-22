import Foundation
import Testing
@testable import LoopingGame

struct BricksTests {
    nonisolated static let tiers: [Tier] = Tier.allCases
    static let seedCount: UInt64 = 150
    static let dt = 1.0 / 120

    private func puzzle(seed: UInt64, tier: Tier) -> BricksPuzzle {
        var rng = SeededRNG(seed: seed)
        return BricksGenerator.generate(difficulty: tier.difficulty, rng: &rng)
    }

    /// Steps while `condition` holds, for at most `seconds` worth of steps (so a finished model,
    /// whose clock stops, can't hang a test).
    static func advance(_ model: inout BricksModel, seconds: Double, while condition: (BricksModel) -> Bool) {
        for _ in 0..<Int(seconds / dt) {
            guard condition(model) else { return }
            model.step(dt: dt)
        }
    }

    /// Runs a round, setting the paddle target from the model before every step.
    static func run(_ puzzle: BricksPuzzle, target: (BricksModel) -> Double?) -> BricksModel {
        var model = BricksModel(puzzle: puzzle)
        for _ in 0..<Int(30 / dt) {
            guard model.outcome == .playing else { break }
            if let x = target(model) { model.setTarget(x: x) }
            model.step(dt: dt)
        }
        return model
    }

    /// A hand-built board: no bricks unless given, and a long round.
    private func board(bricks: [BricksRect] = [], bonus: Int? = nil, speed: Double = 8, paddle: Double = 2) -> BricksPuzzle {
        BricksPuzzle(duration: 30, ballSpeed: speed, paddleWidth: paddle, bricks: bricks, bonusIndex: bonus, launchAngle: 0)
    }

    private func speed(_ ball: BricksBall) -> Double { hypot(ball.vx, ball.vy) }

    // MARK: - Generator

    @Test func tierTableMatchesSpec() {
        let rows = Tier.allCases.map { BricksGenerator.params(for: $0) }
        #expect(rows.map(\.duration) == [6.5, 7.0, 7.5, 7.5, 8.0, 8.0])
        #expect(rows.map(\.ballSpeed) == [12.0, 13.0, 13.8, 14.6, 15.3, 16.0])
        #expect(rows.map(\.paddleWidth) == [2.1, 1.9, 1.75, 1.62, 1.52, 1.45])
        #expect(rows.map(\.rows) == [4, 4, 5, 5, 6, 6])
        #expect(BricksGenerator.params(difficulty: 0) == rows[0])
        #expect(BricksGenerator.params(difficulty: 1) == rows[5])
        // Steadily harder: faster ball, narrower paddle, never a shorter round.
        for (a, b) in zip(rows, rows.dropFirst()) {
            #expect(b.ballSpeed > a.ballSpeed)
            #expect(b.paddleWidth < a.paddleWidth)
            #expect(b.duration >= a.duration)
            #expect(b.rows >= a.rows)
        }
    }

    /// The round is game-paced: it never lasts longer than its survival time, which must stay
    /// at least 3 s under the reward at every tier.
    @Test(arguments: tiers)
    func roundLengthFitsReward(tier: Tier) {
        let reward = BricksGame.descriptor.reward
        let duration = BricksGenerator.params(for: tier).duration
        print("Bricks tier \(tier.rawValue): \(duration)s round, reward \(reward)s")
        #expect(duration <= reward - 3)
        for seed in UInt64(0)..<50 {
            let model = Self.run(puzzle(seed: seed, tier: tier)) { $0.ball.x }
            #expect(model.time <= reward - 3 + Self.dt)
        }
    }

    @Test func generatorIsDeterministic() {
        #expect(puzzle(seed: 42, tier: .three) == puzzle(seed: 42, tier: .three))
        let launches = Set((UInt64(0)..<20).map { puzzle(seed: $0, tier: .three).launchAngle })
        #expect(launches.count > 10)
    }

    @Test(arguments: tiers)
    func generatorInvariants(tier: Tier) throws {
        let p = BricksGenerator.params(for: tier)
        let t = BricksTuning.self
        for seed in 0..<Self.seedCount {
            let board = puzzle(seed: seed, tier: tier)
            #expect(board.duration == p.duration && board.ballSpeed == p.ballSpeed && board.paddleWidth == p.paddleWidth)
            #expect(board.bricks.count == p.rows * t.columns)
            for (index, brick) in board.bricks.enumerated() {
                #expect(brick.minX >= 0 && brick.maxX <= t.width && brick.minY > 2 * t.ballRadius)
                #expect(brick.maxY < t.paddleY - 4, "bricks leave room above the paddle")
                for other in board.bricks[(index + 1)...] {
                    let apart = other.minX >= brick.maxX || other.maxX <= brick.minX
                        || other.minY >= brick.maxY || other.maxY <= brick.minY
                    #expect(apart)
                }
            }
            // One bonus brick, in the front row and off the centre line.
            let bonus = try #require(board.bonusIndex)
            #expect(bonus >= 0 && bonus < board.bricks.count)
            #expect(bonus / t.columns == p.rows - 1)
            #expect(t.bonusColumns.contains(bonus % t.columns))
            // Launch never flat: within the launch cone, either side.
            #expect(t.launchAngle.contains(abs(board.launchAngle)))
        }
    }

    // MARK: - Physics

    @Test func ballRidesThePaddleThenLaunches() {
        var model = BricksModel(puzzle: board())
        model.setTarget(x: 3)
        Self.advance(&model, seconds: BricksTuning.launchDelay - 0.05) { _ in true }
        #expect(!model.launched)
        #expect(model.ball.x == model.paddleX)
        Self.advance(&model, seconds: 1) { !$0.launched }
        #expect(model.launched)
        #expect(model.ball.vy < 0)
        #expect(abs(speed(model.ball) - 8) < 1e-9)
    }

    @Test func ballReflectsOffTheWalls() {
        let r = BricksTuning.ballRadius
        // Each step moves the ball 0.05 across, so starting 0.02 from a wall it bounces this step.
        var left = BricksModel(puzzle: board(), ball: BricksBall(x: r + 0.02, y: 5, vx: -6, vy: -2))
        left.step(dt: Self.dt)
        #expect(left.ball.vx == 6 && left.ball.vy == -2)
        #expect(left.ball.x >= r)

        var right = BricksModel(puzzle: board(), ball: BricksBall(x: BricksTuning.width - r - 0.02, y: 5, vx: 6, vy: 2))
        right.step(dt: Self.dt)
        #expect(right.ball.vx == -6 && right.ball.vy == 2)
        #expect(right.ball.x <= BricksTuning.width - r)

        var top = BricksModel(puzzle: board(), ball: BricksBall(x: 5, y: r + 0.02, vx: 2, vy: -6))
        top.step(dt: Self.dt)
        #expect(top.ball.vx == 2 && top.ball.vy == 6)
        #expect(top.ball.y >= r)
    }

    @Test func ballBreaksABrickAndBouncesBackDown() {
        let brick = BricksRect(minX: 4, minY: 3, maxX: 6, maxY: 3.5)
        var model = BricksModel(puzzle: board(bricks: [brick, BricksRect(minX: 1, minY: 1, maxX: 2, maxY: 1.5)]),
                                ball: BricksBall(x: 5, y: 4, vx: 1, vy: -8))
        Self.advance(&model, seconds: 1) { $0.alive[0] }
        #expect(!model.alive[0])
        #expect(model.bricksLeft == 1)
        #expect(model.ball.vy > 0 && model.ball.vx == 1)
        #expect(model.ball.y > 3.5, "bounced off the brick's underside")
        #expect(model.outcome == .playing)
    }

    @Test func ballBouncesOffABricksSide() {
        let brick = BricksRect(minX: 6, minY: 4, maxX: 7, maxY: 6)
        var model = BricksModel(puzzle: board(bricks: [brick, BricksRect(minX: 1, minY: 1, maxX: 2, maxY: 1.5)]),
                                ball: BricksBall(x: 5, y: 5, vx: 8, vy: -0.5))
        Self.advance(&model, seconds: 1) { $0.alive[0] }
        #expect(!model.alive[0])
        #expect(model.ball.vx == -8 && model.ball.vy == -0.5)
        #expect(model.ball.x < 6)
    }

    @Test func fastBallNeverTunnelsThroughABrick() {
        // A thin brick and a ball far faster than any tier, stepped at 120 Hz.
        let brick = BricksRect(minX: 0, minY: 3, maxX: BricksTuning.width, maxY: 3.1)
        var model = BricksModel(puzzle: board(bricks: [brick, BricksRect(minX: 0, minY: 0.5, maxX: 0.3, maxY: 0.6)], speed: 40),
                                ball: BricksBall(x: 5, y: 6, vx: 0, vy: -40))
        Self.advance(&model, seconds: 1) { $0.alive[0] }
        #expect(!model.alive[0])
        #expect(model.ball.vy > 0 && model.ball.y > 3.1)
    }

    @Test func paddleAngleDependsOnWhereTheBallLands() {
        let t = BricksTuning.self
        func bounce(offset: Double) -> BricksBall {
            var model = BricksModel(puzzle: board(paddle: 2),
                                    ball: BricksBall(x: 5 + offset, y: t.paddleY - 1, vx: 0, vy: 8), paddleX: 5)
            Self.advance(&model, seconds: 1) { $0.paddleHits == 0 }
            #expect(model.paddleHits == 1)
            return model.ball
        }
        let centre = bounce(offset: 0)
        #expect(abs(centre.vx) < 1e-9 && abs(centre.vy + 8) < 1e-9)
        let right = bounce(offset: 0.5)
        #expect(right.vx > 0 && right.vy < 0)
        #expect(abs(atan2(right.vx, -right.vy) - t.maxBounceAngle / 2) < 1e-6)
        let left = bounce(offset: -0.5)
        #expect(abs(left.vx + right.vx) < 1e-9)
        // The ends are clamped: never flatter than the max angle, and speed is kept.
        let edge = bounce(offset: 1.08)
        #expect(abs(atan2(edge.vx, -edge.vy) - t.maxBounceAngle) < 1e-6)
        #expect(abs(speed(edge) - 8) < 1e-9)
    }

    @Test func missingThePaddleLoses() {
        var model = BricksModel(puzzle: board(paddle: 2),
                                ball: BricksBall(x: 9, y: 8, vx: 0, vy: 8), paddleX: 2)
        Self.advance(&model, seconds: 5) { $0.outcome == .playing }
        #expect(model.outcome == .lost)
        #expect(model.missed)
        #expect(model.paddleHits == 0)
    }

    @Test func paddleSlidesAtAFiniteSpeed() {
        var model = BricksModel(puzzle: board(paddle: 2))
        model.steer(toFraction: 1)
        model.step(dt: 0.1)
        #expect(abs(model.paddleX - (5 + BricksTuning.paddleMaxSpeed * 0.1)) < 1e-9)
        model.step(dt: 1)
        #expect(model.paddleX == BricksTuning.width - 1)
        #expect(model.targetFraction == 1)
    }

    // MARK: - Rounds

    @Test(arguments: tiers)
    func trackingPaddleSurvivesEveryRound(tier: Tier) {
        for seed in 0..<Self.seedCount {
            let board = puzzle(seed: seed, tier: tier)
            let centred = Self.run(board) { $0.ball.x }
            #expect(centred.outcome == .won, "seed \(seed)")
            #expect(centred.time >= board.duration - 1e-9 || centred.bricksLeft == 0)
            // Aiming off-centre (to angle the ball back across) survives too.
            let aiming = Self.run(board) { $0.ball.x - 0.3 * board.paddleWidth * ($0.ball.vx > 0 ? 1 : -1) }
            #expect(aiming.outcome == .won, "aiming, seed \(seed)")
        }
    }

    @Test(arguments: tiers)
    func paddleParkedInACornerLoses(tier: Tier) {
        var losses = 0
        for seed in 0..<Self.seedCount {
            let model = Self.run(puzzle(seed: seed, tier: tier)) { $0.launched ? 0 : nil }
            if model.outcome == .lost { losses += 1 }
        }
        print("Bricks tier \(tier.rawValue): parked paddle loses \(losses)/\(Self.seedCount)")
        #expect(Double(losses) >= 0.8 * Double(Self.seedCount))
    }

    /// Aiming at the bonus brick gets it most rounds; just keeping the ball alive gets it less often.
    @Test(arguments: tiers)
    func bonusBrickIsReachable(tier: Tier) {
        let t = BricksTuning.self
        var aimed = 0, passive = 0
        for seed in 0..<Self.seedCount {
            let board = puzzle(seed: seed, tier: tier)
            let target = board.bricks[board.bonusIndex!]
            let aiming = Self.run(board) { model in
                guard model.ball.vy > 0, !model.bonusEarned else { return model.ball.x }
                // Land the ball on the part of the paddle that sends it at the bonus brick.
                let angle = atan2(target.midX - model.ball.x, t.paddleY - target.maxY)
                let offset = min(max(angle / t.maxBounceAngle, -0.9), 0.9)
                return model.ball.x - offset * board.paddleWidth / 2
            }
            if aiming.bonusEarned { aimed += 1 }
            if Self.run(board, target: { $0.ball.x }).bonusEarned { passive += 1 }
        }
        print("Bricks tier \(tier.rawValue): bonus aimed \(aimed)/\(Self.seedCount), passive \(passive)/\(Self.seedCount)")
        #expect(Double(aimed) >= 0.6 * Double(Self.seedCount))
        #expect(passive < aimed)
    }

    @Test func bonusBrickPaysOnce() {
        let bonus = BricksRect(minX: 4.5, minY: 2, maxX: 5.5, maxY: 2.5)
        let plain = BricksRect(minX: 0.3, minY: 2, maxX: 1.3, maxY: 2.5)
        var model = BricksModel(puzzle: board(bricks: [plain, bonus], bonus: 1))
        var awards = 0
        var wasEarned = false
        for _ in 0..<Int(6 / Self.dt) {
            guard model.outcome == .playing else { break }
            model.setTarget(x: model.ball.x)
            model.step(dt: Self.dt)
            if model.bonusEarned && !wasEarned { awards += 1 }
            wasEarned = model.bonusEarned
        }
        #expect(awards == 1)
        #expect(!model.alive[1])
        #expect(model.alive[0], "the plain brick is off the straight-up line")
    }

    @Test func plainBrickNoBonus() {
        let brick = BricksRect(minX: 4.5, minY: 2, maxX: 5.5, maxY: 2.5)
        var model = BricksModel(puzzle: board(bricks: [brick, BricksRect(minX: 0.3, minY: 1, maxX: 1, maxY: 1.4)], bonus: nil))
        Self.advance(&model, seconds: 3) { $0.alive[0] }
        #expect(!model.alive[0])
        #expect(!model.bonusEarned)
    }

    @Test func clearingEveryBrickWinsEarly() {
        let brick = BricksRect(minX: 4.5, minY: 2, maxX: 5.5, maxY: 2.5)
        var model = BricksModel(puzzle: board(bricks: [brick]))
        Self.advance(&model, seconds: 30) { $0.outcome == .playing }
        #expect(model.outcome == .won)
        #expect(model.bricksLeft == 0)
        #expect(model.time < 3)
    }

    // MARK: - Rules without bonuses

    @Test(arguments: tiers)
    func noBonusBrickWithoutBonuses(tier: Tier) {
        for seed in 0..<Self.seedCount {
            var rng = SeededRNG(seed: seed)
            let plain = BricksGenerator.generate(difficulty: tier.difficulty, rng: &rng, bonuses: false)
            let normal = puzzle(seed: seed, tier: tier)
            #expect(plain.bonusIndex == nil)
            // Otherwise the same board: the bonus brick is just a plain brick.
            #expect(plain.bricks == normal.bricks && plain.launchAngle == normal.launchAngle)
        }
    }

    // MARK: - Points duel

    @Test func qualityIsTheShareOfBricksBroken() {
        // One brick on the straight-up line, one off it.
        let centre = BricksRect(minX: 4.5, minY: 2, maxX: 5.5, maxY: 2.5)
        let corner = BricksRect(minX: 0.3, minY: 2, maxX: 1.3, maxY: 2.5)
        var model = BricksModel(puzzle: board(bricks: [corner, centre]))
        #expect(model.quality == 0)
        for _ in 0..<Int(4 / Self.dt) {
            model.setTarget(x: model.ball.x)
            model.step(dt: Self.dt)
        }
        #expect(model.outcome == .playing && model.brokenCount == 1)
        #expect(model.quality == 0.5)
        // Then the paddle leaves the ball: a loss scores the same share.
        model.setTarget(x: 0)
        Self.advance(&model, seconds: 10) { $0.outcome == .playing }
        #expect(model.outcome == .lost)
        #expect(model.quality == 0.5)
    }

    @Test func clearingTheBoardIsPerfect() {
        var model = BricksModel(puzzle: board(bricks: [BricksRect(minX: 4.5, minY: 2, maxX: 5.5, maxY: 2.5)]))
        Self.advance(&model, seconds: 30) { $0.outcome == .playing }
        #expect(model.outcome == .won)
        #expect(model.quality == 1)
    }

    @Test(arguments: tiers)
    func trackingPaddleQualityMatchesBricksBroken(tier: Tier) {
        for seed in 0..<UInt64(30) {
            let board = puzzle(seed: seed, tier: tier)
            let model = Self.run(board) { $0.ball.x }
            #expect(model.outcome == .won)
            #expect(model.quality == Double(model.brokenCount) / Double(board.bricks.count))
            #expect((0...1).contains(model.quality))
        }
    }
}
