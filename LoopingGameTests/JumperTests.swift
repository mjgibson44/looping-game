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

    /// Steps the model while `condition` holds and the round is on, for at most `maxSteps` steps.
    static func step(_ model: inout JumperModel, maxSteps: Int = 3600, while condition: (JumperModel) -> Bool) {
        for _ in 0..<maxSteps {
            guard model.outcome == .playing, condition(model) else { return }
            model.step(dt: dt)
        }
    }

    /// The plan with one input moved to `time`.
    static func plan(_ puzzle: JumperPuzzle, moving index: Int, to time: Double) -> [JumperInput] {
        var inputs = puzzle.plan
        inputs[index] = inputs[index].shifted(by: time - inputs[index].time)
        return inputs.sorted { $0.time < $1.time }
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
        #expect(rows[0].speed == 6.1 && rows[0].slack == 0.21)
        #expect(rows.map(\.speed) == [6.1, 6.3, 6.5, 6.7, 6.9, 7.1])
        #expect(rows.map(\.acceleration) == [0, 0, 0, 0.15, 0.25, 0.4])
        #expect(rows.map(\.stepChance) == [0, 0.15, 0.2, 0.2, 0.25, 0.25])
        #expect(rows.map(\.ceilingChance) == [0, 0, 0.1, 0.15, 0.15, 0.2])
        #expect(rows.map(\.comboChance) == [0.1, 0.3, 0.35, 0.4, 0.45, 0.5])
        #expect(rows.map(\.tripleChance) == [0, 0, 0, 0.25, 0.35, 0.45])
        #expect(JumperGenerator.params(difficulty: Tier.six.difficulty) == rows[5])
        for (a, b) in zip(rows, rows.dropFirst()) {
            #expect(b.speed > a.speed)
            #expect(b.slack < a.slack)
            // Combos get more frequent, longer and tighter.
            #expect(b.comboChance > a.comboChance && b.tripleChance >= a.tripleChance)
            #expect(b.landToBar.upperBound < a.landToBar.upperBound && b.landToBar.lowerBound < a.landToBar.lowerBound)
            #expect(b.barToJump.upperBound < a.barToJump.upperBound && b.barToJump.lowerBound < a.barToJump.lowerBound)
            #expect(b.extraGap.upperBound < a.extraGap.upperBound)  // the random gap shrinks with tier
            #expect(b.wallHeight.upperBound > a.wallHeight.upperBound || b.wallHeight == a.wallHeight)
        }
    }

    @Test func tiersGetHarder() {
        // Higher tiers end faster and have more of the special obstacles (pits, steps, ceilings, combos).
        var previousShare = -1.0, previousSpeed = 0.0
        for tier in Tier.allCases {
            var special = 0, total = 0
            var endSpeed = 0.0
            for seed in 0..<UInt64(150) {
                let puzzle = generate(tier.difficulty, seed: seed)
                let comboMembers = Set(puzzle.combos.flatMap(\.obstacles))
                special += puzzle.obstacles.indices.filter {
                    ![.wall, .high].contains(puzzle.obstacles[$0].kind) || comboMembers.contains($0)
                }.count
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

    // MARK: - Jump/duck combos

    @Test func combosAppearAtEveryTier() {
        // Every level has a combo; higher tiers have more, and more of the inputs are in combos.
        var previousShare = 0.0
        var averages: [Double] = []
        for tier in Tier.allCases {
            let p = JumperGenerator.params(for: tier)
            var count = 0, triples = 0, comboInputs = 0, inputs = 0
            for seed in 0..<Self.seedCount {
                let puzzle = generate(tier.difficulty, seed: seed)
                #expect(!puzzle.combos.isEmpty, "tier \(tier.rawValue) seed \(seed) has no combo")
                count += puzzle.combos.count
                comboInputs += puzzle.combos.map(\.inputs.count).reduce(0, +)
                inputs += puzzle.plan.count
                for combo in puzzle.combos {
                    let beats = combo.pattern.beats
                    if beats.count == 3 { triples += 1 }
                    #expect(combo.obstacles.count == beats.count && combo.inputs.count == beats.count)
                    #expect(combo.gaps.count == beats.count - 1)
                    for (beat, action) in beats.enumerated() {
                        let obstacle = puzzle.obstacles[combo.obstacles[beat]]
                        let input = puzzle.plan[combo.inputs[beat]]
                        #expect(obstacle.kind == (action == .jump ? .wall : .high))
                        #expect(input.isDuck == (action == .duck))
                    }
                    // The obstacles of a combo come one after another.
                    #expect(zip(combo.obstacles, combo.obstacles.dropFirst()).allSatisfy { $1 == $0 + 1 })
                    for (beat, gap) in combo.gaps.enumerated() {
                        let range = beats[beat] == .jump ? p.landToBar : p.barToJump
                        #expect(range.contains(gap))
                    }
                }
            }
            let average = Double(count) / Double(Self.seedCount)
            let share = Double(comboInputs) / Double(inputs)
            print("Jumper tier \(tier.rawValue): \(average) combos per level, \(share) of inputs in combos, \(triples) triples")
            #expect(share > previousShare, "tier \(tier.rawValue) has fewer combos")
            #expect(tier >= .four ? triples > 10 : triples == 0)
            previousShare = share
            averages.append(average)
        }
        // Tier 1 has a few; from tier 2 (where steps and pits take up room too) the count keeps rising.
        #expect(averages[0] >= 1 && averages[0] < averages[5])
        #expect(zip(averages.dropFirst(), averages.dropFirst(2)).allSatisfy { $0 <= $1 + 0.02 })
    }

    @Test func combosAreTight() {
        // The gaps match the layout: the bar arrives `gap` after landing, and the planned jump comes
        // `gap` after leaving the bar.
        let tune = JumperTuning.self
        for tier in Tier.allCases {
            for seed in 0..<UInt64(100) {
                let puzzle = generate(tier.difficulty, seed: seed)
                for combo in puzzle.combos {
                    let beats = combo.pattern.beats
                    for (beat, gap) in combo.gaps.enumerated() {
                        let first = puzzle.plan[combo.inputs[beat]], second = puzzle.plan[combo.inputs[beat + 1]]
                        let bar = puzzle.contactInterval(of: puzzle.obstacles[combo.obstacles[beats[beat] == .duck ? beat : beat + 1]])
                        if beats[beat] == .jump {
                            #expect(abs(bar.lowerBound - (first.time + tune.jumpDuration) - gap) < 1e-6)
                            // The duck is due no later than the bar.
                            #expect(second.time <= bar.lowerBound - JumperGenerator.timingTolerance)
                        } else {
                            #expect(abs(second.time - bar.upperBound - gap) < 1e-6)
                        }
                    }
                }
            }
        }
        // At the top tier there's little time to think: duck within 0.19 s of landing, jump within
        // 0.13 s (plus the wall's slack) of leaving the bar.
        let top = JumperGenerator.params(for: .six)
        #expect(top.landToBar.upperBound <= 0.19 && top.barToJump.upperBound <= 0.13)
    }

    @Test(arguments: difficulties)
    func comboFairness(difficulty: Double) {
        // Every early/on-time/late combination of a combo's inputs (±60 ms) still wins the whole level.
        let d = JumperGenerator.timingTolerance
        for seed in 0..<UInt64(100) {
            let puzzle = generate(difficulty, seed: seed)
            for (comboIndex, combo) in puzzle.combos.enumerated() {
                #expect(JumperGenerator.combosHold(puzzle, combo, tolerance: d))
                let count = combo.inputs.count
                var combinations = 1
                for _ in 0..<count { combinations *= 3 }
                for code in 0..<combinations {
                    var inputs = puzzle.plan
                    var rest = code
                    for index in combo.inputs {
                        inputs[index] = inputs[index].shifted(by: Double(rest % 3 - 1) * d)
                        rest /= 3
                    }
                    let model = JumperGenerator.run(puzzle, inputs: inputs.sorted { $0.time < $1.time }, dt: Self.dt)
                    #expect(model.outcome == .won,
                            "seed \(seed) combo \(comboIndex) \(combo.pattern) offsets \(code) hit \(model.hitObstacleIndex ?? -1)")
                }
            }
        }
    }

    @Test(arguments: difficulties)
    func jumpOnlyPlayerLoses(difficulty: Double) {
        // Every level has a combo, so a player who never ducks runs into a bar.
        for seed in 0..<UInt64(100) {
            let puzzle = generate(difficulty, seed: seed)
            let model = JumperGenerator.run(puzzle, inputs: puzzle.plan.filter { !$0.isDuck }, dt: Self.dt)
            #expect(model.outcome == .lost)
            #expect(model.hitObstacleIndex.map { puzzle.obstacles[$0].kind } == .high, "seed \(seed)")
        }
    }

    @Test(arguments: difficulties)
    func duckingLateAfterTheWallHitsTheBar(difficulty: Double) {
        let tier = Tier(difficulty: difficulty)
        for seed in 0..<UInt64(100) {
            let puzzle = generate(difficulty, seed: seed)
            for combo in puzzle.combos {
                let beats = combo.pattern.beats
                for beat in 0..<(beats.count - 1) where beats[beat] == .jump {
                    let barIndex = combo.obstacles[beat + 1]
                    let duckIndex = combo.inputs[beat + 1]
                    let bar = puzzle.contactInterval(of: puzzle.obstacles[barIndex])
                    // Ducking just after the bar arrives is too late.
                    let late = JumperGenerator.run(puzzle, inputs: Self.plan(puzzle, moving: duckIndex, to: bar.lowerBound + 0.02),
                                                   dt: Self.dt)
                    #expect(late.outcome == .lost && late.hitObstacleIndex == barIndex, "seed \(seed)")
                    // At the top tiers, waiting to land and then reacting (0.25 s) is too slow too.
                    if tier >= .five {
                        let landing = puzzle.plan[combo.inputs[beat]].time + JumperTuning.jumpDuration
                        let slow = JumperGenerator.run(puzzle, inputs: Self.plan(puzzle, moving: duckIndex, to: landing + 0.25),
                                                       dt: Self.dt)
                        #expect(slow.outcome == .lost && slow.hitObstacleIndex == barIndex, "seed \(seed)")
                    }
                }
            }
        }
    }

    @Test(arguments: difficulties)
    func jumpingOutOfTheDuckNeedsGoodTiming(difficulty: Double) {
        let tier = Tier(difficulty: difficulty)
        for seed in 0..<UInt64(100) {
            let puzzle = generate(difficulty, seed: seed)
            for combo in puzzle.combos {
                let beats = combo.pattern.beats
                for beat in 0..<(beats.count - 1) where beats[beat] == .duck {
                    let barIndex = combo.obstacles[beat], wallIndex = combo.obstacles[beat + 1]
                    let jumpIndex = combo.inputs[beat + 1]
                    let bar = puzzle.contactInterval(of: puzzle.obstacles[barIndex])
                    // Jumping while still under the bar hits it.
                    let early = JumperGenerator.run(puzzle, inputs: Self.plan(puzzle, moving: jumpIndex, to: bar.upperBound - 0.04),
                                                    dt: Self.dt)
                    #expect(early.outcome == .lost && early.hitObstacleIndex == barIndex, "seed \(seed)")
                    // Hesitating after leaving the bar hits the wall (tier 1 forgives up to about 0.4 s).
                    let pause = tier >= .five ? 0.3 : 0.45
                    let late = JumperGenerator.run(puzzle, inputs: Self.plan(puzzle, moving: jumpIndex, to: bar.upperBound + pause),
                                                   dt: Self.dt)
                    #expect(late.outcome == .lost && late.hitObstacleIndex == wallIndex, "seed \(seed)")
                }
            }
        }
    }

    @Test func jumpThenDuckByHand() {
        // A wall centred at t = 1.0, then a bar whose contact starts 0.15 s after landing (t = 0.75 + 0.5).
        let tune = JumperTuning.self
        let speed = 5.0
        let barWidth = 0.9
        let barX = tune.playerX + tune.playerHitHalfWidth - tune.hitInset + speed * 1.4
        let level = JumperPuzzle(motion: JumperMotion(speed: speed),
                                 obstacles: [JumperObstacle(kind: .wall, x: tune.playerX + speed * 1.0 - 0.3, width: 0.6),
                                             JumperObstacle(kind: .high, x: barX, width: barWidth)],
                                 finishTime: 2.5)
        // Ducking just before landing (a quick drop) or right on landing wins.
        #expect(run(level, jumpAt: [0.75], duckAt: 1.2).outcome == .won)
        #expect(run(level, jumpAt: [0.75], duckAt: 1.3).outcome == .won)
        // Not ducking, ducking late, or ducking while still over the wall loses.
        #expect(run(level, jumpAt: [0.75]).hitObstacleIndex == 1)
        #expect(run(level, jumpAt: [0.75], duckAt: 1.45).hitObstacleIndex == 1)
        #expect(run(level, jumpAt: [0.75], duckAt: 0.95).hitObstacleIndex == 0)
    }

    @Test func duckThenJumpByHand() {
        // A bar whose contact runs from t = 1.0 to 1.24, then a wall centred at t = 1.6.
        let tune = JumperTuning.self
        let speed = 5.0
        let barX = tune.playerX + tune.playerHitHalfWidth - tune.hitInset + speed * 1.0
        let level = JumperPuzzle(motion: JumperMotion(speed: speed),
                                 obstacles: [JumperObstacle(kind: .high, x: barX, width: 1.0),
                                             JumperObstacle(kind: .wall, x: tune.playerX + speed * 1.6 - 0.3, width: 0.6)],
                                 finishTime: 2.5)
        // Jumping straight out of the duck clears the wall (the jump cancels the duck).
        #expect(run(level, jumpAt: [1.35], duckAt: 0.85).outcome == .won)
        // Too soon is still under the bar; too late hits the wall.
        #expect(run(level, jumpAt: [1.15], duckAt: 0.85).hitObstacleIndex == 0)
        #expect(run(level, jumpAt: [1.6], duckAt: 0.85).hitObstacleIndex == 1)
    }

    @Test func idlePlayerLoses() {
        for difficulty in Self.difficulties {
            for seed in 0..<UInt64(50) {
                let puzzle = generate(difficulty, seed: seed)
                var model = JumperModel(puzzle: puzzle)
                Self.step(&model) { _ in true }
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
        Self.step(&model) { $0.time < 0.76 }
        model.jump()
        Self.step(&model) { $0.isAirborne }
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
        Self.step(&model) { $0.time < 0.76 }
        model.jump()
        Self.step(&model) { $0.isAirborne }
        #expect(model.playerBottom == tune.platformHeight)
        Self.step(&model) { $0.playerBottom > 0 || $0.isAirborne }
        #expect(model.outcome == .playing)
        Self.step(&model) { _ in true }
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
        Self.step(&model) { $0.time < 0.75 }
        model.setDuck(true)
        model.setDuck(false)
        #expect(model.isDucking)
        Self.step(&model) { _ in true }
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
        Self.step(&model) {
            peak = max(peak, $0.playerBottom)
            return $0.isAirborne
        }
        #expect(abs(peak - JumperTuning.jumpPeak) < 0.01)
        #expect(abs(model.time - JumperTuning.jumpDuration) < 0.02)
        #expect(model.playerBottom == 0)
    }
}
