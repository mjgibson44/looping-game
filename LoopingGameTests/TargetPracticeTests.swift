import Testing
@testable import LoopingGame

struct TargetPracticeTests {
    nonisolated static let difficulties: [Double] = [0.35, 0.55, 0.75, 1]  // one per tier
    static let seedCount: UInt64 = 500
    static let dt = 1.0 / 120

    /// Fire one shot with the given settings and run until it resolves.
    static func shoot(_ model: inout TargetPracticeModel, angle: Double, power: Double) -> Bool {
        let before = model.shots.count
        model.fire(angleDegrees: angle, power: power)
        while model.shots.count == before && model.outcome == .playing {
            model.step(dt: dt)
        }
        return model.shots.last?.hit == true
    }

    static func settle(_ model: inout TargetPracticeModel) {
        while model.phase == .settling && model.outcome == .playing { model.step(dt: dt) }
    }

    @Test(arguments: difficulties)
    func generatorInvariants(difficulty: Double) {
        let tune = TargetPracticeTuning.self
        let p = TargetPracticeGenerator.params(difficulty: difficulty)
        for seed in 0..<Self.seedCount {
            var rng = SeededRNG(seed: seed)
            let puzzle = TargetPracticeGenerator.generate(difficulty: difficulty, rng: &rng)
            #expect(puzzle.targetRadius == p.targetRadius)
            #expect(puzzle.shots == p.shots)
            #expect(p.targetX.contains(puzzle.targetX) && p.targetY.contains(puzzle.targetY))
            #expect(puzzle.targetX - puzzle.targetRadius > 4.5)
            #expect(puzzle.targetX + puzzle.targetRadius < tune.fieldWidth)
            #expect(puzzle.targetY - puzzle.targetRadius > 0.3)
            #expect(puzzle.targetY + puzzle.targetRadius < tune.fieldHeight)
            #expect(TargetPracticeGenerator.feasibleAngleSpan(targetX: puzzle.targetX, targetY: puzzle.targetY) >= p.minAngleSpan)
            let barrier = try! #require(puzzle.barrier)
            #expect(barrier.x > tune.bowX + 1 && barrier.x + barrier.width < puzzle.targetX - puzzle.targetRadius - 0.5)
            #expect(barrier.top < tune.fieldHeight - 1)
            #expect(TargetPracticeGenerator.clearAngleSpan(targetX: puzzle.targetX, targetY: puzzle.targetY, barrier: barrier) >= p.minClearSpan)
        }
    }

    @Test(arguments: difficulties)
    func barrierBlocksTheDirectShot(difficulty: Double) {
        // The flattest shot that would reach the target centre hits the barrier instead.
        for seed in 0..<UInt64(100) {
            var rng = SeededRNG(seed: seed)
            let puzzle = TargetPracticeGenerator.generate(difficulty: difficulty, rng: &rng)
            var angle = TargetPracticeTuning.minAngle
            var power: Double?
            while power == nil && angle < TargetPracticeTuning.maxAngle {
                power = TargetPracticeGenerator.exactPower(angleDegrees: angle, targetX: puzzle.targetX, targetY: puzzle.targetY)
                if power == nil { angle += 1 }
            }
            var model = TargetPracticeModel(puzzle: puzzle)
            #expect(!Self.shoot(&model, angle: angle, power: power!), "seed \(seed)")
            #expect(model.shots.last?.blocked == true, "seed \(seed)")
        }
    }

    @Test func targetShrinksWithDifficulty() {
        let radii = Self.difficulties.map { TargetPracticeGenerator.params(difficulty: $0).targetRadius }
        #expect(radii == radii.sorted(by: >))
        #expect(radii.first! > radii.last!)
    }

    @Test func tierTable() {
        let expected: [(Tier, radius: Double, clearance: ClosedRange<Double>, amplitude: Double)] = [
            (.one, 0.60, 0.9...1.3, 0),
            (.two, 0.50, 1.2...1.6, 0),
            (.three, 0.42, 1.4...1.9, 0),
            (.four, 0.42, 1.4...1.8, 0.9),
        ]
        for row in expected {
            let p = TargetPracticeGenerator.params(difficulty: row.0.difficulty)
            #expect(p.targetRadius == row.radius)
            #expect(p.barrierClearance == row.clearance)
            #expect(p.targetAmplitude == row.amplitude)
            // Sweeps don't change between tiers.
            #expect(p.aimPeriod == 2.6 && p.powerPeriod == 2.2)
            #expect(p.shots == 3)
        }
    }

    @Test func tierFourTargetMovesUntilHit() {
        var rng = SeededRNG(seed: 3)
        let puzzle = TargetPracticeGenerator.generate(difficulty: 1, rng: &rng)
        var model = TargetPracticeModel(puzzle: puzzle)
        let start = model.targetY
        for _ in 0..<90 { model.step(dt: Self.dt) }  // a quarter cycle
        #expect(abs(model.targetY - start) > 0.5)
    }

