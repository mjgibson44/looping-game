package com.mgibson.loopinggame.games.tetrisplacement

import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import kotlin.math.max
import kotlin.math.min

data class TetrisPuzzle(
    /** The half-built stack. Treat it as read-only: copy it before changing it. */
    val board: TetrisBoard,
    /** Pieces in play order, already rotated. */
    val pieces: List<TetrisShape>,
    /** Canonical solution: the column (left edge) to drop each piece at. */
    val solution: List<Int>,
    /** Whether each piece starts its sweep at the left edge (moving right) or the right edge. */
    val startsFromLeft: List<Boolean>,
    /** Seconds per one-column sweep step. */
    val stepInterval: Double,
    /** False only if every carving attempt failed and the trivial fallback was used. */
    val isCarved: Boolean,
    /** Clearing this many lines wins. Pieces keep coming until then (or until the stack overflows). */
    val requiredLines: Int = 0,
    /** Seeds the random pieces dealt after the carved ones run out. */
    val extraPieceSeed: Long = 0,
    /** How many upcoming pieces the queue shows. */
    val previewCount: Int = 4,
) {
    /**
     * Pieces the canonical solution drops before it has cleared the required lines (the game is won the
     * moment it has, so later carved pieces may never be needed). The whole solution if it never gets
     * there.
     */
    val solutionLength: Int
        get() {
            val work = board.copy()
            var lines = 0
            for ((index, pair) in pieces.zip(solution).withIndex()) {
                val result = TetrisRules.drop(pair.first, pair.second, work) ?: break
                lines += result.cleared.size
                if (lines >= requiredLines) return index + 1
            }
            return solution.size
        }

    companion object {
        const val WIDTH = 10
        const val HEIGHT = 16
        /** Rows at or above this index are off-limits once a piece locks. Rows above it are the spawn/sweep zone. */
        const val DANGER_ROW = 12
    }
}

/**
 * Builds a half-finished stack by starting from a full, ragged stack and carving the pieces out of its
 * top surface in reverse order. Each carved slot is exactly where a straight hard drop of that piece
 * lands, so dropping the queue in order at the carved columns refills the stack.
 */
object TetrisPlacementGenerator {
    /** Per-tier tuning. Edit these to tune the game. */
    data class Tuning(
        /** Pieces carved out of the stack (the guaranteed-solvable part of the queue). */
        val carvedPieces: Int,
        /** Surface top row of the finished stack (danger row is 12; 11 leaves one spare row). */
        val stackTop: Int,
        /** Seconds per one-column sweep step. */
        val stepInterval: Double,
        /** Lines to clear to win. The canonical solution always clears at least this many. */
        val requiredLines: Int,
        /** Upcoming pieces shown in the queue. */
        val previewCount: Int,
    )

    /**
     * | Tier | Carved | Stack top | Sweep | Lines | Preview |
     * |------|--------|-----------|-------|-------|---------|
     * |  1   |   5    | 11        | 0.26s |   2   |    4    |
     * |  2   |   6    | 11        | 0.24s |   2   |    4    |
     * |  3   |   6    | 12        | 0.22s |   3   |    4    |
     * |  4   |   7    | 12        | 0.20s |   3   |    3    |
     * |  5   |   7    | 12        | 0.18s |   3   |    2    |
     * |  6   |   8    | 12        | 0.16s |   4   |    2    |
     */
    fun tuning(tier: Tier): Tuning = tier.pick(
        Tuning(5, 11, 0.26, 2, 4),
        Tuning(6, 11, 0.24, 2, 4),
        Tuning(6, 12, 0.22, 3, 4),
        Tuning(7, 12, 0.20, 3, 3),
        Tuning(7, 12, 0.18, 3, 2),
        Tuning(8, 12, 0.16, 4, 2),
    )

    const val MAX_ATTEMPTS = 300

    fun make(difficulty: Double, rng: SeededRNG): TetrisPuzzle {
        val tuning = tuning(Tier.of(difficulty))
        val count = tuning.carvedPieces
        val top = tuning.stackTop
        val starts = List(count) { rng.chance(0.5) }
        val stepInterval = tuning.stepInterval
        val requiredLines = tuning.requiredLines
        val extraPieceSeed = rng.next()

        repeat(MAX_ATTEMPTS) {
            val carved = attempt(count, top, rng)
            if (carved != null) {
                val (board, pieces, solution) = carved
                val lines = TetrisRules.linesCleared(board, pieces, solution, TetrisPuzzle.DANGER_ROW)
                if (lines != null && lines >= requiredLines) {
                    return TetrisPuzzle(
                        board, pieces, solution, starts, stepInterval, isCarved = true, requiredLines = requiredLines,
                        extraPieceSeed = extraPieceSeed, previewCount = tuning.previewCount,
                    )
                }
            }
        }
        val fallback = fallbackPuzzle(count)
        return TetrisPuzzle(
            fallback.first, fallback.second, fallback.third, starts, stepInterval, isCarved = false,
            requiredLines = min(requiredLines, 4), extraPieceSeed = extraPieceSeed, previewCount = tuning.previewCount,
        )
    }

    // Carving

    private data class Slot(val shape: TetrisShape, val x: Int, val y: Int)

