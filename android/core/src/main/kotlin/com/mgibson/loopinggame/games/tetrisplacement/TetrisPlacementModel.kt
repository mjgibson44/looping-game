package com.mgibson.loopinggame.games.tetrisplacement

import com.mgibson.loopinggame.core.SeededRNG
import kotlin.math.max
import kotlin.math.min

/** Game state for Block Fit: the current piece sweeps across the top; Drop hard-drops it. */
class TetrisPlacementModel private constructor(
    val puzzle: TetrisPuzzle,
    board: TetrisBoard,
    private var extraRNG: SeededRNG,
) {
    enum class Outcome { PLAYING, WON, LOST }

    sealed class Phase {
        /** Sweeping left/right in the spawn zone. */
        data object Aiming : Phase()
        /** Falling toward `targetY`; `y` is the current (fractional) row of the piece's bottom. */
        data class Falling(val y: Double, val targetY: Int) : Phase()
        data object Done : Phase()
    }

    constructor(puzzle: TetrisPuzzle) : this(puzzle, puzzle.board.copy(), SeededRNG(puzzle.extraPieceSeed)) {
        dealAhead()
        spawn()
    }

    /** The stack so far. Don't change it: it's the model's own (use `copy()` first). */
    var board: TetrisBoard = board
        private set
    var pieceIndex = 0
        private set
    /** Left column of the current piece. */
    var x = 0
        private set
    var direction = 1
        private set
    var phase: Phase = Phase.Aiming
        private set
    var outcome: Outcome = Outcome.PLAYING
        private set
    var linesCleared = 0
        private set
    private var stepTimer = 0.0
    /** Every piece dealt so far: the carved puzzle pieces, then random ones. */
    var pieces: List<TetrisShape> = puzzle.pieces
        private set
    /** Column before the most recent sweep step, and how long ago that step happened. */
    private var previousX: Int? = null
    private var timeSinceAdvance = Double.POSITIVE_INFINITY
    /** Sweep steps left to wait at the wall before bouncing. */
    private var wallPause = 0

    fun copy(): TetrisPlacementModel = TetrisPlacementModel(puzzle, board.copy(), extraRNG.copy()).also {
        it.pieceIndex = pieceIndex
        it.x = x
        it.direction = direction
        it.phase = phase
        it.outcome = outcome
        it.linesCleared = linesCleared
        it.stepTimer = stepTimer
        it.pieces = pieces
        it.previousX = previousX
        it.timeSinceAdvance = timeSinceAdvance
        it.wallPause = wallPause
    }

    val current: TetrisShape? get() = pieces.getOrNull(pieceIndex)

    /** The next few pieces after the current one. */
    val upcoming: List<TetrisShape> get() = pieces.drop(pieceIndex + 1).take(puzzle.previewCount)

    /** Pieces dropped so far, counting the one that ended the game. */
    val piecesUsed: Int get() = if (outcome == Outcome.PLAYING) pieceIndex else pieceIndex + 1

    /**
     * Points duel quality. A win scores pieces used against the carved solution (matching it, or beating
     * it, is full marks); a loss scores the share of the required lines cleared.
     */
    val quality: Double
        get() = when (outcome) {
            Outcome.PLAYING -> 0.0
            Outcome.WON -> winQuality(piecesUsed, puzzle.solutionLength)
            Outcome.LOST -> lossQuality(linesCleared, puzzle.requiredLines)
        }

    val spawnY: Int get() = TetrisPuzzle.HEIGHT - (current?.height ?: 0)

    /** Row the current piece would land on if dropped now. */
    val landingY: Int?
        get() {
            val current = current ?: return null
            if (phase != Phase.Aiming) return null
            return board.landingY(current, x, spawnY)
        }

    /** Current (fractional) bottom row of the falling or aiming piece. */
    val pieceY: Double
        get() = when (val p = phase) {
            is Phase.Falling -> p.y
            else -> spawnY.toDouble()
        }

    fun step(dt: Double) {
        val current = current
        if (outcome != Outcome.PLAYING || current == null) return
        when (val p = phase) {
            Phase.Aiming -> {
                timeSinceAdvance += dt
                stepTimer += dt
                while (stepTimer >= puzzle.stepInterval) {
                    stepTimer -= puzzle.stepInterval
                    // A long frame can run past the move: count the leftover as time since it happened.
                    if (advance(current.width)) timeSinceAdvance = stepTimer
                }
            }
            is Phase.Falling -> {
                val next = p.y - dt * FALL_SPEED
                if (next <= p.targetY) lock(p.targetY) else phase = Phase.Falling(next, p.targetY)
            }
            Phase.Done -> Unit
        }
    }

    /** Moves one column, pausing at the walls and then bouncing off them. Returns whether it moved. */
    fun advance(width: Int): Boolean {
        val maxX = TetrisPuzzle.WIDTH - width
        if (maxX <= 0) return false
        if (wallPause > 0) {
            wallPause -= 1
            return false
        }
        var next = x + direction
        if (next < 0 || next > maxX) {
            direction = -direction
            next = x + direction
        }
        val reachesWall = next == 0 || next == maxX
        // A tap just as the piece reaches a wall is aimed at the wall: it's about to stay there, so don't
        // pull the drop back a column the way the touch-latency grace normally does.
        previousX = if (reachesWall) null else x
        timeSinceAdvance = 0.0
        wallPause = if (reachesWall) WALL_PAUSE_STEPS else 0
        x = next
        return true
    }

    /** Starts the hard drop. Returns false if ignored (already falling or game over). */
    fun drop(): Boolean {
        if (outcome != Outcome.PLAYING || phase != Phase.Aiming) return false
        val previous = previousX
        if (previous != null && timeSinceAdvance < DROP_GRACE_WINDOW) x = previous
        val landing = landingY ?: return false
        phase = Phase.Falling(spawnY.toDouble(), landing)
        return true
    }

    private fun lock(y: Int) {
        val current = current ?: return
        board.place(current, x, y)
        linesCleared += board.clearFullRows().size
        if (TetrisRules.overflows(board, TetrisPuzzle.DANGER_ROW)) {
            phase = Phase.Done
            outcome = Outcome.LOST
            return
        }
        if (linesCleared >= puzzle.requiredLines) {
            phase = Phase.Done
            outcome = Outcome.WON
            return
        }
        pieceIndex += 1
        dealAhead()
        spawn()
    }

    /** Keeps the queue stocked: once the carved pieces run out, random ones follow. */
    private fun dealAhead() {
        while (pieces.size < pieceIndex + 1 + puzzle.previewCount) {
            var next = extraRNG.pick(TetrisShape.all)
            // Avoid dealing the same kind twice in a row.
            val last = pieces.lastOrNull()
            if (last != null && next.tile == last.tile) next = extraRNG.pick(TetrisShape.all)
            pieces = pieces + next
        }
    }

    private fun spawn() {
        val current = current ?: return
        val fromLeft = puzzle.startsFromLeft[pieceIndex % max(1, puzzle.startsFromLeft.size)]
        x = if (fromLeft) 0 else TetrisPuzzle.WIDTH - current.width
        direction = if (fromLeft) 1 else -1
        stepTimer = 0.0
        wallPause = 0
        previousX = null
        timeSinceAdvance = Double.POSITIVE_INFINITY
        phase = Phase.Aiming
        if (!board.fits(current, x, spawnY)) {
            phase = Phase.Done
            outcome = Outcome.LOST
        }
    }

    companion object {
        /** Rows per second during the hard-drop animation. */
        const val FALL_SPEED = 50.0
        /**
         * A drop this soon after a sweep step uses the column before the step: one 60 Hz frame, so a tap
         * that arrives before the new column could have reached the screen still lands where the player
         * saw it. Any longer and a tap on a piece that is visibly in its new column drops it back in the
         * old one.
         */
        const val DROP_GRACE_WINDOW = 1.0 / 60.0
        /**
         * Extra sweep steps the piece waits at a wall before bouncing back, so the edge columns are as
         * easy to hit as the ones in the middle.
         */
        const val WALL_PAUSE_STEPS = 1

        fun winQuality(piecesUsed: Int, solutionLength: Int): Double =
            min(1.0, max(1, solutionLength).toDouble() / max(1, piecesUsed))

        fun lossQuality(linesCleared: Int, requiredLines: Int): Double {
            if (requiredLines <= 0) return 0.0
            return min(1.0, max(0.0, linesCleared.toDouble() / requiredLines))
        }
    }
}
