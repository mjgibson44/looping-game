import Foundation
import Testing
@testable import LoopingGame

struct FlurryTests {
    nonisolated static let difficulties: [Double] = [0.2, 0.36, 0.52, 0.68, 0.84, 1]  // one per tier
    static let dt = 1.0 / 120
    static let seedCount: UInt64 = 300

    private func puzzle(seed: UInt64, difficulty: Double) -> FlurryPuzzle {
        var rng = SeededRNG(seed: seed)
        return FlurryGenerator.generate(difficulty: difficulty, rng: &rng)
    }

    // MARK: - Generator

    @Test func generatorIsDeterministic() {
        for difficulty in Self.difficulties {
            #expect(puzzle(seed: 7, difficulty: difficulty) == puzzle(seed: 7, difficulty: difficulty))
        }
        #expect(puzzle(seed: 7, difficulty: 0.5) != puzzle(seed: 8, difficulty: 0.5))
    }

    @Test func tierTableMatchesSpec() {
        let rows = Tier.allCases.map { FlurryGenerator.parameters(difficulty: $0.difficulty) }
        #expect(rows.map(\.targets) == [4...6, 5...8, 6...9, 7...10, 8...11, 9...12])
        #expect(rows.map(\.distractors) == [3...5, 5...7, 7...10, 9...12, 11...14, 12...16])
        #expect(rows.map(\.lanes) == [3, 4, 4, 5, 5, 6])
        #expect(rows.map(\.mixedDirections) == [false, false, false, true, true, true])
        for row in rows {
            #expect(row.radius.lowerBound >= 0.05)  // about 19pt across the screen's width
            // Two of the largest shapes fit a lane with their gaps.
            #expect(2 * row.radius.upperBound + FlurryPuzzle.minGap <= FlurryPuzzle.laneHeight(lanes: row.lanes) + 1e-9)
            #expect(row.distractorKinds <= FlashCountKind.allCases.count - 2)
        }
    }

    @Test func timedPhasesFitInsideTheReward() {
        // Lead-in, the flurry and the win beat are fixed; only typing the answer is up to the player.
        for tier in Tier.allCases {
            let params = FlurryGenerator.parameters(difficulty: tier.difficulty)
            let longest = params.window + params.crossTime.upperBound
            let fixed = FlurryModel.leadInDuration + longest + FlurryModel.winRevealDuration
            #expect(fixed <= FlurryGame.descriptor.reward - 3 + 0.2, "tier \(tier.rawValue)")
            #expect(FlurryModel.leadInDuration + longest <= FlurryGame.descriptor.reward - 3, "tier \(tier.rawValue)")
            for seed in UInt64(0)..<100 {
                #expect(puzzle(seed: seed, difficulty: tier.difficulty).duration <= longest + 1e-9)
            }
        }
    }

