package com.mgibson.loopinggame.games.islandgolf

import com.mgibson.loopinggame.core.Vec2
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin

/**
 * One shot at an island green, with retro-golf's three-tap swing meter:
 * 1. **Swing**: the marker leaves the sweet spot and slides left; further left is more power.
 * 2. **Set**: locks the power; the marker heads back right.
 * 3. **Hit**: commits. Where the marker sits against the sweet spot sets the curve.
 * Running off the right edge of the meter is a mishit. The ball must come to rest on the green.
 * Stopping in the bullseye around the pin earns a bonus, and holing it a bigger one.
 * Scored (a Points duel), a ball on the green scores by how close to the pin it stopped ([quality]).
 */
class IslandGolfModel(val puzzle: IslandGolfPuzzle) {
    enum class Outcome { PLAYING, WON, LOST }
    enum class Phase { AIMING, BACKSWING, DOWNSWING, FLYING, ROLLING, DONE }

    /**
     * A resolved shot: the ground track is a quadratic curve from the tee through `control` to `end`,
     * then a straight roll to `rest`.
     */
    data class Shot(
        val control: Vec2,
        val end: Vec2,
        val rest: Vec2,
        val carry: Double,
        /** Apex height above the ground track (yards), for drawing. */
        val peak: Double,
        val landsOnGreen: Boolean,
        val restsOnGreen: Boolean,
        val whiff: Boolean,
        /** Dropped in the cup: a hole in one. `rest` is then the pin. */
        val holed: Boolean = false,
        /** Came to rest in the bullseye (and wasn't holed). */
        val bullseye: Boolean = false,
    )

    /** Degrees, 0 straight up the hole, positive right. */
    var aim: Double = 0.0
        private set
    var phase: Phase = Phase.AIMING
        private set
    /** Meter marker position, 0...1. */
    var marker = SWEET_SPOT
        private set
    private var backswingGoingLeft = true
    var lockedPower: Double = 0.0
        private set
    /** Where the power was locked, kept on the meter for reference. */
    var backswingMark: Double? = null
        private set
    var shot: Shot? = null
        private set
    var phaseTime: Double = 0.0
        private set
    var time: Double = 0.0
        private set
    var outcome: Outcome = Outcome.PLAYING
        private set

    fun copy(): IslandGolfModel = IslandGolfModel(puzzle).also {
        it.aim = aim
        it.phase = phase
        it.marker = marker
        it.backswingGoingLeft = backswingGoingLeft
        it.lockedPower = lockedPower
        it.backswingMark = backswingMark
        it.shot = shot
        it.phaseTime = phaseTime
        it.time = time
        it.outcome = outcome
    }

    val canAim: Boolean get() = phase == Phase.AIMING && outcome == Outcome.PLAYING

    /** Seconds earned once the ball has stopped: the hole in one or the bullseye, else null. */
    val bonusSeconds: Double?
        get() {
            val shot = shot
            if (phase != Phase.DONE || shot == null) return null
            if (shot.holed) return HOLE_IN_ONE_BONUS
            return if (shot.bullseye) BULLSEYE_BONUS else null
        }

    /**
     * Scored: how close to the pin the ball stopped, 1 when holed falling linearly to 0 at the green's
     * edge (measured out from the pin through the ball). 0 off the green or before it stops.
     */
    val quality: Double
        get() {
            val shot = shot
            if (phase != Phase.DONE || shot == null || !shot.restsOnGreen) return 0.0
            return quality(shot.rest, shot.holed, puzzle)
        }

    /** This puzzle's swing meter timings. */
    val backswingTime: Double get() = BACKSWING_DURATION * puzzle.meterSlowdown
    val downswingTime: Double get() = DOWNSWING_DURATION * puzzle.meterSlowdown

    /** A mishit only dribbles, so it doesn't hang in the air as long. */
    val flightDuration: Double get() = if (shot?.whiff == true) 0.5 else FLIGHT_DURATION

    /** Meter position whose power carries the ball to the pin and rolls out on it in calm air. */
    val pinMarker: Double
        get() {
            val carry = puzzle.pinDistance / (1 + rollFraction(puzzle.pinDistance))
            val power = min(1.0, carry / puzzle.club.yards)
            return SWEET_SPOT * (1 - power)
        }

    /** The button's label for the next tap. */
    val swingLabel: String
        get() = when (phase) {
            Phase.AIMING -> "Swing"
            Phase.BACKSWING -> "Set"
            Phase.DOWNSWING -> "Hit"
            Phase.FLYING, Phase.ROLLING, Phase.DONE -> "…"
        }

