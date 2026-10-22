package com.mgibson.loopinggame.games.ledges

import kotlin.math.max
import kotlin.math.min

/**
 * You ride the column you're on and move it up and down a level at a time. When its edge
 * reaches you it must be level with the next column; then you step across, that column becomes
 * yours to move, and the one behind stays where you left it. Wins once the last edge is crossed.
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
        if (next !in 0 until puzzle.levels) return false
        previousLevel = level
        movedAt = time
        level = next
        return true
    }

    fun step(dt: Double) {
        if (outcome != Outcome.PLAYING) return
        time += dt
        while (column < lastColumn && time >= puzzle.edgeTime(column)) {
            if (level != puzzle.heights[column + 1]) {
                crashedEdge = column
                outcome = Outcome.LOST
                return
            }
            leftHeights = leftHeights + level
            column += 1
            previousLevel = level
        }
        if (column == lastColumn && time >= puzzle.finishTime) outcome = Outcome.WON
    }

    /**
     * The height to draw for column `index`: yours slides to its new level, the ones behind
     * stay where you left them, the ones ahead are fixed.
     */
    fun drawnHeight(index: Int): Double {
        if (index < column) return leftHeights[index].toDouble()
        if (index != column) return puzzle.heights[index].toDouble()
        val t = min(1.0, max(0.0, (time - movedAt) / LedgesTuning.MOVE_TIME))
        return previousLevel + (level - previousLevel) * t
    }
}
