package com.mgibson.loopinggame.games.innerclock

import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import com.mgibson.loopinggame.core.roundToIntAway
import java.util.Locale
import kotlin.math.min

/** One countdown: the seconds to count down in your head, and how close the stop must be. */
data class InnerClockPuzzle(
    /** Seconds, in tenths (3.4), never more than [InnerClockGenerator.MAX_TARGET]. */
    val target: Double,
    /** The stop must land within this share of [target], either side. */
    val tolerance: Double,
) {
    val window: ClosedFloatingPointRange<Double> get() = target * (1 - tolerance)..target * (1 + tolerance)

    /** "3s" or "3.4s". */
    val targetText: String get() = format(target, 1)

    companion object {
        /** Seconds with up to `digits` decimals, dropping a trailing ".0". */
        fun format(seconds: Double, digits: Int): String {
            val text = String.format(Locale.ROOT, "%.${digits}f", seconds)
            return (if (text.endsWith(".0")) text.dropLast(2) else text) + "s"
        }
    }
}

object InnerClockGenerator {
    const val MAX_TARGET = 5.0

    /**
     * | Tier | Target    | Within |
     * |------|-----------|--------|
     * | 1    | 2.0–3.5s  | 15%    |
     * | 2    | 2.0–4.0s  | 14%    |
     * | 3    | 2.5–4.5s  | 13%    |
     * | 4    | 2.5–5.0s  | 12%    |
     * | 5    | 3.0–5.0s  | 11%    |
     * | 6    | 3.0–5.0s  | 10%    |
     */
    data class Settings(val targets: ClosedFloatingPointRange<Double>, val tolerance: Double)

    fun settings(tier: Tier): Settings = Settings(
        targets = tier.pick(2.0..3.5, 2.0..4.0, 2.5..4.5, 2.5..5.0, 3.0..5.0, 3.0..5.0),
        tolerance = tier.pick(0.15, 0.14, 0.13, 0.12, 0.11, 0.10),
    )

    fun make(difficulty: Double, rng: SeededRNG): InnerClockPuzzle {
        val settings = settings(Tier.of(difficulty))
        // Whole tenths in the range.
        val low = (settings.targets.start * 10).roundToIntAway()
        val high = (min(settings.targets.endInclusive, MAX_TARGET) * 10).roundToIntAway()
        val tenths = rng.nextInt(low..high)
        return InnerClockPuzzle(tenths / 10.0, settings.tolerance)
    }
}
