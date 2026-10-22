package com.mgibson.loopinggame.games.stacker

import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import kotlin.math.max
import kotlin.math.pow

/** Everything needed to play one Stacker round. Rows are numbered from the bottom (row 0). */
data class StackerPuzzle(
    /** Scheduled block width per row (`ROWS` entries). The actual width is also capped by the previous overlap. */
    val widthSchedule: List<Int>,
    /** Seconds per one-cell step on row 0. */
    val baseStepInterval: Double,
    /** Multiplier applied to the step interval for each row climbed (< 1, so it speeds up). */
    val rowSpeedup: Double,
    /** The step interval never drops below this. */
    val minStepInterval: Double,
    /** Whether the moving block on each row starts at the left edge (moving right) or the right edge. */
    val startsFromLeft: List<Boolean>,
) {
    fun stepInterval(row: Int): Double = max(minStepInterval, baseStepInterval * rowSpeedup.pow(row))

    fun scheduledWidth(row: Int): Int = widthSchedule[row.coerceIn(0, widthSchedule.size - 1)]

    companion object {
        const val COLUMNS = 10
        const val ROWS = 10
    }
}

object StackerGenerator {
    /** Per-tier tuning. Edit these to tune the game. */
    data class Tuning(
        /** Scheduled width for each of the 10 rows. */
        val widthSchedule: List<Int>,
        /** Seconds per one-cell step on row 0. */
        val baseStepInterval: Double,
        /** Step interval multiplier per row climbed. */
        val rowSpeedup: Double,
    )

    /**
     * | Tier | Width schedule (rows 0→9) | s/step | per-row |
     * |------|---------------------------|--------|---------|
     * |  1   | 3,3,3,2,2,2,1,1,1,1       | 0.21   | ×0.965  |
     * |  2   | 3,3,2,2,2,1,1,1,1,1       | 0.18   | ×0.965  |
     * |  3   | 2,2,2,1,1,1,1,1,1,1       | 0.16   | ×0.963  |
     * |  4   | all 1                     | 0.145  | ×0.963  |
     * |  5   | all 1                     | 0.13   | ×0.96   |
     * |  6   | all 1                     | 0.115  | ×0.955  |
     */
    fun tuning(tier: Tier): Tuning {
        val ones = List(StackerPuzzle.ROWS) { 1 }
        return tier.pick(
            Tuning(listOf(3, 3, 3, 2, 2, 2, 1, 1, 1, 1), 0.21, 0.965),
            Tuning(listOf(3, 3, 2, 2, 2, 1, 1, 1, 1, 1), 0.18, 0.965),
            Tuning(listOf(2, 2, 2, 1, 1, 1, 1, 1, 1, 1), 0.16, 0.963),
            Tuning(ones, 0.145, 0.963),
            Tuning(ones, 0.13, 0.96),
            Tuning(ones, 0.115, 0.955),
        )
    }

    /** The step interval never drops below this (tier 6's top row is ~0.075s, so it rarely bites). */
    const val MIN_STEP_INTERVAL = 0.065

    fun make(difficulty: Double, rng: SeededRNG): StackerPuzzle {
        val tuning = tuning(Tier.of(difficulty))
        val starts = List(StackerPuzzle.ROWS) { rng.chance(0.5) }
        return StackerPuzzle(tuning.widthSchedule, tuning.baseStepInterval, tuning.rowSpeedup, MIN_STEP_INTERVAL, starts)
    }
}
