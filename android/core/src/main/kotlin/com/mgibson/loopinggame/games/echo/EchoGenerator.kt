package com.mgibson.loopinggame.games.echo

import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier

/** One sequence to echo back on the four pads (0 top-left, 1 top-right, 2 bottom-left, 3 bottom-right). */
data class EchoPuzzle(
    /** Pad indices in playing order. */
    val sequence: List<Int>,
    /** Seconds from one step's start to the next. */
    val stepDuration: Double,
) {
    val litDuration: Double get() = stepDuration * LIT_FRACTION

    /** When step `index` starts. */
    fun onset(index: Int): Double = LEAD_IN + index * stepDuration

    /** When the sequence is over and the player can start. */
    val playbackDuration: Double get() = onset(sequence.size)

    /** The index (into `sequence`) of the step lit at `time`, or null in the lead-in, a gap or after the end. */
    fun litStep(time: Double): Int? {
        if (time < LEAD_IN) return null
        val index = ((time - LEAD_IN) / stepDuration).toInt()
        if (index >= sequence.size) return null
        return if (time - onset(index) < litDuration) index else null
    }

    companion object {
        const val PAD_COUNT = 4
        /** The `Sound.note` each pad plays: C, E, G and the C above, well apart so each pad is easy to hear. */
        val padNotes = listOf(0, 2, 4, 7)
        /** Silence before the first step. */
        const val LEAD_IN = 0.3
        /**
         * Fraction of each step's slot that its pad stays lit. The dark gap after it lets a repeated pad
         * read as two.
         */
        const val LIT_FRACTION = 0.65
    }
}

/**
 * Pad colours (ARGB): the Okabe–Ito yellow, sky blue, vermillion and deep blue that Spot the Match uses.
 * No red/green pair, and each sits at its own brightness, so they stay apart with any common colour
 * blindness (and each pad also has its own place and note).
 */
object EchoPalette {
    val colors: List<Long> = listOf(
        0xFFF0E342, // 0.94, 0.89, 0.26
        0xFF57B5E8, // 0.34, 0.71, 0.91
        0xFFD65E00, // 0.84, 0.37, 0.0
        0xFF0073B3, // 0.0, 0.45, 0.70
    )

    /** Icons on the two light pads are dark (black at 70%), on the two dark pads white. */
    val iconColors: List<Long> = listOf(0xB3000000, 0xB3000000, 0xFFFFFFFF, 0xFFFFFFFF)
}

object EchoGenerator {
    data class Settings(val length: Int, val stepDuration: Double)

    /** Per-tier settings. Edit here to tune. */
    fun settings(tier: Tier): Settings =
        //               steps  seconds per step
        tier.pick(
            /* tier 1 */ Settings(5, 0.40),
            /* tier 2 */ Settings(6, 0.38),
            /* tier 3 */ Settings(6, 0.35),
            /* tier 4 */ Settings(7, 0.33),
            /* tier 5 */ Settings(7, 0.31),
            /* tier 6 */ Settings(8, 0.29),
        )

    fun settings(difficulty: Double): Settings = settings(Tier.of(difficulty))

    /** Random pads, never the same pad three times in a row. */
    fun make(difficulty: Double, rng: SeededRNG): EchoPuzzle {
        val settings = settings(difficulty)
        val sequence = mutableListOf<Int>()
        while (sequence.size < settings.length) {
            val pad = rng.nextInt(EchoPuzzle.PAD_COUNT)
            if (sequence.size >= 2 && sequence[sequence.size - 1] == pad && sequence[sequence.size - 2] == pad) continue
            sequence += pad
        }
        return EchoPuzzle(sequence, settings.stepDuration)
    }
}
