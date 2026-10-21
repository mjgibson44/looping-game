import Foundation
import Testing
@testable import LoopingGame

struct SkiTests {
    nonisolated static let difficulties: [Double] = [0, 0.2, 0.36, 0.52, 0.68, 0.84, 1]  // 0, then one per tier
    static let seedCount: UInt64 = 200
    static let dt = 1.0 / 120

    private func puzzle(seed: UInt64, difficulty: Double) -> SkiPuzzle {
        var rng = SeededRNG(seed: seed)
        return SkiGenerator.generate(difficulty: difficulty, rng: &rng)
    }

    /// Steers the target along a line (by default the racing line: start → each gate centre or detour →
    /// finish). With `delay`, it aims where the line was that many seconds ago, like a player reacting late.
    static func runBot(_ puzzle: SkiPuzzle, along line: [SkiPoint]? = nil, delay: Double = 0) -> SkiModel {
        let points = line ?? puzzle.waypoints
        var model = SkiModel(puzzle: puzzle)
        while model.outcome == .playing && model.time < 60 {
            model.setTarget(x: SkiPuzzle.x(at: model.distance + puzzle.speed * (dt - delay), along: points))
            model.step(dt: dt)
        }
        return model
    }

    static func runIdle(_ puzzle: SkiPuzzle) -> SkiModel {
        var model = SkiModel(puzzle: puzzle)
        while model.outcome == .playing && model.time < 60 { model.step(dt: dt) }
        return model
    }

    // MARK: - Generator

