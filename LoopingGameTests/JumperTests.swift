import Testing
@testable import LoopingGame

struct JumperTests {
    nonisolated static let difficulties: [Double] = [0.35, 0.55, 0.75, 1]  // one per tier
    static let seedCount: UInt64 = 500
    static let dt = 1.0 / 120

    /// Scripted player that knows the level: jumps centred on each low obstacle and ducks
    /// through each high one. `jitter` adds a random timing error (±seconds) to every jump.
    static func runBot(_ puzzle: JumperPuzzle, jitter: Double = 0, rng: inout SeededRNG) -> JumperModel {
        let tune = JumperTuning.self
        let pad = 0.04
        var jumps: [Double] = []
        var ducks: [ClosedRange<Double>] = []
        for obstacle in puzzle.obstacles {
            let contact = puzzle.contactInterval(of: obstacle)
            switch obstacle.kind {
            case .low:
                let center = (contact.lowerBound + contact.upperBound) / 2
                let error = jitter == 0 ? 0 : Double.lerp(-jitter, jitter, rng.unit())
                jumps.append(center - tune.jumpDuration / 2 + error)
            case .high:
                ducks.append((contact.lowerBound - pad)...(contact.upperBound + pad))
            }
        }
        var model = JumperModel(puzzle: puzzle)
        var nextJump = 0
        while model.outcome == .playing && model.time < 60 {
            if nextJump < jumps.count, model.time >= jumps[nextJump] {
                model.jump()
                nextJump += 1
            }
            model.setDuck(ducks.contains { $0.contains(model.time) })
            model.step(dt: dt)
        }
        return model
    }

