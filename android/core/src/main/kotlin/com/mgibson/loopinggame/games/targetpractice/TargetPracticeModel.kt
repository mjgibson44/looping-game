package com.mgibson.loopinggame.games.targetpractice

import com.mgibson.loopinggame.core.Vec2
import com.mgibson.loopinggame.core.lerp
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

/** Exact projectile motion from the bow. */
data class TargetPracticeArc(val angleDegrees: Double, val speed: Double) {
    fun position(t: Double): Vec2 {
        val tune = TargetPracticeTuning
        val theta = angleDegrees * PI / 180
        return Vec2(
            tune.BOW_X + speed * cos(theta) * t,
            tune.BOW_Y + speed * sin(theta) * t - 0.5 * tune.GRAVITY * t * t,
        )
    }

    /** Direction of travel in radians (screen-independent, y up). */
    fun heading(t: Double): Double {
        val theta = angleDegrees * PI / 180
        return atan2(speed * sin(theta) - TargetPracticeTuning.GRAVITY * t, speed * cos(theta))
    }
}

/**
 * One arrow. Its [trace] grows in place while it flies (an arrow's flight is a few hundred points, so
 * copying it every step would be wasteful); [copy] gives an independent copy.
 */
class TargetPracticeShot(
    val arc: TargetPracticeArc,
    val trace: MutableList<Vec2>,
    var hit: Boolean = false,
    /** The arrow struck the bullseye strip across the middle of the target. */
    var bullseye: Boolean = false,
    /** The arrow stuck in the barrier. */
    var blocked: Boolean = false,
    /** For a hit: how far above (+) or below (−) the target's centre the tip struck. */
    var offset: Double? = null,
) {
    fun copy() = TargetPracticeShot(arc, trace.toMutableList(), hit, bullseye, blocked, offset)
}

class TargetPracticeModel(val puzzle: TargetPracticePuzzle) {
    enum class Outcome { PLAYING, WON, LOST }

    enum class Phase {
        AIMING,
        POWERING,
        FLYING,
        /** Waiting a moment after a shot resolved. */
        SETTLING,
    }

    var time: Double = 0.0
        private set
    var phase: Phase = Phase.AIMING
        private set
    var phaseStart: Double = 0.0
        private set
    var lockedAngle: Double? = null
        private set
    /** Finished shots, oldest first. */
    var shots: List<TargetPracticeShot> = emptyList()
        private set
    /** The arrow in flight. */
    var current: TargetPracticeShot? = null
        private set
    var flightTime: Double = 0.0
        private set
    var outcome: Outcome = Outcome.PLAYING
        private set
    /** Clock for the moving target; it stops once an arrow hits so the arrow stays stuck in it. */
    var targetTime: Double = 0.0
        private set

    fun copy(): TargetPracticeModel = TargetPracticeModel(puzzle).also {
        it.time = time
        it.phase = phase
        it.phaseStart = phaseStart
        it.lockedAngle = lockedAngle
        it.shots = shots.map { shot -> shot.copy() }
        it.current = current?.copy()
        it.flightTime = flightTime
        it.outcome = outcome
        it.targetTime = targetTime
    }

    /** Where the target centre is right now. */
    val targetY: Double get() = puzzle.targetY(targetTime)

    /** The arrow that won the round hit the bullseye strip. The view awards the bonus once. */
    val bonusEarned: Boolean get() = shots.lastOrNull()?.bullseye == true

    /**
     * Scored (a Points duel): the average of a shots factor (1 for a first-arrow hit, 2/3 for the
     * second, 1/3 for the third) and accuracy (1 at the target's centre, 0 at its top or bottom edge).
     * 0 until an arrow hits.
     */
    val quality: Double
        get() {
            val index = shots.indexOfFirst { it.hit }
            if (index < 0) return 0.0
            val offset = shots[index].offset ?: return 0.0
            return quality(index, puzzle.shots, offset, puzzle.targetHalfHeight)
        }

    val shotsFired: Int get() = shots.size + (if (current == null) 0 else 1)
    val shotsRemaining: Int get() = puzzle.shots - shotsFired

    /** Angle shown by the aim line (sweeping while aiming, locked afterwards). */
    val displayAngle: Double
        get() {
            if (phase == Phase.AIMING) {
                return lerp(TargetPracticeTuning.MIN_ANGLE, TargetPracticeTuning.MAX_ANGLE, triangle(time - phaseStart, puzzle.aimPeriod))
            }
            return lockedAngle ?: current?.arc?.angleDegrees ?: TargetPracticeTuning.MIN_ANGLE
        }

    /** Power meter value 0...1 (only meaningful while powering). */
    val displayPower: Double
        get() = if (phase == Phase.POWERING) triangle(time - phaseStart, puzzle.powerPeriod) else 0.0

