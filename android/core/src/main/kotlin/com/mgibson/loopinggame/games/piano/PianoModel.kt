package com.mgibson.loopinggame.games.piano

import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min

/**
 * Listening phase: the tune plays itself, one lit key per note, driven by `step(dt)`. Input phase: the
 * player plays it back. Wins the moment the whole tune is entered; a wrong key loses at once.
 */
class PianoModel(val puzzle: PianoPuzzle) {
    enum class Phase { LISTENING, INPUT }
    enum class Outcome { PLAYING, WON, LOST }

    /** A key that is lit right now, and how far through its lit time it is (0...1). */
    data class Flash(val key: Int, val progress: Double)

    var time: Double = 0.0
        private set
    var phase: Phase = Phase.LISTENING
        private set
    /** How many notes of the tune have started playing. The view plays a sound each time it grows. */
    var notesStarted = 0
        private set
    /** Keys the player has entered correctly so far. */
    var entered: List<Int> = emptyList()
        private set
    /** The key pressed out of turn, if the round was lost. */
    var wrongKey: Int? = null
        private set
    var outcome: Outcome = Outcome.PLAYING
        private set
    private var lastPressKey: Int? = null
    private var lastPressTime: Double = 0.0

    /** The key the player should have pressed, once a wrong key has lost the round. */
    val expectedKey: Int?
        get() = if (outcome != Outcome.LOST || entered.size >= puzzle.notes.size) null else puzzle.notes[entered.size]

    /** The key lit right now: the tune's current note while listening, the last press while playing back. */
    val flash: Flash?
        get() = when (phase) {
            Phase.LISTENING -> puzzle.litNote(time)?.let { index ->
                val progress = (time - puzzle.onset(index)) / puzzle.litDuration
                Flash(puzzle.notes[index], min(1.0, max(0.0, progress)))
            }
            Phase.INPUT -> {
                val key = lastPressKey
                if (key == null || time - lastPressTime >= PRESS_FLASH) {
                    null
                } else {
                    Flash(key, min(1.0, max(0.0, (time - lastPressTime) / PRESS_FLASH)))
                }
            }
        }

    val litKey: Int? get() = flash?.key

    fun step(dt: Double) {
        if (outcome != Outcome.PLAYING) return
        time += dt
        if (phase != Phase.LISTENING) return
        while (notesStarted < puzzle.notes.size && time >= puzzle.onset(notesStarted)) notesStarted += 1
        if (time >= puzzle.playbackDuration) {
            notesStarted = puzzle.notes.size
            phase = Phase.INPUT
        }
    }

    /**
     * The player pressed `key`. Returns false when the press is ignored (still listening, or the round is
     * over), so the view only sounds keys that count.
     */
    fun press(key: Int): Boolean {
        if (phase != Phase.INPUT || outcome != Outcome.PLAYING || key !in 0 until puzzle.keyCount) return false
        lastPressKey = key
        lastPressTime = time
        if (key == puzzle.notes[entered.size]) {
            entered = entered + key
            if (entered.size == puzzle.notes.size) outcome = Outcome.WON
        } else {
            wrongKey = key
            outcome = Outcome.LOST
        }
        return true
    }

    companion object {
        /** Seconds a key the player pressed stays lit. */
        const val PRESS_FLASH = 0.3
    }
}

/** Keyboard geometry shared by the view and its tests. */
object PianoLayout {
    /** Note names for the scale `Sound.note` plays (C4 up to E5). */
    val noteNames = listOf("C", "D", "E", "F", "G", "A", "B", "C", "D", "E")

    /**
     * Whether a (decorative) black key sits between white key `index` and the next one: after C, D, F, G
     * and A, but not after E or B.
     */
    fun hasBlackKey(after: Int): Boolean = after % 7 in listOf(0, 1, 3, 4, 5)

    /**
     * The white key under `x` in a row `width` wide of `count` keys with `spacing` between them. A touch
     * in a gap goes to the nearer key.
     */
    fun key(x: Double, width: Double, spacing: Double, count: Int): Int {
        if (count <= 0 || width <= 0) return 0
        val pitch = (width + spacing) / count
        val index = floor((x + spacing / 2) / pitch).toInt()
        return min(count - 1, max(0, index))
    }
}