    @Test func bruteForceGridFindsAHit() {
        // Independent of the analytic solver: sweep the input space with the real model.
        for seed in 0..<UInt64(8) {
            var rng = SeededRNG(seed: seed)
            let puzzle = TargetPracticeGenerator.generate(difficulty: 1, rng: &rng)
            var hits = 0
            for angle in stride(from: 5.0, through: 80.0, by: 2.5) {
                for power in stride(from: 0.0, through: 1.0, by: 0.025) {
                    var model = TargetPracticeModel(puzzle: puzzle)
                    if Self.shoot(&model, angle: angle, power: power) { hits += 1 }
                }
            }
            #expect(hits > 0, "seed \(seed)")
        }
    }

    @Test func hitWinsAfterSettling() {
        var rng = SeededRNG(seed: 7)
        let puzzle = TargetPracticeGenerator.generate(difficulty: 0.35, rng: &rng)
        var model = TargetPracticeModel(puzzle: puzzle)
        let angles = TargetPracticeGenerator.clearAngles(targetX: puzzle.targetX, targetY: puzzle.targetY, barrier: puzzle.barrier)
        let angle = angles[angles.count / 2]
        let power = TargetPracticeGenerator.exactPower(angleDegrees: angle, targetX: puzzle.targetX, targetY: puzzle.targetY)!
        #expect(Self.shoot(&model, angle: angle, power: power))
        #expect(model.phase == .settling)
        Self.settle(&model)
        #expect(model.outcome == .won)
    }

    @Test func threeMissesLose() {
        var rng = SeededRNG(seed: 3)
        let puzzle = TargetPracticeGenerator.generate(difficulty: 0.35, rng: &rng)
        var model = TargetPracticeModel(puzzle: puzzle)
        for shot in 1...3 {
            #expect(model.phase == .aiming)
            // Lowest, weakest shot lands well short of any target.
            #expect(!Self.shoot(&model, angle: 5, power: 0))
            #expect(model.shotsRemaining == 3 - shot)
            Self.settle(&model)
        }
        #expect(model.outcome == .lost)
        #expect(model.shots.count == 3)
        #expect(model.shots.allSatisfy { !$0.hit && $0.trace.last!.y <= 0 })
    }

    @Test func missThenHitWins() {
        var rng = SeededRNG(seed: 21)
        let puzzle = TargetPracticeGenerator.generate(difficulty: Tier.three.difficulty, rng: &rng)
        var model = TargetPracticeModel(puzzle: puzzle)
        #expect(!Self.shoot(&model, angle: 5, power: 0))
        Self.settle(&model)
        let angles = TargetPracticeGenerator.clearAngles(targetX: puzzle.targetX, targetY: puzzle.targetY, barrier: puzzle.barrier)
        let angle = angles[angles.count / 2]
        let power = TargetPracticeGenerator.exactPower(angleDegrees: angle, targetX: puzzle.targetX, targetY: puzzle.targetY)
        #expect(Self.shoot(&model, angle: angle, power: power!))
        Self.settle(&model)
        #expect(model.outcome == .won)
    }

    @Test func tapLocksAngleThenFires() {
        let puzzle = TargetPracticePuzzle(targetX: 7, targetY: 2.5, targetRadius: 0.5, aimPeriod: 2, powerPeriod: 2)
        var model = TargetPracticeModel(puzzle: puzzle)
        #expect(model.displayAngle == TargetPracticeTuning.minAngle)
        for _ in 0..<60 { model.step(dt: Self.dt) }  // quarter period: halfway up the sweep
        let angle = model.displayAngle
        #expect(abs(angle - 42.5) < 0.5)
        model.tap()
        #expect(model.phase == .powering)
        #expect(model.lockedAngle == angle)
        for _ in 0..<60 { model.step(dt: Self.dt) }
        #expect(model.displayAngle == angle)
        #expect(abs(model.displayPower - 0.5) < 0.01)
        model.tap()
        #expect(model.phase == .flying)
        #expect(model.shotsRemaining == 2)
        #expect(model.current?.arc.angleDegrees == angle)
        model.tap()  // ignored in flight
        #expect(model.phase == .flying)
    }

    @Test func triangleWave() {
        #expect(TargetPracticeModel.triangle(0, period: 2) == 0)
        #expect(TargetPracticeModel.triangle(1, period: 2) == 1)
        #expect(TargetPracticeModel.triangle(0.5, period: 2) == 0.5)
        #expect(abs(TargetPracticeModel.triangle(3.5, period: 2) - 0.5) < 1e-9)
    }

    @Test func segmentCircleTest() {
        let c = TargetPracticePoint(x: 0, y: 0)
        #expect(TargetPracticeModel.segment(.init(x: -1, y: 0.2), .init(x: 1, y: 0.2), passesWithin: 0.3, of: c))
        #expect(!TargetPracticeModel.segment(.init(x: -1, y: 0.4), .init(x: 1, y: 0.4), passesWithin: 0.3, of: c))
        #expect(!TargetPracticeModel.segment(.init(x: 1, y: 0), .init(x: 2, y: 0), passesWithin: 0.3, of: c))
    }
}
