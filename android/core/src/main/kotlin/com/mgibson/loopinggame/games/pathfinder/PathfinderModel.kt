package com.mgibson.loopinggame.games.pathfinder

import kotlin.math.max
import kotlin.math.min

/**
 * Turn-based: every move turns (or not) and steps one cell. Stepping into a rock or off the grid loses,
 * as does running out of moves before reaching the goal. Reaching the goal in the fewest possible moves
 * (par) earns a bonus.
 */
class PathfinderModel(val puzzle: PathfinderPuzzle) {
    enum class Outcome { PLAYING, WON, LOST }
    enum class Loss { CRASHED, OUT_OF_MOVES }

    var cell: PathfinderPuzzle.Cell = puzzle.start
        private set
    var heading: PathfinderHeading = puzzle.startHeading
        private set
    /** Cells visited so far, starting with the start cell. */
    var trail: List<PathfinderPuzzle.Cell> = listOf(puzzle.start)
        private set
    var moves = 0
        private set
    /** The rock (or off-grid cell) the player ran into. */
    var crashCell: PathfinderPuzzle.Cell? = null
        private set
    var outcome: Outcome = Outcome.PLAYING
        private set
    var loss: Loss? = null
        private set
    /** Whether par (the fewest possible moves) can still be made from here. */
    var canMakePar = true
        private set

    val movesLeft: Int get() = puzzle.moveLimit - moves

    /** Won in exactly the fewest possible moves. */
    val madePar: Boolean get() = outcome == Outcome.WON && moves == puzzle.shortest

    /**
     * Points duel quality (the moves half; the duel adds speed). A win in par is 1, falling linearly to
     * 0 at the move limit; a loss is 0.
     */
    val quality: Double
        get() = if (outcome != Outcome.WON) 0.0 else movesQuality(moves, puzzle.shortest, puzzle.moveLimit)

    fun move(move: PathfinderMove) {
        if (outcome != Outcome.PLAYING) return
        heading = heading.applying(move)
        val next = cell.moved(heading)
        moves++
        if (puzzle.isBlocked(next)) {
            canMakePar = false
            crashCell = next
            loss = Loss.CRASHED
            outcome = Outcome.LOST
            return
        }
        cell = next
        trail = trail + next
        if (canMakePar) {
            // Still on a shortest route only if the rest of the way is exactly what par leaves.
            val rest = PathfinderGenerator.solve(puzzle, cell, heading)?.size
            canMakePar = rest != null && moves + rest == puzzle.shortest
        }
        if (cell == puzzle.goal) {
            outcome = Outcome.WON
        } else if (movesLeft == 0) {
            canMakePar = false
            loss = Loss.OUT_OF_MOVES
            outcome = Outcome.LOST
        }
    }

    companion object {
        /** Seconds awarded for reaching the goal in par. */
        const val PAR_BONUS = 2.0

        fun movesQuality(moves: Int, shortest: Int, moveLimit: Int): Double {
            val quality = 1 - (moves - shortest).toDouble() / max(1, moveLimit - shortest).toDouble()
            return min(1.0, max(0.0, quality))
        }
    }
}
