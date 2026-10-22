import Foundation

struct TetrisPuzzle: Equatable {
    static let width = 10
    static let height = 16
    /// Rows at or above this index are off-limits once a piece locks. Rows above it are the spawn/sweep zone.
    static let dangerRow = 12

    /// The half-built stack.
    let board: TetrisBoard
    /// Pieces in play order, already rotated.
    let pieces: [TetrisShape]
    /// Canonical solution: the column (left edge) to drop each piece at.
    let solution: [Int]
    /// Whether each piece starts its sweep at the left edge (moving right) or the right edge.
    let startsFromLeft: [Bool]
    /// Seconds per one-column sweep step.
    let stepInterval: Double
    /// False only if every carving attempt failed and the trivial fallback was used.
    let isCarved: Bool
    /// Clearing this many lines wins. Pieces keep coming until then (or until the stack overflows).
    var requiredLines = 0
    /// Seeds the random pieces dealt after the carved ones run out.
    var extraPieceSeed: UInt64 = 0
    /// How many upcoming pieces the queue shows.
    var previewCount = 4

    /// Pieces the canonical solution drops before it has cleared the required lines (the game is
    /// won the moment it has, so later carved pieces may never be needed). The whole solution if it
    /// never gets there.
    var solutionLength: Int {
        var board = board
        var lines = 0
        for (index, (shape, x)) in zip(pieces, solution).enumerated() {
            guard let result = TetrisRules.drop(shape, x: x, on: &board) else { break }
            lines += result.cleared.count
            if lines >= requiredLines { return index + 1 }
        }
        return solution.count
    }
}

/// Builds a half-finished stack by starting from a full, ragged stack and carving the pieces
/// out of its top surface in reverse order. Each carved slot is exactly where a straight hard drop
/// of that piece lands, so dropping the queue in order at the carved columns refills the stack.
enum TetrisPlacementGenerator {
    /// Per-tier tuning. Edit these to tune the game.
    struct Tuning: Equatable {
        /// Pieces carved out of the stack (the guaranteed-solvable part of the queue).
        let carvedPieces: Int
        /// Surface top row of the finished stack (danger row is 12; 11 leaves one spare row).
        let stackTop: Int
        /// Seconds per one-column sweep step.
        let stepInterval: Double
        /// Lines to clear to win. The canonical solution always clears at least this many.
        let requiredLines: Int
        /// Upcoming pieces shown in the queue.
        let previewCount: Int
    }

    /// ┌──────┬────────┬───────────┬───────┬───────┬─────────┐
    /// │ Tier │ Carved │ Stack top │ Sweep │ Lines │ Preview │
    /// ├──────┼────────┼───────────┼───────┼───────┼─────────┤
    /// │  1   │   5    │ 11        │ 0.26s │   2   │    4    │
    /// │  2   │   6    │ 11        │ 0.24s │   2   │    4    │
    /// │  3   │   6    │ 12        │ 0.22s │   3   │    4    │
    /// │  4   │   7    │ 12        │ 0.20s │   3   │    3    │
    /// │  5   │   7    │ 12        │ 0.18s │   3   │    2    │
    /// │  6   │   8    │ 12        │ 0.16s │   4   │    2    │
    /// └──────┴────────┴───────────┴───────┴───────┴─────────┘
    static func tuning(for tier: Tier) -> Tuning {
        tier.pick(
            Tuning(carvedPieces: 5, stackTop: 11, stepInterval: 0.26, requiredLines: 2, previewCount: 4),
            Tuning(carvedPieces: 6, stackTop: 11, stepInterval: 0.24, requiredLines: 2, previewCount: 4),
            Tuning(carvedPieces: 6, stackTop: 12, stepInterval: 0.22, requiredLines: 3, previewCount: 4),
            Tuning(carvedPieces: 7, stackTop: 12, stepInterval: 0.20, requiredLines: 3, previewCount: 3),
            Tuning(carvedPieces: 7, stackTop: 12, stepInterval: 0.18, requiredLines: 3, previewCount: 2),
            Tuning(carvedPieces: 8, stackTop: 12, stepInterval: 0.16, requiredLines: 4, previewCount: 2)
        )
    }

    static func make(difficulty: Double, rng: inout SeededRNG) -> TetrisPuzzle {
        let tuning = tuning(for: Tier(difficulty: difficulty))
        let count = tuning.carvedPieces
        let top = tuning.stackTop
        let starts = (0..<count).map { _ in rng.chance(0.5) }
        let stepInterval = tuning.stepInterval
        let requiredLines = tuning.requiredLines
        let extraPieceSeed = rng.next()

        for _ in 0..<maxAttempts {
            if let (board, pieces, solution) = attempt(count: count, top: top, rng: &rng),
               let lines = TetrisRules.linesCleared(board: board, pieces: pieces, columns: solution, dangerRow: TetrisPuzzle.dangerRow),
               lines >= requiredLines {
                return TetrisPuzzle(
                    board: board, pieces: pieces, solution: solution, startsFromLeft: starts,
                    stepInterval: stepInterval, isCarved: true, requiredLines: requiredLines,
                    extraPieceSeed: extraPieceSeed, previewCount: tuning.previewCount
                )
            }
        }
        let fallback = fallbackPuzzle(count: count)
        return TetrisPuzzle(
            board: fallback.board, pieces: fallback.pieces, solution: fallback.solution, startsFromLeft: starts,
            stepInterval: stepInterval, isCarved: false, requiredLines: min(requiredLines, 4),
            extraPieceSeed: extraPieceSeed, previewCount: tuning.previewCount
        )
    }

