package com.mgibson.loopinggame.games.keepcount

import kotlin.math.abs
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min

/**
 * A bar is counted off, then starts again and goes quiet: keep counting in your head and tap on the beats
 * asked for. Each tap is judged against the next target: within the window it's a hit, anywhere else (or
 * no tap before the window closes) loses.
 */
class KeepCountModel(val puzzle: KeepCountPuzzle) {
    enum class Phase {
        /** The first bar is playing: listen. Taps are ignored. */
        LISTENING,
        /** The second bar: tap on the targets. */
        COUNTING,
        /** The result is on show for `REVEAL_DURATION` before the outcome counts. */
        DONE,
    }

    enum class Outcome { PLAYING, WON, LOST }

    var time = 0.0
        private set
    /** Seconds off each target that was tapped, in order (negative is early). */
    var errors: List<Double> = emptyList()
        private set
    /** Set when the round is lost: the target that was missed, and the tap if there was one. */
    var missedTarget: Int? = null
        private set
    var missedTap: Double? = null
        private set
    var phase = Phase.LISTENING
        private set
    var outcome = Outcome.PLAYING
        private set
    private var revealTime = 0.0

    /** Beats heard so far (over both bars); the view plays a sound as it goes up. */
    val heardBeats: Int
        get() {
            if (time < puzzle.leadIn) return 0
            return min(puzzle.audibleCount, floor((time - puzzle.leadIn) / puzzle.interval).toInt() + 1)
        }

    /** The target the next tap is judged against, 1-based beat of the second bar. */
    val nextTarget: Int? get() = puzzle.targets.getOrNull(errors.size)

    val isWon: Boolean get() = missedTarget == null && errors.size == puzzle.targets.size
    val isBullseye: Boolean get() = isWon && errors.all { abs(it) <= puzzle.interval * BULLSEYE_SHARE }

    /**
     * Points scoring: 1 with every tap dead on, falling to 0 at the window's edge. A loss is half credit
     * for the taps that hit.
     */
    val quality: Double
        get() {
            if (puzzle.targets.isEmpty()) return 0.0
            val count = puzzle.targets.size.toDouble()
            if (!isWon) return 0.5 * errors.size / count
            return errors.sumOf { max(0.0, 1 - abs(it) / puzzle.halfWindow) } / count
        }

    fun tap() {
        val target = nextTarget
        if (phase != Phase.COUNTING || target == null) return
        val error = time - puzzle.timeOfTarget(target)
        if (abs(error) <= puzzle.halfWindow) {
            errors = errors + error
            if (nextTarget == null) phase = Phase.DONE
        } else {
            missedTarget = target
            missedTap = time
            phase = Phase.DONE
        }
    }

    fun step(dt: Double) {
        if (outcome != Outcome.PLAYING) return
        time += dt
        when (phase) {
            // Taps open half a beat before the second bar, so a jumpy finger isn't lost early.
            Phase.LISTENING -> if (time >= puzzle.secondBar - puzzle.interval / 2) phase = Phase.COUNTING
            Phase.COUNTING -> {
                val target = nextTarget
                if (target != null && time > puzzle.timeOfTarget(target) + puzzle.halfWindow) {
                    missedTarget = target
                    phase = Phase.DONE
                }
            }
            Phase.DONE -> {
                revealTime += dt
                if (revealTime >= REVEAL_DURATION) outcome = if (isWon) Outcome.WON else Outcome.LOST
            }
        }
    }

    companion object {
        /** Seconds the result is shown before the game ends. */
        const val REVEAL_DURATION = 1.1
        /** A tap within this share of a beat of its target is a bullseye. */
        const val BULLSEYE_SHARE = 0.06
    }
}
