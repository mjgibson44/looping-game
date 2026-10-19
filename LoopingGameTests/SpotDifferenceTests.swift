import Testing
@testable import LoopingGame

struct SpotDifferenceTests {
    nonisolated static let difficulties: [Double] = [0.2, 0.36, 0.52, 0.68, 0.84, 1.0]

    private func puzzles(_ difficulty: Double, count: Int = 150) -> [SpotDifferencePuzzle] {
        (0..<count).map { seed in
            var rng = SeededRNG(seed: UInt64(seed) &* 7919 &+ 13)
            return SpotDifferenceGenerator.make(difficulty: difficulty, rng: &rng)
        }
    }

    @Test(arguments: difficulties)
    func targetAppearsExactlyOnce(difficulty: Double) {
        let params = SpotDifferenceGenerator.Parameters(difficulty: difficulty)
        for puzzle in puzzles(difficulty) {
            #expect(puzzle.columns == params.columns && puzzle.rows == params.rows)
            #expect(puzzle.cells.count == params.columns * params.rows)
            #expect(puzzle.cells.filter { $0 == puzzle.target }.count == 1)
            #expect(puzzle.cells[puzzle.targetIndex] == puzzle.target)
        }
    }

    @Test(arguments: difficulties)
    func everyComboUsesDistinctPaletteColours(difficulty: Double) {
        let params = SpotDifferenceGenerator.Parameters(difficulty: difficulty)
        let expectedColours = params.colorCount
        for puzzle in puzzles(difficulty) {
            #expect(puzzle.colors.count == expectedColours)
            #expect(Set(puzzle.colors).count == expectedColours)
            #expect(puzzle.target.rings.count == params.ringCount)
            for cell in puzzle.cells {
                #expect(cell.rings.count == params.ringCount)
                #expect(cell.hasDistinctColors)
                #expect(cell.rings.allSatisfy { puzzle.colors.contains($0) })
            }
        }
    }

    @Test func tierTableMatchesSpec() {
        let rows = Tier.allCases.map { SpotDifferenceGenerator.Parameters(difficulty: $0.difficulty) }
        #expect(rows.map(\.columns) == [4, 5, 6, 7, 8, 8])
        #expect(rows.map(\.rows) == [4, 5, 6, 7, 8, 8])
        #expect(rows.map(\.colorCount) == [3, 3, 4, 4, 4, 4])
        #expect(rows.map(\.ringCount) == [2, 3, 3, 3, 3, 4])
        #expect(rows.map(\.oneRingWeight) == [0.40, 0.40, 0.45, 0.55, 0.60, 0.60])
        #expect(rows.allSatisfy { $0.colorCount <= SpotDifferenceGenerator.paletteSize && $0.ringCount <= $0.colorCount })
        #expect(rows.allSatisfy { $0.columns <= SpotDifferenceGenerator.maxColumns && $0.rows <= SpotDifferenceGenerator.maxRows })
        // Fewer items at the start, never fewer as the tiers go up.
        let cells = rows.map { $0.columns * $0.rows }
        #expect(cells == cells.sorted())
        #expect(cells.first! == 16)
        #expect(SpotDifferencePalette.colors.count == SpotDifferenceGenerator.paletteSize)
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
        #expect(oneRingShare(Tier.five.difficulty) > oneRingShare(Tier.three.difficulty))
    }

    @Test func decoysIncludeNearMisses() {
        for puzzle in puzzles(0.35, count: 150) {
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
