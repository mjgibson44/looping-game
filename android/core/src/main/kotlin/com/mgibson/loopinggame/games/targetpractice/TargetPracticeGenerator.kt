package com.mgibson.loopinggame.games.targetpractice

import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import com.mgibson.loopinggame.core.Vec2
import com.mgibson.loopinggame.core.lerp
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin
import kotlin.math.sqrt
import kotlin.math.tan

/**
 * World units are metres-ish: the field is `FIELD_WIDTH` × `FIELD_HEIGHT`, ground at y = 0, y up. The
 * bow sits at bottom-left and the target, a tall board with a bullseye strip across its middle,
 * somewhere on the right.
 */
object TargetPracticeTuning {
    const val FIELD_WIDTH = 10.0
    const val FIELD_HEIGHT = 7.0
    const val BOW_X = 0.8
    const val BOW_Y = 1.0
    const val GRAVITY = 9.8

    const val MIN_ANGLE = 5.0
    const val MAX_ANGLE = 80.0
    const val MIN_SPEED = 2.0
    const val MAX_SPEED = 11.5

    /** Half the target board's width. Its height is per tier (`TargetPracticePuzzle.targetHalfHeight`). */
    const val TARGET_HALF_WIDTH = 0.17
    /** Extra hit margin beyond the drawn target (arrow tip thickness). */
    const val HIT_FORGIVENESS = 0.06
    /** Extra margin either side of the drawn bullseye strip. */
    const val STRIP_FORGIVENESS = 0.03
    /** Seconds for hitting the bullseye strip. */
    const val BULLSEYE_BONUS = 2.0
    /** Pause after a miss before aiming again, and after the last shot before the outcome. */
    const val SETTLE_TIME = 0.45
    /** Safety cap on flight time. */
    const val MAX_FLIGHT_TIME = 6.0

    fun speed(power: Double): Double = lerp(MIN_SPEED, MAX_SPEED, power)

    fun power(speed: Double): Double = (speed - MIN_SPEED) / (MAX_SPEED - MIN_SPEED)
}

/**
 * Swift's `stride(from:through:by:)` over doubles: `start + i * step` for every value up to `end`
 * (computed by multiplying, not by adding, so error doesn't build up).
 */
internal fun strideThrough(start: Double, end: Double, step: Double): Sequence<Double> =
    generateSequence(0) { it + 1 }.map { start + it * step }.takeWhile { it <= end }

/** A floating block between the bow and the target. It rises well above the straight line to the target, so the arrow has to arc over it. */
data class TargetPracticeBarrier(
    /** Left edge. */
    val x: Double,
    val width: Double,
    val bottom: Double,
    val top: Double,
) {
    /** Whether a point is inside the block, grown by `pad` on every side. */
    fun contains(point: Vec2, pad: Double = 0.0): Boolean =
        point.x >= x - pad && point.x <= x + width + pad && point.y >= bottom - pad && point.y <= top + pad
}

data class TargetPracticePuzzle(
    /** Centre of the target board. */
    val targetX: Double,
    val targetY: Double,
    /** Half the board's height. */
    val targetHalfHeight: Double,
    /** Half the height of the bullseye strip across the board's middle. */
    val stripHalfHeight: Double,
    /** Seconds for the aim line to sweep 5° → 80° → 5°. */
    val aimPeriod: Double,
    /** Seconds for the power meter to go 0 → 1 → 0. */
    val powerPeriod: Double,
    val barrier: TargetPracticeBarrier? = null,
    /** Arrows the player gets. */
    val shots: Int = 3,
    /** The target slides up and down its post by this much either side of `targetY` (0 = still). */
    val targetAmplitude: Double = 0.0,
    /** Seconds for one full up-and-down cycle of a moving target. */
    val targetPeriod: Double = 3.0,
    /** The bullseye strip is drawn and pays a bonus. Off where bonuses are (no time bank to pay into). */
    val bullseye: Boolean = true,
) {
    /** Target centre height at `time` seconds into the round. */
    fun targetY(time: Double): Double {
        if (targetAmplitude <= 0) return targetY
        return targetY + targetAmplitude * sin(2 * PI * time / targetPeriod)
    }
}

object TargetPracticeGenerator {
    data class Params(
        val targetHalfHeight: Double,
        val stripHalfHeight: Double,
        val targetX: ClosedFloatingPointRange<Double>,
        val targetY: ClosedFloatingPointRange<Double>,
        val aimPeriod: Double,
        val powerPeriod: Double,
        /** Minimum span of launch angles (degrees) that can hit the target centre. */
        val minAngleSpan: Double,
        /** How far the barrier's top sits above the straight line from bow to target. */
        val barrierClearance: ClosedFloatingPointRange<Double>,
        /** Minimum span of launch angles (degrees) that clear the barrier and still hit the centre. */
        val minClearSpan: Double,
        /** Arrows the player gets. */
        val shots: Int,
        /** Where the barrier sits, as a fraction of the way from the bow to the target. */
        val barrierAlong: ClosedFloatingPointRange<Double>,
        /** Moving target: up/down travel either side of centre (0 = still), and cycle time. */
        val targetAmplitude: Double,
        val targetPeriod: Double,
    )

