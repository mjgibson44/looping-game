package com.mgibson.loopinggame.games.ledges

import kotlin.math.max
import kotlin.math.min

/**
 * You ride the column you're on and move it up and down a level at a time. When its edge
 * reaches you it must be level with the next column; then you step across, that column becomes
 * yours to move, and the one behind stays where you left it. Wins once the last edge is crossed.
 * At a fork your height picks the lane; the dead-end lane ends in a wall.
 */
class LedgesModel(val puzzle: LedgesPuzzle) {
    enum class Outcome { PLAYING, WON, LOST }

    var time: Double = 0.0
        private set
    /** The column you're standing on. */
    var column = 0
        private set
    /** Your column's height. */
    var level: Int = puzzle.heights[0]
        private set
    /** Heights the columns behind you were left at. */
    var leftHeights: List<Int> = emptyList()
        private set
    /** The edge you crashed into, if you did. */
    var crashedEdge: Int? = null
        private set
    /** Whether you took the dead-end lane at the fork. */
    var onDeadEnd = false
        private set
    var outcome: Outcome = Outcome.PLAYING
        private set
    /** For drawing the slide: the level before the last move, and when it happened. */
    var previousLevel: Int = level
        private set
    var movedAt: Double = -1.0
        private set

    val lastColumn: Int get() = puzzle.heights.size - 1

    /** Edges crossed so far. */
    val edgesCrossed: Int get() = column

    /** Moves your column up (`1`) or down (`-1`) a level. Returns whether it moved. */
    fun move(direction: Int): Boolean {
        if (outcome != Outcome.PLAYING || column >= lastColumn) return false
        val next = level + direction
        if (next !in puzzle.levelRange(column, onDeadEnd)) return false
        previousLevel = level
        movedAt = time
        level = next
        return true
    }

    fun step(dt: Double) {
        if (outcome != Outcome.PLAYING) return
        time += dt
        while (column < lastColumn && time >= puzzle.edgeTime(column)) {
            val next = column + 1
            var dead = onDeadEnd
            val fork = puzzle.fork
            if (fork != null && next == fork.column && level == fork.deadHeight) dead = true
            if (level != height(next, dead)) {
                crashedEdge = column
                outcome = Outcome.LOST
                return
            }
            onDeadEnd = dead
            leftHeights = leftHeights + level
            column += 1
            previousLevel = level
        }
        if (column == lastColumn && time >= puzzle.finishTime) outcome = Outcome.WON
    }

    /** The fixed height of column `index` in a lane, or null for the dead-end lane's wall. */
    private fun height(index: Int, dead: Boolean): Int? {
        val fork = puzzle.fork
        if (!dead || fork == null) return puzzle.heights[index]
        return if (index == fork.column) fork.deadHeight else null
    }

    /**
     * The height to draw for column `index` (in the dead-end lane with `dead`): yours slides to its new
     * level, the ones behind stay where you left them, the ones ahead are fixed.
     */
    fun drawnHeight(index: Int, dead: Boolean = false): Double {
        val fixed = (height(index, dead) ?: 0).toDouble()
        val ridden = if (puzzle.fork?.contains(index) == true) onDeadEnd else false
        if (dead != ridden) return fixed
        if (index < column) return leftHeights[index].toDouble()
        if (index != column) return fixed
        val t = min(1.0, max(0.0, (time - movedAt) / LedgesTuning.MOVE_TIME))
        return previousLevel + (level - previousLevel) * t
    }
}
