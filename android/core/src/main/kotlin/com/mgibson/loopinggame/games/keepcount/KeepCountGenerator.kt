package com.mgibson.loopinggame.games.keepcount

import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import com.mgibson.loopinggame.core.roundToIntAway

/**
 * One round: a bar of `beats` is counted off out loud, then the bar starts again and goes quiet after
 * `audible` beats. The player keeps counting in their head and taps on each of `targets`.
 */
data class KeepCountPuzzle(
    /** Beats in a bar (4...8). */
    val beats: Int,
    /** Seconds between beats. */
    val interval: Double,
    /** Beats of the second bar still heard and shown before it goes quiet. */
    val audible: Int,
    /** The beats of the second bar to tap on, 1-based and ascending, all after `audible`. */
    val targets: List<Int>,
    /** A tap must land within this share of a beat of its target, either side. */
    val tolerance: Double,
    /** Silence before the first beat. */
    val leadIn: Double,
) {
    /** Seconds either side of a target a tap still counts. */
    val halfWindow: Double get() = interval * tolerance

    /** When beat `index` (0-based over both bars: 0 until beats is the first bar) sounds. */
    fun timeOfBeat(index: Int): Double = leadIn + index * interval

    /** When beat `beat` (1-based) of the second bar falls. */
    fun timeOfTarget(beat: Int): Double = timeOfBeat(beats + beat - 1)

    /** When the second bar starts. */
    val secondBar: Double get() = timeOfBeat(beats)

    /** Every beat that is heard, over both bars. */
    val audibleCount: Int get() = beats + audible

    /** The latest the round can run before the result shows: the last target's window closes. */
    val lastMoment: Double get() = timeOfTarget(targets.lastOrNull() ?: beats) + halfWindow

    /** "Tap on 8", "Tap on 5 and 8". */
    val instruction: String get() = "Tap on " + targets.joinToString(" and ")
}

object KeepCountGenerator {
    /*
     * Tier table (tune here, and in the Swift version)
     *
     * | Tier | Bar  | Heard | Taps                  | Beat       | Within |
     * |------|------|-------|-----------------------|------------|--------|
     * | 1    | 5–6  | 2     | 1, on the last 2      | 0.30–0.35s | 30%    |
     * | 2    | 6–7  | 2     | 1, on the last 2      | 0.29–0.34s | 28%    |
     * | 3    | 8    | 2–3   | 2, both in beats 5–8  | 0.28–0.33s | 27%    |
     * | 4    | 8    | 2–3   | 2, both in beats 5–8  | 0.27–0.32s | 26%    |
     * | 5    | 8    | 2     | 2, both in beats 5–8  | 0.26–0.31s | 25%    |
     * | 6    | 8    | 2     | 2, both in beats 5–8  | 0.25–0.30s | 24%    |
     *
     * "Heard" is how many beats of the second bar still sound before it goes quiet: always at least two,
     * so you hear where it starts again. Two taps are always both in beats 5–8.
     */
    data class Settings(
        val beats: IntRange,
        /** Beats of the second bar heard before it goes quiet. At least 2. */
        val heard: IntRange,
        /** Seconds between beats, in hundredths. */
        val interval: ClosedFloatingPointRange<Double>,
        val tolerance: Double,
        val taps: Int,
        val leadIn: Double,
    )

    /** With two taps, both are in these beats of the bar. */
    val twoTapBeats = 5..8

    fun settings(tier: Tier): Settings = tier.pick(
        Settings(5..6, 2..2, 0.30..0.35, 0.30, 1, 0.7),
        Settings(6..7, 2..2, 0.29..0.34, 0.28, 1, 0.5),
        Settings(8..8, 2..3, 0.28..0.33, 0.27, 2, 0.5),
        Settings(8..8, 2..3, 0.27..0.32, 0.26, 2, 0.5),
        Settings(8..8, 2..2, 0.26..0.31, 0.25, 2, 0.5),
        Settings(8..8, 2..2, 0.25..0.30, 0.24, 2, 0.5),
    )

    fun make(difficulty: Double, rng: SeededRNG): KeepCountPuzzle {
        val s = settings(Tier.of(difficulty))
        val beats = rng.nextInt(s.beats)
        val audible = rng.nextInt(s.heard)
        val targets = if (s.taps > 1) {
            // Two different beats in 5...8 (the bar is always 8 long when there are two taps).
            val low = maxOf(twoTapBeats.first, audible + 1)
            val high = minOf(twoTapBeats.last, beats)
            val first = rng.nextInt(low until high)
            listOf(first, rng.nextInt(first + 1..high))
        } else {
            // One of the bar's last two beats.
            listOf(rng.nextInt(beats - 1..beats))
        }
        val hundredths = (s.interval.start * 100).roundToIntAway()..(s.interval.endInclusive * 100).roundToIntAway()
        val interval = rng.nextInt(hundredths) / 100.0
        return KeepCountPuzzle(beats, interval, audible, targets, s.tolerance, s.leadIn)
    }
}
