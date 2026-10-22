import Foundation
import Testing
@testable import LoopingGame

struct TargetPracticeTests {
    nonisolated static let difficulties: [Double] = [0.2, 0.36, 0.52, 0.68, 0.84, 1]  // one per tier
    static let seedCount: UInt64 = 500
    static let dt = 1.0 / 120

    /// Fire one shot with the given settings and run until it resolves.
    static func shoot(_ model: inout TargetPracticeModel, angle: Double, power: Double) -> Bool {
        let before = model.shots.count
        model.fire(angleDegrees: angle, power: power)
        var steps = 0
        while model.shots.count == before && model.outcome == .playing && steps < 10_000 {
            model.step(dt: dt)
            steps += 1
        }
        return model.shots.last?.hit == true
    }

    static func settle(_ model: inout TargetPracticeModel) {
        var steps = 0
        while model.phase == .settling && model.outcome == .playing && steps < 10_000 {
            model.step(dt: dt)
            steps += 1
        }
    }

    @Test(arguments: difficulties)
    func generatorInvariants(difficulty: Double) {
        let tune = TargetPracticeTuning.self
        let p = TargetPracticeGenerator.params(difficulty: difficulty)
        for seed in 0..<Self.seedCount {
            var rng = SeededRNG(seed: seed)
            let puzzle = TargetPracticeGenerator.generate(difficulty: difficulty, rng: &rng)
            #expect(puzzle.targetHalfHeight == p.targetHalfHeight)
            #expect(puzzle.stripHalfHeight == p.stripHalfHeight)
            #expect(puzzle.stripHalfHeight < puzzle.targetHalfHeight / 3, "the strip is a narrow part of the board")
            #expect(puzzle.shots == p.shots)
            #expect(p.targetX.contains(puzzle.targetX) && p.targetY.contains(puzzle.targetY))
            #expect(puzzle.targetX - tune.targetHalfWidth > 4.5)
            #expect(puzzle.targetX + tune.targetHalfWidth < tune.fieldWidth)
            #expect(puzzle.targetY - puzzle.targetAmplitude - puzzle.targetHalfHeight > 0.3)
            #expect(puzzle.targetY + puzzle.targetAmplitude + puzzle.targetHalfHeight < tune.fieldHeight)
            #expect(TargetPracticeGenerator.feasibleAngleSpan(targetX: puzzle.targetX, targetY: puzzle.targetY) >= p.minAngleSpan)
            let barrier = try! #require(puzzle.barrier)
            #expect(barrier.x > tune.bowX + 1 && barrier.x + barrier.width < puzzle.targetX - tune.targetHalfWidth - 0.5)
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
        let rows = Self.difficulties.map { TargetPracticeGenerator.params(difficulty: $0) }
        let heights = rows.map(\.targetHalfHeight)
        #expect(heights == heights.sorted(by: >=))
        #expect(heights.first! > heights.last!)
        let strips = rows.map(\.stripHalfHeight)
        #expect(strips == strips.sorted(by: >))
    }

    @Test func tierTable() {
        let expected: [(Tier, height: Double, strip: Double, clearance: ClosedRange<Double>, amplitude: Double)] = [
            (.one, 0.60, 0.12, 0.9...1.3, 0),
            (.two, 0.50, 0.11, 1.2...1.6, 0),
            (.three, 0.42, 0.10, 1.4...1.9, 0),
            (.four, 0.42, 0.09, 1.4...1.8, 0.9),
            (.five, 0.38, 0.085, 1.4...1.9, 1.0),
            (.six, 0.34, 0.08, 1.5...1.9, 1.0),
        ]
        for row in expected {
            let p = TargetPracticeGenerator.params(difficulty: row.0.difficulty)
            #expect(p.targetHalfHeight == row.height)
            #expect(p.stripHalfHeight == row.strip)
            #expect(p.barrierClearance == row.clearance)
            #expect(p.targetAmplitude == row.amplitude)
            // Sweeps don't change between tiers.
            #expect(p.aimPeriod == 2.6 && p.powerPeriod == 2.2)
            #expect(p.shots == 3)
        }
    }

    @Test func topTierTargetMoves() {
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
        let puzzle = TargetPracticePuzzle(targetX: 7, targetY: 2.5, targetHalfHeight: 0.5, stripHalfHeight: 0.1, aimPeriod: 2, powerPeriod: 2)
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

    @Test func segmentRectTest() {
        func entry(_ a: TargetPracticePoint, _ b: TargetPracticePoint) -> TargetPracticePoint? {
            TargetPracticeModel.segment(a, b, entersRectFromX: 0, toX: 0.4, fromY: -1, toY: 1)
        }
        // Through the left face: enters at x = 0, at the height the line has there.
        let hit = entry(.init(x: -1, y: 0.5), .init(x: 1, y: 0.1))
        #expect(abs(hit!.x) < 1e-9 && abs(hit!.y - 0.3) < 1e-9)
        // Down through the top.
        let top = entry(.init(x: 0.2, y: 2), .init(x: 0.2, y: 0))
        #expect(abs(top!.y - 1) < 1e-9)
        #expect(entry(.init(x: -1, y: 1.5), .init(x: 1, y: 1.5)) == nil, "passes over")
        #expect(entry(.init(x: -1, y: 0), .init(x: -0.1, y: 0)) == nil, "stops short")
        let inside = entry(.init(x: 0.1, y: 0), .init(x: 0.3, y: 0))
        #expect(inside == TargetPracticePoint(x: 0.1, y: 0))
    }

    /// A still target with no barrier, and the power whose arc crosses the board's front face at `height`.
    private static func stillTarget() -> TargetPracticePuzzle {
        TargetPracticePuzzle(targetX: 7, targetY: 2.5, targetHalfHeight: 0.5, stripHalfHeight: 0.1, aimPeriod: 2.6, powerPeriod: 2.2)
    }

    private static func power(toHit height: Double, angle: Double, on puzzle: TargetPracticePuzzle) -> Double? {
        let face = puzzle.targetX - TargetPracticeTuning.targetHalfWidth - TargetPracticeTuning.hitForgiveness
        return TargetPracticeGenerator.exactPower(angleDegrees: angle, targetX: face, targetY: height)
    }

    /// The lowest whole-degree angle from which every height can be reached with power in 0...1.
    private static func angle(reaching heights: [Double], on puzzle: TargetPracticePuzzle) -> Double? {
        stride(from: 20.0, through: 70, by: 1).first { angle in
            heights.allSatisfy { power(toHit: $0, angle: angle, on: puzzle) != nil }
        }
    }

    @Test func hittingTheStripIsABullseye() throws {
        let puzzle = Self.stillTarget()
        var model = TargetPracticeModel(puzzle: puzzle)
        let angle = try #require(Self.angle(reaching: [puzzle.targetY], on: puzzle))
        let power = try #require(Self.power(toHit: puzzle.targetY, angle: angle, on: puzzle))
        #expect(Self.shoot(&model, angle: angle, power: power))
        #expect(model.shots.last?.bullseye == true)
        #expect(model.bonusEarned)
        Self.settle(&model)
        #expect(model.outcome == .won)
    }

    @Test func hittingTheBoardOffTheStripWinsWithoutABonus() throws {
        let puzzle = Self.stillTarget()
        let heights = [puzzle.targetY + 0.35, puzzle.targetY - 0.35, puzzle.targetY + 0.75]
        let angle = try #require(Self.angle(reaching: heights, on: puzzle))
        for height in heights.prefix(2) {
            var model = TargetPracticeModel(puzzle: puzzle)
            let power = try #require(Self.power(toHit: height, angle: angle, on: puzzle))
            #expect(Self.shoot(&model, angle: angle, power: power))
            #expect(model.shots.last?.bullseye == false)
            #expect(!model.bonusEarned)
            Self.settle(&model)
            #expect(model.outcome == .won)
        }
        // Just over the top of the board misses.
        var over = TargetPracticeModel(puzzle: puzzle)
        let overPower = try #require(Self.power(toHit: puzzle.targetY + 0.75, angle: angle, on: puzzle))
        #expect(!Self.shoot(&over, angle: angle, power: overPower))
    }

    // MARK: - Scored

    @Test func qualityAveragesShotsAndAccuracy() {
        func q(_ arrow: Int, _ offset: Double) -> Double {
            TargetPracticeModel.quality(arrow: arrow, of: 3, offset: offset, halfHeight: 0.5)
        }
        #expect(q(0, 0) == 1)
        #expect(abs(q(1, 0) - (1 + 2.0 / 3) / 2) < 1e-12)
        #expect(abs(q(2, 0) - (1 + 1.0 / 3) / 2) < 1e-12)
        #expect(q(0, 0.25) == 0.75)
        #expect(q(0, -0.25) == 0.75)
        #expect(q(0, 0.5) == 0.5, "the edge of the board is no accuracy")
        #expect(q(0, 0.55) == 0.5, "the hit forgiveness past the edge counts as the edge")
        #expect(abs(q(2, 0.5) - 1.0 / 6) < 1e-12)
    }

    @Test func modelQualityUsesTheHittingArrow() throws {
        let puzzle = Self.stillTarget()
        let heights = [puzzle.targetY, puzzle.targetY + 0.25]
        let angle = try #require(Self.angle(reaching: heights, on: puzzle))
        // A first-arrow hit dead centre: near full marks.
        var centre = TargetPracticeModel(puzzle: puzzle)
        #expect(centre.quality == 0)
        #expect(Self.shoot(&centre, angle: angle, power: try #require(Self.power(toHit: heights[0], angle: angle, on: puzzle))))
        let offset = try #require(centre.shots.last?.offset)
        #expect(abs(offset) < 0.05)
        #expect(centre.quality > 0.95)
        // A miss, then a hit halfway up: the second arrow's factor and about half accuracy.
        var second = TargetPracticeModel(puzzle: puzzle)
        #expect(!Self.shoot(&second, angle: 5, power: 0))
        Self.settle(&second)
        #expect(Self.shoot(&second, angle: angle, power: try #require(Self.power(toHit: heights[1], angle: angle, on: puzzle))))
        let secondOffset = try #require(second.shots.last?.offset)
        #expect(abs(secondOffset - 0.25) < 0.05)
        #expect(abs(second.quality - TargetPracticeModel.quality(arrow: 1, of: 3, offset: secondOffset, halfHeight: 0.5)) < 1e-12)
        #expect(second.quality < centre.quality)
        // Three misses: nothing.
        var misses = TargetPracticeModel(puzzle: puzzle)
        for _ in 0..<3 {
            _ = Self.shoot(&misses, angle: 5, power: 0)
            Self.settle(&misses)
        }
        #expect(misses.outcome == .lost && misses.quality == 0)
    }

    @Test(arguments: difficulties)
    func everyTierHasAReachableBullseye(difficulty: Double) {
        // Sweep the real model: some aim and power on the meters hits the strip.
        for seed in 0..<UInt64(4) {
            var rng = SeededRNG(seed: seed)
            let puzzle = TargetPracticeGenerator.generate(difficulty: difficulty, rng: &rng)
            var found = false
            search: for angle in stride(from: 5.0, through: 80.0, by: 1.5) {
                for power in stride(from: 0.0, through: 1.0, by: 0.004) {
                    var model = TargetPracticeModel(puzzle: puzzle)
                    if Self.shoot(&model, angle: angle, power: power), model.bonusEarned {
                        found = true
                        break search
                    }
                }
            }
            #expect(found, "seed \(seed) d \(difficulty)")
        }
    }

    // MARK: - Rules without bonuses

    @Test func noBullseyeWithoutBonuses() throws {
        for seed in 0..<UInt64(50) {
            var a = SeededRNG(seed: seed), b = SeededRNG(seed: seed)
            let plain = TargetPracticeGenerator.generate(difficulty: 0.52, rng: &a, bonuses: false)
            var normal = TargetPracticeGenerator.generate(difficulty: 0.52, rng: &b)
            #expect(!plain.bullseye && normal.bullseye)
            normal.bullseye = false
            #expect(plain == normal, "same layout")
        }
        // Hitting the middle of the board wins, with no bonus.
        var puzzle = Self.stillTarget()
        puzzle.bullseye = false
        var model = TargetPracticeModel(puzzle: puzzle)
        let angle = try #require(Self.angle(reaching: [puzzle.targetY], on: puzzle))
        let power = try #require(Self.power(toHit: puzzle.targetY, angle: angle, on: puzzle))
        #expect(Self.shoot(&model, angle: angle, power: power))
        #expect(model.shots.last?.bullseye == false)
        #expect(!model.bonusEarned)
        Self.settle(&model)
        #expect(model.outcome == .won)
    }

    // MARK: - Infinite

    /// Waits for the moment that lands an arrow on the (possibly moving) target's centre, then fires.
    static func hitCentre(_ model: inout TargetPracticeModel) -> Bool {
        let puzzle = model.puzzle
        let angles = TargetPracticeGenerator.clearAngles(targetX: puzzle.targetX, targetY: puzzle.targetY, barrier: puzzle.barrier)
        guard !angles.isEmpty else { return false }
        let angle = angles[angles.count / 2]
        guard let power = TargetPracticeGenerator.exactPower(angleDegrees: angle, targetX: puzzle.targetX, targetY: puzzle.targetY)
        else { return false }
        if puzzle.targetAmplitude > 0 {
            // The target passes its centre every half period; fire so the arrow arrives then.
            let speed = TargetPracticeTuning.speed(forPower: power)
            let flight = (puzzle.targetX - TargetPracticeTuning.bowX) / (speed * cos(angle * .pi / 180))
            let half = puzzle.targetPeriod / 2
            var steps = 0
            while steps < 10_000 {
                let arrival = (model.targetTime + flight).truncatingRemainder(dividingBy: half)
                if arrival < dt || half - arrival < dt / 2 { break }
                model.step(dt: dt)
                steps += 1
            }
        }
        return shoot(&model, angle: angle, power: power)
    }

    @Test func endlessHitBuildsANewSetupAndScores() {
        for seed in 0..<UInt64(20) {
            var model = TargetPracticeModel(endlessSeed: seed)
            #expect(model.isEndless && model.puzzle.shots == 1 && !model.puzzle.bullseye)
            for hit in 1...12 {
                let before = model.puzzle
                #expect(Self.hitCentre(&model), "seed \(seed) hit \(hit)")
                #expect(model.hits == hit)
                Self.settle(&model)
                #expect(model.outcome == .playing, "never wins")
                #expect(model.setup == hit)
                #expect(model.phase == .aiming && model.shots.isEmpty && model.shotsRemaining == 1)
                #expect(model.puzzle != before, "a fresh setup")
                // The new setup is the ramp's tier for the play time so far.
                let tier = InfiniteRamp.tier(at: model.time)
                let p = TargetPracticeGenerator.params(for: tier)
                #expect(model.puzzle.targetHalfHeight == p.targetHalfHeight && model.puzzle.targetAmplitude == p.targetAmplitude)
            }
        }
    }

    @Test func endlessMissEndsTheRun() {
        var model = TargetPracticeModel(endlessSeed: 4)
        #expect(Self.hitCentre(&model))
        Self.settle(&model)
        #expect(!Self.shoot(&model, angle: 5, power: 0))
        Self.settle(&model)
        #expect(model.outcome == .lost)
        #expect(model.hits == 1)
    }

    @Test func endlessSetupsFollowTheRamp() {
        // Setups are rebuilt from the seed and index alone, at the tier asked for.
        let first = TargetPracticeModel(endlessSeed: 11).puzzle
        #expect(first == TargetPracticeGenerator.endlessSetup(seed: 11, index: 0, tier: .three, bonuses: false))
        #expect(first.targetHalfHeight == TargetPracticeGenerator.params(for: .three).targetHalfHeight)
        // Taking a while builds a tier 6 setup next.
        var model = TargetPracticeModel(endlessSeed: 11)
        for _ in 0..<Int(31 / Self.dt) { model.step(dt: Self.dt) }
        #expect(Self.hitCentre(&model))
        Self.settle(&model)
        #expect(model.puzzle == TargetPracticeGenerator.endlessSetup(seed: 11, index: 1, tier: .six, bonuses: false))
        #expect(model.puzzle.targetAmplitude == TargetPracticeGenerator.params(for: .six).targetAmplitude)
    }
}