    @Test(arguments: difficulties)
    func generatorInvariants(difficulty: Double) {
        let params = FlurryGenerator.parameters(difficulty: difficulty)
        let laneHeight = FlurryPuzzle.laneHeight(lanes: params.lanes)
        for seed in UInt64(0)..<Self.seedCount {
            let p = puzzle(seed: seed, difficulty: difficulty)
            let distractors = p.items.filter { $0.kind != p.targetKind }
            #expect(params.targets.contains(p.count), "seed \(seed)")
            #expect(params.distractors.contains(distractors.count), "seed \(seed)")
            #expect(p.lanes == params.lanes)

            let distractorKinds = Set(distractors.map(\.kind))
            #expect(!distractorKinds.contains(p.targetKind))
            #expect(distractorKinds.count == params.distractorKinds, "seed \(seed)")
            if !params.allowsLookalikes, let twin = FlurryGenerator.lookalike(of: p.targetKind) {
                #expect(!distractorKinds.contains(twin), "seed \(seed)")
            }

            for item in p.items {
                #expect(params.radius.contains(item.radius))
                #expect(item.spawn >= 0 && item.spawn <= params.window + 1e-9)
                // Inside its own lane band, with half a gap to spare.
                let top = Double(item.lane) * laneHeight
                #expect(item.y - item.radius >= top + FlurryPuzzle.minGap / 2 - 1e-9, "seed \(seed)")
                #expect(item.y + item.radius <= top + laneHeight - FlurryPuzzle.minGap / 2 + 1e-9, "seed \(seed)")
                if item.kind == .circle { #expect(item.rotation == 0) }
                #expect(abs(item.rotation) <= FlurryGenerator.maxRotation + 1e-9)
                if !params.mixedDirections { #expect(item.speed < 0) }
            }

            // A lane's shapes share a speed, and never touch: check at every frame.
            for lane in 0..<p.lanes {
                let shapes = p.items.filter { $0.lane == lane }
                #expect(Set(shapes.map(\.speed)).count <= 1)
                var t = 0.0
                var clear = true
                while t < p.duration {
                    let visible = shapes.filter { $0.isVisible(at: t) }
                    for i in visible.indices {
                        for j in visible.indices where j > i {
                            let a = visible[i], b = visible[j]
                            if abs(a.x(at: t) - b.x(at: t)) < a.radius + b.radius + FlurryPuzzle.minGap - 1e-6 { clear = false }
                        }
                    }
                    t += 0.05
                }
                #expect(clear, "seed \(seed) lane \(lane)")
            }
        }
    }

    @Test func highTiersRunBothWays() {
        var both = 0
        for seed in UInt64(0)..<50 {
            let p = puzzle(seed: seed, difficulty: Tier.four.difficulty)
            if Set(p.items.map { $0.speed > 0 }).count == 2 { both += 1 }
        }
        #expect(both == 50)
    }

    @Test func everyShapeCanBeTheTarget() {
        var kinds = Set<FlashCountKind>()
        for seed in UInt64(0)..<200 { kinds.insert(puzzle(seed: seed, difficulty: 0.2).targetKind) }
        #expect(kinds == Set(FlashCountKind.allCases))
    }

    @Test func shapesCrossTheWholeField() {
        let item = FlurryItem(kind: .star, lane: 0, y: 0.1, radius: 0.05, rotation: 0, spawn: 1, speed: -0.5)
        #expect(!item.isVisible(at: 1))
        #expect(item.x(at: 1) == 1.05)
        #expect(item.isVisible(at: 1.1))
        #expect(abs(item.exitTime - (1 + 1.1 / 0.5)) < 1e-9)
        #expect(abs(item.x(at: item.exitTime) - -0.05) < 1e-9)
        let other = FlurryItem(kind: .star, lane: 0, y: 0.1, radius: 0.05, rotation: 0, spawn: 0, speed: 0.5)
        #expect(other.x(at: 0) == -0.05)
    }

    // MARK: - Model

    private func makeModel(targets: Int, distractors: Int = 0) -> FlurryModel {
        var items: [FlurryItem] = []
        for i in 0..<(targets + distractors) {
            items.append(FlurryItem(kind: i < targets ? .star : .circle, lane: 0, y: 0.1, radius: 0.05,
                                    rotation: 0, spawn: Double(i) * 0.3, speed: -0.5))
        }
        return FlurryModel(puzzle: FlurryPuzzle(items: items, targetKind: .star, lanes: 1))
    }

    @discardableResult
    private func runPhase(_ model: inout FlurryModel) -> Double {
        let start = model.phase
        var elapsed = 0.0
        var steps = 0
        while model.phase == start && steps < 10_000 {
            model.step(dt: Self.dt)
            elapsed += Self.dt
            steps += 1
        }
        return elapsed
    }

    private func enter(_ value: Int, into model: inout FlurryModel) {
        for character in String(value) { model.press(.digit(Int(String(character))!)) }
    }

    @Test func phasesRunLeadInThenFlurryThenInput() {
        var model = makeModel(targets: 6, distractors: 2)
        #expect(model.phase == .leadIn && model.countdownBeat == 0)
        let leadIn = runPhase(&model)
        #expect(abs(leadIn - FlurryModel.leadInDuration) <= Self.dt * 1.5)
        #expect(model.phase == .flurry)
        // Typing does nothing until the shapes have gone.
        model.press(.digit(6))
        #expect(model.entry.isEmpty)
        let flurry = runPhase(&model)
        #expect(abs(flurry - model.puzzle.duration) <= Self.dt * 1.5)
        #expect(model.phase == .input && model.acceptsInput && !model.isTimed)
        model.step(dt: 30)
        #expect(model.phase == .input)
    }

    @Test func rightCountWinsAndWrongDigitLoses() {
        var win = makeModel(targets: 12, distractors: 3)
        runPhase(&win); runPhase(&win)
        win.press(.digit(1))
        #expect(win.outcome == .playing)
        win.press(.digit(2))
        #expect(win.outcome == .won && win.phase == .reveal)
        runPhase(&win)
        #expect(win.isComplete)

        var lose = makeModel(targets: 5, distractors: 3)
        runPhase(&lose); runPhase(&lose)
        enter(8, into: &lose)
        #expect(lose.outcome == .lost)
        let reveal = runPhase(&lose)
        #expect(abs(reveal - FlurryModel.lossRevealDuration) <= Self.dt * 1.5)
        #expect(lose.isComplete)
    }

    @Test func countdownTicksOncePerBeat() {
        var model = makeModel(targets: 4)
        var beats: [Int] = []
        while model.phase == .leadIn {
            model.step(dt: Self.dt)
            if model.countdownBeat != beats.last ?? 0, model.countdownBeat > 0 { beats.append(model.countdownBeat) }
        }
        #expect(beats == Array(1...FlurryModel.countdownBeats))
    }
}
