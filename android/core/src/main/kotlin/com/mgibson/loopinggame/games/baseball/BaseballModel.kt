package com.mgibson.loopinggame.games.baseball

import com.mgibson.loopinggame.core.Vec2
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

/**
 * A top-down at-bat. Each pitch winds up, flies at the plate, and is resolved as a hit (the bat's
 * contact moment lands inside the timing window, so the ball goes fair), a foul (contact, but early or
 * late enough that it goes foul) or a strike (a miss, or no swing). Fouls count as strikes. A fair hit
 * inside the narrow cone straight up centre field earns a bonus. Scored (a Points duel) is exactly
 * [SCORED_PITCHES] pitches, each scored by how close to the middle of the window the contact was
 * ([quality]); it's won if any of them was hit fair. Deterministic for a given sequence of `step(dt)`
 * and `swing()` calls.
 */
class BaseballModel(
    val puzzle: BaseballPuzzle,
    /** Scored rules: exactly [SCORED_PITCHES] pitches, won if any was hit fair. */
    val scored: Boolean = false,
) {
    enum class Outcome { PLAYING, WON, LOST }

    sealed class Result {
        /** `timing` is the contact error over the window: −1 (early) ... 1 (late). */
        data class Hit(val timing: Double) : Result()
        /** Contact outside the fair window. `timing` is still the error over the window, so |timing| > 1. */
        data class Foul(val timing: Double) : Result()
        data object Strike : Result()
    }

    /** The pitch being thrown (or about to be). */
    var pitch: BaseballPuzzle.Pitch = puzzle.pitches[0]
        private set
    /** The fair timing window, in seconds either side of perfect. */
    val window: Double = puzzle.window
    var time: Double = 0.0
        private set
    var pitchIndex = 0
        private set
    /** Clock for the current pitch, from the start of the windup. */
    var pitchTime: Double = 0.0
        private set
    /** Pitch-clock time the swing started, if the batter has swung at this pitch. */
    var swingStart: Double? = null
        private set
    private var contactChecked = false
    /** How the current pitch ended, once it has. */
    var result: Result? = null
        private set(value) {
            field = value
            if (value != null) results = results + value
        }
    /** How each pitch so far ended, oldest first (the current one too, once it has). */
    var results: List<Result> = emptyList()
        private set
    /** Seconds since `result` was set. */
    var resultTime: Double = 0.0
        private set
    var hits = 0
        private set
    var strikes = 0
        private set
    var outcome: Outcome = Outcome.PLAYING
        private set

    /** Scored: the average pitch quality over all [SCORED_PITCHES] pitches (pitches not yet thrown count as 0). */
    val quality: Double
        get() = results.take(SCORED_PITCHES).sumOf { pitchQuality(it) } / SCORED_PITCHES

    val canSwing: Boolean get() = outcome == Outcome.PLAYING && result == null && swingStart == null

    /** The pitcher is still winding up. */
    val isWindingUp: Boolean get() = result == null && pitchTime < pitch.windup

    /** Ball progress from release (0) to the contact point (1), continuing past it. null before release. */
    val ballProgress: Double?
        get() = if (pitchTime < pitch.windup) null else (pitchTime - pitch.windup) / pitch.travel

    /** Where the pitched ball is, or null before release or once it has been hit. */
    val pitchedBall: Vec2?
        get() {
            if (contactTiming != null) return null
            val p = ballProgress ?: return null
            return pitchPosition(p, pitch.drift)
        }

    /** Contact timing over the fair window, for a hit or a foul. */
    val contactTiming: Double?
        get() = when (val r = result) {
            is Result.Hit -> r.timing
            is Result.Foul -> r.timing
            else -> null
        }

    /** The at-bat's hit went down the middle (inside [MIDDLE_CONE_ANGLE]). */
    val hitDownTheMiddle: Boolean
        get() {
            val r = result as? Result.Hit ?: return false
            return isDownTheMiddle(r.timing)
        }

    /** Where the batted ball is while it flies away. */
    val battedBall: Vec2?
        get() {
            val timing = contactTiming ?: return null
            val contact = pitchPosition(1.0, pitch.drift)
            val angle = sprayAngle(timing)
            val speed = 1.2 + 0.8 * (1 - min(abs(timing), 1.0))
            val distance = speed * resultTime
            return Vec2(contact.x + sin(angle) * distance, contact.y - cos(angle) * distance)
        }

    /** The bat's current angle. */
    val batAngle: Double
        get() {
            val start = swingStart ?: return BAT_REST_ANGLE
            val s = min(max((pitchTime - start) / SWING_DURATION, 0.0), 1.0)
            return BAT_REST_ANGLE - BAT_SWEEP * s
        }

    fun swing() {
        if (!canSwing) return
        swingStart = pitchTime
    }

    fun step(dt: Double) {
        if (outcome != Outcome.PLAYING) return
        time += dt
        val current = result
        if (current != null) {
            resultTime += dt
            val pause = if (current is Result.Hit) HIT_RESULT_DURATION else RESULT_DURATION
            if (resultTime >= pause) finishPitch()
            return
        }
        pitchTime += dt
        val start = swingStart
        if (start != null && !contactChecked && pitchTime >= start + CONTACT_DELAY) {
            contactChecked = true
            val error = start + CONTACT_DELAY - pitch.arrival
            if (abs(error) <= window) {
                hits += 1
                result = Result.Hit(error / window)
                return
            }
            if (abs(error) <= window * FOUL_WINDOW_FACTOR) {
                strikes += 1
                result = Result.Foul(error / window)
                return
            }
        }
        val ball = pitchedBall
        if (ball != null && ball.y >= BaseballPuzzle.CATCHER_Y) {
            strikes += 1
            result = Result.Strike
        }
    }

    /** After the result beat: end the at-bat or bring the next pitch. */
    private fun finishPitch() {
        if (scored && results.size >= SCORED_PITCHES) {
            outcome = if (hits > 0) Outcome.WON else Outcome.LOST
        } else if (scored) {
            nextPitch()
        } else if (hits >= puzzle.hitsNeeded) {
            outcome = Outcome.WON
        } else if (strikes >= puzzle.strikesAllowed) {
            outcome = Outcome.LOST
        } else {
            nextPitch()
        }
    }

    /** Bring the next pitch. */
    private fun nextPitch() {
        pitchIndex += 1
        pitch = puzzle.pitches[min(pitchIndex, puzzle.pitches.size - 1)]
        pitchTime = 0.0
        swingStart = null
        contactChecked = false
        result = null
        resultTime = 0.0
    }

    companion object {
        /** The whole swing, from the bat behind the batter to the follow-through. */
        const val SWING_DURATION = 0.2
        /** The bat is square across the plate at this fraction of the swing. */
        const val CONTACT_FRACTION = 0.45
        const val CONTACT_DELAY = SWING_DURATION * CONTACT_FRACTION
        /** Pause after a strike or foul before the next pitch. */
        const val RESULT_DURATION = 0.45
        /** Pause after a fair hit, while the ball flies, before the at-bat ends. */
        const val HIT_RESULT_DURATION = 0.8
        /** Contact this many fair windows either side of perfect still touches the ball, but fouls it off. */
        const val FOUL_WINDOW_FACTOR = 2.0
        /** The foul lines are this far either side of straight up the middle (radians). */
        const val FOUL_LINE_ANGLE = PI / 4
        /** The widest a foul ball flies from straight up the middle (radians). */
        const val MAX_FOUL_ANGLE = 80.0 * PI / 180
        /**
         * A hit within this angle either side of straight up the middle (radians) is "down the middle"
         * and earns [MIDDLE_BONUS]. 10° is the middle quarter of the fair timing window.
         */
        const val MIDDLE_CONE_ANGLE = 10.0 * PI / 180
        const val MIDDLE_BONUS = 2.0
        /** Scored rules: the at-bat is always this many pitches. */
        const val SCORED_PITCHES = 3

        /** Bat geometry in field units: the hands pivot beside the plate. */
        val batPivot = Vec2(0.36, 0.82)
        const val BAT_LENGTH = 0.27
        /**
         * Bat angles in screen radians (0 = pointing right, y down). It rests pointing back at the
         * catcher and sweeps anticlockwise through the plate to the follow-through.
         */
        const val BAT_REST_ANGLE = PI / 2
        const val BAT_SWEEP = BAT_REST_ANGLE / CONTACT_FRACTION

        /**
         * Scored: one pitch's share of the quality. A fair hit scores by how close to perfect the contact
         * was (1 dead centre, 0 at the edge of the fair window); anything else scores 0.
         */
        fun pitchQuality(result: Result): Double {
            val hit = result as? Result.Hit ?: return 0.0
            return max(0.0, 1 - abs(hit.timing))
        }

        fun isDownTheMiddle(timing: Double): Boolean =
            abs(timing) <= 1 && abs(sprayAngle(timing)) <= MIDDLE_CONE_ANGLE

        /** Spray angle from straight up the middle for a contact timing: fair inside ±1, foul beyond. */
        fun sprayAngle(timing: Double): Double {
            val magnitude = abs(timing)
            val angle = if (magnitude <= 1) {
                magnitude * FOUL_LINE_ANGLE * 0.9
            } else {
                val past = min((magnitude - 1) / (FOUL_WINDOW_FACTOR - 1), 1.0)
                FOUL_LINE_ANGLE + 0.08 + past * (MAX_FOUL_ANGLE - FOUL_LINE_ANGLE - 0.08)
            }
            return if (timing < 0) -angle else angle
        }

        fun pitchPosition(p: Double, drift: Double): Vec2 {
            val start = BaseballPuzzle.releasePoint
            return Vec2(start.x + drift * p * p, start.y + (BaseballPuzzle.CONTACT_Y - start.y) * p)
        }
    }
}
