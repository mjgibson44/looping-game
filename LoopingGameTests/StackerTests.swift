import Testing
@testable import LoopingGame

struct StackerTests {
    private func puzzle(difficulty: Double = 0.35, seed: UInt64 = 1) -> StackerPuzzle {
        var rng = SeededRNG(seed: seed)
        return StackerGenerator.make(difficulty: difficulty, rng: &rng)
    }

    /// Steps the simulation one cell at a time until the moving block's left edge is at `left`.
    private func move(_ model: inout StackerModel, toLeft left: Int) {
        for _ in 0..<200 where model.current.left != left {
            model.step(dt: model.puzzle.stepInterval(row: model.row))
        }
        #expect(model.current.left == left)
    }

    @Test func generatorInvariantsAcrossSeeds() {
        for seed in 0..<600 {
            let difficulty = Double(seed % 11) / 10
            let p = puzzle(difficulty: difficulty, seed: UInt64(seed))
            #expect(p.startsFromLeft.count == StackerPuzzle.rows)
            for row in 0..<StackerPuzzle.rows {
                let interval = p.stepInterval(row: row)
                #expect(interval >= p.minStepInterval)
                #expect(interval <= 0.2)
                if row > 0 { #expect(interval <= p.stepInterval(row: row - 1)) }
            }
        }
    }

    @Test func generatorIsDeterministic() {
        #expect(puzzle(seed: 42) == puzzle(seed: 42))
    }

    @Test func harderIsFaster() {
        let easy = puzzle(difficulty: 0)
        let hard = puzzle(difficulty: 1)
        for row in 0..<StackerPuzzle.rows {
            #expect(hard.stepInterval(row: row) < easy.stepInterval(row: row))
        }
    }

    @Test func schedule() {
        #expect(StackerPuzzle.widthSchedule == [3, 3, 3, 2, 2, 2, 1, 1, 1, 1])
    }

    @Test func blockBouncesBetweenEdges() {
        var model = StackerModel(puzzle: puzzle())
        var seen = Set<Int>()
        for _ in 0..<40 {
            model.advance()
            seen.insert(model.current.left)
            #expect(model.current.left >= 0)
            #expect(model.current.right < StackerPuzzle.columns)
        }
        #expect(seen == Set(0...(StackerPuzzle.columns - 3)))
    }

    @Test func perfectStackFollowsScheduleAndWins() {
        var model = StackerModel(puzzle: puzzle())
        var widths: [Int] = []
        for _ in 0..<StackerPuzzle.rows {
            widths.append(model.current.width)
            move(&model, toLeft: 4)
            let result = model.drop()
            #expect(result?.trimmed == 0)
        }
        #expect(widths == StackerPuzzle.widthSchedule)
        #expect(model.outcome == .won)
        #expect(model.placed.count == StackerPuzzle.rows)
    }

    @Test func trimmingNarrowsTheNextRow() {
        var model = StackerModel(puzzle: puzzle())
        move(&model, toLeft: 3)
        model.drop()  // row 0: 3..5
        move(&model, toLeft: 4)
        let result = model.drop()  // row 1: 4..6 → keeps 4..5
        #expect(result == StackerModel.DropResult(kept: 2, trimmed: 1))
        #expect(model.placed[1] == StackerModel.Segment(left: 4, width: 2))
        #expect(model.trimmed.map(\.column) == [6])
        // Row 2 is scheduled 3 wide but capped to the 2 that overlapped.
        #expect(model.current.width == 2)

        move(&model, toLeft: 5)
        model.drop()  // row 2: 5..6 → keeps 5
        #expect(model.placed[2] == StackerModel.Segment(left: 5, width: 1))
        #expect(model.current.width == 1)  // stays 1 for the rest of the game
    }

    @Test func widthDropsToScheduleEvenWithPerfectPlay() {
        var model = StackerModel(puzzle: puzzle())
        for _ in 0..<3 {
            move(&model, toLeft: 2)
            model.drop()
        }
        #expect(model.current.width == 2)
        for _ in 0..<3 {
            move(&model, toLeft: 2)
            model.drop()
        }
        #expect(model.current.width == 1)
    }

    @Test func missingEntirelyLoses() {
        var model = StackerModel(puzzle: puzzle())
        move(&model, toLeft: 0)
        model.drop()  // 0..2
        move(&model, toLeft: 7)
        let result = model.drop()  // 7..9, no overlap
        #expect(result == StackerModel.DropResult(kept: 0, trimmed: 3))
        #expect(model.outcome == .lost)
        #expect(model.placed.count == 1)
        #expect(model.drop() == nil)
    }

    @Test func trimmedCellsFadeOut() {
        var model = StackerModel(puzzle: puzzle())
        move(&model, toLeft: 0)
        model.drop()
        move(&model, toLeft: 7)
        model.drop()
        #expect(model.isAnimating)
        model.step(dt: StackerModel.trimLifetime + 0.01)
        #expect(model.trimmed.isEmpty)
        #expect(!model.isAnimating)
    }

    @Test func firstRowCanGoAnywhere() {
        for left in 0...7 {
            var model = StackerModel(puzzle: puzzle(seed: UInt64(left)))
            move(&model, toLeft: left)
            #expect(model.drop() == StackerModel.DropResult(kept: 3, trimmed: 0))
        }
    }
}
