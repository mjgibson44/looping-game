package com.mgibson.loopinggame.games.tetrisplacement

/** The seven tetromino kinds, plus pre-built "garbage" for the half-built stack. */
enum class TetrisTile { GARBAGE, I, O, T, S, Z, L, J }

data class TetrisCell(val x: Int, val y: Int)

/** A tetromino in one fixed orientation. Cells are offsets from the bottom-left of its bounding box (y up). */
data class TetrisShape(val tile: TetrisTile, val cells: List<TetrisCell>) {
    val width: Int get() = (cells.maxOfOrNull { it.x } ?: 0) + 1
    val height: Int get() = (cells.maxOfOrNull { it.y } ?: 0) + 1

    /** Lowest and highest offset in column `dx` of the piece (every tetromino column is contiguous). */
    fun columnSpan(dx: Int): Pair<Int, Int> {
        val ys = cells.filter { it.x == dx }.map { it.y }
        return (ys.minOrNull() ?: 0) to (ys.maxOrNull() ?: 0)
    }

    fun cellsAt(x: Int, y: Int): List<TetrisCell> = cells.map { TetrisCell(x + it.x, y + it.y) }

    companion object {
        private fun make(tile: TetrisTile, vararg offsets: Pair<Int, Int>) =
            TetrisShape(tile, offsets.map { TetrisCell(it.first, it.second) })

        /** All 19 distinct fixed orientations. */
        val all: List<TetrisShape> = listOf(
            make(TetrisTile.I, 0 to 0, 1 to 0, 2 to 0, 3 to 0),
            make(TetrisTile.I, 0 to 0, 0 to 1, 0 to 2, 0 to 3),
            make(TetrisTile.O, 0 to 0, 1 to 0, 0 to 1, 1 to 1),
            make(TetrisTile.T, 0 to 0, 1 to 0, 2 to 0, 1 to 1),
            make(TetrisTile.T, 1 to 0, 0 to 1, 1 to 1, 2 to 1),
            make(TetrisTile.T, 0 to 0, 0 to 1, 0 to 2, 1 to 1),
            make(TetrisTile.T, 1 to 0, 1 to 1, 1 to 2, 0 to 1),
            make(TetrisTile.S, 0 to 0, 1 to 0, 1 to 1, 2 to 1),
            make(TetrisTile.S, 1 to 0, 1 to 1, 0 to 1, 0 to 2),
            make(TetrisTile.Z, 1 to 0, 2 to 0, 0 to 1, 1 to 1),
            make(TetrisTile.Z, 0 to 0, 0 to 1, 1 to 1, 1 to 2),
            make(TetrisTile.L, 0 to 0, 0 to 1, 0 to 2, 1 to 0),
            make(TetrisTile.L, 0 to 0, 1 to 0, 2 to 0, 2 to 1),
            make(TetrisTile.L, 0 to 2, 1 to 2, 1 to 1, 1 to 0),
            make(TetrisTile.L, 0 to 0, 0 to 1, 1 to 1, 2 to 1),
            make(TetrisTile.J, 1 to 0, 1 to 1, 1 to 2, 0 to 0),
            make(TetrisTile.J, 0 to 0, 1 to 0, 2 to 0, 0 to 1),
            make(TetrisTile.J, 0 to 0, 0 to 1, 0 to 2, 1 to 2),
            make(TetrisTile.J, 0 to 1, 1 to 1, 2 to 1, 2 to 0),
        )
    }
}

/**
 * A grid of tiles. Row 0 is the bottom. Mutable (ported from a Swift struct): use [copy] wherever Swift
 * copied the value.
 */
class TetrisBoard(val width: Int, val height: Int) {
    private val cells: Array<TetrisTile?> = arrayOfNulls(width * height)

    /** Row-major tiles (a snapshot). */
    val tiles: List<TetrisTile?> get() = cells.toList()

    fun copy(): TetrisBoard = TetrisBoard(width, height).also { cells.copyInto(it.cells) }

