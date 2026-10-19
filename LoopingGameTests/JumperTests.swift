import Foundation
import Testing
@testable import LoopingGame

struct JumperTests {
    nonisolated static let difficulties: [Double] = [0.2, 0.36, 0.52, 0.68, 0.84, 1]  // one per tier
    static let seedCount: UInt64 = 200
    static let dt = 1.0 / 120

    /// 200 levels per tier, generated once and shared by the tests.
    static let levels: [Double: [JumperPuzzle]] = Dictionary(uniqueKeysWithValues: difficulties.map { difficulty in
        (difficulty, (0..<seedCount).map { seed in
            var rng = SeededRNG(seed: seed)
            return JumperGenerator.generate(difficulty: difficulty, rng: &rng)
        })
    })

    private func generate(_ difficulty: Double, seed: UInt64) -> JumperPuzzle {
        if seed < Self.seedCount, let level = Self.levels[difficulty]?[Int(seed)] { return level }
        var rng = SeededRNG(seed: seed)
        return JumperGenerator.generate(difficulty: difficulty, rng: &rng)
    }

    /// Scripted player that plays the level's plan. `jitter` adds a separate random timing error
    /// (±seconds) to every press and every release.
    static func runBot(_ puzzle: JumperPuzzle, jitter: Double = 0, rng: inout SeededRNG) -> JumperModel {
        let inputs = puzzle.plan.map { input in
            jitter == 0 ? input : input.jittered(press: Double.lerp(-jitter, jitter, rng.unit()),
                                                 release: Double.lerp(-jitter, jitter, rng.unit()))
        }
        return JumperGenerator.run(puzzle, inputs: inputs.sorted { $0.time < $1.time }, dt: dt)
    }

