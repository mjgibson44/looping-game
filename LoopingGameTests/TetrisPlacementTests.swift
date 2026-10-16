import Testing
@testable import LoopingGame

struct TetrisPlacementTests {
    private func puzzle(difficulty: Double, seed: UInt64) -> TetrisPuzzle {
        var rng = SeededRNG(seed: seed)
        return TetrisPlacementGenerator.make(difficulty: difficulty, rng: &rng)
    }

    /// Sweeps the current piece to `column`, drops it and runs the fall until it locks.
    private func play(_ model: inout TetrisPlacementModel, column: Int) {
        let index = model.pieceIndex
        for _ in 0..<100 where model.x != column {
            model.step(dt: model.puzzle.stepInterval)
        }
        model.step(dt: TetrisPlacementModel.dropGraceWindow)  // past the touch-latency grace window
        #expect(model.x == column)
        let dropped = model.drop()
        #expect(dropped)
        for _ in 0..<1000 where model.pieceIndex == index && model.outcome == .playing {
            model.step(dt: 1.0 / 120.0)
        }
    }

    @Test func generatorInvariantsAcrossSeeds() {
        for seed in 0..<1000 {
            let difficulty = Double(seed % 11) / 10
            let p = puzzle(difficulty: difficulty, seed: UInt64(seed))
            let tuning = TetrisPlacementGenerator.tuning(for: Tier(difficulty: difficulty))
            #expect(p.isCarved, "seed \(seed) fell back")
            #expect(p.pieces.count == tuning.carvedPieces)
            #expect(p.solution.count == p.pieces.count)
            #expect(p.startsFromLeft.count == p.pieces.count)
            #expect(p.board.width == TetrisPuzzle.width && p.board.height == TetrisPuzzle.height)
            #expect(p.board.topRow < TetrisPuzzle.dangerRow)
            #expect(p.board.topRow >= 4, "board should look half-built")
            for y in 0..<p.board.height { #expect(!p.board.isRowFull(y)) }
            for (shape, x) in zip(p.pieces, p.solution) {
                #expect(x >= 0 && x + shape.width <= TetrisPuzzle.width)
            }
            let lines = TetrisRules.linesCleared(board: p.board, pieces: p.pieces, columns: p.solution, dangerRow: TetrisPuzzle.dangerRow)
            #expect((lines ?? -1) >= p.requiredLines)
            #expect(p.requiredLines == tuning.requiredLines)
            #expect(p.previewCount == tuning.previewCount)
            #expect(p.stepInterval == tuning.stepInterval)
        }
    }

    @Test func tierTable() {
        let expected: [(Tier, carved: Int, sweep: Double, lines: Int, preview: Int)] = [
            (.one, 5, 0.20, 2, 4), (.two, 6, 0.18, 2, 4), (.three, 6, 0.16, 3, 4), (.four, 7, 0.13, 3, 2),
        ]
        for row in expected {
            let p = puzzle(difficulty: row.0.difficulty, seed: 5)
            #expect(p.pieces.count == row.carved)
            #expect(p.stepInterval == row.sweep)
            #expect(p.requiredLines == row.lines)
            #expect(p.previewCount == row.preview)
            #expect(TetrisPlacementModel(puzzle: p).upcoming.count == row.preview)
        }
    }

    @Test func generatorIsDeterministic() {
        #expect(puzzle(difficulty: 0.5, seed: 9) == puzzle(difficulty: 0.5, seed: 9))
    }

    @Test func canonicalSolutionWinsThroughTheModel() {
        for seed in 0..<500 {
            let difficulty = Double(seed % 6) / 5
            var model = TetrisPlacementModel(puzzle: puzzle(difficulty: difficulty, seed: UInt64(seed) &+ 10_000))
            for column in model.puzzle.solution where model.outcome == .playing {
                play(&model, column: column)
            }
            #expect(model.outcome == .won, "seed \(seed) difficulty \(difficulty)")
        }
    }

    @Test func lineClearsHappenInSomePuzzles() {
        var clearing = 0
        for seed in 0..<200 {
            let p = puzzle(difficulty: 0.35, seed: UInt64(seed))
            var board = p.board
            for (shape, x) in zip(p.pieces, p.solution) {
                if let result = TetrisRules.drop(shape, x: x, on: &board), !result.cleared.isEmpty { clearing += 1; break }
            }
        }
        #expect(clearing > 50)
    }

    @Test func dropRightAfterAStepUsesThePreviousColumn() {
        var model = TetrisPlacementModel(puzzle: puzzle(difficulty: 0.35, seed: 3))
        let interval = model.puzzle.stepInterval
        model.step(dt: interval * 2.5)
        let seen = model.x
        model.step(dt: interval * 0.5 + 0.01)
        #expect(model.x != seen)
        let dropped = model.drop()
        #expect(dropped)
        #expect(model.x == seen)
    }

    /// A piece that has been visibly in its new column for a few frames drops there, not back a column.
    @Test func dropAFewFramesAfterAStepUsesTheNewColumn() {
        var model = TetrisPlacementModel(puzzle: puzzle(difficulty: 0.35, seed: 3))
        let interval = model.puzzle.stepInterval
        model.step(dt: interval * 2.5)
        model.step(dt: interval * 0.5 + 0.05)
        let shown = model.x
        let dropped = model.drop()
        #expect(dropped)
        #expect(model.x == shown)
    }

    @Test func piecesKeepComingUntilLinesAreClearedOrTheStackOverflows() {
        // One carved piece on an empty board; dropping everything at the spawn edge never clears a line.
        let board = TetrisBoard(width: TetrisPuzzle.width, height: TetrisPuzzle.height)
        let p = TetrisPuzzle(
            board: board, pieces: [TetrisShape.all[0]], solution: [0], startsFromLeft: [true],
            stepInterval: 0.2, isCarved: true, requiredLines: 2, extraPieceSeed: 7
        )
        var model = TetrisPlacementModel(puzzle: p)
        while model.outcome == .playing {
            if model.phase == .aiming { _ = model.drop() }
            model.step(dt: 1.0 / 120.0)
            if model.outcome == .playing {
                #expect(model.upcoming.count == model.puzzle.previewCount)
            }
        }
        #expect(model.pieceIndex > 1)  // kept dealing past the single carved piece
        #expect(model.outcome == .lost)
        #expect(model.linesCleared < 2)
    }

    @Test func clearingTheRequiredLinesWinsImmediately() {
        for seed in 0..<UInt64(100) {
            var model = TetrisPlacementModel(puzzle: puzzle(difficulty: 0.35, seed: seed))
            for column in model.puzzle.solution where model.outcome == .playing {
                play(&model, column: column)
            }
            #expect(model.outcome == .won)
            #expect(model.linesCleared >= 2)
        }
    }

    @Test func extraPiecesAreDeterministic() {
        var a = TetrisPlacementModel(puzzle: puzzle(difficulty: 0.35, seed: 3))
        var b = TetrisPlacementModel(puzzle: puzzle(difficulty: 0.35, seed: 3))
        for _ in 0..<3000 where a.outcome == .playing {
            if a.phase == .aiming { _ = a.drop(); _ = b.drop() }
            a.step(dt: 1.0 / 120.0)
            b.step(dt: 1.0 / 120.0)
        }
        #expect(a.pieces == b.pieces)
    }

    @Test func pieceSweepsAndBounces() {
        var model = TetrisPlacementModel(puzzle: puzzle(difficulty: 0.35, seed: 3))
        let width = model.current!.width
        var seen = Set<Int>()
        for _ in 0..<40 {
            model.step(dt: model.puzzle.stepInterval)
            seen.insert(model.x)
        }
        #expect(seen == Set(0...(TetrisPuzzle.width - width)))
    }

    @Test func pieceWaitsAtTheWallAndADropAsItArrivesStaysThere() {
        var model = TetrisPlacementModel(puzzle: puzzle(difficulty: 0.35, seed: 3))
        let interval = model.puzzle.stepInterval
        let maxX = TetrisPuzzle.width - model.current!.width
        let wall = model.direction > 0 ? maxX : 0
        var steps = 0
        while model.x != wall && steps < 50 {
            model.step(dt: interval)
            steps += 1
        }
        #expect(model.x == wall)
        // Sits at the wall for an extra step before bouncing.
        model.step(dt: interval)
        #expect(model.x == wall)
        model.step(dt: interval)
        #expect(model.x != wall)

        // A tap right as the piece reaches the wall drops it at the wall.
        var fresh = TetrisPlacementModel(puzzle: puzzle(difficulty: 0.35, seed: 3))
        steps = 0
        while fresh.x != wall && steps < 50 {
            fresh.step(dt: interval)
            steps += 1
        }
        fresh.step(dt: 0.01)
        let dropped = fresh.drop()
        #expect(dropped)
        #expect(fresh.x == wall)
    }

    @Test func dropIsIgnoredWhileFalling() {
        var model = TetrisPlacementModel(puzzle: puzzle(difficulty: 0.35, seed: 4))
        let first = model.drop()
        let second = model.drop()
        #expect(first)
        #expect(!second)
    }

    @Test func overflowingLoses() {
        // A tall stack with a single deep well; a vertical I dropped beside it pokes over the line.
        var board = TetrisBoard(width: TetrisPuzzle.width, height: TetrisPuzzle.height)
        for y in 0..<10 {
            for x in 0..<TetrisPuzzle.width where x != 4 { board[x, y] = .garbage }
        }
        let vertical = TetrisShape.all[1]
        let p = TetrisPuzzle(
            board: board, pieces: [vertical, vertical], solution: [4, 4], startsFromLeft: [true, true],
            stepInterval: 0.2, isCarved: true, requiredLines: 6
        )
        var losing = TetrisPlacementModel(puzzle: p)
        play(&losing, column: 0)  // lands on rows 10...13
        #expect(losing.outcome == .lost)

        var winning = TetrisPlacementModel(puzzle: p)
        play(&winning, column: 4)  // fills the well's bottom rows 0...3, clearing them
        #expect(winning.linesCleared == 4)
        #expect(winning.outcome == .playing)
        play(&winning, column: 4)
        #expect(winning.outcome == .won)
    }

    @Test func lineClearShiftsRowsDown() {
        var board = TetrisBoard(width: 4, height: 6)
        for x in 0..<3 { board[x, 0] = .garbage }
        board[1, 1] = .garbage
        let cleared = TetrisRules.drop(TetrisShape.all[1], x: 3, on: &board)
        #expect(cleared?.landedY == 0)
        #expect(cleared?.cleared == [0])
        #expect(board[1, 0] == .garbage)
        #expect(board[3, 0] == .i && board[3, 2] == .i && board[3, 3] == nil)
    }

    @Test func allShapesAreTetrominoes() {
        #expect(TetrisShape.all.count == 19)
        #expect(Set(TetrisShape.all).count == 19)
        for shape in TetrisShape.all {
            #expect(shape.cells.count == 4)
            #expect(shape.cells.map(\.x).min() == 0 && shape.cells.map(\.y).min() == 0)
            #expect(shape.height <= TetrisPuzzle.height - TetrisPuzzle.dangerRow)
        }
    }
}
