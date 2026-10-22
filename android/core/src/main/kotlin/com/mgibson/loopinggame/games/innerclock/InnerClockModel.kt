package com.mgibson.loopinggame.games.innerclock

import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

/**
 * Count a number of seconds down in your head: tap to start the hidden clock, tap again when you
 * think it has reached zero. Win by stopping within the tolerance of the target.
 */
class InnerClockModel(val puzzle: InnerClockPuzzle) {
    enum class Phase {
        /** The target is on show; the clock hasn't started. */
        WAITING,
        /** The target is hidden and the clock is running. */
        COUNTING,
        /** Stopped: the result is on show for [REVEAL_DURATION] before the outcome counts. */
        DONE,
    }

    enum class Outcome { PLAYING, WON, LOST }

    var phase = Phase.WAITING
        private set
    /** Seconds since the clock started. */
    var elapsed = 0.0
        private set
    var stoppedAt: Double? = null
        private set
    var outcome = Outcome.PLAYING
        private set
    private var revealTime = 0.0

    val isHit: Boolean get() = stoppedAt?.let { it in puzzle.window } ?: false
    /** Positive when stopped late. */
    val error: Double? get() = stoppedAt?.let { it - puzzle.target }
    val isBullseye: Boolean get() = error?.let { abs(it) <= puzzle.target * BULLSEYE_SHARE } ?: false

    /**
     * Points duel: 1 dead on, falling to 0 at the edge of the window. A miss scores nothing (a late
     * one stops itself at the window's edge, so its closeness says nothing).
     */
    val quality: Double
        get() {
            val error = error
            if (!isHit || error == null) return 0.0
            return min(1.0, max(0.0, 1 - abs(error) / (puzzle.target * puzzle.tolerance)))
        }

    fun tap() {
        when (phase) {
            Phase.WAITING -> phase = Phase.COUNTING
            Phase.COUNTING -> stop()
            Phase.DONE -> Unit
        }
    }

    fun step(dt: Double) {
        if (outcome != Outcome.PLAYING) return
        when (phase) {
            Phase.WAITING -> Unit
            Phase.COUNTING -> {
                elapsed += dt
                // Past the window there's nothing to wait for.
                if (elapsed > puzzle.window.endInclusive) stop()
            }
            Phase.DONE -> {
                revealTime += dt
                if (revealTime >= REVEAL_DURATION) outcome = if (isHit) Outcome.WON else Outcome.LOST
            }
        }
    }

    private fun stop() {
        stoppedAt = elapsed
        phase = Phase.DONE
    }

    companion object {
        /** Seconds the result is shown before the game ends. */
        const val REVEAL_DURATION = 1.1
        /** Stopping within this share of the target is a bullseye, worth a bonus. */
        const val BULLSEYE_SHARE = 0.02
    }
}