    /// Steps the model until it isn't playing, `until` (if given) holds, or `maxSteps` run out.
    private static func advance(_ model: inout JumperModel, maxSteps: Int = 6_000,
                                until done: (JumperModel) -> Bool = { _ in false }) {
        var steps = 0
        while model.outcome == .playing && !done(model) && steps < maxSteps {
            model.step(dt: dt)
            steps += 1
        }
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
            #expect(puzzle.plan.allSatisfy { input in
                guard case .jump(_, let hold) = input else { return true }
                return hold == 0 || hold == tune.fullHold
            })
            // Time to react before the first obstacle arrives.
            #expect(puzzle.contactInterval(of: puzzle.obstacles[0]).lowerBound >= 0.8)
            // Ground obstacles don't overlap (except platforms standing in a pit), nor do hanging ones.
            let pits = puzzle.obstacles.filter { $0.kind == .pit }
            func inPit(_ o: JumperObstacle) -> Bool {
                pits.contains { $0.x <= o.x && o.x + o.width <= $0.x + $0.width }
            }
            let ground = puzzle.obstacles.filter { [.wall, .platform, .pit].contains($0.kind) && !($0.kind == .platform && inPit($0)) }
            let hanging = puzzle.obstacles.filter { [.high, .ceiling].contains($0.kind) }
            for row in [ground, hanging] {
                for (a, b) in zip(row, row.dropFirst()) {
                    #expect(b.x >= a.x + a.width - 1e-9, "obstacles overlap, seed \(seed)")
                }
            }
            // Every level has a low ceiling to hop under.
            #expect(puzzle.obstacles.contains { $0.kind == .ceiling && $0.height == tune.hopCeilingBottom })
            for (index, obstacle) in puzzle.obstacles.enumerated() {
                switch obstacle.kind {
                case .wall:
                    if let cycle = obstacle.cycle {
                        #expect(cycle.low == tune.pistonLow && cycle.high == tune.pistonHigh)
                        #expect(cycle.period == p.pistonPeriod)
                    } else if obstacle.height == tune.tallWallHeight {
                        // A tall wall always stands right behind a platform.
                        let platform = puzzle.obstacles[index - 1]
                        #expect(platform.kind == .platform && abs(platform.x + platform.width - obstacle.x) < 1e-9)
                    } else if obstacle.height <= tune.lowWallHeights.upperBound {
                        // Low walls: a hop clears them with time to spare.
                        #expect(window(.hop, over: obstacle, in: puzzle) >= 0.12, "hop window, seed \(seed)")
                    } else {
                        // Full-jump walls: too tall for a hop, with a comfortable window for a full jump.
                        #expect(p.wallHeight.contains(obstacle.height))
                        #expect(obstacle.height - tune.wallForgiveness > tune.hopPeak)
                        #expect(window(.full, over: obstacle, in: puzzle) >= 0.15, "jump window, seed \(seed)")
                    }
                case .ceiling:
                    if let cycle = obstacle.cycle {
                        #expect(cycle.high == tune.gateOpen && cycle.period == p.gatePeriod)
                    } else {
                        #expect([tune.ceilingBottom, tune.hopCeilingBottom].contains(obstacle.height))
                    }
                case .platform:
                    if inPit(obstacle) { #expect(tune.chainHeights.contains(obstacle.height)) }
                    #expect(obstacle.width > 0.3)
                case .high, .pit:
                    break
                }
            }
            if tier >= .two {
                #expect(puzzle.obstacles.contains { $0.height == tune.tallWallHeight }, "no step, seed \(seed)")
            }
        }
    }

    /// Slack (s) the jump leaves around a wall: its time above the wall's hitbox minus the contact.
    private func window(_ jump: JumperJump, over wall: JumperObstacle, in puzzle: JumperPuzzle) -> Double {
        let rise = wall.height - JumperTuning.wallForgiveness
        let contact = puzzle.contactInterval(of: wall)
        return jump.descent(through: rise) - (jump.ascent(through: rise) ?? .infinity) - (contact.upperBound - contact.lowerBound)
    }

    @Test func tallWallNeedsAPlatform() {
        let tune = JumperTuning.self
        // From the ground the jump can't clear it; from a platform it can, with room to spare.
        #expect(tune.tallWallHeight - tune.wallForgiveness > tune.jumpPeak)
        #expect(tune.platformHeight + tune.jumpPeak > tune.tallWallHeight - tune.wallForgiveness + 0.4)
        // A hop can't get onto a platform; a full jump from the highest chain platform still fits on screen.
        #expect(tune.platformHeight - tune.snapTolerance >= tune.hopPeak)
        #expect(tune.platformHeight + tune.jumpPeak + tune.standHeight < tune.viewHeight - tune.groundDepth)
        #expect(tune.chainHeights.upperBound + tune.jumpPeak + tune.standHeight < tune.viewHeight - tune.groundDepth)
        // A hop fits under a low ceiling; a full jump doesn't.
        #expect(tune.hopPeak + tune.standHitHeight < tune.hopCeilingBottom + tune.hangingForgiveness - 0.2)
        #expect(tune.jumpPeak + tune.standHitHeight > tune.hopCeilingBottom + tune.hangingForgiveness + 0.3)
        // A piston that's up can't be jumped.
        #expect(tune.pistonHigh - tune.wallForgiveness > tune.jumpPeak)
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
        // Separate timing errors of up to ±50 ms on every press and every release must be survivable.
        for seed in 0..<Self.seedCount {
            let puzzle = generate(difficulty, seed: seed)
            var jitterRNG = SeededRNG(seed: seed &+ 99)
            let model = Self.runBot(puzzle, jitter: 0.05, rng: &jitterRNG)
            #expect(model.outcome == .won, "seed \(seed) hit obstacle \(model.hitObstacleIndex ?? -1)")
        }
    }

    @Test(arguments: difficulties)
    func levelsNeedBothHopsAndFullJumps(difficulty: Double) {
        // Pressing at the plan's times but only tapping, or only holding, loses.
        var tapHits: [JumperObstacleKind: Int] = [:], holdHits: [JumperObstacleKind: Int] = [:]
        for seed in 0..<Self.seedCount {
            let puzzle = generate(difficulty, seed: seed)
            let taps = JumperGenerator.run(puzzle, inputs: puzzle.plan.map { $0.held(for: 0) })
            let holds = JumperGenerator.run(puzzle, inputs: puzzle.plan.map { $0.held(for: JumperTuning.fullHold) })
            #expect(taps.outcome == .lost, "tap-only won, seed \(seed)")
            #expect(holds.outcome == .lost, "hold-only won, seed \(seed)")
            if let i = taps.hitObstacleIndex { tapHits[puzzle.obstacles[i].kind, default: 0] += 1 }
            if let i = holds.hitObstacleIndex { holdHits[puzzle.obstacles[i].kind, default: 0] += 1 }
        }
        print("Jumper d=\(difficulty) tap-only hits \(tapHits), hold-only hits \(holdHits)")
    }

    @Test func robustnessCheckCatchesTightTiming() {
        // The fairness check isn't vacuous: much larger timing errors lose most levels.
        var losses = 0
        for seed in 0..<UInt64(100) {
            let puzzle = generate(1, seed: seed)
            var rng = SeededRNG(seed: seed &+ 5)
            if Self.runBot(puzzle, jitter: 0.15, rng: &rng).outcome != .won { losses += 1 }
        }
        #expect(losses > 50)
    }

    @Test func tierTable() {
        let rows = Tier.allCases.map { JumperGenerator.params(for: $0) }
        #expect(rows.map(\.speed) == [6.1, 6.3, 6.5, 6.7, 6.9, 7.1])
        #expect(rows.map(\.acceleration) == [0, 0, 0, 0.15, 0.25, 0.4])
        #expect(rows.map(\.stepChance) == [0, 0.1, 0.1, 0.1, 0.1, 0.1])
        #expect(rows.map(\.ceilingChance) == [0, 0, 0.08, 0.08, 0.08, 0.1])
        #expect(rows.map(\.pistonChance) == [0, 0.1, 0.1, 0.1, 0.12, 0.12])
        #expect(rows.map(\.gateChance) == [0, 0, 0.08, 0.1, 0.12, 0.12])
        #expect(rows.map(\.chainLength) == [2...2, 2...3, 2...3, 2...4, 3...4, 3...4])
        #expect(rows.allSatisfy { $0.hopGateChance > 0 && $0.chainChance > 0 })
        #expect(JumperGenerator.params(difficulty: Tier.six.difficulty) == rows[5])
        for (a, b) in zip(rows, rows.dropFirst()) {
            #expect(b.speed > a.speed)
            #expect(b.slack < a.slack && b.pairSlack < a.pairSlack)
            #expect(b.pairChance >= a.pairChance)
            #expect(b.extraGap.upperBound < a.extraGap.upperBound)  // the random gap shrinks with tier
            #expect(b.wallHeight.upperBound > a.wallHeight.upperBound || b.wallHeight == a.wallHeight)
            #expect(b.pistonPeriod <= a.pistonPeriod && b.gatePeriod <= a.gatePeriod)  // faster cycles
            #expect(b.chainChance >= a.chainChance)
        }
    }

    @Test func tiersGetHarder() {
        // Higher tiers end faster and have more of the special obstacles.
        var previousShare = -1.0, previousSpeed = 0.0
        for difficulty in Self.difficulties {
            var special = 0, total = 0
            var endSpeed = 0.0
            for seed in 0..<Self.seedCount {
                let puzzle = generate(difficulty, seed: seed)
                special += puzzle.obstacles.filter { ![.wall, .high].contains($0.kind) || $0.isMoving }.count
                total += puzzle.obstacles.count
                endSpeed += puzzle.motion.speed(at: puzzle.finishTime) / Double(Self.seedCount)
            }
            let share = Double(special) / Double(total)
            print("Jumper d=\(difficulty) special share \(share), end speed \(endSpeed)")
            #expect(share >= previousShare - 0.02, "d=\(difficulty) share \(share)")
            #expect(endSpeed > previousSpeed)
            previousShare = share
            previousSpeed = endSpeed
        }
    }

    /// Kinds of obstacles in a tier's levels, with moving ones and low ceilings told apart.
    private func features(_ difficulty: Double) -> Set<String> {
        var names: Set<String> = []
        for seed in 0..<Self.seedCount {
            for o in generate(difficulty, seed: seed).obstacles {
                if o.isMoving {
                    names.insert(o.kind == .wall ? "piston" : "gate")
                } else if o.kind == .ceiling {
                    names.insert(o.height == JumperTuning.hopCeilingBottom ? "low ceiling" : "ceiling")
                } else if o.kind == .wall {
                    names.insert(o.height == JumperTuning.tallWallHeight ? "tall wall"
                                 : o.height <= JumperTuning.lowWallHeights.upperBound ? "low wall" : "wall")
                } else {
                    names.insert("\(o.kind)")
                }
            }
        }
        return names
    }

    @Test func specialObstaclesAppear() {
        let base: Set<String> = ["wall", "low wall", "high", "low ceiling", "platform", "pit"]
        #expect(features(0.2) == base)
        #expect(features(0.36) == base.union(["tall wall", "piston"]))
        for difficulty in [0.52, 0.68, 0.84, 1.0] {
            #expect(features(difficulty) == base.union(["tall wall", "piston", "ceiling", "gate"]))
        }
    }

    @Test(arguments: difficulties)
    func platformChainsAppear(difficulty: Double) {
        // Chains of platforms over one long pit, as long as the tier allows, at every tier.
        let p = JumperGenerator.params(difficulty: difficulty)
        var lengths: Set<Int> = []
        for seed in 0..<Self.seedCount {
            let puzzle = generate(difficulty, seed: seed)
            for pit in puzzle.obstacles where pit.kind == .pit {
                let platforms = puzzle.obstacles.filter {
                    $0.kind == .platform && pit.x <= $0.x && $0.x + $0.width <= pit.x + pit.width
                }
                if !platforms.isEmpty { lengths.insert(platforms.count) }
            }
        }
        print("Jumper d=\(difficulty) chain lengths \(lengths.sorted())")
        #expect(!lengths.isEmpty)
        #expect(lengths.allSatisfy { p.chainLength.contains($0) })
    }

    @Test func pairsAppearAtHighDifficulty() {
        var pairs = 0
        for seed in 0..<Self.seedCount {
            pairs += generate(1, seed: seed).obstacles.filter(\.isPairFollower).count
        }
        print("Jumper tier 6 pairs \(pairs) in 200 levels")
        #expect(pairs > 30)
    }

    @Test func idlePlayerLoses() {
        for difficulty in Self.difficulties {
            for seed in 0..<UInt64(50) {
                let puzzle = generate(difficulty, seed: seed)
                var model = JumperModel(puzzle: puzzle)
                Self.advance(&model)
                #expect(model.outcome == .lost)
                // Something in the first feature: running under a still ceiling is safe, so then the wall
                // under or after it; falling into a chain's pit can hit its first platform.
                let first = puzzle.obstacles[0]
                let expected: Set<Int> = first.kind == .ceiling && !first.isMoving ? [1]
                    : first.isMoving || first.kind == .pit ? [0, 1] : [0]
                #expect(expected.contains(model.hitObstacleIndex ?? -1), "seed \(seed)")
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

    @Test func inputJitter() {
        let full = JumperInput.fullJump(at: 1)
        guard case .jump(let at, let hold) = full.jittered(press: 0.05, release: -0.05) else {
            Issue.record("not a jump")
            return
        }
        #expect(abs(at - 1.05) < 1e-9 && abs(hold - (JumperTuning.fullHold - 0.1)) < 1e-9)
        // A release can't come before its press.
        guard case .jump(_, let tapHold) = JumperInput.hop(at: 1).jittered(press: 0.05, release: -0.05) else {
            Issue.record("not a jump")
            return
        }
        #expect(tapHold == 0)
        #expect(full.shifted(by: 0.1).jump == .full)
        #expect(JumperInput.hop(at: 1).jump == .hop && full.jump == .full && JumperInput.duck(at: 1).jump == nil)
        #expect(abs(JumperInput.duck(at: 1).jittered(press: -0.05, release: 0.05).time - 0.95) < 1e-9)
    }

    // MARK: - Jumps

    /// Feet height over time for a press at 0 held `hold` seconds, from flat ground, until landing.
    private func trajectory(hold: Double) -> [Double] {
        var model = JumperModel(puzzle: JumperPuzzle(motion: JumperMotion(speed: 5), obstacles: [], finishTime: 10))
        model.pressJump()
        if hold == 0 { model.releaseJump() }
        var heights: [Double] = []
        var steps = 0
        var released = hold == 0
        repeat {
            model.step(dt: Self.dt)
            steps += 1
            if !released, model.time >= hold - 1e-9 {
                model.releaseJump()
                released = true
            }
            heights.append(model.playerBottom)
        } while model.isAirborne && steps < 600
        return heights
    }

    @Test func hopIsAboutHalfAFullJump() {
        let hop = trajectory(hold: 0), full = trajectory(hold: 1)
        let hopPeak = hop.max()!, fullPeak = full.max()!
        #expect(abs(hopPeak - JumperTuning.hopPeak) < 0.01)
        #expect(abs(fullPeak - JumperTuning.jumpPeak) < 0.01)
        #expect((0.45...0.55).contains(hopPeak / fullPeak))
        #expect(abs(Double(hop.count) * Self.dt - JumperJump.hop.airtime) < 0.02)
        #expect(abs(Double(full.count) * Self.dt - JumperJump.full.airtime) < 0.02)
        #expect(JumperJump.full.airtime > JumperJump.hop.airtime + 0.15)
    }

    @Test func anyTapIsTheSameHop() {
        // Up to the hold threshold, how long Jump is held makes no difference; past the top, neither.
        let hop = trajectory(hold: 0)
        for hold in [1 / 120.0, 0.05, 0.1, 0.13] {
            #expect(trajectory(hold: hold) == hop, "hold \(hold)")
        }
        let full = trajectory(hold: 1)
        #expect(trajectory(hold: JumperTuning.fullHold) == full)
        #expect(trajectory(hold: 0.4) == full)
    }

    @Test func lettingGoEarlyCutsAFullJump() {
        // Held past the threshold but let go while still rising: higher than a hop, lower than a full jump.
        let peak = trajectory(hold: 0.2).max()!
        #expect(peak > JumperTuning.hopPeak + 0.2 && peak < JumperTuning.jumpPeak - 0.1)
    }

    @Test func jumpMathsMatchesTheModel() {
        for (jump, hold) in [(JumperJump.hop, 0.0), (.full, 1.0)] {
            for (step, height) in trajectory(hold: hold).enumerated().dropLast() {
                #expect(abs(height - jump.height(at: Double(step + 1) * Self.dt)) < 1e-9)
            }
            for rise in [-0.5, 0.0, 0.3, 0.6] {
                let up = jump.ascent(through: rise)!, down = jump.descent(through: rise)
                #expect(abs(jump.height(at: down) - rise) < 1e-9)
                if rise > 0 { #expect(abs(jump.height(at: up) - rise) < 1e-9) }
            }
        }
        #expect(JumperJump.hop.ascent(through: JumperTuning.hopPeak + 0.01) == nil)
        #expect(JumperJump.full.ascent(through: 1.2)! > JumperTuning.holdThreshold)
    }

    @Test func pressingInTheAirDoesNothing() {
        var model = JumperModel(puzzle: JumperPuzzle(motion: JumperMotion(speed: 5), obstacles: [], finishTime: 10))
        model.setJump(true)
        model.setJump(false)
        model.step(dt: 0.05)
        model.setJump(true)  // ignored mid-air, and holding it doesn't boost the hop
        var peak = 0.0, steps = 0
        while model.isAirborne && steps < 240 {
            model.step(dt: Self.dt)
            peak = max(peak, model.playerBottom)
            steps += 1
        }
        #expect(!model.isAirborne)
        #expect(!model.isFullJump)
        #expect(abs(peak - JumperTuning.hopPeak) < 0.01)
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

    /// Full jumps (held) at `jumpAt`, hops at `hopAt`, and an optional duck.
    private func run(_ puzzle: JumperPuzzle, jumpAt: [Double] = [], hopAt: [Double] = [], duckAt: Double? = nil) -> JumperModel {
        var inputs = jumpAt.map { JumperInput.fullJump(at: $0) } + hopAt.map { JumperInput.hop(at: $0) }
        if let duckAt { inputs.append(.duck(at: duckAt)) }
        return JumperGenerator.run(puzzle, inputs: inputs.sorted { $0.time < $1.time }, dt: Self.dt)
    }

    /// Press time that puts an obstacle of `height` passing at `centre` in the middle of the jump.
    private func press(_ jump: JumperJump, over height: Double, at centre: Double = 1.0) -> Double {
        centre - jump.middle(above: height - JumperTuning.wallForgiveness)
    }

    @Test func wallNeedsAFullJump() {
        let wall = puzzle(.wall)  // 0.85: too tall to hop
        #expect(run(wall).outcome == .lost)
        #expect(run(wall, duckAt: 0.75).outcome == .lost)
        #expect(run(wall, jumpAt: [press(.full, over: JumperTuning.wallHeight)]).outcome == .won)
        #expect(run(wall, hopAt: [press(.hop, over: 0.75)]).outcome == .lost)
        // Far too early or too late.
        #expect(run(wall, jumpAt: [0.2]).outcome == .lost)
        #expect(run(wall, jumpAt: [0.95]).outcome == .lost)
    }

    @Test func lowWallUnderALowCeilingNeedsAHop() {
        let level = puzzle([(.ceiling, 1.0, 3.0, JumperTuning.hopCeilingBottom), (.wall, 1.0, 0.5, 0.35)])
        let hop = press(.hop, over: 0.35)
        #expect(run(level, hopAt: [hop]).outcome == .won)
        let full = run(level, jumpAt: [hop])
        #expect(full.outcome == .lost)
        #expect(full.hitObstacleIndex == 0)  // the ceiling
        #expect(run(level).hitObstacleIndex == 1)  // the wall
        // Without the ceiling a full jump clears a low wall too.
        #expect(run(puzzle(.wall, height: 0.35), jumpAt: [press(.full, over: 0.35)]).outcome == .won)
    }

    @Test func tallerWallsShrinkTheWindow() {
        let speed = JumperMotion(speed: 5)
        func window(_ height: Double) -> Double {
            let wall = puzzle(.wall, height: height).obstacles[0]
            let w = JumperGenerator.widestWindow(.full, over: [wall], motion: speed, from: 0, to: 1.2)!
            return w.upperBound - w.lowerBound
        }
        #expect(window(1.0) < window(0.85) - 0.03)
        #expect(window(1.0) > 0.12)
        // The simulation agrees with the window.
        let tall = puzzle(.wall, height: 1.0)
        let w = JumperGenerator.widestWindow(.full, over: tall.obstacles, motion: speed, from: 0, to: 1.2)!
        #expect(run(tall, jumpAt: [w.lowerBound + 0.02]).outcome == .won)
        #expect(run(tall, jumpAt: [w.upperBound - 0.02]).outcome == .won)
        #expect(run(tall, jumpAt: [w.lowerBound - 0.03]).outcome == .lost)
        #expect(run(tall, jumpAt: [w.upperBound + 0.03]).outcome == .lost)
    }

    @Test func tallWallCantBeJumpedFromTheGround() {
        let wall = puzzle(.wall, height: JumperTuning.tallWallHeight)
        for offset in stride(from: -0.15, through: 0.15, by: 0.01) {
            #expect(run(wall, jumpAt: [0.68 + offset]).outcome == .lost)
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

    /// Full jump onto the step's platform, and the full jump from it over the tall wall.
    private var stepJumps: (onto: Double, over: Double) { (0.7, 1.9 - JumperJump.full.middle(above: 0.8)) }

    @Test func stepNeedsTwoFullJumps() {
        // Running into the platform loses; landing on it and then jumping the wall wins.
        #expect(run(step).outcome == .lost)
        #expect(run(step).hitObstacleIndex == 0)
        let onePlatformJump = run(step, jumpAt: [stepJumps.onto])
        #expect(onePlatformJump.outcome == .lost)
        #expect(onePlatformJump.hitObstacleIndex == 1)
        #expect(onePlatformJump.playerBottom == JumperTuning.platformHeight)  // stood on it until the wall
        #expect(run(step, jumpAt: [stepJumps.onto, stepJumps.over]).outcome == .won)
        // A hop can't get onto it, or over the wall from it.
        #expect(run(step, hopAt: [0.75]).hitObstacleIndex == 0)
        #expect(run(step, jumpAt: [stepJumps.onto], hopAt: [stepJumps.over]).outcome == .lost)
        // Jumping early enough to land before the platform hits its side.
        #expect(run(step, jumpAt: [0.3, stepJumps.over]).outcome == .lost)
    }

    @Test func standingOnAPlatform() {
        var model = JumperModel(puzzle: step)
        Self.advance(&model) { $0.time >= stepJumps.onto }
        model.jump()
        Self.advance(&model) { !$0.isAirborne }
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
        Self.advance(&model) { $0.time >= 0.7 }
        model.jump()
        Self.advance(&model) { !$0.isAirborne }
        #expect(model.playerBottom == tune.platformHeight)
        Self.advance(&model) { $0.playerBottom == 0 && !$0.isAirborne }
        #expect(model.outcome == .playing)
        Self.advance(&model)
        #expect(model.outcome == .won)
    }

    @Test func pitNeedsAJump() {
        let idle = run(puzzle(.pit))
        #expect(idle.outcome == .lost)
        #expect(idle.hitObstacleIndex == 0)
        #expect(idle.playerBottom < 0)
        #expect(run(puzzle(.pit), jumpAt: [1.0 - JumperJump.full.airtime / 2]).outcome == .won)
        // Jumping far too early lands in it.
        #expect(run(puzzle(.pit), jumpAt: [0.3]).outcome == .lost)
    }

    @Test func dontJumpUnderACeiling() {
        // Running under it is fine; jumping (or even hopping) into it is not.
        #expect(run(puzzle(.ceiling)).outcome == .won)
        #expect(run(puzzle(.ceiling), jumpAt: [1.0]).outcome == .lost)
        #expect(run(puzzle(.ceiling), hopAt: [1.0]).outcome == .lost)
        #expect(run(puzzle(.ceiling), duckAt: 0.9).outcome == .won)
    }

    @Test func wallRightAfterACeiling() {
        // The ceiling's contact ends at about t = 1.27; the wall is centred at t = 1.75.
        let level = puzzle([(.ceiling, 1.0, 2.5, nil), (.wall, 1.75, 0.6, nil)])
        #expect(run(level, jumpAt: [press(.full, over: JumperTuning.wallHeight, at: 1.75)]).outcome == .won)
        #expect(run(level, jumpAt: [1.15]).outcome == .lost)  // still under the ceiling
        #expect(run(level).outcome == .lost)
    }

    @Test func highObstacleNeedsADuck() {
        #expect(run(puzzle(.high)).outcome == .lost)
        // A duck lasts `duckDuration`, so tap shortly before the obstacle arrives.
        #expect(run(puzzle(.high), duckAt: 0.75).outcome == .won)
        #expect(run(puzzle(.high), jumpAt: [press(.full, over: 0.85)]).outcome == .lost)
        #expect(run(puzzle(.high), hopAt: [press(.hop, over: 0.5)]).outcome == .lost)
    }

    @Test func tappingDuckDucksForTheMinimumDuration() {
        var model = JumperModel(puzzle: puzzle(.high))
        // Quick tap shortly before the high obstacle arrives (contact centred at t = 1.0).
        Self.advance(&model) { $0.time >= 0.75 }
        model.setDuck(true)
        model.setDuck(false)
        #expect(model.isDucking)
        Self.advance(&model)
        #expect(model.outcome == .won)

        var standing = JumperModel(puzzle: puzzle(.wall))
        standing.setDuck(true)
        standing.setDuck(false)
        for _ in 0..<Int((JumperTuning.duckDuration + 0.05) / Self.dt) { standing.step(dt: Self.dt) }
        #expect(!standing.isDucking)
    }

    @Test func jumpOnlyFromTheGroundAndDuckFastFalls() {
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
        // Fast-falling out of a held jump means it never boosts.
        #expect(!model.isFullJump)
    }

    @Test func runLetsGoBeforeTheNextPress() {
        // A first hold that would last into the second jump is let go before it, so the second still
        // boosts into a full jump over a wall a hop can't clear.
        let level = puzzle([(.wall, 1.0, 0.6, nil), (.wall, 2.0, 0.6, 0.9)], finish: 3)
        let first = press(.full, over: 0.85), second = press(.full, over: 0.9, at: 2.0)
        let inputs: [JumperInput] = [.jump(at: first, hold: second - first + 0.1), .fullJump(at: second)]
        #expect(JumperGenerator.run(level, inputs: inputs).outcome == .won)
        #expect(JumperGenerator.run(level, inputs: [.fullJump(at: first), .hop(at: second)]).outcome == .lost)
    }

    // MARK: - Moving obstacles

    @Test func cycleMaths() {
        let cycle = JumperCycle(low: 0.4, high: 1.9, period: 0.8, lowAt: 1.0)
        #expect(abs(cycle.value(at: 1.0) - 0.4) < 1e-9)
        #expect(abs(cycle.value(at: 1.4) - 1.9) < 1e-9)
        #expect(abs(cycle.value(at: 1.2) - 1.15) < 1e-9)
        #expect(abs(cycle.value(at: 1.0 + 3 * 0.8) - 0.4) < 1e-9)  // periodic
        #expect(abs(cycle.value(at: 0.9) - cycle.value(at: 1.1)) < 1e-9)  // symmetric about the low point
        for i in 0..<100 {
            let v = cycle.value(at: Double(i) * 0.037)
            #expect(v >= 0.4 - 1e-9 && v <= 1.9 + 1e-9)
        }
        let piston = JumperObstacle(kind: .wall, x: 0, width: 0.5, cycle: cycle)
        #expect(piston.height == 1.9 && piston.isMoving)  // drawn guide: how high it reaches
        #expect(piston.height(at: 1.0) == cycle.value(at: 1.0))
        let gate = JumperObstacle(kind: .ceiling, x: 0, width: 0.5, cycle: cycle)
        #expect(gate.height == 0.4)  // how low it reaches
    }

    /// A piston centred at t = 1.0 that is lowest at `lowAt`.
    private func piston(lowAt: Double) -> JumperPuzzle {
        let tune = JumperTuning.self
        let cycle = JumperCycle(low: tune.pistonLow, high: tune.pistonHigh, period: 0.9, lowAt: lowAt)
        let x = tune.playerX + 5 * 1.0 - 0.25
        return JumperPuzzle(motion: JumperMotion(speed: 5),
                            obstacles: [JumperObstacle(kind: .wall, x: x, width: 0.5, cycle: cycle)], finishTime: 2)
    }

    @Test func pistonMustBeJumpedWhileItsDown() {
        let jump = press(.full, over: JumperTuning.pistonLow)
        // Down as you pass: an ordinary full jump clears it.
        #expect(run(piston(lowAt: 1.0), jumpAt: [jump]).outcome == .won)
        // Up as you pass: nothing clears it.
        let up = piston(lowAt: 1.45)
        for offset in stride(from: -0.15, through: 0.15, by: 0.03) {
            #expect(run(up, jumpAt: [jump + offset]).outcome == .lost)
        }
        // Idle: it's never low enough to run over.
        #expect(run(piston(lowAt: 1.0)).hitObstacleIndex == 0)
    }

    @Test func pistonTimingFollowsItsCycle() {
        // Rising as you pass, it's tallest at the end: jump later than usual. Still sinking, it's tallest
        // at the start: jump earlier.
        let usual = press(.full, over: JumperTuning.pistonLow)
        for (lowAt, later) in [(0.85, true), (1.15, false)] {
            let level = piston(lowAt: lowAt)
            let window = JumperGenerator.widestWindow(.full, over: level.obstacles, motion: level.motion, from: 0.2, to: 1.2)!
            let centre = (window.lowerBound + window.upperBound) / 2
            #expect(later ? centre > usual + 0.02 : centre < usual - 0.02, "lowAt \(lowAt) centre \(centre) usual \(usual)")
            #expect(window.upperBound - window.lowerBound > 0.12)
            #expect(run(level, jumpAt: [centre]).outcome == .won)
            #expect(run(level, jumpAt: [window.lowerBound - 0.04]).outcome == .lost)
            #expect(run(level, jumpAt: [window.upperBound + 0.04]).outcome == .lost)
        }
    }

    /// A gate bar over a low wall centred at t = 1.0; the bar is lowest at `closedAt`.
    private func gate(closedAt: Double) -> JumperPuzzle {
        let tune = JumperTuning.self
        let wallX = tune.playerX + 5 * 1.0 - 0.25
        let cycle = JumperCycle(low: 0.25 + tune.gateClosedGap, high: tune.gateOpen, period: 1.2, lowAt: closedAt)
        return JumperPuzzle(motion: JumperMotion(speed: 5),
                            obstacles: [JumperObstacle(kind: .ceiling, x: wallX - 0.3, width: 1.1, cycle: cycle),
                                        JumperObstacle(kind: .wall, x: wallX, width: 0.5, height: 0.25)], finishTime: 2)
    }

    @Test func gateMustBeHoppedWhileItsUp() {
        let hop = press(.hop, over: 0.25)
        #expect(run(gate(closedAt: 1.6), hopAt: [hop]).outcome == .won)  // open as you pass
        let shut = run(gate(closedAt: 1.0), hopAt: [hop])
        #expect(shut.outcome == .lost)
        #expect(shut.hitObstacleIndex == 0)  // the bar
        #expect(run(gate(closedAt: 1.6)).outcome == .lost)  // still has a wall under it
    }

    @Test func windowMathsMatchesTheModel() {
        // The generator's press window for moving obstacles agrees with simulation.
        var checked = 0
        for seed in 0..<Self.seedCount where checked < 25 {
            let puzzle = generate(1, seed: seed)
            for (index, obstacle) in puzzle.obstacles.enumerated() where obstacle.isMoving {
                let group = obstacle.kind == .wall ? [obstacle] : [obstacle, puzzle.obstacles[index + 1]]
                let jump: JumperJump = obstacle.kind == .wall ? .full : .hop
                let contact = puzzle.contactInterval(of: obstacle).lowerBound
                guard let window = JumperGenerator.widestWindow(jump, over: group, motion: puzzle.motion,
                                                                from: contact - 0.8, to: contact) else { continue }
                let solo = JumperPuzzle(motion: puzzle.motion, obstacles: group, finishTime: contact + 1)
                let make: (Double) -> JumperInput = jump == .full ? { .fullJump(at: $0) } : { .hop(at: $0) }
                #expect(JumperGenerator.run(solo, inputs: [make(window.lowerBound + 0.02)]).outcome == .won)
                #expect(JumperGenerator.run(solo, inputs: [make(window.upperBound - 0.02)]).outcome == .won)
                checked += 1
            }
        }
        #expect(checked >= 10)
    }

    // MARK: - Platform chains

    /// Ground, a pit with one platform 0.3 high in it, and ground again: hop on, then hop off.
    private var chain: (puzzle: JumperPuzzle, hops: [Double], landed: Double) {
        let tune = JumperTuning.self
        let motion = JumperMotion(speed: 5)
        func x(_ time: Double) -> Double { tune.playerX + motion.scroll(at: time) }
        let hop = JumperJump.hop
        let first = 1.0
        let landed = first + hop.descent(through: 0.3)
        let second = landed + 0.17
        let down = second + hop.descent(through: -0.3)
        let platformX = x(first + 0.18) + tune.playerHitHalfWidth - tune.hitInset
        let platformEnd = x(second + 0.09) - tune.playerHitHalfWidth
        let pitX = x(first + 0.11) - tune.playerHitHalfWidth - tune.pitInset
        let pitEnd = x(down - 0.09) + tune.playerHitHalfWidth + tune.pitInset
        let obstacles = [JumperObstacle(kind: .pit, x: pitX, width: pitEnd - pitX),
                         JumperObstacle(kind: .platform, x: platformX, width: platformEnd - platformX, height: 0.3)]
        return (JumperPuzzle(motion: motion, obstacles: obstacles, finishTime: down + 0.5), [first, second], landed)
    }

    @Test func platformChainLanding() {
        let level = chain
        #expect(run(level.puzzle, hopAt: level.hops).outcome == .won)
        // Standing on the platform in the pit between the hops.
        var model = JumperModel(puzzle: level.puzzle)
        Self.advance(&model) { $0.time >= level.hops[0] }
        model.pressJump()
        model.releaseJump()
        Self.advance(&model) { $0.time >= level.landed + 0.05 }
        #expect(!model.isAirborne)
        #expect(model.playerBottom == 0.3)
        // Each hop has room either way.
        for offset in [-0.06, 0.06] {
            #expect(run(level.puzzle, hopAt: [level.hops[0] + offset, level.hops[1] - offset]).outcome == .won)
        }
    }

    @Test func fallingIntoThePitLoses() {
        let level = chain
        for model in [run(level.puzzle),  // straight in
                      run(level.puzzle, hopAt: [level.hops[0]]),  // walk off the platform's end
                      run(level.puzzle, hopAt: [level.hops[0] - 0.25, level.hops[1]])] {  // short of the platform
            #expect(model.outcome == .lost)
            #expect(model.playerBottom < 0)
        }
        // A full jump flies over the short platform's start and is still in the air for the next press.
        #expect(run(level.puzzle, jumpAt: [level.hops[0]], hopAt: [level.hops[1]]).outcome == .lost)
    }
}
