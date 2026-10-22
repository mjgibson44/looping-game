package com.mgibson.loopinggame.games.stacker

import com.mgibson.loopinggame.core.MiniGameRules
import com.mgibson.loopinggame.core.roundToIntAway
import kotlin.math.max
import kotlin.math.min

/**
 * Game state for Stacker. Plain value logic so it can be simulated in tests. Its collections are
 * read-only lists that get replaced (never changed in place), so [copy] is a true value copy, like the
 * Swift struct.
 */
class StackerModel(
    val puzzle: StackerPuzzle,
    /** Expert (Timed or Lives): the block doesn't bounce back, so carrying it past the far edge loses. */
    val hardcore: Boolean,
) {
    enum class Outcome { PLAYING, WON, LOST }

    /** A horizontal run of cells on one row. */
    data class Segment(val left: Int, val width: Int) {
        val right: Int get() = left + width - 1

        fun contains(column: Int) = column in left..right
    }

    /** A cell cut off by a misaligned drop. Kept briefly so the view can animate it falling away. */
    data class TrimmedCell(val column: Int, val row: Int, val age: Double)

    /** Result of a single drop, for haptics and tests. */
    data class DropResult(val kept: Int, val trimmed: Int)

    constructor(puzzle: StackerPuzzle, rules: MiniGameRules = MiniGameRules.standard) :
        this(puzzle, rules.hardcore || rules.expert)

    /** Placed segments, index = row. */
    var placed: List<Segment> = emptyList()
        private set
    /**
     * Continuous travel of the moving block in cells, between 0 and `COLUMNS - width`. It's only used for
     * timing: the block is drawn, and drops, at the nearest whole cell ([current]).
     */
    var position: Double = 0.0
        private set
    /** Width of the moving block. */
    var width: Int = 0
        private set
    /** +1 moving right, −1 moving left. */
    var direction: Int = 1
        private set
    var trimmed: List<TrimmedCell> = emptyList()
        private set
    var outcome: Outcome = Outcome.PLAYING
        private set
    /** True until a drop trims a cell. A win that is still perfect earns [PERFECT_BONUS]. */
    var isPerfect = true
        private set
    /** Hardcore: the round was lost by carrying the block off the far edge. */
    var ranOff = false
        private set
    /** Kept / dropped width of each drop that landed, in row order (the Points measure). */
    var keptShares: List<Double> = emptyList()
        private set

    init {
        spawn(0, puzzle.scheduledWidth(0))
    }

    /** A value copy, so a test can try a move without changing this model. */
    fun copy(): StackerModel = StackerModel(puzzle, hardcore).also {
        it.placed = placed
        it.position = position
        it.width = width
        it.direction = direction
        it.trimmed = trimmed
        it.outcome = outcome
        it.isPerfect = isPerfect
        it.ranOff = ranOff
        it.keptShares = keptShares
    }

    /** Row the moving block is on. */
    val row: Int get() = placed.size

    /** Seconds per one-cell step right now. */
    val stepInterval: Double get() = puzzle.stepInterval(row)

    private val maxLeft: Double get() = (StackerPuzzle.COLUMNS - width).toDouble()

    /**
     * The cells the block occupies on screen, which is exactly what a drop right now would lock. It jumps
     * one cell per step interval (spending one interval on each edge cell too).
     */
    val current: Segment get() = Segment(position.roundToIntAway(), width)

    /** The perfect-run bonus this round earned: [PERFECT_BONUS] once it's won without a trim, else 0. */
    val earnedBonus: Double get() = if (outcome == Outcome.WON && isPerfect) PERFECT_BONUS else 0.0

    /**
     * Points quality (`MiniGameContext.score`): on a win the average share of each drop kept (1 for a
     * stack with nothing trimmed); otherwise the share of the rows stacked.
     */
    val quality: Double
        get() {
            if (outcome != Outcome.WON) return min(1.0, placed.size.toDouble() / StackerPuzzle.ROWS)
            if (keptShares.isEmpty()) return 1.0
            return keptShares.sum() / keptShares.size
        }

    /** True while anything still needs per-frame updates (movement or trimmed cells fading). */
    val isAnimating: Boolean get() = outcome == Outcome.PLAYING || trimmed.isNotEmpty()

    fun step(dt: Double) {
        if (trimmed.isNotEmpty()) {
            trimmed = trimmed.map { it.copy(age = it.age + dt) }.filter { it.age < TRIM_LIFETIME }
        }
        if (outcome != Outcome.PLAYING) return
        move(dt / stepInterval)
    }

    /**
     * Advances the block's travel by `cells` along its direction, bouncing off the edges (or, in hardcore,
     * running off the far one).
     */
    fun move(cells: Double) {
        if (maxLeft <= 0 || outcome != Outcome.PLAYING) return
        position += direction * cells
        if (hardcore) {
            // The edge cell is drawn while the travel is within half a cell of it, so past that the block
            // has had its full step on the last cell.
            if (position > maxLeft + 0.5 || position < -0.5) runOff()
            return
        }
        while (position < 0 || position > maxLeft) {
            if (position > maxLeft) {
                position = 2 * maxLeft - position
                direction = -1
            } else {
                position = -position
                direction = 1
            }
        }
    }

    /** Hardcore: the block went past the far edge without being dropped, so it falls away and loses. */
    private fun runOff() {
        val edge = Segment(if (direction > 0) maxLeft.toInt() else 0, width)
        position = edge.left.toDouble()
        trimmed = trimmed + (edge.left..edge.right).map { TrimmedCell(it, row, 0.0) }
        isPerfect = false
        ranOff = true
        outcome = Outcome.LOST
    }

    /** Locks the moving block where it's drawn, trimming any overhang. */
    fun drop(): DropResult? {
        if (outcome != Outcome.PLAYING) return null
        val row = this.row
        val dropped = current
        var kept = dropped
        placed.lastOrNull()?.let { below ->
            val left = max(dropped.left, below.left)
            val right = min(dropped.right, below.right)
            kept = Segment(left, max(0, right - left + 1))
        }

        trimmed = trimmed + (dropped.left..dropped.right)
            .filter { kept.width == 0 || !kept.contains(it) }
            .map { TrimmedCell(it, row, 0.0) }
        val result = DropResult(kept.width, dropped.width - kept.width)
        if (result.trimmed > 0) isPerfect = false

        if (kept.width <= 0) {
            outcome = Outcome.LOST
            return result
        }
        keptShares = keptShares + kept.width.toDouble() / dropped.width
        placed = placed + kept
        if (placed.size == StackerPuzzle.ROWS) {
            outcome = Outcome.WON
            return result
        }
        spawn(placed.size, min(puzzle.scheduledWidth(placed.size), kept.width))
        return result
    }

    private fun spawn(row: Int, width: Int) {
        val fromLeft = puzzle.startsFromLeft[row % puzzle.startsFromLeft.size]
        val left = if (fromLeft) 0 else StackerPuzzle.COLUMNS - width
        position = left.toDouble()
        this.width = width
        direction = if (fromLeft) 1 else -1
    }

    companion object {
        const val TRIM_LIFETIME = 0.5
        /** Seconds awarded for stacking every row without trimming a single cell. */
        const val PERFECT_BONUS = 3.0
    }
}
