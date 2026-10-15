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
            #expect(p.isCarved, "seed \(seed) fell back")
            #expect(p.pieces.count == Int.lerp(4, 7, difficulty))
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
            #expect(p.requiredLines == (difficulty < 0.5 ? 2 : 3))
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

    @Test func placingEveryPieceWithoutEnoughLinesLoses() {
        var model = TetrisPlacementModel(puzzle: puzzle(difficulty: 0.35, seed: 5))
        // Drop everything at the far left: no lines get cleared.
        while model.outcome == .playing {
            if model.phase == .aiming { _ = model.drop() }
            model.step(dt: 1.0 / 120.0)
        }
        if model.linesCleared < model.puzzle.requiredLines {
            #expect(model.outcome == .lost)
        }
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
            stepInterval: 0.2, isCarved: true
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