    val canSwing: Boolean
        get() = outcome == Outcome.PLAYING && phase in listOf(Phase.AIMING, Phase.BACKSWING, Phase.DOWNSWING)

    fun nudgeAim(steps: Double) {
        if (!canAim) return
        aim = min(max(aim + steps * AIM_STEP, -MAX_AIM), MAX_AIM)
    }

    /** The swing button: start the backswing, lock the power, then commit the shot. */
    fun tapSwing() {
        if (outcome != Outcome.PLAYING) return
        when (phase) {
            Phase.AIMING -> {
                marker = SWEET_SPOT
                backswingGoingLeft = true
                backswingMark = null
                phase = Phase.BACKSWING
            }
            Phase.BACKSWING -> {
                backswingMark = marker
                lockedPower = min(max((SWEET_SPOT - marker) / SWEET_SPOT, 0.0), 1.0)
                phase = Phase.DOWNSWING
            }
            Phase.DOWNSWING -> launch(shot(puzzle, aim, max(0.05, lockedPower), SWEET_SPOT - marker))
            Phase.FLYING, Phase.ROLLING, Phase.DONE -> Unit
        }
    }

    fun step(dt: Double) {
        if (outcome != Outcome.PLAYING) return
        time += dt
        when (phase) {
            Phase.AIMING -> Unit
            Phase.BACKSWING -> {
                marker += (if (backswingGoingLeft) -1 else 1) * SWEET_SPOT / backswingTime * dt
                if (marker <= 0) {
                    marker = 0.0
                    backswingGoingLeft = false
                }
                if (marker >= 1) {
                    marker = 1.0
                    launch(whiff(aim))
                }
            }
            Phase.DOWNSWING -> {
                marker += dt / downswingTime
                if (marker >= 1) {
                    marker = 1.0
                    launch(whiff(aim))
                }
            }
            Phase.FLYING -> {
                phaseTime += dt
                if (phaseTime >= flightDuration) {
                    phaseTime = 0.0
                    phase = if (shot?.landsOnGreen == true) Phase.ROLLING else Phase.DONE
                }
            }
            Phase.ROLLING -> {
                phaseTime += dt
                if (phaseTime >= ROLL_DURATION) {
                    phaseTime = 0.0
                    phase = Phase.DONE
                }
            }
            Phase.DONE -> {
                phaseTime += dt
                if (phaseTime >= RESULT_PAUSE) {
                    outcome = if (shot?.restsOnGreen == true) Outcome.WON else Outcome.LOST
                }
            }
        }
    }

    private fun launch(shot: Shot) {
        this.shot = shot
        phaseTime = 0.0
        phase = Phase.FLYING
    }

    // Drawing helpers

    /** The ball's ground position and its height above it right now. */
    val ball: Pair<Vec2, Double>
        get() {
            val shot = shot ?: return Vec2.zero to 0.0
            return when (phase) {
                Phase.FLYING -> {
                    val t = min(phaseTime / flightDuration, 1.0)
                    val u = 1 - t
                    val position = Vec2(
                        2 * u * t * shot.control.x + t * t * shot.end.x,
                        2 * u * t * shot.control.y + t * t * shot.end.y,
                    )
                    position to shot.peak * sin(PI * t)
                }
                Phase.ROLLING -> {
                    val t = min(phaseTime / ROLL_DURATION, 1.0)
                    val eased = 1 - (1 - t) * (1 - t)
                    Vec2(
                        shot.end.x + (shot.rest.x - shot.end.x) * eased,
                        shot.end.y + (shot.rest.y - shot.end.y) * eased,
                    ) to 0.0
                }
                Phase.DONE -> (if (shot.landsOnGreen) shot.rest else shot.end) to 0.0
                Phase.AIMING, Phase.BACKSWING, Phase.DOWNSWING -> Vec2.zero to 0.0
            }
        }

