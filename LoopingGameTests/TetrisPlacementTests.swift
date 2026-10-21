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
        for seed in 0..<600 {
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
            (.one, 5, 0.26, 2, 4), (.two, 6, 0.24, 2, 4), (.three, 6, 0.22, 3, 4),
            (.four, 7, 0.20, 3, 3), (.five, 7, 0.18, 3, 2), (.six, 8, 0.16, 4, 2),
        ]
        #expect(expected.map(\.0) == Tier.allCases)
        for row in expected {
            let p = puzzle(difficulty: row.0.difficulty, seed: 5)
            #expect(p.pieces.count == row.carved)
            #expect(p.stepInterval == row.sweep)
            #expect(p.requiredLines == row.lines)
            #expect(p.previewCount == row.preview)
            #expect(TetrisPlacementModel(puzzle: p).upcoming.count == row.preview)
        }
    }

    @Test func tiersGetHarder() {
        let rows = Tier.allCases.map { TetrisPlacementGenerator.tuning(for: $0) }
        for (easier, harder) in zip(rows, rows.dropFirst()) {
            #expect(harder.stepInterval < easier.stepInterval)
            #expect(harder.carvedPieces >= easier.carvedPieces)
            #expect(harder.requiredLines >= easier.requiredLines)
            #expect(harder.previewCount <= easier.previewCount)
        }
    }

    // MARK: - Solver

    /// Depth-first search over every column for each piece of the queue, in order (pieces come
    /// pre-rotated, so the column is the only choice). Returns columns that clear `requiredLines`
    /// without overflowing, or nil. Independent of the generator's carving.
    private func solve(_ p: TetrisPuzzle) -> [Int]? {
        struct State: Hashable {
            let tiles: [TetrisTile?]
            let index: Int
            let lines: Int
        }
        var dead = Set<State>()
        let danger = TetrisPuzzle.dangerRow
        // A cap on positions visited, so a pathological board fails the test instead of hanging it.
        var budget = 200_000

        func search(_ board: TetrisBoard, _ index: Int, _ lines: Int) -> [Int]? {
            if lines >= p.requiredLines { return [] }
            guard index < p.pieces.count, budget > 0 else { return nil }
            budget -= 1
            // The remaining lines need their empty cells filled by four cells per remaining piece.
            let gaps = (0..<danger).map { y in (0..<board.width).count { board[$0, y] == nil } }.sorted()
            guard gaps.prefix(p.requiredLines - lines).reduce(0, +) <= 4 * (p.pieces.count - index) else { return nil }
            let state = State(tiles: board.tiles, index: index, lines: lines)
            guard !dead.contains(state) else { return nil }

            let shape = p.pieces[index]
            // Line clears first, then the lowest landing: the likeliest to fill a gap.
            var options: [(x: Int, board: TetrisBoard, landed: Int, cleared: Int)] = []
            for x in 0...(board.width - shape.width) {
                var next = board
                guard let result = TetrisRules.drop(shape, x: x, on: &next),
                      !TetrisRules.overflows(next, dangerRow: danger) else { continue }
                options.append((x, next, result.landedY, result.cleared.count))
            }
            options.sort { ($0.cleared, -$0.landed) > ($1.cleared, -$1.landed) }
            for option in options {
                if let rest = search(option.board, index + 1, lines + option.cleared) { return [option.x] + rest }
            }
            dead.insert(state)
            return nil
        }
        return search(p.board, 0, 0)
    }

    /// Every generated puzzle at every tier is solvable with its own queue, checked by brute force
    /// rather than trusting the carving, and the solver's answer wins when played through the model.
    @Test(arguments: Tier.allCases)
    func everyPuzzleIsSolvable(tier: Tier) {
        for seed in UInt64(0)..<150 {
            let p = puzzle(difficulty: tier.difficulty, seed: seed &+ 50_000)
            #expect(p.isCarved, "tier \(tier.rawValue) seed \(seed) fell back")
            guard let columns = solve(p) else {
                Issue.record("tier \(tier.rawValue) seed \(seed) has no solution")
                continue
            }
            var model = TetrisPlacementModel(puzzle: p)
            for column in columns where model.outcome == .playing {
                play(&model, column: column)
            }
            #expect(model.outcome == .won, "tier \(tier.rawValue) seed \(seed)")
        }
    }

    @Test func solverRejectsAnImpossibleQueue() {
        // Two rows each missing a cell at opposite ends, and a single horizontal I to fill them.
        var board = TetrisBoard(width: TetrisPuzzle.width, height: TetrisPuzzle.height)
        for x in 1..<TetrisPuzzle.width { board[x, 1] = .garbage }
        for x in 0..<(TetrisPuzzle.width - 1) { board[x, 0] = .garbage }
        let p = TetrisPuzzle(
            board: board, pieces: [TetrisShape.all[0]], solution: [0], startsFromLeft: [true],
            stepInterval: 0.2, isCarved: true, requiredLines: 1
        )
        #expect(solve(p) == nil)
        var easier = p
        easier.requiredLines = 0
        #expect(solve(easier) == [])
    }

    /// Game time of a win played perfectly: the canonical columns, dropped the moment the piece
    /// reaches them. Nine seeds in ten leave 3s of the reward for the player's reactions, and even
    /// the slowest (every piece aimed at the far wall) fits inside it.
    @Test(arguments: Tier.allCases)
    func scriptedWinFitsInTheReward(tier: Tier) {
        let dt = 1.0 / 120.0
        var times: [Double] = []
        for seed in UInt64(0)..<150 {
            var model = TetrisPlacementModel(puzzle: puzzle(difficulty: tier.difficulty, seed: seed))
            var time = 0.0
            var index = 0
            // Frames the piece has shown in its column: tap a few frames in, past the touch-latency grace.
            var framesThere = 0
            while model.outcome == .playing && time < 30 {
                if model.phase == .aiming, index < model.puzzle.solution.count, model.x == model.puzzle.solution[index] {
                    framesThere += 1
                    if framesThere >= 3 {
                        model.drop()
                        index += 1
                        framesThere = 0
                    }
                } else {
                    framesThere = 0
                }
                model.step(dt: dt)
                time += dt
            }
            #expect(model.outcome == .won, "tier \(tier.rawValue) seed \(seed)")
            times.append(time)
        }
        times.sort()
        let reward = TetrisPlacementGame.descriptor.reward
        print("BlockFit tier \(tier.rawValue) median \(times[times.count / 2])s p90 \(times[times.count * 9 / 10])s max \(times.last!)s")
        #expect(times[times.count * 9 / 10] <= reward - 3)
        #expect(times.last! <= reward - 1)
    }

    @Test func generatorIsDeterministic() {
        #expect(puzzle(difficulty: 0.5, seed: 9) == puzzle(difficulty: 0.5, seed: 9))
    }

    @Test func canonicalSolutionWinsThroughTheModel() {
        for seed in 0..<600 {
            let difficulty = Tier.allCases[seed % Tier.allCases.count].difficulty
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

    // MARK: - Points quality

    @Test func winQualityComparesPiecesWithTheSolution() {
        #expect(TetrisPlacementModel.winQuality(piecesUsed: 5, solutionLength: 5) == 1)
        #expect(TetrisPlacementModel.winQuality(piecesUsed: 4, solutionLength: 5) == 1)  // beating it is capped
        #expect(TetrisPlacementModel.winQuality(piecesUsed: 10, solutionLength: 5) == 0.5)
    }

    @Test func lossQualityIsTheShareOfLinesCleared() {
        #expect(TetrisPlacementModel.lossQuality(linesCleared: 0, requiredLines: 3) == 0)
        #expect(TetrisPlacementModel.lossQuality(linesCleared: 1, requiredLines: 4) == 0.25)
        #expect(TetrisPlacementModel.lossQuality(linesCleared: 0, requiredLines: 0) == 0)
    }

    @Test func playingTheCarvedSolutionScoresFullMarks() {
        for seed in 0..<UInt64(120) {
            let difficulty = Tier.allCases[Int(seed) % Tier.allCases.count].difficulty
            var model = TetrisPlacementModel(puzzle: puzzle(difficulty: difficulty, seed: seed &+ 500))
            for column in model.puzzle.solution where model.outcome == .playing {
                play(&model, column: column)
            }
            #expect(model.outcome == .won)
            #expect(model.piecesUsed == model.puzzle.solutionLength)
            #expect(model.quality == 1, "seed \(seed)")
        }
    }

    @Test func extraPiecesLowerTheWinQuality() {
        // A 4-row stack with a one-wide well: one I down the well clears the 4 lines needed, so the
        // solution is one piece. Wasting the first I at the side halves the quality.
        var board = TetrisBoard(width: TetrisPuzzle.width, height: TetrisPuzzle.height)
        for y in 0..<4 {
            for x in 0..<TetrisPuzzle.width where x != 4 { board[x, y] = .garbage }
        }
        let vertical = TetrisShape.all[1]
        let p = TetrisPuzzle(
            board: board, pieces: [vertical, vertical], solution: [4, 4], startsFromLeft: [true, true],
            stepInterval: 0.2, isCarved: true, requiredLines: 4
        )
        #expect(p.solutionLength == 1)
        var model = TetrisPlacementModel(puzzle: p)
        play(&model, column: 0)
        #expect(model.outcome == .playing)
        play(&model, column: 4)
        #expect(model.outcome == .won)
        #expect(model.piecesUsed == 2)
        #expect(model.quality == 0.5)
    }

    @Test func aLossScoresTheLinesCleared() {
        // An 11-row stack with a 4-wide gap: a flat I fills the bottom row (1 line of 4), then a
        // standing I at the side pokes over the danger line.
        var board = TetrisBoard(width: TetrisPuzzle.width, height: TetrisPuzzle.height)
        for y in 0..<11 {
            for x in 0..<TetrisPuzzle.width where !(3...6).contains(x) { board[x, y] = .garbage }
        }
        let flat = TetrisShape.all[0], standing = TetrisShape.all[1]
        let p = TetrisPuzzle(
            board: board, pieces: [flat, standing], solution: [3, 3], startsFromLeft: [true, true],
            stepInterval: 0.2, isCarved: true, requiredLines: 4
        )
        var model = TetrisPlacementModel(puzzle: p)
        play(&model, column: 3)
        #expect(model.linesCleared == 1)
        play(&model, column: 0)
        #expect(model.outcome == .lost)
        #expect(model.quality == 0.25)
    }
}
