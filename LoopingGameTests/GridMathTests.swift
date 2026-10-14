import Testing
@testable import LoopingGame

struct GridMathTests {
    static let difficulties: [Double] = [0, 0.35, 0.7, 1]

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
                #expect(puzzle.values.count == 9)
                #expect(puzzle.target != 0)
                #expect(puzzle.values.allSatisfy { $0 != 0 && abs($0) <= params.maxMagnitude })
                #expect((2...params.maxSolutionSize).contains(puzzle.solution.count))
                #expect(puzzle.solution.reduce(0) { $0 + puzzle.values[$1] } == puzzle.target)
                // No single tap wins.
                #expect(!puzzle.values.contains(puzzle.target))
                // At least one subset (the built one) works.
                #expect(subsetSums(puzzle.values).contains { $0.sum == puzzle.target })
            }
        }
    }

    @Test func generatorIsDeterministic() {
        var a = SeededRNG(seed: 42), b = SeededRNG(seed: 42)
        #expect(GridMathGenerator.generate(difficulty: 0.35, rng: &a) == GridMathGenerator.generate(difficulty: 0.35, rng: &b))
    }

    @Test func difficultyWidensValues() {
        let easy = GridMathGenerator.parameters(difficulty: 0)
        let hard = GridMathGenerator.parameters(difficulty: 1)
        #expect(easy.maxMagnitude < hard.maxMagnitude)
        #expect(easy.maxSolutionSize < hard.maxSolutionSize)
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