    private fun attempt(count: Int, top: Int, rng: SeededRNG): Triple<TetrisBoard, List<TetrisShape>, List<Int>>? {
        val width = TetrisPuzzle.WIDTH
        val board = TetrisBoard(width, TetrisPuzzle.HEIGHT)

        // 1. The finished stack: a ragged surface within 3 rows of `top`, solid underneath.
        val heights = mutableListOf<Int>()
        var h = top - rng.nextModulo(3)
        repeat(width) {
            heights += h
            val roll = rng.unit()
            val delta = if (roll < 0.3) -1 else if (roll < 0.6) 1 else 0
            h = min(top, max(top - 2, h + delta))
        }
        for (x in 0 until width) for (y in 0 until heights[x]) board[x, y] = TetrisTile.GARBAGE

        // 2. Carve pieces out of the surface, last piece first.
        val slots = mutableListOf<Slot>()
        var previousTile: TetrisTile? = null
        repeat(count) {
            val candidates = carveCandidates(board)
            if (candidates.isEmpty()) return null
            // Pick a kind first so shapes with many fitting spots don't dominate; avoid immediate repeats.
            var kinds = candidates.map { it.shape.tile }.distinct().sortedBy { it.name }
            if (kinds.size > 1 && previousTile != null) kinds = kinds.filter { it != previousTile }
            val kind = kinds[rng.nextModulo(kinds.size)]
            val options = candidates.filter { it.shape.tile == kind }
            val slot = options[rng.nextModulo(options.size)]
            for (cell in slot.shape.cellsAt(slot.x, slot.y)) board[cell.x, cell.y] = null
            slots += slot
            previousTile = kind
        }
        slots.reverse()
        val slotCells = slots.flatMap { it.shape.cellsAt(it.x, it.y) }.toSet()
        val lowestSlotRow = slotCells.minOfOrNull { it.y } ?: 0

        // 3. No row may start full: punch a buried hole (never directly under a slot) into each full row.
        for (y in 0 until board.height) {
            if (!board.isRowFull(y)) continue
            val buried = (0 until width).filter { x -> y + 1 < board.height && board[x, y + 1] != null }
            val pool = if (buried.isEmpty()) (0 until width).filter { TetrisCell(it, y + 1) !in slotCells } else buried
            if (pool.isEmpty()) return null
            board[pool[rng.nextModulo(pool.size)], y] = null
        }

        // 4. Organic noise: occasional second hole deep in the stack, below the carved area.
        if (lowestSlotRow > 1) {
            for (y in 0 until lowestSlotRow - 1) {
                if (!rng.chance(0.3)) continue
                val buried = (0 until width).filter { board[it, y] != null && board[it, y + 1] != null }
                if (buried.isNotEmpty()) board[buried[rng.nextModulo(buried.size)], y] = null
            }
        }

        // 5. Verify: nothing over the line, no full rows, and the canonical order replays to a win (line
        //    clears included, since they shift the stack).
        val pieces = slots.map { it.shape }
        val columns = slots.map { it.x }
        if (TetrisRules.overflows(board, TetrisPuzzle.DANGER_ROW) ||
            (0 until board.height).any { board.isRowFull(it) } ||
            !TetrisRules.replay(board, pieces, columns, TetrisPuzzle.DANGER_ROW)
        ) return null
        return Triple(board, pieces, columns)
    }

    /**
     * Every (shape, column) whose cells sit at the very top of their columns, are all filled, and rest on
     * something once removed, i.e. a straight hard drop would land exactly there.
     */
    private fun carveCandidates(board: TetrisBoard): List<Slot> {
        val result = mutableListOf<Slot>()
        for (shape in TetrisShape.all) {
            for (x in 0..(board.width - shape.width)) {
                // Align the piece's top in its first column with that column's surface.
                val span0 = shape.columnSpan(0)
                val y = board.columnHeight(x) - 1 - span0.second
                if (y < 0) continue
                var valid = true
                var rests = false
                for (dx in 0 until shape.width) {
                    val (bottom, top) = shape.columnSpan(dx)
                    if (board.columnHeight(x + dx) != y + top + 1) {
                        valid = false
                        break
                    }
                    for (dy in bottom..top) if (board[x + dx, y + dy] == null) valid = false
                    if (!valid) break
                    if (board.isSolid(x + dx, y + bottom - 1)) rests = true
                }
                if (valid && rests) result += Slot(shape, x, y)
            }
        }
        return result
    }

    // Fallback

    /**
     * Trivial but valid layout, used only if carving fails repeatedly: a stack with a four-deep well in
     * the left column, and vertical I-pieces. The first one clears four lines.
     */
    private fun fallbackPuzzle(count: Int): Triple<TetrisBoard, List<TetrisShape>, List<Int>> {
        val board = TetrisBoard(TetrisPuzzle.WIDTH, TetrisPuzzle.HEIGHT)
        for (y in 0 until 6) {
            for (x in 1 until TetrisPuzzle.WIDTH) {
                if (!(y >= 4 && x == TetrisPuzzle.WIDTH - 1)) board[x, y] = TetrisTile.GARBAGE
            }
        }
        val vertical = TetrisShape.all[1]
        return Triple(board, List(count) { vertical }, List(count) { 0 })
    }
}
