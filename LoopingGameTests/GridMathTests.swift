import Testing
@testable import LoopingGame

struct GridMathTests {
    static let difficulties: [Double] = Tier.allCases.map(\.difficulty)

    private func subsetSums(_ values: [Int]) -> [(mask: Int, sum: Int)] {
        (1..<(1 << values.count)).map { mask in
            (mask, values.indices.reduce(0) { mask & (1 << $1) != 0 ? $0 + values[$1] : $0 })
        }
    }

    @Test func generatorInvariantsHoldOverManySeeds() {
        for difficulty in Self.difficulties {
            let params = GridMathGenerator.parameters(difficulty: difficulty)
            for seed in 0..<600 as Range<UInt64> {
                var rng = SeededRNG(seed: seed)
                let puzzle = GridMathGenerator.generate(difficulty: difficulty, rng: &rng)
                #expect(puzzle.size == params.gridSize)
                #expect(puzzle.values.count == params.gridSize * params.gridSize)
                #expect(puzzle.target > 0)
                #expect(params.targetRange.contains(puzzle.target))
                #expect(puzzle.values.allSatisfy { params.magnitudes.contains(abs($0)) })
                #expect(params.solutionSizes.contains(puzzle.solution.count))
                #expect(puzzle.solution.reduce(0) { $0 + puzzle.values[$1] } == puzzle.target)
                // No single tap wins.
                #expect(!puzzle.values.contains(puzzle.target))
                // At least one subset (the built one) works. (Exhaustive check only on 3×3; 4×4 has 65k subsets.)
                if puzzle.size == 3 {
                    #expect(subsetSums(puzzle.values).contains { $0.sum == puzzle.target })
                }
            }
        }
    }

    @Test func generatorIsDeterministic() {
        var a = SeededRNG(seed: 42), b = SeededRNG(seed: 42)
        #expect(GridMathGenerator.generate(difficulty: 0.35, rng: &a) == GridMathGenerator.generate(difficulty: 0.35, rng: &b))
    }

    @Test func tierTableMatchesSpec() {
        let tiers = Tier.allCases.map { GridMathGenerator.parameters(difficulty: $0.difficulty) }
        #expect(tiers.map(\.gridSize) == [3, 3, 3, 4])
        #expect(tiers.map(\.magnitudes) == [2...9, 3...12, 5...15, 6...18])
        #expect(tiers.map(\.solutionSizes) == [3...3, 3...4, 3...4, 3...5])
        #expect(tiers.map(\.targetRange) == [12...22, 18...30, 25...40, 32...50])
        #expect(tiers.map(\.negativeChance) == [0.3, 0.35, 0.4, 0.4])
    }

    @Test func negativeShareMatchesTheTable() {
        for difficulty in Self.difficulties {
            let params = GridMathGenerator.parameters(difficulty: difficulty)
            var negatives = 0, cells = 0
            for seed in 0..<300 as Range<UInt64> {
                var rng = SeededRNG(seed: seed)
                let puzzle = GridMathGenerator.generate(difficulty: difficulty, rng: &rng)
                negatives += puzzle.values.filter { $0 < 0 }.count
                cells += puzzle.values.count
            }
            let share = Double(negatives) / Double(cells)
            #expect(abs(share - params.negativeChance) < 0.05, "difficulty \(difficulty): \(share)")
        }
    }

    @Test func selectingTheSolutionWins() {
        var rng = SeededRNG(seed: 7)
        let puzzle = GridMathGenerator.generate(difficulty: 0.35, rng: &rng)
        var model = GridMathModel(puzzle: puzzle)
        let cells = puzzle.solution.sorted()
        for cell in cells.dropLast() {
            model.toggle(cell)
            // A strict prefix may coincidentally hit the target, which is also a win.
            if model.outcome == .won { return }
        }
        model.toggle(cells.last!)
        #expect(model.outcome == .won)
    }

    @Test func anyMatchingSubsetWins() {
        let puzzle = GridMathPuzzle(values: [3, 4, -2, 5, 1, 6, -1, 2, 8], target: 7, solution: [0, 1])
        var model = GridMathModel(puzzle: puzzle)
        model.toggle(3)  // 5
        model.toggle(7)  // +2 = 7, a different subset from the generator's
        #expect(model.outcome == .won)
    }

    @Test func togglingDeselectsAndNeverLoses() {
        let puzzle = GridMathPuzzle(values: [3, 4, -2, 5, 1, 6, -1, 2, 8], target: 7, solution: [0, 1])
        var model = GridMathModel(puzzle: puzzle)
        model.toggle(8)  // 8
        model.toggle(5)  // 14
        #expect(model.outcome == .playing)
        model.toggle(5)  // back to 8
        #expect(model.selected == [8])
        model.toggle(6)  // 8 - 1 = 7
        #expect(model.outcome == .won)
        // Input after the win is ignored.
        model.toggle(0)
        #expect(model.selected == [8, 6])
    }

    @Test func emptySelectionNeverWins() {
        let puzzle = GridMathPuzzle(values: [3, -3, 1, 1, 1, 1, 1, 1, 1], target: 4, solution: [0, 2])
        var model = GridMathModel(puzzle: puzzle)
        model.toggle(0)
        model.toggle(0)
        #expect(model.outcome == .playing)
        #expect(model.selected.isEmpty)
    }
}