    /**
     * Per-tier tuning. The aim and power sweeps stay the same on every tier; harder tiers make the
     * target placement harder instead (shorter board, thinner strip, further, higher, taller barrier
     * nearer the target), and from tier 4 the target slides up and down its post.
     *
     * | Tier | Half height | Strip ± | Target x | Target y | Barrier top above line | Barrier along | Moves      | Shots |
     * |------|-------------|---------|----------|----------|------------------------|---------------|------------|-------|
     * |  1   |  0.60       | 0.12    | 5.5–8.0  | 1.0–3.8  | 0.9–1.3                | 0.40–0.60     | no         |   3   |
     * |  2   |  0.50       | 0.11    | 6.2–8.6  | 1.8–4.6  | 1.2–1.6                | 0.50–0.65     | no         |   3   |
     * |  3   |  0.42       | 0.10    | 6.8–9.0  | 2.5–5.2  | 1.4–1.9                | 0.55–0.70     | no         |   3   |
     * |  4   |  0.42       | 0.09    | 6.5–9.0  | 2.2–4.4  | 1.4–1.8                | 0.50–0.65     | ±0.9, 3s   |   3   |
     * |  5   |  0.38       | 0.085   | 6.8–9.0  | 2.3–4.3  | 1.4–1.9                | 0.55–0.70     | ±1.0, 2.8s |   3   |
     * |  6   |  0.34       | 0.08    | 7.0–9.2  | 2.4–4.2  | 1.5–1.9                | 0.55–0.70     | ±1.0, 2.5s |   3   |
     *
     * Aim sweep 2.6s and power sweep 2.2s on every tier. Every tier keeps `minAngleSpan` 12° and
     * `minClearSpan` 6° (reachable over the barrier); a moving target must be reachable at its centre
     * and both ends of its travel.
     */
    fun params(tier: Tier): Params = tier.pick(
        Params(0.60, 0.12, 5.5..8.0, 1.0..3.8, 2.6, 2.2, 12.0, 0.9..1.3, 6.0, 3, 0.40..0.60, 0.0, 3.0),
        Params(0.50, 0.11, 6.2..8.6, 1.8..4.6, 2.6, 2.2, 12.0, 1.2..1.6, 6.0, 3, 0.50..0.65, 0.0, 3.0),
        Params(0.42, 0.10, 6.8..9.0, 2.5..5.2, 2.6, 2.2, 12.0, 1.4..1.9, 6.0, 3, 0.55..0.70, 0.0, 3.0),
        Params(0.42, 0.09, 6.5..9.0, 2.2..4.4, 2.6, 2.2, 12.0, 1.4..1.8, 6.0, 3, 0.50..0.65, 0.9, 3.0),
        Params(0.38, 0.085, 6.8..9.0, 2.3..4.3, 2.6, 2.2, 12.0, 1.4..1.9, 6.0, 3, 0.55..0.70, 1.0, 2.8),
        Params(0.34, 0.08, 7.0..9.2, 2.4..4.2, 2.6, 2.2, 12.0, 1.5..1.9, 6.0, 3, 0.55..0.70, 1.0, 2.5),
    )

    fun params(difficulty: Double): Params = params(Tier.of(difficulty))

    const val BARRIER_WIDTH = 0.3
    const val BARRIER_BOTTOM = 0.55
    /** The arrow must pass at least this far above the barrier for a layout to count as clearable. */
    const val BARRIER_MARGIN = 0.15

    /** With `bonuses` off the board has no bullseye strip; the layout is the same. */
    fun generate(difficulty: Double, rng: SeededRNG, bonuses: Boolean = true): TargetPracticePuzzle =
        layout(difficulty, rng).copy(bullseye = bonuses)

    private fun layout(difficulty: Double, rng: SeededRNG): TargetPracticePuzzle {
        val p = params(difficulty)
        repeat(200) {
            val x = lerp(p.targetX.start, p.targetX.endInclusive, rng.unit())
            val y = lerp(p.targetY.start, p.targetY.endInclusive, rng.unit())
            // A moving target must be fair at the centre and both ends of its travel.
            val heights = if (p.targetAmplitude > 0) listOf(y - p.targetAmplitude, y, y + p.targetAmplitude) else listOf(y)
            if (!heights.all { it - p.targetHalfHeight > 0.3 && it + p.targetHalfHeight < TargetPracticeTuning.FIELD_HEIGHT }) return@repeat
            if (!heights.all { feasibleAngleSpan(x, it) >= p.minAngleSpan }) return@repeat
            val barrier = makeBarrier(
                x, y,
                along = lerp(p.barrierAlong.start, p.barrierAlong.endInclusive, rng.unit()),
                clearance = lerp(p.barrierClearance.start, p.barrierClearance.endInclusive, rng.unit()),
            ) ?: return@repeat
            if (!heights.all { clearAngleSpan(x, it, barrier) >= p.minClearSpan }) return@repeat
            return puzzle(x, y, barrier, p)
        }
        // Practically never needed: a known-comfortable layout.
        val barrier = makeBarrier(7.0, 2.5, along = 0.5, clearance = 1.2)
        return puzzle(7.0, 2.5, barrier, p)
    }

