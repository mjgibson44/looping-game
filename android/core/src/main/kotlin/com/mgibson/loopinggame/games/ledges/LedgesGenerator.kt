package com.mgibson.loopinggame.games.ledges

import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier

/**
 * A row of columns scrolling past. You ride on the column you're on and move it up and down;
 * at each edge it has to be level with the next column.
 */
data class LedgesPuzzle(
    /** Each column's height, in levels (0 is the lowest). You start on column 0. */
    val heights: List<Int>,
    /** Heights run 0 until levels. */
    val levels: Int,
    /** Seconds between edges: how long each column takes to scroll past. */
    val columnTime: Double,
    /** Seconds on the first column before its edge arrives. */
    val leadIn: Double = LedgesTuning.LEAD_IN,
    /** Where the course splits in two, if it does (from tier 4). */
    val fork: LedgesFork? = null,
) {
    /** Time at which the edge after column `index` reaches you. */
    fun edgeTime(after: Int): Double = leadIn + after * columnTime

    /** When the last edge has been crossed and the round is won. */
    val finishTime: Double get() = edgeTime(heights.size - 2) + LedgesTuning.FINISH_TAIL

    /**
     * The levels column `index` can be moved through: all of them, or one lane's at a fork. `dead`
     * picks the dead-end lane.
     */
    fun levelRange(index: Int, dead: Boolean = false): IntRange {
        val fork = fork
        if (fork == null || !fork.contains(index)) return 0 until levels
        return if (fork.isUpper(dead)) fork.upperBottom until levels else 0..fork.lowerTop
    }
}

/**
 * A split in the course: from `column` it runs in two lanes, one low and one high, with a gap between
 * them. Your height at the edge into `column` picks the lane. The route in `heights` is the lane that
 * goes on; the other has one column (`deadHeight`) and then a wall.
 */
data class LedgesFork(
    /** The first column after the split. */
    val column: Int,
    /** The dead-end lane's one column. */
    val deadHeight: Int,
    val deadIsUpper: Boolean,
    /** The low lane runs 0..lowerTop, the high lane upperBottom until levels. */
    val lowerTop: Int,
    val upperBottom: Int,
) {
    /** Where the dead-end lane's wall stands. The lane that goes on stays in its lane up to here. */
    val wallColumn: Int get() = column + 1

    fun contains(index: Int): Boolean = index in column..wallColumn

    /** Whether a lane is the high one. */
    fun isUpper(dead: Boolean): Boolean = dead == deadIsUpper
}

object LedgesTuning {
    /**
     * Seconds on the first column before its edge arrives (from tier 3; the first tiers give longer
     * to get oriented, see `LedgesGenerator.Settings.leadIn`).
     */
    const val LEAD_IN = 0.5
    /** Edges at the start where the next column is already level, so there's a moment to get ready. */
    const val FREE_EDGES = 2
    /** Seconds after stepping onto the last column before the round is won. */
    const val FINISH_TAIL = 0.3
    /** Seconds the platform takes to slide to a new level (drawing only). */
    const val MOVE_TIME = 0.08
}

object LedgesGenerator {
    data class Settings(
        val levels: Int,
        /** Columns after the free lead-up (the course has `FREE_EDGES` more). */
        val columns: Int,
        val columnTime: Double,
        /** Largest change in height from one column to the next. */
        val maxStep: Int,
        /** Chance the next column is the same height (leave it where it is). */
        val sameChance: Double,
        /** Seconds on the first column before its edge arrives. */
        val leadIn: Double = LedgesTuning.LEAD_IN,
        /** Whether the course splits once, with one lane hitting a dead end. */
        val fork: Boolean = false,
    )

    /**
     * Per-tier settings. Edit here to tune. Every round ends within the reward minus 3 seconds.
     * The first two tiers start with a longer ride on the first column, so there's time to see what's
     * coming, and scroll a little slower. From tier 4 the course splits once, in its second half.
     */
    fun settings(tier: Tier): Settings =
        //                 levels  columns  seconds/column  max step  same  lead-in
        tier.pick(
            /* tier 1 */ Settings(5, 8, 0.66, 2, 0.15, 1.3),
            /* tier 2 */ Settings(5, 9, 0.58, 2, 0.15, 1.0),
            /* tier 3 */ Settings(5, 10, 0.53, 2, 0.12),
            /* tier 4 */ Settings(6, 11, 0.5, 2, 0.12, fork = true),
            /* tier 5 */ Settings(6, 12, 0.47, 2, 0.1, fork = true),
            /* tier 6 */ Settings(6, 13, 0.44, 2, 0.08, fork = true),
        )

    fun settings(difficulty: Double): Settings = settings(Tier.of(difficulty))

    fun make(difficulty: Double, rng: SeededRNG): LedgesPuzzle {
        val s = settings(difficulty)
        val count = s.columns + LedgesTuning.FREE_EDGES
        // A fork goes in the second half, with a normal column on either side of it: one before it, at a
        // height between the lanes, and at least one after the lanes join again, which starts at a height
        // in the lane that goes on.
        var forkColumn: Int? = null
        var deadIsUpper = false
        if (s.fork) {
            forkColumn = rng.nextInt(maxOf(LedgesTuning.FREE_EDGES + 3, count / 2)..count - 3)
            deadIsUpper = rng.chance(0.5)
        }
        val lowerTop = s.levels / 2 - 2
        val upperBottom = s.levels / 2 + 1
        /** The levels the route's column `index` must sit in. */
        fun range(index: Int): IntRange {
            val f = forkColumn ?: return 0 until s.levels
            return when (index) {
                f - 1 -> lowerTop + 1 until upperBottom
                // The lane's two columns, and the first one after it: you reach that from inside the lane.
                in f..f + 2 -> if (deadIsUpper) 0..lowerTop else upperBottom until s.levels
                else -> 0 until s.levels
            }
        }
        fun steps(previous: Int, range: IntRange): List<Int> =
            (1..s.maxStep).flatMap { listOf(previous - it, previous + it) }.filter { it in range }

        // A level lead-up, then the course proper.
        val start = rng.nextInt(1 until s.levels - 1)
        val heights = MutableList(LedgesTuning.FREE_EDGES + 1) { start }
        for (index in heights.size until count) {
            val previous = heights[index - 1]
            val allowed = range(index)
            // The first edge after the lead-up always needs a move, so standing still never wins.
            if (index > LedgesTuning.FREE_EDGES + 1 && previous in allowed && rng.chance(s.sameChance)) {
                heights.add(previous)
                continue
            }
            val options = steps(previous, allowed)
            heights.add(options[rng.nextModulo(options.size)])
        }
        val fork = forkColumn?.let { f ->
            val deadRange = if (deadIsUpper) upperBottom until s.levels else 0..lowerTop
            val options = steps(heights[f - 1], deadRange)
            LedgesFork(f, options[rng.nextModulo(options.size)], deadIsUpper, lowerTop, upperBottom)
        }
        return LedgesPuzzle(heights.toList(), s.levels, s.columnTime, s.leadIn, fork)
    }
}