    @Test func tierTableMatchesSpec() {
        let rows = Tier.allCases.map { SkiGenerator.params(for: $0) }
        #expect(rows.map(\.speed) == [5.2, 5.6, 6.0, 6.4, 6.8, 7.2])
        #expect(rows.map(\.gateCount) == [5, 5, 6, 6, 6, 6])
        #expect(rows.map(\.opening) == [1.25, 1.15, 1.1, 1.05, 1.0, 0.95])
        #expect(rows.map(\.obstacleCount) == [22, 27, 31, 35, 40, 44])
        #expect(rows.map(\.lineRockChance) == [0.5, 0.65, 0.75, 0.85, 0.92, 1.0])
        #expect(rows.map(\.lineRockAt) == [0.45, 0.5, 0.55, 0.6, 0.65, 0.7])
        #expect(rows.map(\.guardChance) == [0.2, 0.35, 0.5, 0.65, 0.8, 0.95])
        #expect(SkiGenerator.params(difficulty: Tier.six.difficulty) == rows[5])
        #expect(SkiGenerator.params(difficulty: 0) == rows[0])
        for p in rows {
            // Going straight down never passes a gate.
            #expect(p.offset.lowerBound > p.opening / 2 - SkiTuning.passInset)
            // Alternating gates are always reachable: the widest swing fits the shortest gap.
            #expect(p.offset.lowerBound + p.offset.upperBound
                    <= SkiTuning.reachFraction * SkiTuning.maxLateralSpeed * p.gapTime.lowerBound)
            // The longest course still finishes within the reward minus 3 seconds.
            let longest = SkiTuning.leadIn + Double(p.gateCount - 1) * p.gapTime.upperBound + SkiTuning.finishTail
            #expect(longest <= SkiGame.descriptor.reward - 3 + 1e-9, "longest \(longest)")
        }
        for (a, b) in zip(rows, rows.dropFirst()) {
            #expect(b.speed > a.speed && b.opening < a.opening && b.obstacleCount > a.obstacleCount)
            #expect(b.corridorMargin <= a.corridorMargin)
        }
    }

    @Test func generatorIsDeterministic() {
        #expect(puzzle(seed: 42, difficulty: 0.2) == puzzle(seed: 42, difficulty: 0.2))
        #expect(puzzle(seed: 42, difficulty: 0.2) != puzzle(seed: 43, difficulty: 0.2))
    }

    @Test(arguments: difficulties)
    func generatorInvariants(difficulty: Double) {
        let p = SkiGenerator.params(difficulty: difficulty)
        let tune = SkiTuning.self
        let lateralLimit = tune.reachFraction * tune.maxLateralSpeed
        for seed in 0..<Self.seedCount {
            let course = puzzle(seed: seed, difficulty: difficulty)
            #expect(course.speed == p.speed)
            #expect(course.gates.count == p.gateCount)
            #expect(abs(course.gates[0].y - p.speed * tune.leadIn) < 1e-9)
            #expect(abs(course.finishY - (course.gates.last!.y + p.speed * tune.finishTail)) < 1e-9)
            #expect(course.duration >= 4 && course.duration <= SkiGame.descriptor.reward - 3 + 1e-9,
                    "duration \(course.duration) seed \(seed)")
            for (a, b) in zip(course.gates, course.gates.dropFirst()) {
                let gap = (b.y - a.y) / p.speed
                #expect(gap >= p.gapTime.lowerBound - 1e-9 && gap <= p.gapTime.upperBound + 1e-9)
            }
            for gate in course.gates {
                #expect(gate.opening == p.opening)
                #expect(gate.leftPole >= tune.minX && gate.rightPole <= tune.maxX, "seed \(seed)")
                #expect(!gate.admits(tune.width / 2), "a straight run passes a gate, seed \(seed)")
            }
            // Reachability: the racing line never needs more than reachFraction of the max lateral speed.
            #expect(course.waypoints.count == p.gateCount + course.detours.count + 2)
            for index in 1..<course.waypoints.count {
                let needed = course.lateralSpeed(intoWaypoint: index)
                #expect(needed <= lateralLimit + 1e-9, "segment \(index) needs \(needed), seed \(seed)")
            }
            // Every detour swings round a boulder sitting right on the straight line between its gates.
            for detour in course.detours {
                guard let after = course.gates.firstIndex(where: { $0.y > detour.y }), after > 0 else {
                    Issue.record("detour outside the gates, seed \(seed)")
                    continue
                }
                let a = course.gates[after - 1], b = course.gates[after]
                let onLine = course.obstacles.contains { rock in
                    rock.kind == .rock && abs(rock.y - detour.y) < 1e-9
                        && SkiPuzzle.segmentDistance(x: rock.x, y: rock.y, from: SkiPoint(x: a.x, y: a.y),
                                                     to: SkiPoint(x: b.x, y: b.y)) < 1e-6
                }
                #expect(onLine, "seed \(seed)")
            }
            // Obstacles: nearly all placed, all clear of the corridor, the gates, the finish and each other.
            #expect(course.obstacles.count >= p.obstacleCount * 3 / 4, "only \(course.obstacles.count), seed \(seed)")
            #expect(course.obstacles.count <= p.obstacleCount + course.detours.count)
            for (index, obstacle) in course.obstacles.enumerated() {
                let clearance = course.distanceToPath(x: obstacle.x, y: obstacle.y) - obstacle.radius - tune.skierHitRadius
                #expect(clearance >= p.corridorMargin - 1e-9, "obstacle \(index) clearance \(clearance), seed \(seed)")
                if !course.diamonds.isEmpty {
                    let bonusClearance = SkiPuzzle.distance(x: obstacle.x, y: obstacle.y, to: course.bonusWaypoints)
                        - obstacle.radius - tune.skierHitRadius
                    #expect(bonusClearance >= tune.diamondMargin - 1e-9, "seed \(seed)")
                }
                #expect(obstacle.y >= tune.startClear(for: p) && obstacle.y <= course.finishY)
                #expect(obstacle.kind == .tree ? obstacle.shape.isEmpty : obstacle.shape.count == 7)
                let range = obstacle.kind == .tree ? SkiGenerator.treeRadius
                                                   : SkiGenerator.rockRadius.lowerBound...SkiGenerator.boulderRadius.upperBound
                #expect(range.contains(obstacle.radius))
                for gate in course.gates {
                    let d = SkiPuzzle.segmentDistance(x: obstacle.x, y: obstacle.y,
                                                      from: SkiPoint(x: gate.leftPole, y: gate.y),
                                                      to: SkiPoint(x: gate.rightPole, y: gate.y))
                    #expect(d >= obstacle.radius + tune.gateClearance - 1e-9)
                }
                for other in course.obstacles[(index + 1)...] {
                    #expect(hypot(other.x - obstacle.x, other.y - obstacle.y)
                            >= other.radius + obstacle.radius + tune.obstacleSpacing - 1e-9)
                }
            }
            // Diamonds: off the racing line, within the slider's reach, just before a gate and outside its poles.
            #expect(course.diamonds.count <= p.diamonds)
            for diamond in course.diamonds {
                #expect(course.distanceToPath(x: diamond.x, y: diamond.y) >= 0.5 - 1e-9)
                #expect(diamond.x >= tune.minX && diamond.x <= tune.maxX)
                let gate = course.gates.first { $0.y > diamond.y }!
                #expect(gate.y - diamond.y < 2.5)
                #expect(abs(diamond.x - gate.x) > gate.opening / 2)
            }
            // Edge trees are out of reach.
            #expect(!course.decor.isEmpty)
            for tree in course.decor {
                #expect(tree.x + tree.radius <= tune.minX - tune.skierHitRadius
                        || tree.x - tree.radius >= tune.maxX + tune.skierHitRadius)
            }
        }
    }

    @Test func boulderBlocksTheStraightLine() {
        // A skier going straight from gate to gate hits the boulder; the racing line goes round it.
        var checked = 0
        for seed in UInt64(0)..<100 {
            let course = puzzle(seed: seed, difficulty: 1)
            guard !course.detours.isEmpty else { continue }
            let straight = [SkiPoint(x: SkiTuning.width / 2, y: 0)] + course.gates.map { SkiPoint(x: $0.x, y: $0.y) }
                + [SkiPoint(x: course.gates.last!.x, y: course.finishY)]
            let model = Self.runBot(course, along: straight)
            #expect(model.outcome == .lost && model.hitObstacle != nil, "seed \(seed)")
            checked += 1
        }
        #expect(checked >= 75)
    }

    @Test func moreBouldersOnTheLineAtHigherTiers() {
        var previous = 0.0
        for tier in Tier.allCases {
            var detours = 0, obstacles = 0
            for seed in UInt64(0)..<200 {
                let course = puzzle(seed: seed, difficulty: tier.difficulty)
                detours += course.detours.count
                obstacles += course.obstacles.count
            }
            let perCourse = Double(detours) / 200
            print("Ski tier \(tier.rawValue) boulders on the line \(perCourse), obstacles \(Double(obstacles) / 200)")
            #expect(perCourse >= previous - 0.1, "tier \(tier.rawValue) \(perCourse)")
            #expect(perCourse >= 0.8)
            previous = perCourse
        }
    }

    @Test(arguments: difficulties)
    func racingLineBotWins(difficulty: Double) {
        for seed in 0..<Self.seedCount {
            let course = puzzle(seed: seed, difficulty: difficulty)
            let model = Self.runBot(course)
            #expect(model.outcome == .won,
                    "seed \(seed) missed \(model.missedGate ?? -1) hit \(model.hitObstacle ?? -1)")
            #expect(model.passedGates == course.gates.count)
            #expect(abs(model.time - course.duration) < 0.02)
            // A win always pays more than it cost.
            #expect(model.time <= SkiGame.descriptor.reward - 3 + 0.02)
        }
    }

    @Test(arguments: difficulties)
    func diamondHunterWinsAndCollectsEverything(difficulty: Double) {
        var withDiamonds = 0
        for seed in 0..<Self.seedCount {
            let course = puzzle(seed: seed, difficulty: difficulty)
            guard !course.diamonds.isEmpty else { continue }
            withDiamonds += 1
            let model = Self.runBot(course, along: course.bonusWaypoints)
            #expect(model.outcome == .won, "seed \(seed) missed \(model.missedGate ?? -1) hit \(model.hitObstacle ?? -1)")
            #expect(model.collectedDiamonds.count == course.diamonds.count, "seed \(seed)")
        }
        print("Ski d=\(difficulty) courses with diamonds \(withDiamonds)/\(Self.seedCount)")
        #expect(withDiamonds >= Int(Self.seedCount) / 6)
    }

    @Test(arguments: difficulties)
    func diamondsAreRisky(difficulty: Double) {
        // Going for a diamond 0.15 s late usually costs the gate (or a rock); taking the racing line
        // never picks one up.
        var lateLosses = 0, attempts = 0
        for seed in UInt64(0)..<200 {
            let course = puzzle(seed: seed, difficulty: difficulty)
            guard !course.diamonds.isEmpty else { continue }
            #expect(Self.runBot(course).collectedDiamonds.isEmpty, "seed \(seed)")
            attempts += 1
            if Self.runBot(course, along: course.bonusWaypoints, delay: 0.15).outcome == .lost { lateLosses += 1 }
        }
        print("Ski d=\(difficulty) late diamond hunter lost \(lateLosses)/\(attempts)")
        #expect(lateLosses * 2 >= attempts)
    }

    @Test(arguments: difficulties)
    func lateBotUsuallyWins(difficulty: Double) {
        // Reacting 0.1 s late is not a hard guarantee, but the margins should cover it nearly always.
        var wins = 0
        for seed in UInt64(0)..<200 where Self.runBot(puzzle(seed: seed, difficulty: difficulty), delay: 0.1).outcome == .won {
            wins += 1
        }
        print("Ski d=\(difficulty) late bot wins \(wins)/200")
        #expect(wins >= 170)
    }

    @Test func roundLengthIsReasonable() {
        for tier in Tier.allCases {
            var total = 0.0
            for seed in UInt64(0)..<200 { total += puzzle(seed: seed, difficulty: tier.difficulty).duration }
            let average = total / 200
            print("Ski tier \(tier.rawValue) average course \(average)s")
            #expect((4.5...6.5).contains(average), "tier \(tier.rawValue) average \(average)")
        }
    }

    @Test(arguments: difficulties)
    func idleSkierLoses(difficulty: Double) {
        for seed in UInt64(0)..<200 {
            let model = Self.runIdle(puzzle(seed: seed, difficulty: difficulty))
            #expect(model.outcome == .lost, "seed \(seed)")
            #expect(model.missedGate != nil || model.hitObstacle != nil)
            #expect(model.passedGates == 0)
        }
    }

    @Test func diamondIsCollectedOnce() {
        let course = SkiPuzzle(speed: 3, gates: [SkiGate(x: 3, y: 6, opening: 1.4)], obstacles: [],
                               diamonds: [SkiPoint(x: 3, y: 3), SkiPoint(x: 5, y: 4)], finishY: 9)
        var model = SkiModel(puzzle: course)
        while model.outcome == .playing && model.time < 10 { model.step(dt: Self.dt) }
        #expect(model.outcome == .won)
        #expect(model.collectedDiamonds == [0])
    }

    // MARK: - Model

    /// One gate straight ahead of the start (so an idle skier passes it), optional obstacles, and a finish.
    private func course(gateX: Double = 3, obstacles: [SkiObstacle] = []) -> SkiPuzzle {
        SkiPuzzle(speed: 3, gates: [SkiGate(x: gateX, y: 6, opening: 1.4)], obstacles: obstacles, finishY: 9)
    }

    @Test func straightRunThroughACentredGateWins() {
        var model = SkiModel(puzzle: course())
        while model.outcome == .playing && model.time < 10 { model.step(dt: Self.dt) }
        #expect(model.outcome == .won)
        #expect(model.passedGates == 1)
        #expect(abs(model.time - 3) < 0.02)
    }

    @Test func hittingAnObstacleLoses() {
        let rock = SkiObstacle(kind: .rock, x: 3, y: 3, radius: 0.25, shape: [1, 1, 1])
        var model = SkiModel(puzzle: course(obstacles: [rock]))
        while model.outcome == .playing && model.time < 10 { model.step(dt: Self.dt) }
        #expect(model.outcome == .lost)
        #expect(model.hitObstacle == 0)
        #expect(model.missedGate == nil)
        // Contact when the skier's edge reaches the rock's edge.
        let contact = (3 - 0.25 - SkiTuning.skierHitRadius) / 3
        #expect(abs(model.time - contact) < 0.02)
    }

    @Test func steeringAroundAnObstacleAvoidsIt() {
        let tree = SkiObstacle(kind: .tree, x: 3, y: 3, radius: 0.35, shape: [])
        var model = SkiModel(puzzle: course(obstacles: [tree]))
        model.setTarget(x: 4.2)
        while model.distance < 4 && model.outcome == .playing { model.step(dt: Self.dt) }
        #expect(model.outcome == .playing)
        model.setTarget(x: 3)
        while model.outcome == .playing && model.time < 10 { model.step(dt: Self.dt) }
        #expect(model.outcome == .won)
    }

    @Test func missingAGateLoses() {
        var model = SkiModel(puzzle: course(gateX: 1.5))
        while model.outcome == .playing && model.time < 10 { model.step(dt: Self.dt) }
        #expect(model.outcome == .lost)
        #expect(model.missedGate == 0)
        #expect(model.hitObstacle == nil)
        #expect(abs(model.distance - 6) < 0.05)
    }

    @Test func passingAnOffsetGateCounts() {
        var model = SkiModel(puzzle: course(gateX: 1.5))
        model.setTarget(x: 1.5)
        while model.passedGates == 0 && model.outcome == .playing { model.step(dt: Self.dt) }
        #expect(model.passedGates == 1)
        #expect(model.outcome == .playing)
        while model.outcome == .playing && model.time < 10 { model.step(dt: Self.dt) }
        #expect(model.outcome == .won)
    }

    @Test func gateEdgeIsJudgedAtTheCrossing() {
        let gate = SkiGate(x: 3, y: 6, opening: 1.4)
        #expect(gate.admits(3 + 0.7 - SkiTuning.passInset - 0.001))
        #expect(!gate.admits(3 + 0.7 - SkiTuning.passInset + 0.001))
        #expect(!gate.admits(3 - 0.7))
    }

    @Test func lateralSpeedIsCapped() {
        var model = SkiModel(puzzle: course())
        model.setTarget(x: SkiTuning.maxX)
        var previous = model.x
        for _ in 0..<30 {
            model.step(dt: Self.dt)
            #expect(model.x - previous <= SkiTuning.maxLateralSpeed * Self.dt + 1e-12)
            #expect(abs(model.lateralVelocity) <= SkiTuning.maxLateralSpeed + 1e-9)
            previous = model.x
        }
        // A quarter second at full speed, not a teleport.
        #expect(abs(model.x - (3 + SkiTuning.maxLateralSpeed * 0.25)) < 1e-9)
        while model.distance < 5.5 && model.outcome == .playing { model.step(dt: Self.dt) }
        #expect(abs(model.x - SkiTuning.maxX) < 1e-9)  // arrives and stops at the target
        #expect(abs(model.lateralVelocity) < 1e-9)
    }

    @Test func targetIsClampedAndFrozenAfterOutcome() {
        var model = SkiModel(puzzle: course(gateX: 1.5))
        model.steer(toFraction: 2)
        #expect(model.targetX == SkiTuning.maxX)
        model.steer(toFraction: -1)
        #expect(model.targetX == SkiTuning.minX)
        model.steer(toFraction: 0.5)
        #expect(abs(model.targetX - SkiTuning.width / 2) < 1e-9)
        #expect(abs(model.targetFraction - 0.5) < 1e-9)
        while model.outcome == .playing && model.time < 10 { model.step(dt: Self.dt) }
        #expect(model.outcome == .lost)
        let frozen = (model.x, model.distance, model.time)
        model.steer(toFraction: 1)
        model.step(dt: Self.dt)
        #expect(abs(model.targetX - SkiTuning.width / 2) < 1e-9)
        #expect(model.x == frozen.0 && model.distance == frozen.1 && model.time == frozen.2)
    }

    @Test func racingLineInterpolates() {
        let course = SkiPuzzle(speed: 3, gates: [SkiGate(x: 2, y: 4, opening: 1), SkiGate(x: 4, y: 8, opening: 1)],
                               obstacles: [], finishY: 10)
        #expect(course.waypoints.map(\.x) == [3, 2, 4, 4])
        #expect(course.pathX(at: -1) == 3)
        #expect(abs(course.pathX(at: 2) - 2.5) < 1e-9)
        #expect(abs(course.pathX(at: 6) - 3) < 1e-9)
        #expect(course.pathX(at: 9) == 4)
        #expect(course.pathX(at: 20) == 4)
        #expect(abs(course.distanceToPath(x: 4, y: 9) - 0) < 1e-9)
        #expect(abs(course.distanceToPath(x: 5, y: 9) - 1) < 1e-9)
        #expect(abs(course.lateralSpeed(intoWaypoint: 2) - 1.5) < 1e-9)  // 2 units in 4/3 s
    }

    @Test func trailStaysShort() {
        var model = SkiModel(puzzle: course())
        for _ in 0..<(120 * 3) { model.step(dt: Self.dt) }
        let oldest = model.trail.first!.y
        #expect(oldest >= model.distance - SkiTuning.skierFromBottom - 0.5 - 1e-9)
        #expect(model.trail.count < Int((SkiTuning.skierFromBottom + 0.6) / SkiTuning.trailSpacing) + 2)
    }

    // MARK: - Rules: no bonuses

    @Test(arguments: difficulties)
    func withoutBonusesThereAreNoDiamonds(difficulty: Double) {
        for seed in UInt64(0)..<100 {
            var rng = SeededRNG(seed: seed)
            let course = SkiGenerator.generate(difficulty: difficulty, bonuses: false, rng: &rng)
            #expect(course.diamonds.isEmpty, "seed \(seed)")
            #expect(Self.runBot(course).outcome == .won, "seed \(seed)")
        }
        // With bonuses on (the default) the course is the same as before the rules existed.
        var a = SeededRNG(seed: 7), b = SeededRNG(seed: 7)
        #expect(SkiGenerator.generate(difficulty: difficulty, rng: &a)
                == SkiGenerator.generate(difficulty: difficulty, bonuses: true, rng: &b))
    }

    // MARK: - Rules: Infinite (endless course)

    /// Lays out `count` stretches of an endless course from `seed` on the Infinite ramp.
    static func stretches(seed: UInt64, count: Int,
                          tierAt: @escaping (Double) -> Tier = { InfiniteRamp.tier(at: $0) },
                          overdriveAt: @escaping (Double) -> Double = { InfiniteRamp.overdrive(at: $0) })
        -> (stretches: [SkiPuzzle], endless: SkiEndless) {
        var endless = SkiEndless(seed: seed, tierAt: tierAt, overdriveAt: overdriveAt)
        let stretches = (0..<count).map { _ in endless.next() }
        return (stretches, endless)
    }

    /// An endless course on the Infinite ramp, as the game sets it up.
    static func endlessModel(seed: UInt64) -> SkiModel {
        SkiModel(endlessSeed: seed, tierAt: { InfiniteRamp.tier(at: $0) }, overdriveAt: { InfiniteRamp.overdrive(at: $0) })
    }

    /// The bot steers along the course the model holds now, aiming where the racing line is one step ahead.
    static func runEndlessBot(seed: UInt64, seconds: Double, delay: Double = 0) -> SkiModel {
        var model = Self.endlessModel(seed: seed)
        while model.outcome == .playing && model.time < seconds {
            model.setTarget(x: SkiPuzzle.x(at: model.distance + model.speed * (dt - delay), along: model.puzzle.waypoints))
            model.step(dt: dt)
        }
        return model
    }

    @Test func endlessCourseIsDeterministic() {
        let a = Self.stretches(seed: 5, count: 6).stretches
        #expect(a == Self.stretches(seed: 5, count: 6).stretches)
        #expect(a != Self.stretches(seed: 6, count: 6).stretches)
        // A stretch depends only on the seed and its index (and the gate before it).
        #expect(SkiEndless.stretchSeed(5, index: 3) == SkiEndless.stretchSeed(5, index: 3))
        #expect(SkiEndless.stretchSeed(5, index: 3) != SkiEndless.stretchSeed(5, index: 4))
    }

    @Test func endlessTierFollowsPlayTime() {
        let (stretches, endless) = Self.stretches(seed: 1, count: 40)
        #expect(endless.segments.count == stretches.count)
        var start = 0.0, startY = 0.0
        for (stretch, segment) in zip(stretches, endless.segments) {
            // Each stretch takes the tier (and overdrive) of the moment the skier reaches it, and their speed.
            #expect(segment.tier == InfiniteRamp.tier(at: start))
            #expect(segment.overdrive == InfiniteRamp.overdrive(at: start))
            #expect(stretch.speed == SkiGenerator.endlessParams(for: segment.tier, overdrive: segment.overdrive).speed)
            #expect(abs(segment.startY - startY) < 1e-9)
            start += (stretch.finishY - startY) / stretch.speed
            startY = stretch.finishY
        }
        #expect(endless.segments.first?.tier == .three)
        #expect(endless.segments.last?.tier == .six)
        #expect(Set(endless.segments.map(\.tier)) == [.three, .four, .five, .six])
    }

    /// Overdrive ramps for the passability check: the Infinite ramp, and the ceiling from the start.
    nonisolated static let overdriveRamps = ["ramp", "ceiling"]

    @Test(arguments: overdriveRamps)
    func longEndlessCourseStaysPassable(ramp: String) {
        // 70 stretches (280 gates, about three minutes of skiing, past the ceiling at 130 s) for many
        // seeds, checked as one course. Or 70 stretches all at the ceiling.
        let tune = SkiTuning.self
        let lateralLimit = tune.reachFraction * tune.maxLateralSpeed
        for seed in UInt64(0)..<40 {
            let (stretches, endless) = ramp == "ramp"
                ? Self.stretches(seed: seed, count: 70)
                : Self.stretches(seed: seed, count: 70, tierAt: { _ in .six },
                                 overdriveAt: { _ in SkiGenerator.overdriveSteps })
            #expect(endless.segments.last!.overdrive >= SkiGenerator.overdriveSteps)
            var line: [SkiPoint] = [stretches[0].waypoints[0]]
            var gates: [SkiGate] = [], obstacles: [(SkiObstacle, margin: Double)] = []
            for (index, stretch) in stretches.enumerated() {
                let segment = endless.segments[index]
                let p = SkiGenerator.endlessParams(for: segment.tier, overdrive: segment.overdrive)
                #expect(stretch.diamonds.isEmpty)
                #expect(stretch.gates.count == SkiEndless.gatesPerStretch)
                #expect(stretch.finishY == stretch.gates.last!.y)
                // It carries on from the last gate of the stretch before.
                if let previous = gates.last {
                    #expect(stretch.waypoints[0] == SkiPoint(x: previous.x, y: previous.y))
                }
                for gate in stretch.gates {
                    #expect(gate.opening == p.opening)
                    #expect(gate.leftPole >= tune.minX && gate.rightPole <= tune.maxX)
                    if let last = gates.last {
                        let gap = (gate.y - last.y) / stretch.speed
                        #expect(gap >= p.gapTime.lowerBound - 1e-9 && gap <= p.gapTime.upperBound + 1e-9,
                                "gap \(gap) seed \(seed) stretch \(index)")
                    }
                    gates.append(gate)
                }
                // Reachability at this stretch's speed.
                for (a, b) in zip(stretch.waypoints, stretch.waypoints.dropFirst()) {
                    #expect(b.y > a.y)
                    let needed = stretch.lateralSpeed(from: a, to: b)
                    #expect(needed <= lateralLimit + 1e-9, "needs \(needed), seed \(seed) stretch \(index)")
                }
                line += stretch.waypoints.dropFirst()
                obstacles += stretch.obstacles.map { ($0, p.corridorMargin) }
            }
            // Every obstacle keeps clear of the whole racing line (not just its own stretch's), of every
            // gate, and of every other obstacle.
            for (index, (obstacle, margin)) in obstacles.enumerated() {
                // The line near the obstacle (consecutive points are at most a gate gap apart).
                let near = line.filter { abs($0.y - obstacle.y) < 8 }
                let clearance = SkiPuzzle.distance(x: obstacle.x, y: obstacle.y, to: near) - obstacle.radius - tune.skierHitRadius
                #expect(clearance >= margin - 1e-9, "obstacle \(index) clearance \(clearance), seed \(seed)")
                for gate in gates where abs(gate.y - obstacle.y) < 2 {
                    let d = SkiPuzzle.segmentDistance(x: obstacle.x, y: obstacle.y,
                                                      from: SkiPoint(x: gate.leftPole, y: gate.y),
                                                      to: SkiPoint(x: gate.rightPole, y: gate.y))
                    #expect(d >= obstacle.radius + tune.gateClearance - 1e-9)
                }
                for (other, _) in obstacles[(index + 1)...] where abs(other.y - obstacle.y) < 2 {
                    #expect(hypot(other.x - obstacle.x, other.y - obstacle.y)
                            >= other.radius + obstacle.radius + tune.obstacleSpacing - 1e-9, "seed \(seed)")
                }
            }
            // About as busy as a standard course of the same tier.
            let perGate = Double(obstacles.count) / Double(gates.count)
            #expect(perGate >= 3.5, "\(perGate) obstacles a gate, seed \(seed)")
        }
    }

    @Test func endlessRacingLineBotKeepsGoing() {
        // Three and a half minutes of play: through every tier, past tier 6 and well past the ceiling.
        for seed in UInt64(0)..<40 {
            let model = Self.runEndlessBot(seed: seed, seconds: 210)
            #expect(model.outcome == .playing,
                    "seed \(seed) lost after \(model.passedGates) gates: missed \(model.missedGate ?? -1) hit \(model.hitObstacle ?? -1)")
            #expect(model.passedGates >= 260, "seed \(seed) \(model.passedGates) gates")
            #expect(model.speed == SkiGenerator.endlessCeiling.speed)
            // Only the course near the skier is kept.
            #expect(model.puzzle.gates.count <= 3 * SkiEndless.gatesPerStretch)
            #expect(model.puzzle.gates.allSatisfy { $0.y >= model.distance - SkiEndless.behind - 30 })
            #expect(model.puzzle.finishY >= model.distance + SkiTuning.lookahead)
        }
    }

    @Test func nearPerfectBotSurvivesWellPastTierSix() {
        // Reacting 40 ms late still gets through three minutes: 2.5 minutes past tier 6, and at the
        // ceiling for the last 50 s.
        for seed in UInt64(0)..<30 {
            let model = Self.runEndlessBot(seed: seed, seconds: 180, delay: 0.04)
            #expect(model.outcome == .playing,
                    "seed \(seed) lost after \(model.passedGates) gates at \(model.time)s: missed \(model.missedGate ?? -1) hit \(model.hitObstacle ?? -1)")
        }
    }

    @Test func endlessLateBotUsuallyGoesFar() {
        // Reacting 0.1 s late isn't guaranteed to survive, but it should get a long way.
        var total = 0
        for seed in UInt64(0)..<40 {
            total += Self.runEndlessBot(seed: seed, seconds: 60, delay: 0.1).passedGates
        }
        let average = Double(total) / 40
        print("Ski endless late bot average gates in a minute \(average)")
        #expect(average >= 40)
    }

    @Test func endlessCourseNeverFinishes() {
        var model = Self.endlessModel(seed: 3)
        #expect(model.isEndless)
        // An idle skier loses at a gate or an obstacle, and never wins.
        while model.outcome == .playing && model.time < 60 { model.step(dt: Self.dt) }
        #expect(model.outcome == .lost)
        #expect(model.missedGate != nil || model.hitObstacle != nil)
        #expect(model.passedGates == 0)
    }

    @Test func endlessSpeedStepsUpWithTheTier() {
        var model = Self.endlessModel(seed: 2)
        var speeds: [Double] = []
        while model.outcome == .playing && model.time < 45 {
            model.setTarget(x: SkiPuzzle.x(at: model.distance + model.speed * Self.dt, along: model.puzzle.waypoints))
            if speeds.last != model.speed { speeds.append(model.speed) }
            model.step(dt: Self.dt)
        }
        #expect(model.outcome == .playing)
        // A step a tier up to tier 5, then (from tier 6, at 30 s) a little faster every stretch.
        let tiers = [Tier.three, .four, .five].map { SkiGenerator.params(for: $0).speed }
        #expect(Array(speeds.prefix(3)) == tiers)
        let past = speeds.dropFirst(3)
        #expect(past.count >= 3)
        #expect(past.first! >= SkiGenerator.params(for: .six).speed)
        #expect(zip(past, past.dropFirst()).allSatisfy { $0 < $1 })
        #expect(past.last! < SkiGenerator.endlessCeiling.speed)
    }

    @Test func endlessKeepsGettingHarderPastTierSix() {
        // Settings for stretches reached at 30 s (tier 6), 60 s and 120 s, then the ceiling from 130 s.
        let p = [30.0, 60, 120, 130, 300].map {
            SkiGenerator.endlessParams(for: InfiniteRamp.tier(at: $0), overdrive: InfiniteRamp.overdrive(at: $0))
        }
        var six = SkiGenerator.params(for: .six)
        six.diamonds = 0
        #expect(p[0] == six)
        for (a, b) in zip(p.prefix(4), p.dropFirst().prefix(3)) {
            #expect(b.speed > a.speed)
            #expect(b.opening < a.opening)
            #expect(b.gapTime.upperBound < a.gapTime.upperBound)
            #expect(b.obstacleCount > a.obstacleCount)
            #expect(b.corridorMargin < a.corridorMargin)
        }
        #expect(p[3] == SkiGenerator.endlessParams(for: .six, overdrive: SkiGenerator.overdriveSteps))
        #expect(p[4] == p[3])
        #expect(p[3].speed == SkiGenerator.endlessCeiling.speed)

        // Laid out, stretches get busier (obstacles a gate) and keep their swerves round line rocks.
        func busyness(at time: Double) -> (obstacles: Double, detours: Double) {
            var obstacles = 0, detours = 0, gates = 0
            for seed in UInt64(0)..<40 {
                var rng = SeededRNG(seed: seed)
                var previous: SkiGate? = SkiGate(x: 2, y: 0, opening: 0.95)
                for _ in 0..<5 {
                    let stretch = SkiGenerator.stretch(for: .six, overdrive: InfiniteRamp.overdrive(at: time),
                                                       gates: SkiEndless.gatesPerStretch, after: previous, rng: &rng)
                    obstacles += stretch.obstacles.count
                    detours += stretch.detours.count
                    gates += stretch.gates.count
                    previous = stretch.gates.last
                }
            }
            return (Double(obstacles) / Double(gates), Double(detours) / Double(gates))
        }
        let busy = [30.0, 60, 120].map(busyness)
        print("Ski endless obstacles/gate at 30, 60, 120 s: \(busy.map(\.obstacles)), line rocks/gate \(busy.map(\.detours))")
        #expect(busy[0].obstacles < busy[1].obstacles && busy[1].obstacles < busy[2].obstacles)
        #expect(busy[2].detours >= 0.4)
    }

    // MARK: - Points quality

    @Test func gateAccuracyIsOneAtTheCentreAndZeroAtTheEdgeOfWhatPasses() {
        let gate = SkiGate(x: 3, y: 6, opening: 1.4)
        let limit = 0.7 - SkiTuning.passInset
        #expect(gate.accuracy(3) == 1)
        #expect(abs(gate.accuracy(3 + limit / 2) - 0.5) < 1e-9)
        #expect(abs(gate.accuracy(3 - limit / 4) - 0.75) < 1e-9)
        #expect(gate.accuracy(3 + limit) == 0)
        #expect(gate.accuracy(3 - 0.7) == 0)
    }

    @Test func straightThroughTheCentreIsPerfect() {
        var model = SkiModel(puzzle: course())
        while model.outcome == .playing && model.time < 10 { model.step(dt: Self.dt) }
        #expect(model.outcome == .won)
        #expect(model.gateAccuracies == [1])
        #expect(model.quality == 1)
    }

    @Test func offCentreCrossingScoresLess() {
        // The skier holds x = 3; the gate's centre is 0.3 to the right.
        var model = SkiModel(puzzle: course(gateX: 3.3))
        while model.outcome == .playing && model.time < 10 { model.step(dt: Self.dt) }
        #expect(model.outcome == .won)
        let expected = 1 - 0.3 / (0.7 - SkiTuning.passInset)
        #expect(abs(model.quality - expected) < 1e-9)
    }

    @Test(arguments: difficulties)
    func racingLineWinsAverageTheirGates(difficulty: Double) {
        for seed in UInt64(0)..<50 {
            let model = Self.runBot(puzzle(seed: seed, difficulty: difficulty))
            #expect(model.outcome == .won)
            #expect(model.gateAccuracies.count == model.puzzle.gates.count)
            let mean = model.gateAccuracies.reduce(0, +) / Double(model.gateAccuracies.count)
            #expect(abs(model.quality - mean) < 1e-9)
            // The racing line runs through every gate's centre.
            #expect(model.quality > 0.9, "seed \(seed) quality \(model.quality)")
        }
    }

    @Test func lossReportsTheShareOfGatesPassed() {
        let gates = [SkiGate(x: 3, y: 4, opening: 1.4), SkiGate(x: 1.2, y: 7, opening: 1.4)]
        var model = SkiModel(puzzle: SkiPuzzle(speed: 3, gates: gates, obstacles: [], finishY: 9))
        while model.outcome == .playing && model.time < 10 { model.step(dt: Self.dt) }
        #expect(model.outcome == .lost)
        #expect(model.missedGate == 1)
        #expect(model.quality == 0.5)

        var missed = SkiModel(puzzle: course(gateX: 1.5))
        while missed.outcome == .playing && missed.time < 10 { missed.step(dt: Self.dt) }
        #expect(missed.outcome == .lost)
        #expect(missed.quality == 0)
    }

    @Test func endlessCourseKeepsNoAccuracies() {
        let model = Self.runEndlessBot(seed: 3, seconds: 20)
        #expect(model.passedGates > 0)
        #expect(model.gateAccuracies.isEmpty)
    }
}
