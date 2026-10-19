import Testing
@testable import LoopingGame

struct JumperTests {
    nonisolated static let difficulties: [Double] = [0.2, 0.36, 0.52, 0.68, 0.84, 1]  // one per tier
    static let seedCount: UInt64 = 200
    static let dt = 1.0 / 120

    private func generate(_ difficulty: Double, seed: UInt64) -> JumperPuzzle {
        var rng = SeededRNG(seed: seed)
        return JumperGenerator.generate(difficulty: difficulty, rng: &rng)
    }

    /// Scripted player that plays the level's plan. `jitter` adds a random timing error (±seconds) to every input.
    static func runBot(_ puzzle: JumperPuzzle, jitter: Double = 0, rng: inout SeededRNG) -> JumperModel {
        let inputs = puzzle.plan.map { $0.shifted(by: jitter == 0 ? 0 : Double.lerp(-jitter, jitter, rng.unit())) }
        return JumperGenerator.run(puzzle, inputs: inputs.sorted { $0.time < $1.time }, dt: dt)
    }

    // MARK: - Generator

    @Test(arguments: difficulties)
    func generatorInvariants(difficulty: Double) {
        let tune = JumperTuning.self
        let tier = Tier(difficulty: difficulty)
        let p = JumperGenerator.params(difficulty: difficulty)
        let maxTime = JumperGame.descriptor.reward - 3
        var totalTime = 0.0
        defer { print("Jumper d=\(difficulty) average level time \(totalTime / Double(Self.seedCount))") }
        for seed in 0..<Self.seedCount {
            let puzzle = generate(difficulty, seed: seed)
            totalTime += puzzle.finishTime
            #expect(puzzle.motion == JumperMotion(speed: p.speed, acceleration: p.acceleration))
            #expect(puzzle.obstacles.count >= 5, "only \(puzzle.obstacles.count), seed \(seed)")
            #expect(puzzle.finishTime >= 3 && puzzle.finishTime <= maxTime, "finish \(puzzle.finishTime) seed \(seed)")
            #expect(zip(puzzle.plan, puzzle.plan.dropFirst()).allSatisfy { $0.time < $1.time })
            // Time to react before the first obstacle arrives.
            #expect(puzzle.contactInterval(of: puzzle.obstacles[0]).lowerBound >= 0.8)
            for (a, b) in zip(puzzle.obstacles, puzzle.obstacles.dropFirst()) {
                #expect(b.x >= a.x + a.width - 1e-9, "obstacles overlap, seed \(seed)")
            }
            for (index, obstacle) in puzzle.obstacles.enumerated() {
                if tier == .one { #expect([.wall, .high].contains(obstacle.kind)) }
                guard obstacle.kind == .wall else { continue }
                if obstacle.height == tune.tallWallHeight {
                    // A tall wall always stands right behind a platform.
                    let platform = puzzle.obstacles[index - 1]
                    #expect(platform.kind == .platform && abs(platform.x + platform.width - obstacle.x) < 1e-9)
                } else {
                    // A fixed jump has a comfortable timing window for every ordinary wall.
                    #expect(p.wallHeight.contains(obstacle.height))
                    let clear = (1 - (obstacle.height - tune.wallForgiveness) / tune.jumpPeak).squareRoot()
                    let contact = puzzle.contactInterval(of: obstacle)
                    let window = clear * tune.jumpDuration - (contact.upperBound - contact.lowerBound)
                    #expect(window >= 0.15, "jump window \(window) seed \(seed)")
                }
            }
            if tier >= .two {
                #expect(puzzle.obstacles.contains { $0.kind == .platform }, "no step, seed \(seed)")
            }
        }
    }

    @Test func tallWallNeedsAPlatform() {
        let tune = JumperTuning.self
        // From the ground the jump can't clear it; from a platform it can, with room to spare.
        #expect(tune.tallWallHeight - tune.wallForgiveness > tune.jumpPeak)
        #expect(tune.platformHeight + tune.jumpPeak > tune.tallWallHeight - tune.wallForgiveness + 0.4)
        // A jump from a platform still fits on screen.
        #expect(tune.platformHeight + tune.jumpPeak + tune.standHeight < tune.viewHeight - tune.groundDepth)
    }

    @Test(arguments: difficulties)
    func perfectPlayerWins(difficulty: Double) {
        for seed in 0..<Self.seedCount {
            let puzzle = generate(difficulty, seed: seed)
            var rng = SeededRNG(seed: seed)
            let model = Self.runBot(puzzle, rng: &rng)
            #expect(model.outcome == .won, "seed \(seed) hit obstacle \(model.hitObstacleIndex ?? -1)")
            #expect(model.time <= JumperGame.descriptor.reward - 3 + Self.dt)
        }
    }

    @Test(arguments: difficulties)
    func sloppyPlayerStillWins(difficulty: Double) {
        // Timing errors of ±50 ms on every input must be survivable.
        for seed in 0..<Self.seedCount {
            let puzzle = generate(difficulty, seed: seed)
            var jitterRNG = SeededRNG(seed: seed &+ 99)
            let model = Self.runBot(puzzle, jitter: 0.05, rng: &jitterRNG)
            #expect(model.outcome == .won, "seed \(seed) hit obstacle \(model.hitObstacleIndex ?? -1)")
        }
    }

    @Test func tierTable() {
        let rows = Tier.allCases.map { JumperGenerator.params(for: $0) }
        // Tier 1 plays like the old tier 3.
        #expect(rows[0].speed == 6.1 && rows[0].slack == 0.21 && rows[0].pairChance == 0.30 && rows[0].pairSlack == 0.135)
        #expect(rows.map(\.speed) == [6.1, 6.3, 6.5, 6.7, 6.9, 7.1])
        #expect(rows.map(\.acceleration) == [0, 0, 0, 0.15, 0.25, 0.4])
        #expect(rows.map(\.stepChance) == [0, 0.15, 0.2, 0.2, 0.25, 0.25])
        #expect(rows.map(\.ceilingChance) == [0, 0, 0.1, 0.15, 0.15, 0.2])
        #expect(JumperGenerator.params(difficulty: Tier.six.difficulty) == rows[5])
        for (a, b) in zip(rows, rows.dropFirst()) {
            #expect(b.speed > a.speed)
            #expect(b.slack < a.slack && b.pairSlack < a.pairSlack)
            #expect(b.pairChance >= a.pairChance)
            #expect(b.extraGap.upperBound < a.extraGap.upperBound)  // the random gap shrinks with tier
            #expect(b.wallHeight.upperBound > a.wallHeight.upperBound || b.wallHeight == a.wallHeight)
        }
    }

    @Test func tiersGetHarder() {
        // Higher tiers end faster and have more of the special obstacles (pits, steps, ceilings).
        var previousShare = -1.0, previousSpeed = 0.0
        for tier in Tier.allCases {
            var special = 0, total = 0
            var endSpeed = 0.0
            for seed in 0..<UInt64(150) {
                let puzzle = generate(tier.difficulty, seed: seed)
                special += puzzle.obstacles.filter { ![.wall, .high].contains($0.kind) }.count
                total += puzzle.obstacles.count
                endSpeed += puzzle.motion.speed(at: puzzle.finishTime) / 150
            }
            let share = Double(special) / Double(total)
            print("Jumper tier \(tier.rawValue) special share \(share), end speed \(endSpeed)")
            #expect(share >= previousShare - 0.02, "tier \(tier.rawValue) share \(share)")
            #expect(endSpeed > previousSpeed)
            previousShare = share
            previousSpeed = endSpeed
        }
    }

    @Test func specialObstaclesAppear() {
        var kinds: [Tier: Set<JumperObstacleKind>] = [:]
        for tier in Tier.allCases {
            for seed in 0..<UInt64(200) {
                kinds[tier, default: []].formUnion(generate(tier.difficulty, seed: seed).obstacles.map(\.kind))
            }
        }
        #expect(kinds[.one] == [.wall, .high])
        #expect(kinds[.two] == [.wall, .high, .pit, .platform])
        for tier in [Tier.three, .four, .five, .six] {
            #expect(kinds[tier] == [.wall, .high, .pit, .platform, .ceiling])
        }
    }

    @Test func pairsAppearAtHighDifficulty() {
        var pairs = 0
        for seed in 0..<UInt64(200) {
            pairs += generate(1, seed: seed).obstacles.filter(\.isPairFollower).count
        }
        print("Jumper tier 6 pairs \(pairs) in 200 levels")
        #expect(pairs > 50)
    }

    @Test func idlePlayerLoses() {
        for difficulty in Self.difficulties {
            for seed in 0..<UInt64(50) {
                let puzzle = generate(difficulty, seed: seed)
                var model = JumperModel(puzzle: puzzle)
                while model.outcome == .playing && model.time < 30 { model.step(dt: Self.dt) }
                #expect(model.outcome == .lost)
                // The first obstacle, or the wall after a ceiling (running under a ceiling is safe).
                let expected = puzzle.obstacles[0].kind == .ceiling ? 1 : 0
                #expect(model.hitObstacleIndex == expected, "seed \(seed)")
            }
        }
    }

    @Test func speedBuildsUp() {
        let motion = JumperMotion(speed: 6, acceleration: 0.5)
        #expect(motion.speed(at: 4) == 8)
        #expect(abs(motion.scroll(at: 4) - 28) < 1e-9)
        #expect(abs(motion.time(atScroll: 28) - 4) < 1e-9)
        #expect(abs(JumperMotion(speed: 5).time(atScroll: 10) - 2) < 1e-9)
    }

    // MARK: - Model

    /// Obstacles at speed 5 with no speed-up; `centre` is when each one's middle passes the player.
    private func puzzle(_ items: [(JumperObstacleKind, centre: Double, width: Double, height: Double?)],
                        finish: Double = 2.5) -> JumperPuzzle {
        let speed = 5.0
        let obstacles = items.map { kind, centre, width, height in
            JumperObstacle(kind: kind, x: JumperTuning.playerX + speed * centre - width / 2, width: width, height: height)
        }
        return JumperPuzzle(motion: JumperMotion(speed: speed), obstacles: obstacles, finishTime: finish)
    }

    /// One obstacle whose contact is centred at t = 1.0.
    private func puzzle(_ kind: JumperObstacleKind, height: Double? = nil) -> JumperPuzzle {
        let width: Double = switch kind {
        case .wall: 0.6
        case .pit: 1.6
        case .ceiling: 2.5
        default: 1.0
        }
        return puzzle([(kind, 1.0, width, height)], finish: 2)
    }

    private func run(_ puzzle: JumperPuzzle, jumpAt: [Double] = [], duckAt: Double? = nil) -> JumperModel {
        var inputs = jumpAt.map { JumperInput.jump(at: $0) }
        if let duckAt { inputs.append(.duck(at: duckAt)) }
        return JumperGenerator.run(puzzle, inputs: inputs.sorted { $0.time < $1.time }, dt: Self.dt)
    }

    @Test func wallNeedsAJump() {
        #expect(run(puzzle(.wall)).outcome == .lost)
        #expect(run(puzzle(.wall), duckAt: 0.75).outcome == .lost)
        #expect(run(puzzle(.wall), jumpAt: [1.0 - JumperTuning.jumpDuration / 2]).outcome == .won)
        // Far too early or too late.
        #expect(run(puzzle(.wall), jumpAt: [0.2]).outcome == .lost)
        #expect(run(puzzle(.wall), jumpAt: [0.95]).outcome == .lost)
    }

    @Test func tallerWallsShrinkTheWindow() {
        // A jump 80 ms early clears a normal wall but not a tall one of the highest tier.
        let early = 1.0 - JumperTuning.jumpDuration / 2 - 0.12
        #expect(run(puzzle(.wall, height: 0.55), jumpAt: [early]).outcome == .won)
        #expect(run(puzzle(.wall, height: 0.85), jumpAt: [early]).outcome == .lost)
    }

    @Test func tallWallCantBeJumpedFromTheGround() {
        let wall = puzzle(.wall, height: JumperTuning.tallWallHeight)
        for offset in stride(from: -0.15, through: 0.15, by: 0.01) {
            #expect(run(wall, jumpAt: [0.75 + offset]).outcome == .lost)
        }
    }

    /// A platform from t = 1.0 to the tall wall, which is centred at t = 1.9.
    private var step: JumperPuzzle {
        let tune = JumperTuning.self
        let speed = 5.0
        let front = tune.playerX + tune.playerHitHalfWidth - tune.hitInset + speed * 1.0
        let wallWidth = 0.5
        let wallX = tune.playerX + speed * 1.9 - wallWidth / 2
        return JumperPuzzle(motion: JumperMotion(speed: speed),
                            obstacles: [JumperObstacle(kind: .platform, x: front, width: wallX - front),
                                        JumperObstacle(kind: .wall, x: wallX, width: wallWidth, height: tune.tallWallHeight)],
                            finishTime: 3)
    }

    @Test func stepNeedsTwoJumps() {
        // Running into the platform loses; landing on it and then jumping the wall wins.
        #expect(run(step).outcome == .lost)
        #expect(run(step).hitObstacleIndex == 0)
        let onePlatformJump = run(step, jumpAt: [0.76])
        #expect(onePlatformJump.outcome == .lost)
        #expect(onePlatformJump.hitObstacleIndex == 1)
        #expect(onePlatformJump.playerBottom == JumperTuning.platformHeight)  // stood on it until the wall
        #expect(run(step, jumpAt: [0.76, 1.65]).outcome == .won)
        // Jumping early enough to land before the platform hits its side.
        #expect(run(step, jumpAt: [0.3, 1.65]).outcome == .lost)
    }

    @Test func standingOnAPlatform() {
        var model = JumperModel(puzzle: step)
        while model.time < 0.76 && model.outcome == .playing { model.step(dt: Self.dt) }
        model.jump()
        while model.isAirborne && model.time < 10 { model.step(dt: Self.dt) }
        #expect(model.playerBottom == JumperTuning.platformHeight)
        #expect(model.outcome == .playing)
        // Duck works up there too.
        model.duck()
        #expect(model.isDucking)
        model.step(dt: Self.dt)
        #expect(model.playerBottom == JumperTuning.platformHeight)
    }

    @Test func walkingOffAPlatformFallsToTheGround() {
        let tune = JumperTuning.self
        let front = tune.playerX + tune.playerHitHalfWidth - tune.hitInset + 5
        let platform = JumperObstacle(kind: .platform, x: front, width: 2)
        var model = JumperModel(puzzle: JumperPuzzle(motion: JumperMotion(speed: 5), obstacles: [platform], finishTime: 3))
        while model.time < 0.76 && model.outcome == .playing { model.step(dt: Self.dt) }
        model.jump()
        while model.isAirborne && model.time < 10 { model.step(dt: Self.dt) }
        #expect(model.playerBottom == tune.platformHeight)
        while (model.playerBottom > 0 || model.isAirborne) && model.time < 10 { model.step(dt: Self.dt) }
        #expect(model.outcome == .playing)
        while model.outcome == .playing && model.time < 30 { model.step(dt: Self.dt) }
        #expect(model.outcome == .won)
    }

    @Test func pitNeedsAJump() {
        let idle = run(puzzle(.pit))
        #expect(idle.outcome == .lost)
        #expect(idle.hitObstacleIndex == 0)
        #expect(idle.playerBottom < 0)
        #expect(run(puzzle(.pit), jumpAt: [0.75]).outcome == .won)
        // Jumping far too early lands in it.
        #expect(run(puzzle(.pit), jumpAt: [0.4]).outcome == .lost)
    }

    @Test func dontJumpUnderACeiling() {
        // Running under it is fine; jumping into it is not.
        #expect(run(puzzle(.ceiling)).outcome == .won)
        #expect(run(puzzle(.ceiling), jumpAt: [1.0]).outcome == .lost)
        #expect(run(puzzle(.ceiling), duckAt: 0.9).outcome == .won)
    }

    @Test func wallRightAfterACeiling() {
        // The ceiling's contact ends at about t = 1.3; the wall is centred at t = 1.75.
        let level = puzzle([(.ceiling, 1.0, 2.5, nil), (.wall, 1.75, 0.6, nil)])
        #expect(run(level, jumpAt: [1.5]).outcome == .won)
        #expect(run(level, jumpAt: [1.2]).outcome == .lost)  // still under the ceiling
        #expect(run(level).outcome == .lost)
    }

    @Test func highObstacleNeedsADuck() {
        #expect(run(puzzle(.high)).outcome == .lost)
        // A duck lasts `duckDuration`, so tap shortly before the obstacle arrives.
        #expect(run(puzzle(.high), duckAt: 0.75).outcome == .won)
        #expect(run(puzzle(.high), jumpAt: [1.0 - JumperTuning.jumpDuration / 2]).outcome == .lost)
    }

    @Test func tappingDuckDucksForTheMinimumDuration() {
        var model = JumperModel(puzzle: puzzle(.high))
        // Quick tap shortly before the high obstacle arrives (contact centred at t = 1.0).
        while model.time < 0.75 && model.outcome == .playing { model.step(dt: Self.dt) }
        model.setDuck(true)
        model.setDuck(false)
        #expect(model.isDucking)
        while model.outcome == .playing && model.time < 30 { model.step(dt: Self.dt) }
        #expect(model.outcome == .won)

        var standing = JumperModel(puzzle: puzzle(.wall))
        standing.setDuck(true)
        standing.setDuck(false)
        for _ in 0..<Int((JumperTuning.duckDuration + 0.05) / Self.dt) { standing.step(dt: Self.dt) }
        #expect(!standing.isDucking)
    }

    @Test func jumpIsFixedAndDuckOnlyOnGround() {
        var model = JumperModel(puzzle: puzzle(.high))
        model.jump()
        model.step(dt: 0.1)
        let flight = model.flight
        model.jump()  // ignored mid-air
        #expect(model.flight == flight)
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
        var model = JumperModel(puzzle: puzzle(.wall))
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
        var model = JumperModel(puzzle: puzzle(.wall))
        model.jump()
        var peak = 0.0
        while model.isAirborne && model.time < 10 {
            peak = max(peak, model.playerBottom)
            model.step(dt: Self.dt)
        }
        #expect(abs(peak - JumperTuning.jumpPeak) < 0.01)
        #expect(abs(model.time - JumperTuning.jumpDuration) < 0.02)
        #expect(model.playerBottom == 0)
    }
}
