package com.mgibson.loopinggame.games.flashcount

import com.mgibson.loopinggame.core.DigitAnswer
import com.mgibson.loopinggame.core.PadToken
import kotlin.math.max
import kotlin.math.min

/**
 * LEAD_IN: a short countdown so the player is looking at the field.
 * SHOWING: the shapes are on screen for the puzzle's flash duration.
 * INPUT: the shapes are gone; the player types the count. Each digit is checked as it's typed
 * ([DigitAnswer]): a wrong digit loses, and the last right digit wins.
 * REVEAL: a beat to show the result (on a loss, the shapes come back with the right answer).
 * FINISHED: the round is over and the view reports it.
 * Every timed phase advances only through [step].
 */
class FlashCountModel(val puzzle: FlashCountPuzzle) {
    enum class Phase { LEAD_IN, SHOWING, INPUT, REVEAL, FINISHED }
    enum class Outcome { PLAYING, WON, LOST }

    var phase = Phase.LEAD_IN
        private set
    /** Seconds spent in the current phase. */
    var phaseTime = 0.0
        private set
    /** False until the first step (the run's "Ready" beat holds the game before that). */
    var hasStarted = false
        private set
    var entry: List<PadToken> = emptyList()
        private set
    var outcome = Outcome.PLAYING
        private set

    /** How long a phase lasts, or null if it waits for the player (or never ends). */
    fun duration(phase: Phase): Double? = when (phase) {
        Phase.LEAD_IN -> LEAD_IN_DURATION
        Phase.SHOWING -> puzzle.flashDuration
        Phase.REVEAL -> if (outcome == Outcome.WON) WIN_REVEAL_DURATION else LOSS_REVEAL_DURATION
        Phase.INPUT, Phase.FINISHED -> null
    }

    /** True while time moves the game on (the view runs its game loop only then). */
    val isTimed: Boolean get() = duration(phase) != null

    /** 1...COUNTDOWN_BEATS once the lead-in has started, 0 otherwise. Changes on each countdown tick. */
    val countdownBeat: Int
        get() {
            if (!hasStarted || phase != Phase.LEAD_IN) return 0
            val beat = LEAD_IN_DURATION / COUNTDOWN_BEATS
            return min(COUNTDOWN_BEATS, (phaseTime / beat).toInt() + 1)
        }

    val acceptsInput: Boolean get() = phase == Phase.INPUT && outcome == Outcome.PLAYING
    val isComplete: Boolean get() = phase == Phase.FINISHED

    fun step(dt: Double) {
        if (dt <= 0 || !isTimed) return
        hasStarted = true
        var remaining = dt
        // Carry any leftover time into the next phase so long frames keep the timing exact.
        while (remaining > 0) {
            val limit = duration(phase) ?: break
            val left = limit - phaseTime
            if (remaining < left) {
                phaseTime += remaining
                return
            }
            remaining -= max(0.0, left)
            advance()
        }
    }

    private fun advance() {
        phaseTime = 0.0
        phase = when (phase) {
            Phase.LEAD_IN -> Phase.SHOWING
            Phase.SHOWING -> Phase.INPUT
            Phase.REVEAL -> Phase.FINISHED
            Phase.INPUT, Phase.FINISHED -> phase
        }
    }

    fun press(token: PadToken) {
        if (!acceptsInput || token !is PadToken.Digit) return
        entry = entry + token
        when (DigitAnswer.check(entry, puzzle.count)) {
            DigitAnswer.Verdict.PARTIAL -> return
            DigitAnswer.Verdict.CORRECT -> outcome = Outcome.WON
            DigitAnswer.Verdict.WRONG -> outcome = Outcome.LOST
        }
        phase = Phase.REVEAL
        phaseTime = 0.0
    }

    companion object {
        const val LEAD_IN_DURATION = 0.6
        /** Countdown ticks during the lead-in, evenly spaced from its start. */
        const val COUNTDOWN_BEATS = 2
        const val WIN_REVEAL_DURATION = 0.4
        const val LOSS_REVEAL_DURATION = 1.6
    }
}
