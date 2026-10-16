import Foundation
import Testing
@testable import LoopingGame

struct SkiTests {
    nonisolated static let difficulties: [Double] = [0, 0.35, 0.55, 0.75, 1]
    static let seedCount: UInt64 = 500
    static let dt = 1.0 / 120

    private func puzzle(seed: UInt64, difficulty: Double) -> SkiPuzzle {
        var rng = SeededRNG(seed: seed)
        return SkiGenerator.generate(difficulty: difficulty, rng: &rng)
    }

    /// Steers the target along the racing line (start → each gate centre → finish). With `delay`,
    /// it aims where the line was that many seconds ago, like a player reacting late.
    static func runBot(_ puzzle: SkiPuzzle, delay: Double = 0) -> SkiModel {
        var model = SkiModel(puzzle: puzzle)
        while model.outcome == .playing && model.time < 60 {
            model.setTarget(x: puzzle.pathX(at: model.distance + puzzle.speed * (dt - delay)))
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
        #expect(rows.map(\.speed) == [4.2, 4.8, 5.4, 6.0])
        #expect(rows.map(\.gateCount) == [8, 9, 10, 11])
        #expect(rows.map(\.opening) == [1.25, 1.1, 0.95, 0.85])
        #expect(rows.map(\.obstacleCount) == [18, 26, 34, 42])
        #expect(rows.map(\.corridorMargin) == [0.32, 0.28, 0.25, 0.22])
        #expect(SkiGenerator.params(difficulty: Tier.four.difficulty) == rows[3])
        #expect(SkiGenerator.params(difficulty: 0) == rows[0])
        for tier in Tier.allCases {
            let p = rows[tier.rawValue - 1]
            // Going straight down never passes a gate.
            #expect(p.offset.lowerBound > p.opening / 2 - SkiTuning.passInset)
            // Alternating gates are always reachable: the widest swing fits the shortest gap.
            #expect(p.offset.lowerBound + p.offset.upperBound
                    <= SkiTuning.reachFraction * SkiTuning.maxLateralSpeed * p.gapTime.lowerBound)
        }
    }

    @Test func generatorIsDeterministic() {
        #expect(puzzle(seed: 42, difficulty: 0.35) == puzzle(seed: 42, difficulty: 0.35))
        #expect(puzzle(seed: 42, difficulty: 0.35) != puzzle(seed: 43, difficulty: 0.35))
    }

    @Test func generatorMatchesPythonReference() {
        // Gate positions from the Python port used to verify the tuning (seed 7, tier 1).
        let expected: [(Double, Double)] = [
            (3.808394, 7.14), (1.973779, 12.285799), (3.964038, 16.747702), (2.14822, 21.088673),
            (4.235666, 26.296541), (1.760193, 31.403749), (4.178661, 35.946428), (2.027779, 40.854723),
        ]
        let gates = puzzle(seed: 7, difficulty: 0.35).gates
        #expect(gates.count == expected.count)
        for (gate, reference) in zip(gates, expected) {
            #expect(abs(gate.x - reference.0) < 1e-5 && abs(gate.y - reference.1) < 1e-5)
        }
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
            #expect((8...14).contains(course.duration), "duration \(course.duration) seed \(seed)")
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
            #expect(course.waypoints.count == p.gateCount + 2)
            for index in 1..<course.waypoints.count {
                let needed = course.lateralSpeed(intoWaypoint: index)
                #expect(needed <= lateralLimit + 1e-9, "segment \(index) needs \(needed), seed \(seed)")
            }
            // Obstacles: nearly all placed, all clear of the corridor, the gates, the finish and each other.
            #expect(course.obstacles.count >= p.obstacleCount - 2, "only \(course.obstacles.count), seed \(seed)")
            #expect(course.obstacles.count <= p.obstacleCount)
            for (index, obstacle) in course.obstacles.enumerated() {
                let clearance = course.distanceToPath(x: obstacle.x, y: obstacle.y) - obstacle.radius - tune.skierHitRadius
                #expect(clearance >= p.corridorMargin - 1e-9, "obstacle \(index) clearance \(clearance), seed \(seed)")
                #expect(obstacle.y >= tune.startClear && obstacle.y <= course.finishY)
                #expect(obstacle.kind == .tree ? obstacle.shape.isEmpty : obstacle.shape.count == 7)
                let range = obstacle.kind == .tree ? SkiGenerator.treeRadius : SkiGenerator.rockRadius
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
            // Edge trees are out of reach.
            #expect(!course.decor.isEmpty)
            for tree in course.decor {
                #expect(tree.x + tree.radius <= tune.minX - tune.skierHitRadius
                        || tree.x - tree.radius >= tune.maxX + tune.skierHitRadius)
            }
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
        }
    }

    @Test(arguments: difficulties)
    func lateBotUsuallyWins(difficulty: Double) {
        // Reacting 0.15 s late is not a hard guarantee, but the margins should cover it nearly always.
        var wins = 0
        for seed in UInt64(0)..<200 where Self.runBot(puzzle(seed: seed, difficulty: difficulty), delay: 0.15).outcome == .won {
            wins += 1
        }
        print("Ski d=\(difficulty) late bot wins \(wins)/200")
        #expect(wins >= 190)
    }

    @Test func roundLengthIsReasonable() {
        for tier in Tier.allCases {
            var total = 0.0
            for seed in UInt64(0)..<200 { total += puzzle(seed: seed, difficulty: tier.difficulty).duration }
            let average = total / 200
            print("Ski tier \(tier.rawValue) average course \(average)s")
            #expect((9...13).contains(average), "tier \(tier.rawValue) average \(average)")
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
}