    @Test(arguments: difficulties)
    func generatorInvariants(difficulty: Double) {
        let p = JumperGenerator.params(difficulty: difficulty)
        let tune = JumperTuning.self
        let clearFraction = (1 - tune.lowHitHeight / tune.jumpPeak).squareRoot()
        var totalTime = 0.0
        defer { print("Jumper d=\(difficulty) average level time \(totalTime / Double(Self.seedCount))") }
        for seed in 0..<Self.seedCount {
            var rng = SeededRNG(seed: seed)
            let puzzle = JumperGenerator.generate(difficulty: difficulty, rng: &rng)
            totalTime += puzzle.finishTime
            #expect(puzzle.obstacles.count == p.obstacleCount)
            #expect((6...9).contains(puzzle.obstacles.count))
            #expect((3...10).contains(puzzle.finishTime), "finish \(puzzle.finishTime) seed \(seed)")
            // Time to react before the first obstacle arrives.
            #expect(puzzle.contactInterval(of: puzzle.obstacles[0]).lowerBound >= 0.8)
            for (a, b) in zip(puzzle.obstacles, puzzle.obstacles.dropFirst()) {
                #expect(b.x >= a.x + a.width, "obstacles overlap, seed \(seed)")
            }
            for obstacle in puzzle.obstacles {
                if Tier(difficulty: difficulty) == .one { #expect(!obstacle.isPairFollower) }
                if obstacle.kind == .low {
                    // A fixed jump has a comfortable timing window for every low obstacle.
                    let contact = puzzle.contactInterval(of: obstacle)
                    let window = clearFraction * tune.jumpDuration - (contact.upperBound - contact.lowerBound)
                    #expect(window >= 0.2, "jump window \(window) seed \(seed)")
                }
            }
        }
    }

    @Test(arguments: difficulties)
    func perfectPlayerWins(difficulty: Double) {
        for seed in 0..<Self.seedCount {
            var rng = SeededRNG(seed: seed)
            let puzzle = JumperGenerator.generate(difficulty: difficulty, rng: &rng)
            let model = Self.runBot(puzzle, rng: &rng)
            #expect(model.outcome == .won, "seed \(seed) hit obstacle \(model.hitObstacleIndex ?? -1)")
        }
    }

    @Test(arguments: difficulties)
    func sloppyPlayerStillWins(difficulty: Double) {
        // Timing errors of ±50 ms on every jump must be survivable.
        for seed in 0..<Self.seedCount {
            var rng = SeededRNG(seed: seed)
            let puzzle = JumperGenerator.generate(difficulty: difficulty, rng: &rng)
            var jitterRNG = SeededRNG(seed: seed &+ 99)
            let model = Self.runBot(puzzle, jitter: 0.05, rng: &jitterRNG)
            #expect(model.outcome == .won, "seed \(seed) hit obstacle \(model.hitObstacleIndex ?? -1)")
        }
    }

    @Test func tierTable() {
        let expected: [(Tier, speed: Double, count: Int, pair: Double, slack: Double, pairSlack: Double)] = [
            (.one, 5.2, 6, 0, 0.26, 0.16),
            (.two, 5.7, 7, 0.15, 0.23, 0.15),
            (.three, 6.1, 8, 0.30, 0.21, 0.135),
            (.four, 6.5, 9, 0.40, 0.18, 0.12),
        ]
        var previousGap = Double.infinity
        for row in expected {
            let p = JumperGenerator.params(difficulty: row.0.difficulty)
            #expect(p.speed == row.speed)
            #expect(p.obstacleCount == row.count)
            #expect(p.pairChance == row.pair)
            #expect(p.slack == row.slack)
            #expect(p.pairSlack == row.pairSlack)
            #expect(p.extraGap.upperBound < previousGap)  // the random gap shrinks with tier
            previousGap = p.extraGap.upperBound
        }
    }

    @Test func pairsAppearAtHighDifficulty() {
        var pairs = 0
        for seed in 0..<UInt64(200) {
            var rng = SeededRNG(seed: seed)
            pairs += JumperGenerator.generate(difficulty: 1, rng: &rng).obstacles.filter(\.isPairFollower).count
        }
        #expect(pairs > 100)
    }

    @Test func idlePlayerLoses() {
        for seed in 0..<UInt64(50) {
            var rng = SeededRNG(seed: seed)
            var model = JumperModel(puzzle: JumperGenerator.generate(difficulty: 0.35, rng: &rng))
            while model.outcome == .playing { model.step(dt: Self.dt) }
            #expect(model.outcome == .lost)
            #expect(model.hitObstacleIndex == 0)
        }
    }

    private func puzzle(_ kind: JumperObstacleKind) -> JumperPuzzle {
        // One obstacle whose contact is centred at t = 1.0.
        let speed = 5.0
        let width = kind == .low ? 0.6 : 1.0
        let x = JumperTuning.playerX + speed * 1.0 - width / 2
        return JumperPuzzle(speed: speed,
                            obstacles: [JumperObstacle(kind: kind, x: x, width: width, isPairFollower: false)],
                            finishTime: 2)
    }

    private func run(_ puzzle: JumperPuzzle, jumpAt: Double? = nil, duck: Bool = false, duckAt: Double? = nil) -> JumperModel {
        var model = JumperModel(puzzle: puzzle)
        model.setDuck(duck)
        var jumped = false
        var ducked = false
        while model.outcome == .playing {
            if let jumpAt, !jumped, model.time >= jumpAt { model.jump(); jumped = true }
            if let duckAt, !ducked, model.time >= duckAt { model.duck(); ducked = true }
            model.step(dt: Self.dt)
        }
        return model
    }

    @Test func lowObstacleNeedsAJump() {
        #expect(run(puzzle(.low)).outcome == .lost)
        #expect(run(puzzle(.low), duck: true).outcome == .lost)
        #expect(run(puzzle(.low), jumpAt: 1.0 - JumperTuning.jumpDuration / 2).outcome == .won)
        // Far too early or too late.
        #expect(run(puzzle(.low), jumpAt: 0.2).outcome == .lost)
        #expect(run(puzzle(.low), jumpAt: 0.95).outcome == .lost)
    }

    @Test func highObstacleNeedsADuck() {
        #expect(run(puzzle(.high)).outcome == .lost)
        // A duck only lasts `duckDuration`, so it has to come shortly before the contact at t = 1.0.
        #expect(run(puzzle(.high), duck: true).outcome == .lost)
        #expect(run(puzzle(.high), duckAt: 0.75).outcome == .won)
        #expect(run(puzzle(.high), jumpAt: 1.0 - JumperTuning.jumpDuration / 2).outcome == .lost)
    }

    @Test func tappingDuckDucksForTheMinimumDuration() {
        var model = JumperModel(puzzle: puzzle(.high))
        // Quick tap shortly before the high obstacle arrives (contact centred at t = 1.0).
        while model.time < 0.75 { model.step(dt: Self.dt) }
        model.setDuck(true)
        model.setDuck(false)
        #expect(model.isDucking)
        while model.outcome == .playing { model.step(dt: Self.dt) }
        #expect(model.outcome == .won)

        var standing = JumperModel(puzzle: puzzle(.low))
        standing.setDuck(true)
        standing.setDuck(false)
        for _ in 0..<Int((JumperTuning.duckDuration + 0.05) / Self.dt) { standing.step(dt: Self.dt) }
        #expect(!standing.isDucking)
    }

    @Test func jumpIsFixedAndDuckOnlyOnGround() {
        var model = JumperModel(puzzle: puzzle(.high))
        model.jump()
        model.step(dt: 0.1)
        let start = model.jumpStartTime
        model.jump()  // ignored mid-air
        #expect(model.jumpStartTime == start)
        model.setDuck(true)
        #expect(!model.isDucking)
        #expect(model.playerBottom > 0)
        for _ in 0..<30 { model.step(dt: Self.dt) }  // fast-fall lands well within the duck
        #expect(!model.isAirborne)
        #expect(model.isDucking)
        #expect(model.playerHitHeight == JumperTuning.duckHitHeight)
    }

    @Test func duckCannotBeHeldOrRetriggeredWhileDucking() {
        var model = JumperModel(puzzle: puzzle(.high))
        model.duck()
        let end = model.duckEndTime
        model.step(dt: 0.2)
        model.duck()  // ignored: still ducking
        #expect(model.duckEndTime == end)
        for _ in 0..<Int((JumperTuning.duckDuration) / Self.dt) { model.step(dt: Self.dt) }
        #expect(!model.isDucking)  // holding the button wouldn't have kept it down
    }

    @Test func duckMidJumpFastFallsThenDucks() {
        var model = JumperModel(puzzle: puzzle(.low))
        model.jump()
        for _ in 0..<12 { model.step(dt: Self.dt) }  // 0.1 s up
        let height = model.playerBottom
        #expect(height > 0.5)
        model.setDuck(true)
        #expect(model.isAirborne)
        model.step(dt: Self.dt)
        #expect(model.playerBottom < height)  // dropping straight away
        let fallSteps = Int((height / JumperTuning.fastFallSpeed) / Self.dt) + 2
        for _ in 0..<fallSteps { model.step(dt: Self.dt) }
        #expect(!model.isAirborne)
        #expect(model.isDucking)
    }

    @Test func jumpPeaksAtConfiguredHeight() {
        var model = JumperModel(puzzle: puzzle(.low))
        model.jump()
        var peak = 0.0
        while model.isAirborne {
            peak = max(peak, model.playerBottom)
            model.step(dt: Self.dt)
        }
        #expect(abs(peak - JumperTuning.jumpPeak) < 0.01)
        #expect(abs(model.time - JumperTuning.jumpDuration) < 0.02)
    }
}
