import Testing
@testable import LoopingGame

struct GridMathTests {
    static let difficulties: [Double] = Tier.allCases.map(\.difficulty)

    /// Every non-empty subset's bit mask and sum.
    private func subsetSums(_ values: [Int]) -> [(mask: Int, sum: Int)] {
        (1..<(1 << values.count)).map { mask in
            (mask, values.indices.reduce(0) { mask & (1 << $1) != 0 ? $0 + values[$1] : $0 })
        }
    }

    @Test func generatorInvariantsHoldOverManySeeds() {
        for difficulty in Self.difficulties {
            let params = GridMathGenerator.parameters(difficulty: difficulty)
            for seed in 0..<200 as Range<UInt64> {
                var rng = SeededRNG(seed: seed)
                let puzzle = GridMathGenerator.generate(difficulty: difficulty, rng: &rng)
                #expect(puzzle.size == params.gridSize)
                #expect(puzzle.values.count == params.gridSize * params.gridSize)
                #expect(params.targetRange.contains(puzzle.target))
                // Positives only: no cell is ever zero or negative.
                #expect(puzzle.values.allSatisfy { $0 > 0 }, "seed \(seed) difficulty \(difficulty)")
                // Cells are in the tier's range, apart from the near misses just under the target.
                let nearMisses = puzzle.values.filter { !params.values.contains($0) }
                #expect(nearMisses.count <= params.nearMisses)
                #expect(nearMisses.allSatisfy { $0 < puzzle.target && $0 > puzzle.target - params.values.lowerBound })
                #expect(params.solutionSizes.contains(puzzle.solution.count))
                #expect(puzzle.solution.reduce(0) { $0 + puzzle.values[$1] } == puzzle.target)
                // No single tap wins.
                #expect(!puzzle.values.contains(puzzle.target))
                // At least one subset (the built one) works, and the model's check agrees.
                #expect(puzzle.canComplete([]))
                #expect(puzzle.canComplete(puzzle.solution))
                for cell in puzzle.solution { #expect(puzzle.canComplete([cell])) }
            }
        }
    }

    @Test func nearMissesAreNeverPartOfAnAnswer() {
        var seen = 0
        for seed in 0..<100 as Range<UInt64> {
            var rng = SeededRNG(seed: seed)
            let difficulty = Tier.six.difficulty
            let params = GridMathGenerator.parameters(difficulty: difficulty)
            let puzzle = GridMathGenerator.generate(difficulty: difficulty, rng: &rng)
            for cell in puzzle.values.indices where !params.values.contains(puzzle.values[cell]) {
                seen += 1
                #expect(!puzzle.canComplete([cell]))
            }
        }
        #expect(seen >= 250)  // three per round at tier 6
    }

    @Test func generatorIsDeterministic() {
        var a = SeededRNG(seed: 42), b = SeededRNG(seed: 42)
        #expect(GridMathGenerator.generate(difficulty: 0.35, rng: &a) == GridMathGenerator.generate(difficulty: 0.35, rng: &b))
    }

    @Test func tierTableMatchesSpec() {
        let tiers = Tier.allCases.map { GridMathGenerator.parameters(difficulty: $0.difficulty) }
        #expect(tiers.map(\.gridSize) == [3, 3, 3, 4, 4, 4])
        #expect(tiers.map(\.values) == [1...9, 2...12, 3...15, 3...18, 4...22, 5...25])
        #expect(tiers.map(\.solutionSizes) == [3...3, 3...3, 3...4, 3...4, 3...5, 4...5])
        #expect(tiers.map(\.targetRange) == [10...20, 15...28, 20...36, 24...44, 30...52, 36...60])
        #expect(tiers.map(\.nearMisses) == [0, 1, 1, 2, 2, 3])
        for params in tiers {
            #expect(params.values.lowerBound > 0)
            // Constructible for the fallback.
            #expect(params.solutionSizes.contains { k in
                k * params.values.lowerBound <= params.targetRange.upperBound
                    && k * params.values.upperBound >= params.targetRange.lowerBound
            })
        }
        // Steadily harder: bigger numbers and targets, never fewer near misses.
        for (lower, upper) in zip(tiers, tiers.dropFirst()) {
            #expect(upper.values.upperBound > lower.values.upperBound)
            #expect(upper.targetRange.lowerBound > lower.targetRange.lowerBound)
            #expect(upper.nearMisses >= lower.nearMisses)
        }
    }

    @Test func selectingTheSolutionWins() {
        for difficulty in Self.difficulties {
            var rng = SeededRNG(seed: 7)
            let puzzle = GridMathGenerator.generate(difficulty: difficulty, rng: &rng)
            var model = GridMathModel(puzzle: puzzle)
            // Every prefix of an answer is still completable, so it never loses on the way.
            for cell in puzzle.solution.sorted() {
                #expect(model.outcome == .playing)
                model.toggle(cell)
            }
            #expect(model.outcome == .won)
        }
    }

    @Test func anyMatchingSubsetWins() {
        let puzzle = GridMathPuzzle(values: [3, 4, 2, 5, 1, 6, 9, 2, 8], target: 7, solution: [0, 1])
        var model = GridMathModel(puzzle: puzzle)
        model.toggle(3)  // 5
        model.toggle(7)  // +2 = 7, a different subset from the generator's
        #expect(model.outcome == .won)
    }

    @Test func togglingDeselects() {
        let puzzle = GridMathPuzzle(values: [3, 4, 2, 5, 1, 6, 9, 2, 8], target: 12, solution: [6, 0])
        var model = GridMathModel(puzzle: puzzle)
        model.toggle(8)  // 8
        model.toggle(4)  // 9: still fine, 9 + 3 = 12
        #expect(model.outcome == .playing)
        model.toggle(4)  // back to 8
        #expect(model.selected == [8])
        model.toggle(1)  // 8 + 4 = 12
        #expect(model.outcome == .won)
        // Input after the win is ignored.
        model.toggle(0)
        #expect(model.selected == [8, 1])
    }

    /// 9 needs 1 more and there's no 1; 6 needs 4, which 4 makes.
    private let tight = GridMathPuzzle(values: [9, 6, 4, 2, 3, 7, 8, 5, 11], target: 10, solution: [1, 2])

    @Test func aSelectionThatStillFitsAnAnswerKeepsPlaying() {
        var model = GridMathModel(puzzle: tight)
        model.toggle(1)  // 6: 6 + 4 = 10
        #expect(model.outcome == .playing)
        #expect(tight.canComplete([1]))
        model.toggle(2)  // 6 + 4
        #expect(model.outcome == .won)
    }

    @Test func aTapThatCantBePartOfAnyAnswerLosesAtOnce() {
        var model = GridMathModel(puzzle: tight)
        model.toggle(0)  // 9: nothing left adds exactly 1
        #expect(!tight.canComplete([0]))
        #expect(model.outcome == .lost)
        #expect(model.wrongCell == 0)
        // Locked after the loss.
        model.toggle(1)
        #expect(model.selected == [0])
        #expect(model.outcome == .lost)
    }

    @Test func goingPastTheTargetLosesAtOnce() {
        var model = GridMathModel(puzzle: tight)
        model.toggle(4)  // 3: 3 + 7 = 10
        #expect(model.outcome == .playing)
        model.toggle(6)  // 3 + 8 = 11: past the target, and nothing comes back down
        #expect(model.outcome == .lost)
        #expect(model.wrongCell == 6)
        #expect(!tight.canComplete([8]))  // 11 alone is already too much
    }

    @Test func canCompleteMatchesBruteForce() {
        for difficulty in Self.difficulties.prefix(3) {
            for seed in 0..<30 as Range<UInt64> {
                var rng = SeededRNG(seed: seed)
                let puzzle = GridMathGenerator.generate(difficulty: difficulty, rng: &rng)
                let answers = subsetSums(puzzle.values).filter { $0.sum == puzzle.target }.map(\.mask)
                #expect(!answers.isEmpty)
                for mask in 1..<(1 << puzzle.cellCount) where mask.nonzeroBitCount <= 3 {
                    let selection = Set((0..<puzzle.cellCount).filter { mask & (1 << $0) != 0 })
                    let expected = answers.contains { $0 & mask == mask }
                    #expect(puzzle.canComplete(selection) == expected)
                }
            }
        }
    }

    @Test func emptySelectionNeverWins() {
        let puzzle = GridMathPuzzle(values: [3, 1, 1, 1, 1, 1, 1, 1, 1], target: 4, solution: [0, 1])
        var model = GridMathModel(puzzle: puzzle)
        model.toggle(0)
        model.toggle(0)
        #expect(model.outcome == .playing)
        #expect(model.selected.isEmpty)
    }
}
