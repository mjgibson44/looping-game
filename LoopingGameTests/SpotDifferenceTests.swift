import Testing
@testable import LoopingGame

struct SpotDifferenceTests {
    private func puzzles(_ difficulty: Double, count: Int = 600) -> [SpotDifferencePuzzle] {
        (0..<count).map { seed in
            var rng = SeededRNG(seed: UInt64(seed) &* 7919 &+ 13)
            return SpotDifferenceGenerator.make(difficulty: difficulty, rng: &rng)
        }
    }

    @Test(arguments: [0.0, 0.35, 0.7, 1.0])
    func targetAppearsExactlyOnce(difficulty: Double) {
        for puzzle in puzzles(difficulty) {
            #expect(puzzle.cells.count == 64)
            #expect(puzzle.cells.filter { $0 == puzzle.target }.count == 1)
            #expect(puzzle.cells[puzzle.targetIndex] == puzzle.target)
        }
    }

    @Test(arguments: [0.0, 0.35, 1.0])
    func everyComboUsesThreeDistinctPaletteColours(difficulty: Double) {
        let expectedColours = SpotDifferenceGenerator.Parameters(difficulty: difficulty).colorCount
        for puzzle in puzzles(difficulty) {
            #expect(puzzle.colors.count == expectedColours)
            #expect(Set(puzzle.colors).count == expectedColours)
            for cell in puzzle.cells {
                #expect(cell.hasDistinctColors)
                #expect(cell.rings.allSatisfy { puzzle.colors.contains($0) })
            }
        }
    }

    @Test func colourCountScalesWithDifficulty() {
        #expect(SpotDifferenceGenerator.Parameters(difficulty: 0).colorCount == 4)
        #expect(SpotDifferenceGenerator.Parameters(difficulty: 1).colorCount == 6)
    }

    @Test func harderPuzzlesHaveMoreOneRingDecoys() {
        func oneRingShare(_ difficulty: Double) -> Double {
            var near = 0
            var total = 0
            for puzzle in puzzles(difficulty, count: 200) {
                for (index, cell) in puzzle.cells.enumerated() where index != puzzle.targetIndex {
                    total += 1
                    if cell.distance(to: puzzle.target) == 1 { near += 1 }
                }
            }
            return Double(near) / Double(total)
        }
        #expect(oneRingShare(1) > oneRingShare(0))
    }

    @Test func decoysIncludeNearMisses() {
        for puzzle in puzzles(0.35, count: 200) {
            let decoys = puzzle.cells.enumerated().filter { $0.offset != puzzle.targetIndex }.map(\.element)
            #expect(decoys.contains { $0.distance(to: puzzle.target) == 1 || $0.isPermutation(of: puzzle.target) })
        }
    }

    @Test func generationIsDeterministic() {
        var a = SeededRNG(seed: 42)
        var b = SeededRNG(seed: 42)
        let first = SpotDifferenceGenerator.make(difficulty: 0.5, rng: &a)
        let second = SpotDifferenceGenerator.make(difficulty: 0.5, rng: &b)
        #expect(first.cells == second.cells)
        #expect(first.target == second.target)
    }

    @Test func tappingTheMatchWins() {
        var rng = SeededRNG(seed: 5)
        var model = SpotDifferenceModel(puzzle: SpotDifferenceGenerator.make(difficulty: 0.35, rng: &rng))
        model.tap(model.puzzle.targetIndex)
        #expect(model.outcome == .won)
    }

    @Test func tappingADecoyLosesAndFurtherTapsAreIgnored() {
        var rng = SeededRNG(seed: 6)
        var model = SpotDifferenceModel(puzzle: SpotDifferenceGenerator.make(difficulty: 0.35, rng: &rng))
        let wrong = model.puzzle.targetIndex == 0 ? 1 : 0
        model.tap(wrong)
        #expect(model.outcome == .lost)
        model.tap(model.puzzle.targetIndex)
        #expect(model.outcome == .lost)
        #expect(model.tappedIndex == wrong)
    }
}