    /** The single button: lock angle, then lock power and fire. */
    fun tap() {
        if (outcome != Outcome.PLAYING) return
        when (phase) {
            Phase.AIMING -> {
                lockedAngle = displayAngle
                phase = Phase.POWERING
                phaseStart = time
            }
            Phase.POWERING -> fire(lockedAngle ?: displayAngle, displayPower)
            Phase.FLYING, Phase.SETTLING -> Unit
        }
    }

    /** Launch an arrow. Exposed for tests; the UI goes through [tap]. */
    fun fire(angleDegrees: Double, power: Double) {
        if (outcome != Outcome.PLAYING || shotsRemaining <= 0 || current != null) return
        val tune = TargetPracticeTuning
        val angle = min(tune.MAX_ANGLE, max(tune.MIN_ANGLE, angleDegrees))
        val arc = TargetPracticeArc(angle, tune.speed(min(1.0, max(0.0, power))))
        current = TargetPracticeShot(arc, mutableListOf(arc.position(0.0)))
        lockedAngle = angle
        flightTime = 0.0
        phase = Phase.FLYING
        phaseStart = time
    }

    fun step(dt: Double) {
        if (outcome != Outcome.PLAYING) return
        time += dt
        if (shots.none { it.hit }) targetTime += dt
        when (phase) {
            Phase.AIMING, Phase.POWERING -> Unit
            Phase.FLYING -> advanceArrow(dt)
            Phase.SETTLING -> {
                if (time - phaseStart < TargetPracticeTuning.SETTLE_TIME) return
                if (shots.lastOrNull()?.hit == true) {
                    outcome = Outcome.WON
                } else if (shotsRemaining == 0) {
                    outcome = Outcome.LOST
                } else {
                    phase = Phase.AIMING
                    phaseStart = time
                    lockedAngle = null
                }
            }
        }
    }

    private fun advanceArrow(dt: Double) {
        val shot = current ?: return
        val tune = TargetPracticeTuning
        val previous = shot.arc.position(flightTime)
        flightTime += dt
        val next = shot.arc.position(flightTime)
        shot.trace.add(next)

        val pad = tune.HIT_FORGIVENESS
        val entry = segment(
            previous, next,
            minX = puzzle.targetX - tune.TARGET_HALF_WIDTH - pad, maxX = puzzle.targetX + tune.TARGET_HALF_WIDTH + pad,
            minY = targetY - puzzle.targetHalfHeight - pad, maxY = targetY + puzzle.targetHalfHeight + pad,
        )
        val hit = entry != null
        val blocked = puzzle.barrier?.contains(next, pad = 0.03) ?: false
        val landed = next.y <= 0 || next.x >= tune.FIELD_WIDTH + 0.5 || flightTime >= tune.MAX_FLIGHT_TIME
        if (entry != null) {
            shot.hit = true
            // Where the tip struck decides the bullseye; the arrow stays stuck there.
            shot.bullseye = puzzle.bullseye && abs(entry.y - targetY) <= puzzle.stripHalfHeight + tune.STRIP_FORGIVENESS
            shot.offset = entry.y - targetY
            shot.trace[shot.trace.size - 1] = entry
        } else if (blocked) {
            shot.blocked = true
        }
        if (hit || blocked || landed) {
            shots = shots + shot
            current = null
            phase = Phase.SETTLING
            phaseStart = time
        }
    }

    companion object {
        /** `arrow` is the hitting arrow's index from 0, out of `shots` arrows. */
        fun quality(arrow: Int, shots: Int, offset: Double, halfHeight: Double): Double {
            val shotsFactor = max(0, shots - arrow).toDouble() / max(1, shots)
            val accuracy = if (halfHeight > 0) min(1.0, max(0.0, 1 - abs(offset) / halfHeight)) else 0.0
            return (shotsFactor + accuracy) / 2
        }

        /** 0 → 1 → 0 triangle wave starting at 0. */
        fun triangle(t: Double, period: Double): Double {
            val f = (t / period) % 1.0
            return 1 - abs(f * 2 - 1)
        }

        /**
         * Where segment a→b first touches the rectangle `minX...maxX` × `minY...maxY`, or null if it
         * misses (Liang–Barsky clipping). A segment that starts inside touches at `a`.
         */
        fun segment(a: Vec2, b: Vec2, minX: Double, maxX: Double, minY: Double, maxY: Double): Vec2? {
            val dx = b.x - a.x
            val dy = b.y - a.y
            var enter = 0.0
            var exit = 1.0
            val pairs = arrayOf(-dx to a.x - minX, dx to maxX - a.x, -dy to a.y - minY, dy to maxY - a.y)
            for ((p, q) in pairs) {
                if (p == 0.0) {
                    if (q < 0) return null
                    continue
                }
                val u = q / p
                if (p < 0) enter = max(enter, u) else exit = min(exit, u)
                if (enter > exit) return null
            }
            return Vec2(a.x + enter * dx, a.y + enter * dy)
        }
    }
}