    companion object {
        const val BULLSEYE_BONUS = 2.0
        const val HOLE_IN_ONE_BONUS = 5.0

        // Swing meter (retro-golf's feel)

        /** Marker rest position across the meter (0 = far left, 1 = far right). */
        const val SWEET_SPOT = 0.75
        /**
         * Seconds the backswing takes from the sweet spot to the left edge, and the downswing across the
         * whole meter, at full speed (tier 3 up; `IslandGolfPuzzle.meterSlowdown` slows it on the first tiers).
         */
        const val BACKSWING_DURATION = 0.72
        const val DOWNSWING_DURATION = 0.57

        // Shot physics (retro-golf's HoleScene)

        /** Fraction of carry the ball curves sideways per unit of accuracy, for a 7 iron. */
        const val CURVE_FACTOR = 0.7
        const val CURVE_REFERENCE_YARDS = 160.0
        /** Longer clubs curve more for the same swing error. */
        const val CURVE_CLUB_EXPONENT = 1.9
        /** Yards of push per mph of wind on a full shot. */
        const val WIND_YARDS_PER_MPH = 2.2
        const val WIND_REFERENCE_YARDS = 250.0
        /** Roll after landing on the green, as a fraction of retro-golf's fairway roll (the green is soft and the target is small). */
        const val GREEN_ROLL_GRIP = 0.25

        // Pacing

        const val AIM_STEP = 1.0
        const val MAX_AIM = 30.0
        const val FLIGHT_DURATION = 1.5
        const val ROLL_DURATION = 0.45
        /** Pause on the result before the round reports. */
        const val RESULT_PAUSE = 0.6

        fun quality(rest: Vec2, holed: Boolean, puzzle: IslandGolfPuzzle): Double {
            if (holed) return 1.0
            val edge = puzzle.edgeDistance(rest)
            if (edge <= 0) return 0.0
            return min(1.0, max(0.0, 1 - rest.distance(puzzle.pin) / edge))
        }

        fun rollFraction(carry: Double): Double = min(carry * 0.09, 22.0) / carry * GREEN_ROLL_GRIP

        /**
         * retro-golf's approach shot: carry from power, pushed along and across by the wind, curved
         * sideways by the swing accuracy (more for longer clubs), then a short roll on the green.
         */
        fun shot(puzzle: IslandGolfPuzzle, aim: Double, power: Double, accuracy: Double): Shot {
            val a = aim * PI / 180
            val dir = Vec2(sin(a), cos(a))
            val perp = Vec2(cos(a), -sin(a)) // right of travel
            val wind = puzzle.windVector
            val along = wind.x * dir.x + wind.y * dir.y
            val cross = wind.x * perp.x + wind.y * perp.y

            val baseCarry = max(10.0, puzzle.club.yards * power)
            val windScale = baseCarry / WIND_REFERENCE_YARDS
            val carry = max(10.0, baseCarry + along * WIND_YARDS_PER_MPH * windScale)
            val clubAmplifier = (puzzle.club.yards / CURVE_REFERENCE_YARDS).pow(CURVE_CLUB_EXPONENT)
            val lateral = accuracy * CURVE_FACTOR * clubAmplifier * carry + cross * WIND_YARDS_PER_MPH * windScale

            val end = Vec2(dir.x * carry + perp.x * lateral, dir.y * carry + perp.y * lateral)
            val control = Vec2(
                dir.x * carry * 0.55 + perp.x * lateral * 0.15,
                dir.y * carry * 0.55 + perp.y * lateral * 0.15,
            )
            val landsOnGreen = puzzle.isOnGreen(end)
            var rest = end
            var holed = false
            if (landsOnGreen) {
                val roll = carry * rollFraction(carry)
                val hx = end.x - control.x
                val hy = end.y - control.y
                val length = max(1e-9, hypot(hx, hy))
                rest = Vec2(end.x + hx / length * roll, end.y + hy / length * roll)
                // The ball drops if it lands in the cup or rolls over it.
                if (distance(puzzle.pin, end, rest) <= IslandGolfPuzzle.CUP_RADIUS) {
                    holed = true
                    rest = puzzle.pin
                }
            }
            val restsOnGreen = landsOnGreen && puzzle.isOnGreen(rest)
            return Shot(
                control, end, rest, carry, peak = min(carry * 0.18, 26.0),
                landsOnGreen = landsOnGreen, restsOnGreen = restsOnGreen, whiff = false,
                holed = holed, bullseye = restsOnGreen && !holed && puzzle.isInBullseye(rest),
            )
        }

        /** Shortest distance from `p` to the segment a→b. */
        fun distance(p: Vec2, a: Vec2, b: Vec2): Double {
            val dx = b.x - a.x
            val dy = b.y - a.y
            val lengthSquared = dx * dx + dy * dy
            val u = if (lengthSquared > 0) min(1.0, max(0.0, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSquared)) else 0.0
            return hypot(a.x + u * dx - p.x, a.y + u * dy - p.y)
        }

        /** A topped shot that dribbles off the tee into the water. */
        fun whiff(aim: Double): Shot {
            val a = aim * PI / 180
            val end = Vec2(sin(a) * 8, cos(a) * 8)
            return Shot(
                Vec2(end.x / 2, end.y / 2), end, end, carry = 8.0, peak = 0.0,
                landsOnGreen = false, restsOnGreen = false, whiff = true,
            )
        }
    }
}
