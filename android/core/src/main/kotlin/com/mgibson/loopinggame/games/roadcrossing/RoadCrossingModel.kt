package com.mgibson.loopinggame.games.roadcrossing

import kotlin.math.max
import kotlin.math.min

enum class RoadCrossingMove(val rows: Int, val columns: Int) {
    FORWARD(1, 0),
    LEFT(0, -1),
    RIGHT(0, 1),
}

/**
 * Road crossing with hops forward and sideways between cells (never back). Deterministic for a given
 * sequence of [step] and moves.
 */
class RoadCrossingModel(val puzzle: RoadCrossingPuzzle) {
    enum class Outcome { PLAYING, WON, LOST }

    var time = 0.0
        private set
    /** The cell the player is in or hopping to. During a hop this is already the target cell. */
    var row = 0
        private set
    var column = RoadCrossingTuning.START_COLUMN
        private set
    /** The hop in progress, if any. */
    var currentMove: RoadCrossingMove? = null
        private set
    var moveStartTime: Double? = null
        private set
    /** Moves tapped while already hopping; each starts the moment the previous one lands. */
    var queuedMoves: List<RoadCrossingMove> = emptyList()
        private set
    var outcome = Outcome.PLAYING
        private set
    /** Set the moment the player touches the bonus diamond. It is then gone. */
    var bonusCollected = false
        private set

    val isMoving: Boolean get() = moveStartTime != null

    /** 0...1 progress of the current hop (1 when standing still). */
    val hopProgress: Double
        get() {
            val start = moveStartTime ?: return 1.0
            return min(1.0, max(0.0, (time - start) / RoadCrossingTuning.HOP_TIME))
        }

    /** The cell being left by the current hop (the current cell when standing still). */
    private val fromRow: Int get() = row - (currentMove?.rows ?: 0)
    private val fromColumn: Int get() = column - (currentMove?.columns ?: 0)

    /**
     * For the first half of a hop the player still counts as being in the cell being left, then in the
     * cell being entered. Matches where the player is drawn.
     */
    private val inFirstHalf: Boolean get() = isMoving && hopProgress < 0.5

    /** The lane that can hit the player. */
    val collisionRow: Int get() = if (inFirstHalf) fromRow else row

    /** The player's x for collisions (a cell centre). */
    val playerX: Double get() = RoadCrossingTuning.x(if (inFirstHalf) fromColumn else column)

    private val eased: Double
        get() {
            val p = hopProgress
            return p * p * (3 - 2 * p)
        }

    /** Continuous position for drawing. */
    val visualRow: Double get() = fromRow + (row - fromRow) * eased
    val visualX: Double get() = RoadCrossingTuning.x(fromColumn) + (column - fromColumn) * eased

    /** Forward hop (kept for the bot and tests). */
    fun hop() = move(RoadCrossingMove.FORWARD)

    /** Hops one cell. Moves off the board (past the side columns) are ignored. */
    fun move(move: RoadCrossingMove) {
        if (outcome != Outcome.PLAYING) return
        // Where the player will be once the queue has played out.
        var landingRow = row
        var landingColumn = column
        for (queued in queuedMoves) {
            landingRow += queued.rows
            landingColumn += queued.columns
        }
        val targetRow = landingRow + move.rows
        val targetColumn = landingColumn + move.columns
        if (targetRow !in 0..puzzle.goalRow || targetColumn !in 0 until RoadCrossingTuning.COLUMNS) return
        if (isMoving) {
            if (queuedMoves.size < MAX_QUEUED_MOVES) queuedMoves = queuedMoves + move
            return
        }
        start(move)
    }

    private fun start(move: RoadCrossingMove) {
        row += move.rows
        column += move.columns
        currentMove = move
        moveStartTime = time
    }

    fun step(dt: Double) {
        if (outcome != Outcome.PLAYING) return
        time += dt
        val start = moveStartTime
        if (start != null && time - start >= RoadCrossingTuning.HOP_TIME) {
            moveStartTime = null
            currentMove = null
            if (row == puzzle.goalRow) {
                outcome = Outcome.WON
                return
            }
            if (queuedMoves.isNotEmpty()) {
                val next = queuedMoves.first()
                queuedMoves = queuedMoves.drop(1)
                start(next)
            }
        }
        val lane = puzzle.lanes[collisionRow]
        if (lane.isBlocked(time, playerX)) {
            outcome = Outcome.LOST
            return
        }
        if (!bonusCollected && lane.touchesBonus(time, playerX)) {
            bonusCollected = true
        }
    }

    companion object {
        const val MAX_QUEUED_MOVES = 10
    }
}
