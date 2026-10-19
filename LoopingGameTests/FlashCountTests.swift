import Foundation
import Testing
@testable import LoopingGame

struct FlashCountTests {
    nonisolated static let difficulties: [Double] = [0.2, 0.36, 0.52, 0.68, 0.84, 1]  // one per tier
    static let dt = 1.0 / 120
    static let seedCount: UInt64 = 400

    private func puzzle(seed: UInt64, difficulty: Double) -> FlashCountPuzzle {
        var rng = SeededRNG(seed: seed)
        return FlashCountGenerator.generate(difficulty: difficulty, rng: &rng)
    }

    private func inBounds(x: Double, y: Double, radius r: Double) -> Bool {
        let m = FlashCountPuzzle.edgeMargin - 1e-9
        return x - r >= m && y - r >= m
            && x + r <= FlashCountPuzzle.width - m && y + r <= FlashCountPuzzle.height - m
    }

    // MARK: - Generator

    @Test func generatorIsDeterministic() {
        for difficulty in Self.difficulties {
            #expect(puzzle(seed: 7, difficulty: difficulty) == puzzle(seed: 7, difficulty: difficulty))
        }
        #expect(puzzle(seed: 7, difficulty: 0.75) != puzzle(seed: 8, difficulty: 0.75))
    }

    @Test func puzzlesVaryAcrossSeeds() {
        var layouts = Set<[Double]>()
        for seed in UInt64(0)..<200 {
            layouts.insert(puzzle(seed: seed, difficulty: 0.35).items.map(\.x))
        }
        #expect(layouts.count > 190)
    }

    @Test func tierTableMatchesSpec() {
        let rows = Tier.allCases.map { FlashCountGenerator.parameters(difficulty: $0.difficulty) }
        #expect(rows.map(\.targets) == [4...8, 6...10, 6...10, 7...11, 7...11, 7...11])
        #expect(rows.map(\.distractors) == [0...0, 0...0, 3...5, 4...6, 5...7, 6...8])
        #expect(rows.map(\.distractorKinds) == [0, 0, 2, 3, 3, 4])
        #expect(rows.map(\.flashDuration) == [1.3, 1.0, 0.9, 0.8, 0.75, 0.7])
        let rules: [FlashCountGenerator.ColorRule] = [
            .mixed, .mixed, .targetColorReserved, .targetColorShared, .targetColorShared, .targetColorShared,
        ]
        #expect(rows.map(\.colorRule) == rules)
        for row in rows {
            #expect(row.radius.lowerBound >= 0.05)  // about 17pt on an iPhone SE
            #expect(row.distractorKinds < FlashCountKind.allCases.count)
            // Every count fits the two-digit pad.
            #expect(row.targets.upperBound <= 99 && row.targets.lowerBound >= 1)
        }
    }