    static let maxAttempts = 300

    // MARK: - Carving

    private struct Slot {
        let shape: TetrisShape
        let x: Int
        let y: Int
    }

    private static func attempt(count: Int, top: Int, rng: inout SeededRNG) -> (TetrisBoard, [TetrisShape], [Int])? {
        let width = TetrisPuzzle.width
        var board = TetrisBoard(width: width, height: TetrisPuzzle.height)

        // 1. The finished stack: a ragged surface within 3 rows of `top`, solid underneath.
        var heights: [Int] = []
        var h = top - Int(rng.next() % 3)
        for _ in 0..<width {
            heights.append(h)
            let roll = rng.unit()
            let delta = roll < 0.3 ? -1 : (roll < 0.6 ? 1 : 0)
            h = min(top, max(top - 2, h + delta))
        }
        for x in 0..<width {
            for y in 0..<heights[x] { board[x, y] = .garbage }
        }

        // 2. Carve pieces out of the surface, last piece first.
        var slots: [Slot] = []
        var previousTile: TetrisTile?
        for _ in 0..<count {
            let candidates = carveCandidates(on: board)
            guard !candidates.isEmpty else { return nil }
            // Pick a kind first so shapes with many fitting spots don't dominate; avoid immediate repeats.
            var kinds = Array(Set(candidates.map(\.shape.tile))).sorted { "\($0)" < "\($1)" }
            if kinds.count > 1, let previousTile { kinds.removeAll { $0 == previousTile } }
            let kind = kinds[Int(rng.next() % UInt64(kinds.count))]
            let options = candidates.filter { $0.shape.tile == kind }
            let slot = options[Int(rng.next() % UInt64(options.count))]
            for cell in slot.shape.cells(atX: slot.x, y: slot.y) { board[cell.x, cell.y] = nil }
            slots.append(slot)
            previousTile = kind
        }
        slots.reverse()
        let slotCells = Set(slots.flatMap { $0.shape.cells(atX: $0.x, y: $0.y) })
        let lowestSlotRow = slotCells.map(\.y).min() ?? 0

        // 3. No row may start full: punch a buried hole (never directly under a slot) into each full row.
        for y in 0..<board.height where board.isRowFull(y) {
            let buried = (0..<width).filter { x in y + 1 < board.height && board[x, y + 1] != nil }
            let pool = buried.isEmpty
                ? (0..<width).filter { !slotCells.contains(TetrisCell(x: $0, y: y + 1)) }
                : buried
            guard !pool.isEmpty else { return nil }
            board[pool[Int(rng.next() % UInt64(pool.count))], y] = nil
        }

        // 4. Organic noise: occasional second hole deep in the stack, below the carved area.
        if lowestSlotRow > 1 {
            for y in 0..<(lowestSlotRow - 1) where rng.chance(0.3) {
                let buried = (0..<width).filter { board[$0, y] != nil && board[$0, y + 1] != nil }
                if !buried.isEmpty { board[buried[Int(rng.next() % UInt64(buried.count))], y] = nil }
            }
        }

        // 5. Verify: nothing over the line, no full rows, and the canonical order replays to a win
        //    (line clears included, since they shift the stack).
        let pieces = slots.map(\.shape)
        let columns = slots.map(\.x)
        guard !TetrisRules.overflows(board, dangerRow: TetrisPuzzle.dangerRow),
              !(0..<board.height).contains(where: { board.isRowFull($0) }),
              TetrisRules.replay(board: board, pieces: pieces, columns: columns, dangerRow: TetrisPuzzle.dangerRow)
        else { return nil }
        return (board, pieces, columns)
    }

    /// Every (shape, column) whose cells sit at the very top of their columns, are all filled,
    /// and rest on something once removed, i.e. a straight hard drop would land exactly there.
    private static func carveCandidates(on board: TetrisBoard) -> [Slot] {
        var result: [Slot] = []
        for shape in TetrisShape.all {
            for x in 0...(board.width - shape.width) {
                // Align the piece's top in its first column with that column's surface.
                let span0 = shape.columnSpan(0)
                let y = board.columnHeight(x) - 1 - span0.top
                guard y >= 0 else { continue }
                var valid = true
                var rests = false
                for dx in 0..<shape.width {
                    let span = shape.columnSpan(dx)
                    if board.columnHeight(x + dx) != y + span.top + 1 { valid = false; break }
                    for dy in span.bottom...span.top where board[x + dx, y + dy] == nil { valid = false }
                    if !valid { break }
                    if board.isSolid(x + dx, y + span.bottom - 1) { rests = true }
                }
                if valid && rests { result.append(Slot(shape: shape, x: x, y: y)) }
            }
        }
        return result
    }

    // MARK: - Fallback

    /// Trivial but valid layout, used only if carving fails repeatedly: a stack with a four-deep well
    /// in the left column, and vertical I-pieces. The first one clears four lines.
    private static func fallbackPuzzle(count: Int) -> (board: TetrisBoard, pieces: [TetrisShape], solution: [Int]) {
        var board = TetrisBoard(width: TetrisPuzzle.width, height: TetrisPuzzle.height)
        for y in 0..<6 {
            for x in 1..<TetrisPuzzle.width where !(y >= 4 && x == TetrisPuzzle.width - 1) { board[x, y] = .garbage }
        }
        let vertical = TetrisShape.all[1]
        return (board, Array(repeating: vertical, count: count), Array(repeating: 0, count: count))
    }
}
