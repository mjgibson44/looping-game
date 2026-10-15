import Foundation

/// The seven tetromino kinds, plus pre-built "garbage" for the half-built stack.
enum TetrisTile: Equatable, Hashable {
    case garbage
    case i, o, t, s, z, l, j
}

struct TetrisCell: Hashable {
    var x: Int
    var y: Int
}

/// A tetromino in one fixed orientation. Cells are offsets from the bottom-left of its bounding box (y up).
struct TetrisShape: Equatable, Hashable {
    let tile: TetrisTile
    let cells: [TetrisCell]

    var width: Int { (cells.map(\.x).max() ?? 0) + 1 }
    var height: Int { (cells.map(\.y).max() ?? 0) + 1 }

    /// Lowest and highest offset in column `dx` of the piece (every tetromino column is contiguous).
    func columnSpan(_ dx: Int) -> (bottom: Int, top: Int) {
        let ys = cells.filter { $0.x == dx }.map(\.y)
        return (ys.min() ?? 0, ys.max() ?? 0)
    }

    func cells(atX x: Int, y: Int) -> [TetrisCell] {
        cells.map { TetrisCell(x: x + $0.x, y: y + $0.y) }
    }

    private static func make(_ tile: TetrisTile, _ offsets: [(Int, Int)]) -> TetrisShape {
        TetrisShape(tile: tile, cells: offsets.map { TetrisCell(x: $0.0, y: $0.1) })
    }

    /// All 19 distinct fixed orientations.
    static let all: [TetrisShape] = [
        make(.i, [(0, 0), (1, 0), (2, 0), (3, 0)]),
        make(.i, [(0, 0), (0, 1), (0, 2), (0, 3)]),
        make(.o, [(0, 0), (1, 0), (0, 1), (1, 1)]),
        make(.t, [(0, 0), (1, 0), (2, 0), (1, 1)]),
        make(.t, [(1, 0), (0, 1), (1, 1), (2, 1)]),
        make(.t, [(0, 0), (0, 1), (0, 2), (1, 1)]),
        make(.t, [(1, 0), (1, 1), (1, 2), (0, 1)]),
        make(.s, [(0, 0), (1, 0), (1, 1), (2, 1)]),
        make(.s, [(1, 0), (1, 1), (0, 1), (0, 2)]),
        make(.z, [(1, 0), (2, 0), (0, 1), (1, 1)]),
        make(.z, [(0, 0), (0, 1), (1, 1), (1, 2)]),
        make(.l, [(0, 0), (0, 1), (0, 2), (1, 0)]),
        make(.l, [(0, 0), (1, 0), (2, 0), (2, 1)]),
        make(.l, [(0, 2), (1, 2), (1, 1), (1, 0)]),
        make(.l, [(0, 0), (0, 1), (1, 1), (2, 1)]),
        make(.j, [(1, 0), (1, 1), (1, 2), (0, 0)]),
        make(.j, [(0, 0), (1, 0), (2, 0), (0, 1)]),
        make(.j, [(0, 0), (0, 1), (0, 2), (1, 2)]),
        make(.j, [(0, 1), (1, 1), (2, 1), (2, 0)]),
    ]
}

/// A grid of tiles. Row 0 is the bottom.
struct TetrisBoard: Equatable {
    let width: Int
    let height: Int
    private(set) var tiles: [TetrisTile?]

    init(width: Int, height: Int) {
        self.width = width
        self.height = height
        tiles = Array(repeating: nil, count: width * height)
    }

    subscript(x: Int, y: Int) -> TetrisTile? {
        get { tiles[y * width + x] }
        set { tiles[y * width + x] = newValue }
    }

    /// Walls and floor count as solid; open sky above the board does not.
    func isSolid(_ x: Int, _ y: Int) -> Bool {
        if x < 0 || x >= width || y < 0 { return true }
        if y >= height { return false }
        return self[x, y] != nil
    }

    func fits(_ shape: TetrisShape, x: Int, y: Int) -> Bool {
        shape.cells(atX: x, y: y).allSatisfy { !isSolid($0.x, $0.y) }
    }

    /// Row the piece comes to rest on when hard-dropped straight down from `fromY`.
    func landingY(_ shape: TetrisShape, x: Int, fromY: Int) -> Int {
        var y = fromY
        while fits(shape, x: x, y: y - 1) { y -= 1 }
        return y
    }

    /// Height of column `x` (index of its top filled cell + 1, or 0 if empty).
    func columnHeight(_ x: Int) -> Int {
        for y in stride(from: height - 1, through: 0, by: -1) where self[x, y] != nil { return y + 1 }
        return 0
    }

    func isRowFull(_ y: Int) -> Bool {
        (0..<width).allSatisfy { self[$0, y] != nil }
    }

    /// Highest occupied row, or -1 for an empty board.
    var topRow: Int {
        for y in stride(from: height - 1, through: 0, by: -1) where (0..<width).contains(where: { self[$0, y] != nil }) {
            return y
        }
        return -1
    }

    mutating func place(_ shape: TetrisShape, x: Int, y: Int) {
        for cell in shape.cells(atX: x, y: y) { self[cell.x, cell.y] = shape.tile }
    }

    /// Removes full rows, shifting everything above down. Returns the cleared row indices (pre-shift).
    @discardableResult
    mutating func clearFullRows() -> [Int] {
        let full = (0..<height).filter { isRowFull($0) }
        guard !full.isEmpty else { return [] }
        var kept: [[TetrisTile?]] = []
        for y in 0..<height where !full.contains(y) {
            kept.append((0..<width).map { self[$0, y] })
        }
        while kept.count < height { kept.append(Array(repeating: nil, count: width)) }
        for y in 0..<height {
            for x in 0..<width { self[x, y] = kept[y][x] }
        }
        return full
    }
}

enum TetrisRules {
    /// Hard-drops `shape` at column `x` from the top of the board, locks it and clears lines.
    /// Returns nil if the piece can't even spawn.
    static func drop(_ shape: TetrisShape, x: Int, on board: inout TetrisBoard) -> (landedY: Int, cleared: [Int])? {
        let spawnY = board.height - shape.height
        guard board.fits(shape, x: x, y: spawnY) else { return nil }
        let y = board.landingY(shape, x: x, fromY: spawnY)
        board.place(shape, x: x, y: y)
        return (y, board.clearFullRows())
    }

    /// True if any block sits on or above the danger row.
    static func overflows(_ board: TetrisBoard, dangerRow: Int) -> Bool {
        board.topRow >= dangerRow
    }

    /// Plays a full placement sequence. True if every piece is placed without overflowing.
    static func replay(board: TetrisBoard, pieces: [TetrisShape], columns: [Int], dangerRow: Int) -> Bool {
        linesCleared(board: board, pieces: pieces, columns: columns, dangerRow: dangerRow) != nil
    }

    /// Plays a full placement sequence and returns how many lines it cleared,
    /// or nil if a piece couldn't spawn or the stack overflowed.
    static func linesCleared(board: TetrisBoard, pieces: [TetrisShape], columns: [Int], dangerRow: Int) -> Int? {
        var board = board
        var lines = 0
        for (shape, x) in zip(pieces, columns) {
            guard let result = drop(shape, x: x, on: &board) else { return nil }
            if overflows(board, dangerRow: dangerRow) { return nil }
            lines += result.cleared.count
        }
        return lines
    }
}
