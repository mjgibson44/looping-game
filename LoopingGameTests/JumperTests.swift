import Testing
@testable import LoopingGame

struct JumperTests {
    nonisolated static let difficulties: [Double] = [0.2, 0.36, 0.52, 0.68, 0.84, 1]  // one per tier
    static let seedCount: UInt64 = 200
    static let dt = 1.0 / 120

    /// Levels for seeds 0..<seedCount at every tier, generated once and shared by the tests.
    static let levels: [[JumperPuzzle]] = Tier.allCases.map { tier in
        (0..<seedCount).map { seed in
            var rng = SeededRNG(seed: seed)
            return JumperGenerator.generate(difficulty: tier.difficulty, rng: &rng)
        }
    }

    private func generate(_ difficulty: Double, seed: UInt64) -> JumperPuzzle {
        if seed < Self.seedCount { return Self.levels[Tier(difficulty: difficulty).rawValue - 1][Int(seed)] }
        var rng = SeededRNG(seed: seed)
        return JumperGenerator.generate(difficulty: difficulty, rng: &rng)
    }

    /// Scripted player that plays the level's plan. `jitter` adds a random timing error (±seconds) to every
    /// input, kept within the run tolerance for a run's jumps.
    static func runBot(_ puzzle: JumperPuzzle, jitter: Double = 0, rng: inout SeededRNG) -> JumperModel {
        let tolerances = puzzle.tolerances
        let inputs = puzzle.plan.enumerated().map { index, input in
            let error = min(jitter, tolerances[index])
            return input.shifted(by: jitter == 0 ? 0 : Double.lerp(-error, error, rng.unit()))
        }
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

    /// Plays the whole level with the given plan inputs shifted by -d, 0 or +d in every combination.
    static func everyCombinationWins(_ puzzle: JumperPuzzle, inputs group: [Int], tolerance d: Double) -> (Bool, Int) {
        var combinations = 1
        for _ in group { combinations *= 3 }
        for code in 0..<combinations {
            var inputs = puzzle.plan
            var rest = code
            for index in group {
                inputs[index] = inputs[index].shifted(by: Double(rest % 3 - 1) * d)
                rest /= 3
            }
            let model = JumperGenerator.run(puzzle, inputs: inputs.sorted { $0.time < $1.time }, dt: dt)
            if model.outcome != .won { return (false, code) }
        }
        return (true, -1)
    }

    // MARK: - Generator

    @Test(arguments: difficulties)
    func generatorInvariants(difficulty: Double) {
        let tune = JumperTuning.self
        let tier = Tier(difficulty: difficulty)
        let p = JumperGenerator.params(difficulty: difficulty)
        let maxTime = JumperGame.descriptor.reward - 3
        var totalTime = 0.0, longest = 0.0
        defer {
            print("Jumper tier \(tier.rawValue) level time average \(totalTime / Double(Self.seedCount)), max \(longest)")
        }
        for seed in 0..<Self.seedCount {
            let puzzle = generate(difficulty, seed: seed)
            totalTime += puzzle.finishTime
            longest = max(longest, puzzle.finishTime)
            #expect(puzzle.motion == JumperMotion(speed: p.speed, acceleration: p.acceleration))
            #expect(puzzle.obstacles.count >= 5, "only \(puzzle.obstacles.count), seed \(seed)")
            #expect(puzzle.finishTime >= 5 && puzzle.finishTime <= maxTime, "finish \(puzzle.finishTime) seed \(seed)")
            #expect(zip(puzzle.plan, puzzle.plan.dropFirst()).allSatisfy { $0.time < $1.time })
            // Every level has a combo and a platform run.
            #expect(!puzzle.combos.isEmpty, "no combo, seed \(seed)")
            #expect(!puzzle.runs.isEmpty, "no run, seed \(seed)")
            // Time to react before the first obstacle arrives.
            #expect(puzzle.contactInterval(of: puzzle.obstacles[0]).lowerBound >= 0.8)
            for (a, b) in zip(puzzle.obstacles, puzzle.obstacles.dropFirst()) {
                #expect(b.x >= a.x + a.width - 1e-9, "obstacles overlap, seed \(seed)")
            }
            for (index, obstacle) in puzzle.obstacles.enumerated() {
                guard obstacle.kind == .wall else { continue }
                if obstacle.height == tune.tallWallHeight {
                    // A tall wall always stands right behind a platform.
                    let platform = puzzle.obstacles[index - 1]
                    #expect(platform.kind == .platform && abs(platform.x + platform.width - obstacle.x) < 1e-9)
                } else {
                    // A fixed jump has a fair timing window for every ordinary wall.
                    #expect(p.wallHeight.contains(obstacle.height))
                    let clear = (1 - (obstacle.height - tune.wallForgiveness) / tune.jumpPeak).squareRoot()
                    let contact = puzzle.contactInterval(of: obstacle)
                    let window = clear * tune.jumpDuration - (contact.upperBound - contact.lowerBound)
                    #expect(window >= 0.15, "jump window \(window) seed \(seed)")
                }
            }
        }
    }

    @Test func tallWallNeedsAPlatform() {
        let tune = JumperTuning.self
        // From the ground the jump can't clear it; from a platform it can, with room to spare.
        #expect(tune.tallWallHeight - tune.wallForgiveness > tune.jumpPeak)
        #expect(tune.platformHeight + tune.jumpPeak > tune.tallWallHeight - tune.wallForgiveness + 0.4)
        // A jump from a platform or the highest pillar still fits on screen.
        let screenTop = tune.viewHeight - tune.groundDepth
        #expect(tune.platformHeight + tune.jumpPeak + tune.standHeight < screenTop)
        #expect(tune.pillarHeights.upperBound + tune.jumpPeak + tune.standHeight < screenTop)
        // Even the tallest ordinary wall can be jumped from the ground.
        let top = JumperGenerator.params(for: .six).wallHeight.upperBound
        #expect(top - tune.wallForgiveness < tune.jumpPeak - 0.3)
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
        // Timing errors of ±50 ms on every input (within the run tolerance in a run) must be survivable.
        for seed in 0..<Self.seedCount {
            let puzzle = generate(difficulty, seed: seed)
            for round in 0..<UInt64(3) {
                var jitterRNG = SeededRNG(seed: seed &* 7 &+ round &+ 99)
                let model = Self.runBot(puzzle, jitter: 0.05, rng: &jitterRNG)
                #expect(model.outcome == .won, "seed \(seed) round \(round) hit obstacle \(model.hitObstacleIndex ?? -1)")
            }
        }
    }

    @Test(arguments: difficulties)
    func everyLevelIsRobust(difficulty: Double) {
        // The generator's own check: every input ±60 ms early, late or alternating, and every
        // combination within each combo and each run.
        for seed in 0..<UInt64(50) {
            #expect(JumperGenerator.isRobust(generate(difficulty, seed: seed)), "seed \(seed)")
        }
    }

    @Test func tierTable() {
        let rows = Tier.allCases.map { JumperGenerator.params(for: $0) }
        #expect(rows.map(\.speed) == [7.0, 7.6, 8.2, 8.8, 9.4, 10.0])
        #expect(rows.map(\.acceleration) == [0.2, 0.3, 0.4, 0.5, 0.6, 0.7])
        #expect(rows.map(\.slack) == [0.14, 0.12, 0.10, 0.08, 0.07, 0.06])
        #expect(rows.map(\.extraGap) == [0...0.12, 0...0.10, 0...0.08, 0...0.06, 0...0.05, 0...0.04])
        #expect(rows.map(\.wallHeight) == [0.55...0.75, 0.55...0.85, 0.6...0.95, 0.6...1.0, 0.65...1.05, 0.7...1.1])
        #expect(rows.map(\.ceilingChance) == [0.10, 0.15, 0.15, 0.20, 0.20, 0.25])
        #expect(rows.map(\.comboChance) == [0.30, 0.35, 0.40, 0.45, 0.50, 0.55])
        #expect(rows.map(\.tripleChance) == [0, 0.15, 0.25, 0.35, 0.45, 0.55])
        #expect(rows.map(\.landToBar) == [0.26...0.32, 0.22...0.28, 0.19...0.24, 0.16...0.21, 0.14...0.18, 0.12...0.16])
        #expect(rows.map(\.barToJump) == [0.15...0.20, 0.13...0.17, 0.12...0.15, 0.10...0.13, 0.09...0.12, 0.08...0.11])
        // Pits and steps at every tier.
        #expect(rows.allSatisfy { $0.pitChance > 0 && $0.stepChance > 0 })
        // Platform runs: from 2 roomy pillars at tier 1 to up to 4 tight ones at tier 6.
        #expect(rows.map(\.runChance) == [0.15, 0.20, 0.25, 0.30, 0.35, 0.40])
        #expect(rows.map(\.pillars) == [2...2, 2...3, 3...3, 3...4, 3...4, 4...4])
        #expect(rows.map(\.waitPillars) == [1...1, 1...1, 1...1, 1...2, 1...2, 1...2])
        #expect(rows.map(\.wait) == [0.28...0.35, 0.25...0.32, 0.22...0.30, 0.20...0.27, 0.17...0.24, 0.15...0.22])
        #expect(rows.map(\.pillarWidth) == [0.9, 0.8, 0.75, 0.7, 0.6, 0.55])
        #expect(rows.map(\.runTolerance) == [0.05, 0.045, 0.04, 0.035, 0.03, 0.025])
        #expect(rows.map(\.stand) == [0.02...0.06, 0.01...0.05, 0.01...0.04, 0...0.03, 0...0.02, 0...0.01])
        // Skinny: a pillar's top is about the runner's width (0.4) or a little more.
        #expect(rows.allSatisfy { $0.pillarWidth < 1 && $0.pillarWidth > 2 * JumperTuning.playerHitHalfWidth })
        #expect(rows.allSatisfy { $0.runTolerance < JumperGenerator.timingTolerance })
        #expect(JumperGenerator.params(difficulty: Tier.six.difficulty) == rows[5])
        for (a, b) in zip(rows, rows.dropFirst()) {
            #expect(b.speed > a.speed && b.acceleration > a.acceleration)
            #expect(b.slack < a.slack)
            #expect(b.comboChance > a.comboChance && b.tripleChance > a.tripleChance)
            #expect(b.runChance > a.runChance && b.pillars.upperBound >= a.pillars.upperBound)
            #expect(b.stand.upperBound < a.stand.upperBound)
            // Waits get shorter and there can be more of them.
            #expect(b.wait.lowerBound < a.wait.lowerBound && b.wait.upperBound < a.wait.upperBound)
            #expect(b.waitPillars.upperBound >= a.waitPillars.upperBound)
            #expect(b.pillarWidth < a.pillarWidth && b.runTolerance < a.runTolerance)
            #expect(b.rise.upperBound > a.rise.upperBound)
        }
        // Tier 1 plays at least as fast as the old tier 6.
        #expect(rows[0].speed >= 7.0 && rows[0].slack <= 0.16)
    }

    @Test func tiersGetHarder() {
        // Higher tiers end faster, and more of the inputs are in combos and runs.
        var previousShare = -1.0, previousSpeed = 0.0
        for tier in Tier.allCases {
            var grouped = 0, total = 0
            var endSpeed = 0.0
            for seed in 0..<Self.seedCount {
                let puzzle = generate(tier.difficulty, seed: seed)
                grouped += puzzle.combos.map(\.inputs.count).reduce(0, +) + puzzle.runs.map(\.inputs.count).reduce(0, +)
                total += puzzle.plan.count
                endSpeed += puzzle.motion.speed(at: puzzle.finishTime) / Double(Self.seedCount)
            }
            let share = Double(grouped) / Double(total)
            print("Jumper tier \(tier.rawValue): \(share) of inputs in combos and runs, end speed \(endSpeed)")
            #expect(share > previousShare, "tier \(tier.rawValue) share \(share)")
            #expect(endSpeed > previousSpeed)
            previousShare = share
            previousSpeed = endSpeed
        }
    }

    @Test func specialObstaclesAppear() {
        // Every tier has all of them: walls, bars, ceilings, pits, and platforms (steps and pillars).
        for tier in Tier.allCases {
            var kinds: Set<JumperObstacleKind> = []
            var steps = 0
            for seed in 0..<Self.seedCount {
                let puzzle = generate(tier.difficulty, seed: seed)
                kinds.formUnion(puzzle.obstacles.map(\.kind))
                steps += puzzle.obstacles.filter { $0.height == JumperTuning.tallWallHeight }.count
            }
            #expect(kinds == [.wall, .high, .pit, .platform, .ceiling], "tier \(tier.rawValue)")
            #expect(steps > 10, "tier \(tier.rawValue) has \(steps) steps")
        }
    }

    // MARK: - Jump/duck combos

    @Test func combosAppearAtEveryTier() {
        var averages: [Double] = []
        for tier in Tier.allCases {
            let p = JumperGenerator.params(for: tier)
            var count = 0, triples = 0
            for seed in 0..<Self.seedCount {
                let puzzle = generate(tier.difficulty, seed: seed)
                #expect(!puzzle.combos.isEmpty, "tier \(tier.rawValue) seed \(seed) has no combo")
                count += puzzle.combos.count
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
                    // The obstacles and inputs of a combo come one after another.
                    #expect(zip(combo.obstacles, combo.obstacles.dropFirst()).allSatisfy { $1 == $0 + 1 })
                    #expect(zip(combo.inputs, combo.inputs.dropFirst()).allSatisfy { $1 == $0 + 1 })
                    for (beat, gap) in combo.gaps.enumerated() {
                        let range = beats[beat] == .jump ? p.landToBar : p.barToJump
                        #expect(range.contains(gap))
                    }
                }
            }
            let average = Double(count) / Double(Self.seedCount)
            print("Jumper tier \(tier.rawValue): \(average) combos per level, \(triples) triples")
            #expect(average >= 1.5, "tier \(tier.rawValue)")
            #expect(tier >= .two ? triples > 10 : triples == 0)
            averages.append(average)
        }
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
        // At the top tier there's little time to think: duck within 0.16 s of landing, jump within
        // 0.11 s (plus the wall's slack) of leaving the bar.
        let top = JumperGenerator.params(for: .six)
        #expect(top.landToBar.upperBound <= 0.16 && top.barToJump.upperBound <= 0.11)
    }

