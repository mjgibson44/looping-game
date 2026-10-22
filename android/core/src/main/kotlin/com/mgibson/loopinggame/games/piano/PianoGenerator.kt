package com.mgibson.loopinggame.games.piano

import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Sound
import com.mgibson.loopinggame.core.Tier
import kotlin.math.min

/**
 * One tune to play back: the keys on the keyboard and the notes, as key indices from the left. Key `i`
 * plays `Sound.note(i)`, so the keyboard is always the lowest `keyCount` notes of the scale.
 */
data class PianoPuzzle(
    val keyCount: Int,
    /** Key indices in 0 until keyCount, in playing order. */
    val notes: List<Int>,
    /** Seconds from one note's start to the next. */
    val noteDuration: Double,
) {
    val litDuration: Double get() = noteDuration * LIT_FRACTION

    /** When note `index` starts. */
    fun onset(ofNote: Int): Double = LEAD_IN + ofNote * noteDuration

    /** When the tune is over and the player can start. */
    val playbackDuration: Double get() = onset(notes.size)

    /** The index (into `notes`) of the note lit at `time`, or null in the lead-in, a gap or after the end. */
    fun litNote(time: Double): Int? {
        if (time < LEAD_IN) return null
        val index = ((time - LEAD_IN) / noteDuration).toInt()
        if (index >= notes.size) return null
        return if (time - onset(index) < litDuration) index else null
    }

    companion object {
        /** Silence before the first note. */
        const val LEAD_IN = 0.4
        /**
         * Fraction of each note's slot that its key stays lit. The dark gap after it lets a repeated note
         * read as two.
         */
        const val LIT_FRACTION = 0.7
    }
}

object PianoGenerator {
    data class Settings(val keys: Int, val notes: Int, val noteDuration: Double)

    /**
     * The most keys any tier shows. More than this and the keys get too narrow to tap reliably on a
     * phone, so the top tiers get harder through longer, faster tunes instead.
     */
    const val MAX_KEYS = 7

    /** Per-tier settings. Edit here to tune. */
    fun settings(tier: Tier): Settings =
        //        keys  notes  seconds per note
        tier.pick(
            Settings(5, 4, 0.55),
            Settings(6, 5, 0.5),
            Settings(7, 6, 0.45),
            Settings(7, 7, 0.4),
            Settings(7, 8, 0.37),
            Settings(7, 9, 0.34),
        )

    fun settings(difficulty: Double): Settings = settings(Tier.of(difficulty))

    /** Random notes on the lowest `keys` keys, never the same note three times in a row. */
    fun make(difficulty: Double, rng: SeededRNG): PianoPuzzle {
        val settings = settings(difficulty)
        val keyCount = min(settings.keys, Sound.noteCount)
        val notes = mutableListOf<Int>()
        while (notes.size < settings.notes) {
            val note = rng.nextInt(0 until keyCount)
            if (notes.size >= 2 && notes[notes.size - 1] == note && notes[notes.size - 2] == note) continue
            notes.add(note)
        }
        return PianoPuzzle(keyCount, notes, settings.noteDuration)
    }
}