    @Test(arguments: difficulties)
    func generatorInvariants(difficulty: Double) {
        let params = FlashCountGenerator.parameters(difficulty: difficulty)
        for seed in UInt64(0)..<Self.seedCount {
            let p = puzzle(seed: seed, difficulty: difficulty)
            let targets = p.items.filter { $0.kind == p.targetKind }
            let distractors = p.items.filter { $0.kind != p.targetKind }

            #expect(params.targets.contains(p.count), "seed \(seed)")
            #expect(targets.count == p.count)
            #expect(params.distractors.contains(distractors.count), "seed \(seed)")
            #expect(p.hasDistractors == !distractors.isEmpty)
            #expect(p.flashDuration == params.flashDuration)

            // Distractors are only ever other kinds, spread over the tier's number of kinds.
            let distractorKinds = Set(distractors.map(\.kind))
            #expect(!distractorKinds.contains(p.targetKind))
            #expect(distractorKinds.count == min(params.distractorKinds, distractors.count), "seed \(seed)")

            for item in p.items {
                #expect(params.radius.contains(item.radius), "seed \(seed)")
                #expect(inBounds(x: item.x, y: item.y, radius: item.radius), "seed \(seed)")
                #expect((0..<FlashCountPuzzle.colorCount).contains(item.color))
                #expect(abs(item.rotation) <= FlashCountGenerator.maxRotation + 1e-9)
                if item.kind == .circle { #expect(item.rotation == 0) }
            }

            // No two shapes overlap, and there's a visible gap between them.
            var clear = true
            for i in p.items.indices {
                for j in p.items.indices where j > i {
                    let a = p.items[i], b = p.items[j]
                    if hypot(a.x - b.x, a.y - b.y) < a.radius + b.radius + FlashCountPuzzle.minGap - 1e-9 { clear = false }
                }
            }
            #expect(clear, "seed \(seed) difficulty \(difficulty)")

            switch params.colorRule {
            case .mixed:
                #expect(p.targetColor == nil)
            case .targetColorReserved:
                #expect(p.targetColor != nil)
                #expect(targets.allSatisfy { $0.color == p.targetColor })
                #expect(distractors.allSatisfy { $0.color != p.targetColor }, "seed \(seed)")
            case .targetColorShared:
                #expect(p.targetColor != nil)
                #expect(targets.allSatisfy { $0.color == p.targetColor })
            }
        }
    }

    @Test func lowTiersHaveNoDistractorsAndHighTiersDo() {
        for seed in UInt64(0)..<100 {
            #expect(!puzzle(seed: seed, difficulty: Tier.one.difficulty).hasDistractors)
            #expect(!puzzle(seed: seed, difficulty: Tier.two.difficulty).hasDistractors)
            #expect(puzzle(seed: seed, difficulty: Tier.three.difficulty).hasDistractors)
            #expect(puzzle(seed: seed, difficulty: Tier.four.difficulty).hasDistractors)
            #expect(puzzle(seed: seed, difficulty: Tier.six.difficulty).hasDistractors)
        }
    }

    @Test func timedPhasesFitInsideTheReward() {
        // Lead-in, flash and win beat are fixed; only typing the answer is up to the player.
        for tier in Tier.allCases {
            let flash = FlashCountGenerator.parameters(difficulty: tier.difficulty).flashDuration
            let fixed = FlashCountModel.leadInDuration + flash + FlashCountModel.winRevealDuration
            #expect(fixed <= FlashCountGame.descriptor.reward - 3, "tier \(tier.rawValue)")
        }
    }

    @Test func varietyAcrossSeeds() {
        var targetKinds = Set<FlashCountKind>()
        var sawMixedColours = false
        var sharedDistractors = 0, otherDistractors = 0
        for seed in UInt64(0)..<300 {
            let easy = puzzle(seed: seed, difficulty: Tier.one.difficulty)
            targetKinds.insert(easy.targetKind)
            if Set(easy.items.map(\.color)).count > 1 { sawMixedColours = true }

            let hard = puzzle(seed: seed, difficulty: Tier.six.difficulty)
            for item in hard.items where item.kind != hard.targetKind {
                if item.color == hard.targetColor { sharedDistractors += 1 } else { otherDistractors += 1 }
            }
        }
        #expect(targetKinds == Set(FlashCountKind.allCases))
        #expect(sawMixedColours)
        // Top tier: colour is no help, so distractors often wear the targets' colour.
        let total = Double(sharedDistractors + otherDistractors)
        #expect(Double(sharedDistractors) > total * 0.35)
        #expect(Double(otherDistractors) > total * 0.35)
    }

    @Test(arguments: difficulties)
    func gridFallbackFitsTheLargestRound(difficulty: Double) {
        let params = FlashCountGenerator.parameters(difficulty: difficulty)
        let count = params.targets.upperBound + params.distractors.upperBound
        var rng = SeededRNG(seed: 1)
        let spots = FlashCountGenerator.gridLayout(count: count, radius: params.radius.lowerBound, rng: &rng)
        #expect(spots.count == count)
        for spot in spots {
            #expect(inBounds(x: spot.x, y: spot.y, radius: spot.radius))
        }
        for i in spots.indices {
            for j in spots.indices where j > i {
                #expect(FlashCountGenerator.isClear(spots[i], spots[j]))
            }
        }
    }

    // MARK: - Model

    /// `targets` stars and `distractors` circles in a tidy row layout.
    private func makeModel(targets: Int, distractors: Int = 0, flash: Double = 1.0) -> FlashCountModel {
        var items: [FlashCountItem] = []
        for i in 0..<(targets + distractors) {
            items.append(FlashCountItem(
                kind: i < targets ? .star : .circle, color: 0,
                x: 0.08 + Double(i % 8) * 0.12, y: 0.1 + Double(i / 8) * 0.2,
                radius: 0.04, rotation: 0
            ))
        }
        let puzzle = FlashCountPuzzle(items: items, targetKind: .star, targetColor: nil, flashDuration: flash)
        return FlashCountModel(puzzle: puzzle)
    }

    /// Steps until the phase changes; returns the time that took.
    @discardableResult
    private func runPhase(_ model: inout FlashCountModel) -> Double {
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

    private func enter(_ value: Int, into model: inout FlashCountModel) {
        for character in String(value) {
            model.press(.digit(Int(String(character))!))
        }
    }

    @Test func phasesRunLeadInThenFlashThenInput() {
        var model = makeModel(targets: 6, flash: 0.9)
        #expect(model.phase == .leadIn)
        #expect(model.isTimed)
        #expect(!model.hasStarted)
        #expect(model.countdownBeat == 0)

        let leadIn = runPhase(&model)
        #expect(abs(leadIn - FlashCountModel.leadInDuration) <= Self.dt * 1.5)
        #expect(model.phase == .showing)

        let flash = runPhase(&model)
        #expect(abs(flash - 0.9) <= Self.dt * 1.5)
        #expect(model.phase == .input)
        #expect(!model.isTimed)
        #expect(model.acceptsInput)

        // Input waits for the player however long it takes.
        model.step(dt: 30)
        #expect(model.phase == .input)
    }

    @Test func countdownTicksOncePerBeat() {
        var model = makeModel(targets: 5)
        var beats: [Int] = []
        while model.phase == .leadIn {
            model.step(dt: Self.dt)
            if model.countdownBeat != (beats.last ?? 0) { beats.append(model.countdownBeat) }
        }
        // The last change is back to 0 when the lead-in ends.
        #expect(beats == Array(1...FlashCountModel.countdownBeats) + [0])
    }

    @Test func aLongFrameCarriesThroughPhases() {
        var model = makeModel(targets: 5, flash: 1.0)
        model.step(dt: FlashCountModel.leadInDuration + 0.25)
        #expect(model.phase == .showing)
        #expect(abs(model.phaseTime - 0.25) < 1e-9)
        model.step(dt: 5)
        #expect(model.phase == .input)
    }

    @Test func zeroOrNegativeStepsDoNothing() {
        var model = makeModel(targets: 5)
        model.step(dt: 0)
        model.step(dt: -1)
        #expect(model.phase == .leadIn)
        #expect(!model.hasStarted)
    }

    @Test func inputIsIgnoredBeforeTheInputPhase() {
        var model = makeModel(targets: 7)
        model.press(.digit(7))
        #expect(model.entry.isEmpty)
        #expect(model.outcome == .playing)

        runPhase(&model)
        #expect(model.phase == .showing)
        model.press(.digit(7))
        #expect(model.entry.isEmpty)
        #expect(model.outcome == .playing)

        runPhase(&model)
        model.press(.digit(7))
        #expect(model.entry == [.digit(7)])
    }

    @Test func correctAnswerWinsOnTheLastDigit() {
        var model = makeModel(targets: 12, distractors: 4)
        #expect(model.puzzle.count == 12)
        runPhase(&model)
        runPhase(&model)
        model.press(.digit(1))
        #expect(model.outcome == .playing)  // a right first digit waits for the next
        #expect(model.acceptsInput)
        model.press(.digit(2))
        #expect(model.outcome == .won)
        #expect(model.phase == .reveal)
        #expect(!model.isComplete)

        let reveal = runPhase(&model)
        #expect(abs(reveal - FlashCountModel.winRevealDuration) <= Self.dt * 1.5)
        #expect(model.isComplete)
        #expect(model.outcome == .won)
    }

    @Test func aWrongFirstDigitLosesAfterShowingTheAnswer() {
        var model = makeModel(targets: 9, distractors: 3)
        runPhase(&model)
        runPhase(&model)
        model.press(.digit(1))  // counted the circles too: 12
        #expect(model.outcome == .lost)
        #expect(model.phase == .reveal)
        #expect(model.isTimed)
        #expect(!model.acceptsInput)

        let reveal = runPhase(&model)
        #expect(abs(reveal - FlashCountModel.lossRevealDuration) <= Self.dt * 1.5)
        #expect(model.isComplete)
        #expect(!model.isTimed)

        // Locked after the result.
        model.press(.digit(9))
        #expect(model.entry == [.digit(1)])
        #expect(model.outcome == .lost)
    }

    @Test func aWrongSecondDigitLoses() {
        var model = makeModel(targets: 12)
        runPhase(&model)
        runPhase(&model)
        model.press(.digit(1))
        model.press(.digit(3))
        #expect(model.outcome == .lost)
    }

    @Test func shapeKeysAreIgnored() {
        var model = makeModel(targets: 8)
        runPhase(&model)
        runPhase(&model)
        model.press(.symbol(.circle))
        #expect(model.entry.isEmpty)
        #expect(model.outcome == .playing)
        model.press(.digit(8))
        #expect(model.outcome == .won)
    }

    @Test(arguments: difficulties)
    func generatedRoundsAreWinnable(difficulty: Double) {
        for seed in UInt64(0)..<20 {
            var model = FlashCountModel(puzzle: puzzle(seed: seed, difficulty: difficulty))
            runPhase(&model)
            runPhase(&model)
            #expect(model.phase == .input)
            enter(model.puzzle.count, into: &model)
            #expect(model.outcome == .won, "seed \(seed)")
        }
    }
}