    @Test(arguments: difficulties)
    func comboFairness(difficulty: Double) {
        // Every early/on-time/late combination of a combo's inputs (±60 ms) still wins the whole level.
        let d = JumperGenerator.timingTolerance
        for seed in 0..<UInt64(40) {
            let puzzle = generate(difficulty, seed: seed)
            for (comboIndex, combo) in puzzle.combos.enumerated() {
                #expect(JumperGenerator.combosHold(puzzle, combo, tolerance: d))
                let (won, code) = Self.everyCombinationWins(puzzle, inputs: combo.inputs, tolerance: d)
                #expect(won, "seed \(seed) combo \(comboIndex) \(combo.pattern) offsets \(code)")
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
                    // From tier 3, waiting to land and then reacting (0.25 s) is too slow too.
                    if tier >= .three {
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
                    // Hesitating after leaving the bar hits the wall.
                    let pause = tier >= .four ? 0.35 : 0.45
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

    // MARK: - Platform runs

    @Test func runsAppearFromTierOne() {
        // Every level has a run (a second one fits now and then); higher tiers' runs have more pillars.
        // Late in a fast level skinny pillars go by too fast to land on, so there's rarely room for two.
        var previousPillarsPerRun = 0.0, firstPillarsPerLevel = 0.0
        var anyUp = false, anyDown = false
        for tier in Tier.allCases {
            let p = JumperGenerator.params(for: tier)
            var runs = 0, runInputs = 0, inputs = 0, pillars = 0
            for seed in 0..<Self.seedCount {
                let puzzle = generate(tier.difficulty, seed: seed)
                runs += puzzle.runs.count
                inputs += puzzle.plan.count
                for run in puzzle.runs {
                    runInputs += run.inputs.count
                    pillars += run.pillars.count
                    #expect(p.pillars.contains(run.pillars.count))
                    #expect(run.pits.count == run.pillars.count + 1 && run.inputs.count == run.pillars.count + 1)
                    // Skinny pillars and wider wait pillars, mixed: every run has both.
                    #expect(run.stands.count == run.pillars.count && run.waits.count == run.pillars.count)
                    #expect(run.waits.contains(true) && run.waits.contains(false), "seed \(seed)")
                    #expect(p.waitPillars.contains(run.waits.filter { $0 }.count))
                    #expect(run.tolerance == p.runTolerance)
                    for (pillar, (stand, isWait)) in zip(run.pillars, zip(run.stands, run.waits)) {
                        let width = puzzle.obstacles[pillar].width
                        if isWait {
                            #expect(p.wait.contains(stand))
                            // Clearly wider than a skinny pillar.
                            #expect(width > p.pillarWidth + 0.6, "wait pillar \(width) seed \(seed)")
                        } else {
                            // The stand is cut short when a pillar goes by too fast for it.
                            #expect(stand >= 0 && stand <= p.stand.upperBound)
                            #expect(abs(width - p.pillarWidth) < 1e-9)
                        }
                    }
                    #expect(zip(run.inputs, run.inputs.dropFirst()).allSatisfy { $1 == $0 + 1 })
                    #expect(run.inputs.allSatisfy { !puzzle.plan[$0].isDuck })
                    // Pit, pillar, pit, …, pillar, pit, edge to edge.
                    var members: [Int] = []
                    for (i, pillar) in run.pillars.enumerated() { members += [run.pits[i], pillar] }
                    members.append(run.pits.last!)
                    #expect(zip(members, members.dropFirst()).allSatisfy { $1 == $0 + 1 }, "seed \(seed)")
                    for (a, b) in zip(members, members.dropFirst()) {
                        let left = puzzle.obstacles[a], right = puzzle.obstacles[b]
                        #expect(abs(left.x + left.width - right.x) < 1e-9)
                    }
                    for pit in run.pits {
                        #expect(puzzle.obstacles[pit].kind == .pit)
                        #expect(puzzle.obstacles[pit].width >= 0.9, "narrow pit, seed \(seed)")
                    }
                    let heights = run.pillars.map { puzzle.obstacles[$0].height }
                    for (index, height) in zip(run.pillars, heights) {
                        #expect(puzzle.obstacles[index].kind == .platform)
                        #expect(JumperTuning.pillarHeights.contains(height))
                    }
                    for (a, b) in zip(heights, heights.dropFirst()) {
                        #expect(abs(b - a) >= p.rise.lowerBound - 1e-9 || [JumperTuning.pillarHeights.lowerBound,
                                                                          JumperTuning.pillarHeights.upperBound].contains(b))
                        if b > a { anyUp = true }
                        if b < a { anyDown = true }
                    }
                }
            }
            let share = Double(runInputs) / Double(inputs)
            print("Jumper tier \(tier.rawValue): \(Double(runs) / Double(Self.seedCount)) runs per level, "
                  + "\(Double(pillars) / Double(max(1, runs))) pillars per run, \(share) of inputs in runs")
            #expect(runs >= Int(Self.seedCount))
            let pillarsPerLevel = Double(pillars) / Double(Self.seedCount)
            let pillarsPerRun = Double(pillars) / Double(runs)
            #expect(pillarsPerRun > previousPillarsPerRun - 0.05, "tier \(tier.rawValue)")
            if tier == .one { firstPillarsPerLevel = pillarsPerLevel }
            if tier == .six { #expect(pillarsPerLevel > 1.4 * firstPillarsPerLevel) }
            previousPillarsPerRun = pillarsPerRun
        }
        #expect(anyUp && anyDown)
    }

    @Test(arguments: difficulties)
    func runFairness(difficulty: Double) {
        // Every early/on-time/late combination of a run's jumps (by the run tolerance) gets across, in the
        // generator's branching check and when the whole level is played.
        for seed in 0..<Self.seedCount {
            let puzzle = generate(difficulty, seed: seed)
            for run in puzzle.runs {
                #expect(JumperGenerator.runHolds(puzzle, run), "seed \(seed)")
            }
        }
        for seed in 0..<UInt64(6) {
            let puzzle = generate(difficulty, seed: seed)
            for (index, run) in puzzle.runs.enumerated() {
                let (won, code) = Self.everyCombinationWins(puzzle, inputs: run.inputs, tolerance: run.tolerance)
                #expect(won, "seed \(seed) run \(index) offsets \(code)")
            }
        }
    }

    @Test(arguments: difficulties)
    func missingARunJumpFallsIn(difficulty: Double) {
        // Skipping any jump of a run drops the player into a pit (or into the side of the next pillar,
        // on the way down).
        for seed in 0..<UInt64(100) {
            let puzzle = generate(difficulty, seed: seed)
            for run in puzzle.runs {
                for (step, input) in run.inputs.enumerated() {
                    var inputs = puzzle.plan
                    inputs.remove(at: input)
                    let model = JumperGenerator.run(puzzle, inputs: inputs, dt: Self.dt)
                    #expect(model.outcome == .lost, "seed \(seed) step \(step)")
                    let from = step == 0 ? 0 : puzzle.obstacles[run.pillars[step - 1]].height
                    #expect(model.playerBottom < from - 0.05, "seed \(seed) step \(step) didn't fall")
                    let allowed = [run.pits[step]] + (step < run.pillars.count ? [run.pillars[step]] : [])
                    #expect(model.hitObstacleIndex.map { allowed.contains($0) } == true,
                            "seed \(seed) step \(step) hit \(model.hitObstacleIndex ?? -1)")
                }
            }
        }
    }

    @Test(arguments: difficulties)
    func runJumpsAreTight(difficulty: Double) {
        // A run's jumps work within the tolerance, but just outside the pillar's window they don't: you
        // land short of a skinny pillar or past it, run off it before jumping, or tap so early that the
        // tap is lost.
        var lateRoom = 0.0, count = 0.0
        for seed in 0..<UInt64(100) {
            let puzzle = generate(difficulty, seed: seed)
            for run in puzzle.runs {
                for (step, input) in run.inputs.enumerated() {
                    #expect(run.late[step] >= run.tolerance && run.early[step] >= run.tolerance)
                    // Late, there's only a few hundredths of a second past the tolerance (a bit more
                    // landing on a wait pillar from the ground: you may land anywhere before the wait).
                    let roomy = step == 0 ? (run.waits[0] ? run.stands[0] + 0.1 : 0.12) : 0.06
                    #expect(run.late[step] - run.tolerance < roomy, "seed \(seed) step \(step)")
                    lateRoom += run.late[step] - run.tolerance
                    count += 1
                    let time = puzzle.plan[input].time
                    let late = JumperGenerator.run(puzzle, inputs: Self.plan(puzzle, moving: input, to: time + run.late[step] + 0.02),
                                                   dt: Self.dt)
                    #expect(late.outcome == .lost, "seed \(seed) step \(step) late")
                    // (Skipped when the player would still be in the air from the obstacle before: a tap
                    // just before landing jumps on landing.)
                    let earlyTime = time - run.early[step] - 0.02
                    if step > 0 || input == 0 || earlyTime > puzzle.plan[input - 1].time + 0.7 {
                        let early = JumperGenerator.run(puzzle, inputs: Self.plan(puzzle, moving: input, to: earlyTime),
                                                        dt: Self.dt)
                        #expect(early.outcome == .lost, "seed \(seed) step \(step) early")
                    }
                }
            }
        }
        print("Jumper tier \(Tier(difficulty: difficulty).rawValue): run jumps can be at most \(lateRoom / max(1, count)) s later than the tolerance on average")
    }

    @Test(arguments: difficulties)
    func spammingJumpLosesOnWaitPillars(difficulty: Double) {
        // A player who jumps again the moment they land (tapping Jump all the time) gets through skinny
        // pillars but jumps off a wait pillar too soon and lands short.
        var played = 0
        for seed in 0..<UInt64(100) {
            let puzzle = generate(difficulty, seed: seed)
            guard let run = puzzle.runs.first else { continue }
            var model = JumperModel(puzzle: puzzle)
            let entry = puzzle.plan[run.inputs[0]].time
            JumperGenerator.advance(&model, inputs: puzzle.plan, until: entry + 0.05, dt: Self.dt)
            #expect(model.outcome == .playing && model.isAirborne)
            let end = puzzle.plan[run.inputs.last!].time + 0.8
            for _ in 0..<2400 {
                guard model.outcome == .playing, model.time < end else { break }
                model.jump()
                model.step(dt: Self.dt)
            }
            played += 1
            let members = Set(run.pillars + run.pits)
            #expect(model.outcome == .lost, "seed \(seed)")
            #expect(model.hitObstacleIndex.map { members.contains($0) } == true, "seed \(seed)")
        }
        #expect(played == 100)
    }

    /// Ground until t = 0.68, a pit, a pillar 0.6 high from t = 1.0 to 1.8, a pit, and ground again
    /// from t = 2.1.
    private var pillar: JumperPuzzle {
        let tune = JumperTuning.self
        let speed = 5.0
        let front = tune.playerX + tune.playerHitHalfWidth - tune.hitInset + speed * 1.0
        let back = tune.playerX - tune.playerHitHalfWidth + speed * 1.8
        let pitStart = front - 2.0
        let groundStart = tune.playerX + tune.playerHitHalfWidth + tune.pitInset + speed * 2.1
        return JumperPuzzle(motion: JumperMotion(speed: speed),
                            obstacles: [JumperObstacle(kind: .pit, x: pitStart, width: front - pitStart),
                                        JumperObstacle(kind: .platform, x: front, width: back - front, height: 0.6),
                                        JumperObstacle(kind: .pit, x: back, width: groundStart - back)],
                            finishTime: 3.5)
    }

    @Test func pillarOverPitsByHand() {
        // Jump onto the pillar, then off it to the ground beyond.
        #expect(run(pillar, jumpAt: [0.6, 1.65]).outcome == .won)
        // No jump: into the first pit. Only the first jump: off the pillar's edge into the second.
        let idle = run(pillar)
        #expect(idle.outcome == .lost && idle.hitObstacleIndex == 0)
        let one = run(pillar, jumpAt: [0.6])
        #expect(one.outcome == .lost && one.hitObstacleIndex == 2 && one.playerBottom < 0)
        // Jumping off too late (after stepping off the edge) is ignored.
        #expect(run(pillar, jumpAt: [0.6, 1.85]).outcome == .lost)
    }

    @Test func jumpTappedJustBeforeLandingJumpsOnLanding() {
        var model = JumperModel(puzzle: pillar)
        model.jump()
        Self.step(&model) { $0.time < JumperTuning.jumpDuration - 0.08 }
        model.jump()  // in the air, 80 ms before landing
        #expect(model.isAirborne)
        Self.step(&model) { $0.time < JumperTuning.jumpDuration + 0.05 }
        #expect(model.isAirborne && model.playerBottom > 0.3)  // took off again on landing
        // Tapped too early, the tap is dropped.
        var early = JumperModel(puzzle: pillar)
        early.jump()
        Self.step(&early) { $0.time < JumperTuning.jumpDuration - 0.2 }
        early.jump()
        Self.step(&early) { $0.time < JumperTuning.jumpDuration + 0.05 }
        #expect(!early.isAirborne && early.playerBottom == 0)
    }

    @Test func idlePlayerLoses() {
        for difficulty in Self.difficulties {
            for seed in 0..<UInt64(50) {
                let puzzle = generate(difficulty, seed: seed)
                var model = JumperModel(puzzle: puzzle)
                Self.step(&model) { _ in true }
                #expect(model.outcome == .lost)
                // The first obstacle, or the one after it (a pit's far side or the wall after a ceiling).
                #expect(model.hitObstacleIndex == 0 || model.hitObstacleIndex == 1, "seed \(seed)")
                if puzzle.obstacles[0].kind != .pit && puzzle.obstacles[0].kind != .ceiling {
                    #expect(model.hitObstacleIndex == 0, "seed \(seed)")
                }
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
        // A jump 120 ms early clears a low wall but not the tallest wall of the top tier.
        let early = 1.0 - JumperTuning.jumpDuration / 2 - 0.12
        let tallest = JumperGenerator.params(for: .six).wallHeight.upperBound
        #expect(run(puzzle(.wall, height: 0.55), jumpAt: [early]).outcome == .won)
        #expect(run(puzzle(.wall, height: tallest), jumpAt: [early]).outcome == .lost)
        // On time, it clears.
        #expect(run(puzzle(.wall, height: tallest), jumpAt: [1.0 - JumperTuning.jumpDuration / 2]).outcome == .won)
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
        model.jump()  // doesn't change the jump in progress
        #expect(model.flight == flight)
        model.setDuck(true)
        #expect(!model.isDucking)
        #expect(model.playerBottom > 0)
        for _ in 0..<30 { model.step(dt: Self.dt) }  // fast-fall lands well within the duck
        #expect(!model.isAirborne)  // the duck dropped the remembered jump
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

    // MARK: - Rules: Infinite (endless course)

    nonisolated static let endlessTiers: [Tier] = [.three, .four, .five, .six]

    /// An endless course on the Infinite ramp, as the game sets it up.
    static func endless(seed: UInt64) -> JumperEndless {
        JumperEndless(seed: seed, tierAt: { InfiniteRamp.tier(at: $0) }, overdriveAt: { InfiniteRamp.overdrive(at: $0) })
    }

    static func endlessModel(seed: UInt64) -> JumperModel {
        JumperModel(endlessSeed: seed, tierAt: { InfiniteRamp.tier(at: $0) }, overdriveAt: { InfiniteRamp.overdrive(at: $0) })
    }

    /// Plays an endless course from `seed` with the plan's inputs, each moved by `offset(k)` for the k-th input.
    static func runEndlessBot(seed: UInt64, seconds: Double, offset: (Int) -> Double = { _ in 0 }) -> JumperModel {
        var model = Self.endlessModel(seed: seed)
        var queue: [JumperInput] = []
        var queuedUntil = -Double.infinity
        var count = 0
        while model.outcome == .playing && model.time < seconds {
            for input in model.puzzle.plan where input.time > queuedUntil {
                queue.append(input.shifted(by: offset(count)))
                queuedUntil = input.time
                count += 1
            }
            while let index = queue.firstIndex(where: { model.time >= $0.time }) {
                if queue[index].isDuck { model.duck() } else { model.jump() }
                queue.remove(at: index)
            }
            model.step(dt: dt)
        }
        return model
    }

    @Test(arguments: endlessTiers)
    func endlessStretchesAreFair(tier: Tier) {
        // Every stretch passes the level's own fairness checks, and has a combo and a platform run.
        let p = JumperGenerator.endlessParams(for: tier)
        var total = 0.0
        for seed in UInt64(0)..<60 {
            var rng = SeededRNG(seed: JumperEndless.stretchSeed(seed, index: 1))
            let stretch = JumperGenerator.stretch(for: tier, leadIn: JumperEndless.leadIn, rng: &rng)
            total += stretch.finishTime
            #expect(stretch.motion == JumperMotion(speed: p.speed))
            #expect(stretch.finishTime <= JumperGenerator.stretchDuration + 1e-9)
            #expect(stretch.finishTime >= 3, "finish \(stretch.finishTime) seed \(seed)")
            #expect(!stretch.combos.isEmpty && !stretch.runs.isEmpty, "seed \(seed)")
            // The first action is due at the lead-in (or, after a ceiling, once past it).
            #expect(stretch.plan[0].time >= JumperEndless.leadIn - 1e-9)
            #expect(JumperGenerator.isRobust(stretch), "seed \(seed)")
        }
        print("Jumper endless tier \(tier.rawValue) speed \(p.speed), stretch average \(total / 60)s")
    }

    nonisolated static let overdrives: [Double] = [1, 3, 6, 9, 10, 25]

    @Test(arguments: overdrives)
    func endlessStretchesAreFairPastTierSix(overdrive: Double) {
        // Faster and tighter stretches still pass every fairness check, with the tier's own run tolerance
        // (not the roomy settings the generator falls back to), and the same time on a skinny pillar.
        let p = JumperGenerator.endlessParams(for: .six, overdrive: overdrive)
        let six = JumperGenerator.endlessParams(for: .six)
        #expect(abs((p.pillarWidth + 0.4) / p.speed - (six.pillarWidth + 0.4) / six.speed) < 1e-9)
        var triples = 0, combos = 0
        for seed in UInt64(0)..<60 {
            var rng = SeededRNG(seed: JumperEndless.stretchSeed(seed, index: 7))
            let stretch = JumperGenerator.stretch(for: .six, overdrive: overdrive, leadIn: JumperEndless.leadIn, rng: &rng)
            #expect(stretch.motion == JumperMotion(speed: p.speed))
            #expect(stretch.finishTime <= JumperGenerator.stretchDuration + 1e-9)
            #expect(stretch.finishTime >= 3, "finish \(stretch.finishTime) seed \(seed)")
            #expect(!stretch.combos.isEmpty && !stretch.runs.isEmpty, "seed \(seed)")
            #expect(stretch.runs.allSatisfy { $0.tolerance == p.runTolerance }, "seed \(seed)")
            #expect(stretch.plan[0].time >= JumperEndless.leadIn - 1e-9)
            #expect(JumperGenerator.isRobust(stretch), "seed \(seed)")
            combos += stretch.combos.count
            triples += stretch.combos.filter { $0.pattern.beats.count == 3 }.count
        }
        print("Jumper endless overdrive \(overdrive) speed \(p.speed): \(triples) of \(combos) combos triple")
    }

    @Test func endlessKeepsGettingHarderPastTierSix() {
        // Settings for stretches started at 30 s (tier 6), 60 s and 120 s, then the ceiling from 130 s.
        let p = [30.0, 60, 120, 130, 300].map {
            JumperGenerator.endlessParams(for: InfiniteRamp.tier(at: $0), overdrive: InfiniteRamp.overdrive(at: $0))
        }
        #expect(p[0] == JumperGenerator.endlessParams(for: .six))
        for (a, b) in zip(p.prefix(4), p.dropFirst().prefix(3)) {
            #expect(b.speed > a.speed)
            #expect(b.slack < a.slack)
            #expect(b.tripleChance > a.tripleChance)
            #expect(b.landToBar.upperBound < a.landToBar.upperBound)
            #expect(b.barToJump.upperBound < a.barToJump.upperBound)
            #expect(b.wallHeight.upperBound > a.wallHeight.upperBound)
            // Timing tolerances never tighten.
            #expect(b.runTolerance == a.runTolerance)
        }
        #expect(p[3] == JumperGenerator.endlessParams(for: .six, overdrive: JumperGenerator.overdriveSteps))
        #expect(p[4] == p[3])
        #expect(p[3].speed == JumperGenerator.endlessCeiling.speed)

        // Laid out: more of the combos are triples, and the gaps inside them are shorter.
        func measure(at time: Double) -> (triples: Double, gap: Double) {
            var combos = 0, triples = 0, gaps: [Double] = []
            for seed in UInt64(0)..<60 {
                var rng = SeededRNG(seed: JumperEndless.stretchSeed(seed, index: 3))
                let stretch = JumperGenerator.stretch(for: .six, overdrive: InfiniteRamp.overdrive(at: time),
                                                      leadIn: JumperEndless.leadIn, rng: &rng)
                combos += stretch.combos.count
                triples += stretch.combos.filter { $0.pattern.beats.count == 3 }.count
                gaps += stretch.combos.flatMap(\.gaps)
            }
            return (Double(triples) / Double(combos), gaps.reduce(0, +) / Double(gaps.count))
        }
        let m = [30.0, 60, 120].map(measure)
        print("Jumper endless triple share at 30, 60, 120 s: \(m.map(\.triples)), combo gap \(m.map(\.gap))")
        #expect(m[0].triples < m[2].triples)
        #expect(m[0].gap > m[1].gap && m[1].gap > m[2].gap)
    }

    @Test func nearPerfectBotSurvivesWellPastTierSix() {
        // Three minutes of play (2.5 minutes past tier 6, the last 50 s at the ceiling), on time and with
        // every input jittered by up to 20 ms.
        let d = 0.02
        for seed in UInt64(0)..<15 {
            var jitter = SeededRNG(seed: seed &+ 2000)
            let offsets: [(String, (Int) -> Double)] = [
                ("on time", { _ in 0 }), ("jitter", { _ in Double.lerp(-d, d, jitter.unit()) }),
            ]
            for (name, offset) in offsets {
                let model = Self.runEndlessBot(seed: seed, seconds: 180, offset: offset)
                #expect(model.outcome == .playing,
                        "seed \(seed) \(name): lost after \(model.cleared) at \(model.time)s, obstacle \(model.hitObstacleIndex ?? -1)")
                #expect(model.endless!.speed(at: model.time) == JumperGenerator.endlessCeiling.speed)
            }
        }
    }

    @Test func endlessSpeedsStepUpByTier() {
        let speeds = Self.endlessTiers.map { JumperGenerator.endlessParams(for: $0).speed }
        #expect(zip(speeds, speeds.dropFirst()).allSatisfy { $0 < $1 })
        for tier in Self.endlessTiers {
            let p = JumperGenerator.params(for: tier)
            #expect(JumperGenerator.endlessParams(for: tier).speed == p.speed + p.acceleration * JumperGenerator.endlessSpeedUpTime)
            #expect(JumperGenerator.endlessParams(for: tier).acceleration == 0)
        }
        // Past tier 6 the speed keeps rising with the overdrive, up to the ceiling.
        let past = [0.0, 1, 2.5, 5, 9, 10].map { JumperGenerator.endlessParams(for: .six, overdrive: $0).speed }
        #expect(past[0] == speeds.last)
        #expect(zip(past, past.dropFirst()).allSatisfy { $0 < $1 })
        #expect(past.last == JumperGenerator.endlessCeiling.speed)
        #expect(JumperGenerator.endlessParams(for: .six, overdrive: 40).speed == JumperGenerator.endlessCeiling.speed)
    }

    @Test func endlessCourseIsDeterministic() {
        func stretches(_ seed: UInt64) -> [JumperPuzzle] {
            var endless = Self.endless(seed: seed)
            return (0..<5).map { _ in endless.next() }
        }
        #expect(stretches(9) == stretches(9))
        #expect(stretches(9) != stretches(10))
    }

    @Test func endlessStretchesJoinCleanly() {
        for seed in UInt64(0)..<30 {
            var endless = Self.endless(seed: seed)
            var obstacles: [JumperObstacle] = [], plan: [JumperInput] = []
            var startTime = 0.0
            for index in 0..<40 {
                let lead = endless.nextLeadIn
                let duckFree = endless.duckFree
                let stretch = endless.next()
                let segment = endless.segments[index]
                // Each stretch takes the tier (and the speed) of the moment it starts, and carries on
                // the scroll from where the last one ended.
                #expect(segment.startTime == startTime)
                #expect(segment.tier == InfiniteRamp.tier(at: startTime))
                #expect(segment.overdrive == InfiniteRamp.overdrive(at: startTime))
                #expect(segment.speed == JumperGenerator.endlessParams(for: segment.tier, overdrive: segment.overdrive).speed)
                if index > 0 {
                    let before = endless.segments[index - 1]
                    #expect(abs(segment.startScroll - (before.startScroll + before.speed * (startTime - before.startTime))) < 1e-9)
                    // Its first action waits for a duck still running from the stretch before.
                    #expect(lead >= JumperEndless.leadIn)
                    #expect(startTime + lead >= duckFree + 2 * JumperGenerator.timingTolerance + 0.03 - 1e-9)
                } else {
                    #expect(lead == JumperTuning.leadIn)
                }
                #expect(stretch.plan[0].time >= startTime + lead - 1e-9)
                // Obstacles and inputs follow on from the stretch before without overlapping it.
                if let last = obstacles.last {
                    #expect(stretch.obstacles[0].x >= last.x + last.width, "seed \(seed) stretch \(index)")
                }
                if let last = plan.last {
                    #expect(stretch.plan[0].time > last.time + 0.3, "seed \(seed) stretch \(index)")
                }
                obstacles += stretch.obstacles
                plan += stretch.plan
                startTime = stretch.finishTime
            }
            #expect(endless.segments.last?.tier == .six)
            // Forty stretches run past the ceiling (130 s), each at least as fast as the one before.
            #expect(endless.segments.last!.overdrive >= JumperGenerator.overdriveSteps)
            #expect(zip(endless.segments, endless.segments.dropFirst()).allSatisfy { $0.speed <= $1.speed })
        }
    }

    @Test func longEndlessCourseIsClearable() {
        // Seventy seconds of play (through every tier and 40 s at tier 6), on time and with inputs
        // early, late or jittered by 20 ms (inside every tolerance, including the tightest platform run's).
        let d = 0.02
        for seed in UInt64(0)..<25 {
            var jitter = SeededRNG(seed: seed &+ 1000)
            let offsets: [(String, (Int) -> Double)] = [
                ("on time", { _ in 0 }), ("early", { _ in -d }), ("late", { _ in d }),
                ("jitter", { _ in Double.lerp(-d, d, jitter.unit()) }),
            ]
            for (name, offset) in offsets {
                let model = Self.runEndlessBot(seed: seed, seconds: 70, offset: offset)
                #expect(model.outcome == .playing,
                        "seed \(seed) \(name): lost after \(model.cleared) at \(model.time)s, obstacle \(model.hitObstacleIndex ?? -1)")
                #expect(model.cleared >= 90, "seed \(seed) \(name): cleared \(model.cleared)")
                // Only the course near the player is kept.
                #expect(model.puzzle.obstacles.count < 80)
                #expect(model.endless!.segments.count <= 2)
            }
        }
    }

    @Test func endlessCourseNeverFinishes() {
        var model = Self.endlessModel(seed: 4)
        #expect(model.isEndless)
        #expect(model.progress == 0)
        Self.step(&model) { _ in true }
        #expect(model.outcome == .lost)
        #expect(model.cleared <= 1)
    }

    @Test func clearedCountsHazardsNotFloors() {
        // Playing a level through counts every wall, bar, ceiling and pit, and no platform.
        for difficulty in Self.difficulties {
            for seed in UInt64(0)..<30 {
                let puzzle = generate(difficulty, seed: seed)
                var rng = SeededRNG(seed: seed)
                let model = Self.runBot(puzzle, rng: &rng)
                #expect(model.outcome == .won)
                #expect(model.cleared == puzzle.obstacles.filter { $0.kind != .platform }.count, "seed \(seed)")
            }
        }
    }
}