    operator fun get(x: Int, y: Int): TetrisTile? = cells[y * width + x]

    operator fun set(x: Int, y: Int, value: TetrisTile?) {
        cells[y * width + x] = value
    }

    /** Walls and floor count as solid; open sky above the board does not. */
    fun isSolid(x: Int, y: Int): Boolean {
        if (x < 0 || x >= width || y < 0) return true
        if (y >= height) return false
        return this[x, y] != null
    }

    fun fits(shape: TetrisShape, x: Int, y: Int): Boolean = shape.cellsAt(x, y).all { !isSolid(it.x, it.y) }

    /** Row the piece comes to rest on when hard-dropped straight down from `fromY`. */
    fun landingY(shape: TetrisShape, x: Int, fromY: Int): Int {
        var y = fromY
        while (fits(shape, x, y - 1)) y -= 1
        return y
    }

    /** Height of column `x` (index of its top filled cell + 1, or 0 if empty). */
    fun columnHeight(x: Int): Int {
        for (y in height - 1 downTo 0) if (this[x, y] != null) return y + 1
        return 0
    }

    fun isRowFull(y: Int): Boolean = (0 until width).all { this[it, y] != null }

    /** Highest occupied row, or -1 for an empty board. */
    val topRow: Int
        get() {
            for (y in height - 1 downTo 0) if ((0 until width).any { this[it, y] != null }) return y
            return -1
        }

    fun place(shape: TetrisShape, x: Int, y: Int) {
        for (cell in shape.cellsAt(x, y)) this[cell.x, cell.y] = shape.tile
    }

    /** Removes full rows, shifting everything above down. Returns the cleared row indices (pre-shift). */
    fun clearFullRows(): List<Int> {
        val full = (0 until height).filter { isRowFull(it) }
        if (full.isEmpty()) return emptyList()
        val kept = mutableListOf<List<TetrisTile?>>()
        for (y in 0 until height) if (y !in full) kept += (0 until width).map { this[it, y] }
        while (kept.size < height) kept += List(width) { null }
        for (y in 0 until height) for (x in 0 until width) this[x, y] = kept[y][x]
        return full
    }

    override fun equals(other: Any?): Boolean =
        other is TetrisBoard && other.width == width && other.height == height && other.cells.contentEquals(cells)

    override fun hashCode(): Int = 31 * (31 * width + height) + cells.contentHashCode()
}

object TetrisRules {
    data class DropResult(val landedY: Int, val cleared: List<Int>)

    /**
     * Hard-drops `shape` at column `x` from the top of the board, locks it and clears lines (changing
     * `board`). Returns null if the piece can't even spawn.
     */
    fun drop(shape: TetrisShape, x: Int, board: TetrisBoard): DropResult? {
        val spawnY = board.height - shape.height
        if (!board.fits(shape, x, spawnY)) return null
        val y = board.landingY(shape, x, spawnY)
        board.place(shape, x, y)
        return DropResult(y, board.clearFullRows())
    }

    /** True if any block sits on or above the danger row. */
    fun overflows(board: TetrisBoard, dangerRow: Int): Boolean = board.topRow >= dangerRow

    /** Plays a full placement sequence. True if every piece is placed without overflowing. */
    fun replay(board: TetrisBoard, pieces: List<TetrisShape>, columns: List<Int>, dangerRow: Int): Boolean =
        linesCleared(board, pieces, columns, dangerRow) != null

    /**
     * Plays a full placement sequence (on a copy of `board`) and returns how many lines it cleared, or
     * null if a piece couldn't spawn or the stack overflowed.
     */
    fun linesCleared(board: TetrisBoard, pieces: List<TetrisShape>, columns: List<Int>, dangerRow: Int): Int? {
        val work = board.copy()
        var lines = 0
        for ((shape, x) in pieces.zip(columns)) {
            val result = drop(shape, x, work) ?: return null
            if (overflows(work, dangerRow)) return null
            lines += result.cleared.size
        }
        return lines
    }
}
