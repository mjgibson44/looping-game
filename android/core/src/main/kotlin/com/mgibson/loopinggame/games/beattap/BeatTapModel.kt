package com.mgibson.loopinggame.games.beattap

import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

/**
 * Tiles stream down four lanes, Piano Tiles style: tap each tile anywhere on it while it's on screen.
 * A tap on empty space, or a tile that scrolls off the bottom untapped, is a miss and costs a heart.
 * Wins once every tile is dealt with and a heart is left; loses when the hearts run out. There's no
 * bonus tile: every tile has to be hit anyway, so a bonus on one would be free time.
 */
class BeatTapModel(val chart: BeatTapChart) {
    enum class Outcome { PLAYING, WON, LOST }
    enum class NoteState { PENDING, HIT, MISSED }

    sealed class TapResult {
        /** Hit `chart.notes[index]`. */
        data class Hit(val index: Int) : TapResult()
        /** Empty space: a miss. */
        data object Stray : TapResult()
        /** The round is over, or the lane doesn't exist. */
        data object Ignored : TapResult()
    }

    /** The last tap in a lane, for flashing it. */
    data class LaneTap(val time: Double, val hit: Boolean)

    var time: Double = 0.0
        private set
    var states: List<NoteState> = List(chart.notes.size) { NoteState.PENDING }
        private set
    /** When each note was hit or missed. */
    var judgedAt: List<Double?> = List(chart.notes.size) { null }
        private set
    var misses = 0
        private set
    var lastTaps: List<LaneTap?> = List(BeatTapChart.LANE_COUNT) { null }
        private set
    var outcome: Outcome = Outcome.PLAYING
        private set

    val heartsLeft: Int get() = max(0, chart.hearts - misses)

    /** 0 at the start, 1 once the last note has been judged. */
    val progress: Double get() = min(1.0, time / max(chart.endTime, 0.01))

    fun step(dt: Double) {
        if (outcome != Outcome.PLAYING) return
        time += dt
        // A tile is missed once it has scrolled fully off the bottom.
        val newStates = states.toMutableList()
        val newJudged = judgedAt.toMutableList()
        var changed = false
        for (index in states.indices) {
            if (states[index] == NoteState.PENDING && time > chart.notes[index].time + chart.tileLength / 2) {
                newStates[index] = NoteState.MISSED
                newJudged[index] = time
                misses += 1
                changed = true
            }
        }
        if (changed) {
            states = newStates
            judgedAt = newJudged
        }
        settle()
    }

    /**
     * A finger landed on `lane`, on the spot that `songTime` is scrolling past (the bottom of the lanes
     * is the current time, the top is `lookAhead` later). Hits the unjudged tile there.
     */
    fun tap(lane: Int, songTime: Double): TapResult {
        if (outcome != Outcome.PLAYING || lane !in 0 until BeatTapChart.LANE_COUNT) return TapResult.Ignored
        val reach = chart.tileLength / 2 + TOUCH_SLOP
        val notes = chart.notes
        val index = notes.indices
            .filter { states[it] == NoteState.PENDING && notes[it].lane == lane && abs(notes[it].time - songTime) <= reach }
            .minByOrNull { abs(notes[it].time - songTime) }
        if (index == null) {
            lastTaps = lastTaps.toMutableList().also { it[lane] = LaneTap(time, false) }
            misses += 1
            settle()
            return TapResult.Stray
        }
        states = states.toMutableList().also { it[index] = NoteState.HIT }
        judgedAt = judgedAt.toMutableList().also { it[index] = time }
        lastTaps = lastTaps.toMutableList().also { it[lane] = LaneTap(time, true) }
        settle()
        return TapResult.Hit(index)
    }

    /** How early tile `index` was hit, or null if it wasn't. */
    fun earliness(of: Int): Double? {
        if (states[of] != NoteState.HIT) return null
        val time = judgedAt[of] ?: return null
        return earliness(time, chart.notes[of], chart)
    }

    val hitCount: Int get() = states.count { it == NoteState.HIT }

    /** Points duel quality: on a win, the average earliness over the tiles; otherwise the share of tiles hit. */
    val quality: Double
        get() {
            if (chart.notes.isEmpty()) return 0.0
            val count = chart.notes.size.toDouble()
            if (outcome != Outcome.WON) return hitCount / count
            return chart.notes.indices.sumOf { earliness(it) ?: 0.0 } / count
        }

    private fun settle() {
        if (misses >= chart.hearts) {
            outcome = Outcome.LOST
        } else if (NoteState.PENDING !in states) {
            outcome = Outcome.WON
        }
    }

    companion object {
        /** A tap this close (in song time) beyond a tile's edge still counts, for fingers that land just off it. */
        const val TOUCH_SLOP = 0.05

        /** The first moment tile `note` can be seen: its bottom edge reaches the top of the lanes. */
        fun firstVisible(note: BeatTapNote, chart: BeatTapChart): Double = note.time - chart.tileLength / 2 - chart.lookAhead

        /**
         * The last moment tile `note` can still be hit: its top edge leaves the bottom of the lanes (any
         * later and `step` counts it missed).
         */
        fun lastHittable(note: BeatTapNote, chart: BeatTapChart): Double = note.time + chart.tileLength / 2

        /**
         * How early a tile hit at `time` was: 1 the moment it first shows at the top of the lanes, falling
         * linearly to 0 at the last moment it can be hit. A tile can be tapped anywhere while it's on
         * screen, so this is the whole window it's tappable in.
         */
        fun earliness(hitAt: Double, note: BeatTapNote, chart: BeatTapChart): Double {
            val start = firstVisible(note, chart)
            val end = lastHittable(note, chart)
            return min(1.0, max(0.0, (end - hitAt) / (end - start)))
        }
    }
}