    private fun puzzle(x: Double, y: Double, barrier: TargetPracticeBarrier?, p: Params) = TargetPracticePuzzle(
        targetX = x,
        targetY = y,
        targetHalfHeight = p.targetHalfHeight,
        stripHalfHeight = p.stripHalfHeight,
        aimPeriod = p.aimPeriod,
        powerPeriod = p.powerPeriod,
        barrier = barrier,
        shots = p.shots,
        targetAmplitude = p.targetAmplitude,
        targetPeriod = p.targetPeriod,
    )

    /**
     * A barrier `along` (0...1) of the way from the bow to the target, its top `clearance` above the
     * straight line between them. Null if it wouldn't fit under the top of the field.
     */
    fun makeBarrier(targetX: Double, targetY: Double, along: Double, clearance: Double): TargetPracticeBarrier? {
        val t = TargetPracticeTuning
        val centre = t.BOW_X + (targetX - t.BOW_X) * along
        val lineY = t.BOW_Y + (targetY - t.BOW_Y) * (centre - t.BOW_X) / (targetX - t.BOW_X)
        val top = lineY + clearance
        if (top >= t.FIELD_HEIGHT - 1.2) return null
        return TargetPracticeBarrier(centre - BARRIER_WIDTH / 2, BARRIER_WIDTH, BARRIER_BOTTOM, top)
    }

    /** Height of the arc at horizontal position `x`. */
    fun arcHeight(angleDegrees: Double, speed: Double, x: Double): Double {
        val t = TargetPracticeTuning
        val theta = angleDegrees * PI / 180
        val dx = x - t.BOW_X
        return t.BOW_Y + tan(theta) * dx - t.GRAVITY * dx * dx / (2 * speed * speed * cos(theta) * cos(theta))
    }

    /** Whether this arc passes comfortably over the barrier. */
    fun clears(barrier: TargetPracticeBarrier, angleDegrees: Double, speed: Double): Boolean =
        strideThrough(barrier.x - 0.05, barrier.x + barrier.width + 0.05, 0.05).all {
            arcHeight(angleDegrees, speed, it) > barrier.top + BARRIER_MARGIN
        }

    /** Degrees of the allowed angle range (1° resolution) that hit the centre and clear the barrier. */
    fun clearAngleSpan(targetX: Double, targetY: Double, barrier: TargetPracticeBarrier): Double =
        clearAngles(targetX, targetY, barrier).size.toDouble()

    /** Whole-degree launch angles that hit the target centre and clear the barrier (if any). */
    fun clearAngles(targetX: Double, targetY: Double, barrier: TargetPracticeBarrier?): List<Double> {
        val t = TargetPracticeTuning
        return strideThrough(t.MIN_ANGLE, t.MAX_ANGLE, 1.0).filter { angle ->
            if (exactPower(angle, targetX, targetY) == null) return@filter false
            val speed = exactSpeed(angle, targetX, targetY) ?: return@filter false
            barrier?.let { clears(it, angle, speed) } ?: true
        }.toList()
    }

    /** Launch speed for which the arc from the bow at `angle` passes exactly through (x, y), or null if no such arc exists. */
    fun exactSpeed(angleDegrees: Double, targetX: Double, targetY: Double): Double? {
        val t = TargetPracticeTuning
        val theta = angleDegrees * PI / 180
        val dx = targetX - t.BOW_X
        val dy = targetY - t.BOW_Y
        val denom = 2 * cos(theta) * cos(theta) * (dx * tan(theta) - dy)
        if (dx <= 0 || denom <= 0) return null
        return sqrt(t.GRAVITY * dx * dx / denom)
    }

    /** Exact launch power that hits the target centre at this angle, if it is in 0...1. */
    fun exactPower(angleDegrees: Double, targetX: Double, targetY: Double): Double? {
        val v = exactSpeed(angleDegrees, targetX, targetY) ?: return null
        val power = TargetPracticeTuning.power(v)
        return if (power in 0.0..1.0) power else null
    }

    /** Degrees of the allowed angle range (1° resolution) from which the centre is reachable. */
    fun feasibleAngleSpan(targetX: Double, targetY: Double): Double {
        val t = TargetPracticeTuning
        var count = 0
        var angle = t.MIN_ANGLE
        while (angle <= t.MAX_ANGLE) {
            if (exactPower(angle, targetX, targetY) != null) count += 1
            angle += 1
        }
        return count.toDouble()
    }
}
