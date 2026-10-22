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
) {
    /** Time at which the edge after column `index` reaches you. */
    fun edgeTime(after: Int): Double = leadIn + after * columnTime

    /** When the last edge has been crossed and the round is won. */
    val finishTime: Double get() = edgeTime(heights.size - 2) + LedgesTuning.FINISH_TAIL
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
    )

    /**
     * Per-tier settings. Edit here to tune. Every round ends within the reward minus 3 seconds.
     * The first two tiers start with a longer ride on the first column, so there's time to see what's
     * coming, and scroll a little slower.
     */
    fun settings(tier: Tier): Settings =
        //                 levels  columns  seconds/column  max step  same  lead-in
        tier.pick(
            /* tier 1 */ Settings(5, 8, 0.66, 2, 0.15, 1.3),
            /* tier 2 */ Settings(5, 9, 0.58, 2, 0.15, 1.0),
            /* tier 3 */ Settings(5, 10, 0.53, 2, 0.12),
            /* tier 4 */ Settings(6, 11, 0.5, 2, 0.12),
            /* tier 5 */ Settings(6, 12, 0.47, 2, 0.1),
            /* tier 6 */ Settings(6, 13, 0.44, 2, 0.08),
        )

    fun settings(difficulty: Double): Settings = settings(Tier.of(difficulty))

    fun make(difficulty: Double, rng: SeededRNG): LedgesPuzzle {
        val s = settings(difficulty)
        // A level lead-up, then the course proper.
        val start = rng.nextInt(1 until s.levels - 1)
        val heights = MutableList(LedgesTuning.FREE_EDGES + 1) { start }
        for (index in heights.size until s.columns + LedgesTuning.FREE_EDGES) {
            val previous = heights[index - 1]
            // The first edge after the lead-up always needs a move, so standing still never wins.
            if (index > LedgesTuning.FREE_EDGES + 1 && rng.chance(s.sameChance)) {
                heights.add(previous)
                continue
            }
            val options = (1..s.maxStep).flatMap { listOf(previous - it, previous + it) }.filter { it in 0 until s.levels }
            heights.add(options[rng.nextInt(options.size)])
        }
        return LedgesPuzzle(heights.toList(), s.levels, s.columnTime, s.leadIn)
    }
}
