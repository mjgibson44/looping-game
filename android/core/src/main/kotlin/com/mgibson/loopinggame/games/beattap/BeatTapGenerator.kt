package com.mgibson.loopinggame.games.beattap

import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import kotlin.math.floor

/**
 * One tile to tap. Its centre reaches the bottom of the lanes at `time` (seconds of song time); it can
 * be tapped anywhere on it while it's on screen.
 */
data class BeatTapNote(
    val time: Double,
    val lane: Int,
    /**
     * The MIDI note it plays when hit. Lanes are only where the tile is, as in Piano Tiles: the tune
     * comes from playing the tiles in order.
     */
    val pitch: Int,
)

/** A short song: notes sorted by time (then lane), plus how it plays. */
data class BeatTapChart(
    val notes: List<BeatTapNote>,
    /** Seconds a point takes to scroll from the top of the lanes to the bottom. */
    val lookAhead: Double,
    /** Seconds of song time one tile spans (its height on screen is `tileLength / lookAhead` of a lane). */
    val tileLength: Double,
    /** Misses the player can take; the last one loses. */
    val hearts: Int,
    /** Seconds between rhythm slots, and when the first slot reaches the hit line: the beat grid. */
    val beat: Double = 0.5,
    val firstBeat: Double = 0.0,
) {
    /** When the last tile has been judged at the latest: it has scrolled fully off the bottom. */
    val endTime: Double get() = (notes.lastOrNull()?.time ?: 0.0) + tileLength / 2

    /** Every pitch the chart plays, for rendering the tones before the song starts. */
    val pitches: List<Int> get() = notes.map { it.pitch }.toSet().sorted()

    companion object {
        const val LANE_COUNT = 4
    }
}

/** The tune the tiles play: a major scale, up to the octave and back down, over and over. */
object BeatTapScale {
    /** Semitones above the root of each step of a major scale, root to octave. */
    val steps = listOf(0, 2, 4, 5, 7, 9, 11, 12)
    /** Roots the scale starts on, C4 to G4, so the top note stays at or below G5. */
    val roots = 60..67

    /** The `index`th note of the scale on `root`, going up first (or down from the octave first). */
    fun pitch(root: Int, index: Int, descendingFirst: Boolean): Int {
        val period = 2 * (steps.size - 1)
        val i = (index + (if (descendingFirst) steps.size - 1 else 0)) % period
        return root + steps[if (i < steps.size) i else period - i]
    }
}

object BeatTapGenerator {
    data class Settings(
        /** Seconds between rows. */
        val beat: Double,
        /** Chance that a note adds a second tile, an octave below. */
        val chordChance: Double,
        val lookAhead: Double,
        val hearts: Int,
        /** Silence before the first tile starts falling. */
        val leadIn: Double = LEAD_IN,
    )

    /** A tile spans this share of a beat, so tiles fill their rows of the grid with a small gap. */
    const val TILE_FRACTION = 0.9

    /** The whole round, from the first frame to reporting the win, fits in this many seconds. */
    const val SONG_LENGTH = 6.5
    /** The view waits this long after the last note before reporting the win. */
    const val FINISH_DELAY = 0.4
    /** Silence before the first note starts falling (from tier 3; the first tiers wait longer). */
    const val LEAD_IN = 0.3
    /**
     * Two notes in the same lane are at least this far apart, so a lane is never hammered. A row never
     * reuses a lane of the row before, so this is two beats of the fastest tier.
     */
    const val MIN_SAME_LANE_GAP = 0.3
    /**
     * Two-tile rows are at least this many rows apart (three single rows between them), so the fast
     * tiers never string them back to back or alternate them with singles.
     */
    const val MIN_ROWS_BETWEEN_DOUBLES = 4

    /**
     * Per-tier settings. Edit here to tune.
     *
     * A row is `beat / lookAhead` of the lane tall (about a quarter); `lookAhead` is the time a tile
     * takes to cross the lanes. Both drop sharply at tier 3 (more tiles a second, and they scroll
     * faster), then ease up gently through tier 6. One heart everywhere: any miss (a stray tap or a tile
     * let through) loses. Tiers 1 and 2 scroll slower and wait a little longer before the first tile, so
     * there's a moment to see the lanes before the first tap is due (about 2 s in at tier 1).
     */
    fun settings(tier: Tier): Settings =
        //        beat  chords  scroll  hearts  lead-in
        tier.pick(
            Settings(0.27, 0.06, 1.2, 1, 0.6),
            Settings(0.24, 0.1, 1.04, 1, 0.45),
            Settings(0.18, 0.16, 0.76, 1),
            Settings(0.175, 0.17, 0.74, 1),
            Settings(0.165, 0.18, 0.71, 1),
            Settings(0.155, 0.19, 0.68, 1),
        )

    fun settings(difficulty: Double): Settings = settings(Tier.of(difficulty))

    /**
     * A major scale in a random key, one note on every row with no empty rows, going up and down until
     * the round ends. Each row's tile goes in a random lane the row before didn't use. Some rows add a
     * second tile an octave below, more on higher tiers, but never close together.
     */
    fun make(difficulty: Double, rng: SeededRNG): BeatTapChart {
        val s = settings(difficulty)
        val tileLength = s.beat * TILE_FRACTION
        // The first tile starts just above the lanes; the last one leaves the bottom in time.
        val firstTime = s.leadIn + s.lookAhead + tileLength / 2
        val lastTime = SONG_LENGTH - FINISH_DELAY - tileLength / 2
        val slotCount = floor((lastTime - firstTime) / s.beat).toInt() + 1
        val root = rng.nextInt(BeatTapScale.roots)
        val descendingFirst = rng.chance(0.5)

        val notes = mutableListOf<BeatTapNote>()
        var previousLanes = listOf<Int>()
        var lastDouble = -MIN_ROWS_BETWEEN_DOUBLES
        for (slot in 0 until slotCount) {
            val pitch = BeatTapScale.pitch(root, slot, descendingFirst)
            val time = firstTime + slot * s.beat
            val free = rng.shuffled((0 until BeatTapChart.LANE_COUNT).filter { it !in previousLanes }).toMutableList()
            val lanes = mutableListOf(free.removeAt(0))
            notes.add(BeatTapNote(time, lanes[0], pitch))
            if (slot > 0 && slot - lastDouble >= MIN_ROWS_BETWEEN_DOUBLES && rng.chance(s.chordChance)) {
                lastDouble = slot
                lanes.add(free.removeAt(0))
                notes.add(BeatTapNote(time, lanes[1], pitch - 12))
            }
            previousLanes = lanes
        }
        return BeatTapChart(
            notes.sortedWith(compareBy({ it.time }, { it.lane })), s.lookAhead, tileLength, s.hearts,
            beat = s.beat, firstBeat = firstTime,
        )
    }
}
