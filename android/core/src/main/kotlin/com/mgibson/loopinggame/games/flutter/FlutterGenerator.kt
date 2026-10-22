package com.mgibson.loopinggame.games.flutter

import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import com.mgibson.loopinggame.core.Vec2
import com.mgibson.loopinggame.core.lerp
import kotlin.math.PI
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

/**
 * World units: the floor is y = 0 and the ceiling y = [VIEW_HEIGHT]; the visible strip is [VIEW_WIDTH]
 * units wide. The bird stays at screen x = [BIRD_X] while the world scrolls left at `speed` units/s, so
 * its world x is `BIRD_X + speed * time`.
 */
object FlutterTuning {
    const val VIEW_WIDTH = 6.4
    const val VIEW_HEIGHT = 7.5
    /** The canvas also shows this much ground below the floor. */
    const val GROUND_DEPTH = 0.4

    const val BIRD_X = 1.6
    /** Drawn radius of the bird; the hitbox is a little smaller to be fair. */
    const val BIRD_RADIUS = 0.26
    const val HIT_RADIUS = 0.22

    const val GRAVITY = 18.0
    /**
     * A flap sets the upward speed to this (it doesn't add up), so a flap always rises [flapRise] units
     * before falling again.
     */
    const val FLAP_VELOCITY = 5.4
    const val MAX_FALL_SPEED = 9.0
    val flapRise: Double get() = FLAP_VELOCITY * FLAP_VELOCITY / (2 * GRAVITY)
    /**
     * The bird starts here and gets one free flap when the round starts (or, on the first tiers,
     * hovers here for a moment, see [FlutterPuzzle.hover]).
     */
    const val START_Y = 3.4

    const val PIPE_WIDTH = 0.7
    /**
     * Seconds before the first gate's centre reaches the bird (from tier 3; the first tiers give
     * longer, see [FlutterGenerator.Params.leadIn]).
     */
    const val LEAD_IN = 1.4
    /** A gap's edges (including its movement) stay at least this far from the floor and ceiling. */
    const val EDGE_MARGIN = 0.7

    /**
     * Reachability: between gates the course never asks the bird to climb faster than [CLIMB_RATE] or
     * drop faster than [DROP_RATE] (units/s), leaving [SETTLE_TIME] to line up. Steady flapping three to
     * five times a second climbs at about 3–4 units/s.
     */
    const val CLIMB_RATE = 2.8
    const val DROP_RATE = 3.5
    const val SETTLE_TIME = 0.15

    /** A moving gap bobs up and down with this period (s). */
    const val MOVE_PERIOD = 2.6

    const val BONUS_SECONDS = 2
    const val BONUS_RADIUS = 0.2
    /** The bonus diamond's centre sits this far inside the gap from one of its edges. */
    const val BONUS_INSET = 0.25

    /** Points duel: radius of the dot drawn at each gap's centre. */
    const val AIM_DOT_RADIUS = 0.07
}

data class FlutterGate(
    /** World x of the pipes' centre line. */
    val x: Double,
    /** Gap centre when not moving (and the centre of its bobbing). */
    val baseY: Double,
    val gapHeight: Double,
    /** Vertical bobbing amplitude (0 for a still gap). */
    val amplitude: Double,
    /** Bobbing phase (radians). */
    val phase: Double,
) {
    fun gapCenter(time: Double): Double {
        if (amplitude <= 0) return baseY
        return baseY + amplitude * sin(phase + 2 * PI * time / FlutterTuning.MOVE_PERIOD)
    }

    fun gapBottom(time: Double): Double = gapCenter(time) - gapHeight / 2
    fun gapTop(time: Double): Double = gapCenter(time) + gapHeight / 2
    val minX: Double get() = x - FlutterTuning.PIPE_WIDTH / 2
    val maxX: Double get() = x + FlutterTuning.PIPE_WIDTH / 2
}

data class FlutterBonus(
    val gateIndex: Int,
    /** Offset from the gate's gap centre (moves with the gap). */
    val offset: Double,
)

data class FlutterPuzzle(
    val speed: Double,
    val gates: List<FlutterGate>,
    val bonus: FlutterBonus?,
    /**
     * Seconds the bird holds its starting height before gravity takes it, unless it flaps first
     * (0: it opens with a free flap instead). Gives a moment to get oriented on the first tiers.
     */
    val hover: Double = 0.0,
) {
    /**
     * Seconds between the bird's back clearing gate `index - 1` (or the start, for 0) and its front
     * reaching gate `index`.
     */
    fun freeTime(before: Int): Double {
        val r = FlutterTuning.HIT_RADIUS
        val entry = (gates[before].minX - r - FlutterTuning.BIRD_X) / speed
        val exit = if (before == 0) 0.0 else (gates[before - 1].maxX + r - FlutterTuning.BIRD_X) / speed
        return entry - exit
    }

    /** Elapsed seconds at which the bird clears the last gate (the round is won then). */
    val finishTime: Double
        get() = (gates.last().maxX + FlutterTuning.HIT_RADIUS - FlutterTuning.BIRD_X) / speed

    fun bonusPosition(time: Double): Vec2? {
        val bonus = bonus ?: return null
        val gate = gates[bonus.gateIndex]
        return Vec2(gate.x, gate.gapCenter(time) + bonus.offset)
    }
}

object FlutterGenerator {
    data class Params(
        val speed: Double,
        val gateCount: Int,
        val gapHeight: Double,
        /** Distance between consecutive gates' centres (units). */
        val spacing: Double,
        /** Largest change in gap height from one gate to the next (before the reach limit). */
        val swing: Double,
        /**
         * Every change is at least this share of `swing` (where the slope allows), so higher tiers keep
         * making the bird climb and dive.
         */
        val minSwing: Double,
        /** Seconds before the first gate's centre reaches the bird. */
        val leadIn: Double = FlutterTuning.LEAD_IN,
        /** Seconds the bird hovers at the start until the first flap ([FlutterPuzzle.hover]). */
        val hover: Double = 0.0,
    )

    /**
     * Per-tier tuning. Edit these to tune the game.
     *
     * | Tier | Speed | Gates | Gap  | Spacing | Swing | Min swing |
     * |------|-------|-------|------|---------|-------|-----------|
     * |  1   |  3.4  |   5   | 2.1  |   3.8   |  1.6  |   50%     |
     * |  2   |  3.8  |   5   | 1.95 |   4.0   |  1.9  |   55%     |
     * |  3   |  4.2  |   6   | 1.72 |   4.2   |  2.2  |   60%     |
     * |  4   |  4.5  |   6   | 1.6  |   4.4   |  2.4  |   65%     |
     * |  5   |  4.8  |   6   | 1.5  |   4.5   |  2.6  |   70%     |
     * |  6   |  5.1  |   7   | 1.42 |   4.6   |  2.8  |   75%     |
     *
     * One flap rises about 0.8 and the bird is 0.44 across, so a gap under about 1.3 can't be flown
     * through. Gaps never move. A swing is also capped by how far the bird can climb or drop between two
     * gates, so wider spacing on high tiers leaves room for the bigger ones. The course scrolls at a
     * fixed speed, so its length (at most the reward minus 3 s) is set by the gate count, spacing and
     * speed. Tiers 1 and 2 also give time to get oriented: the bird hovers for 1 s (0.6 s) until the
     * first flap, and the first gate arrives after 2.1 s (1.8 s) instead of 1.4 s.
     */
    fun params(tier: Tier): Params = tier.pick(
        Params(speed = 3.4, gateCount = 5, gapHeight = 2.1, spacing = 3.8, swing = 1.6, minSwing = 0.5,
            leadIn = 2.1, hover = 1.0),
        Params(speed = 3.8, gateCount = 5, gapHeight = 1.95, spacing = 4.0, swing = 1.9, minSwing = 0.55,
            leadIn = 1.8, hover = 0.6),
        Params(speed = 4.2, gateCount = 6, gapHeight = 1.72, spacing = 4.2, swing = 2.2, minSwing = 0.6),
        Params(speed = 4.5, gateCount = 6, gapHeight = 1.6, spacing = 4.4, swing = 2.4, minSwing = 0.65),
        Params(speed = 4.8, gateCount = 6, gapHeight = 1.5, spacing = 4.5, swing = 2.6, minSwing = 0.7),
        Params(speed = 5.1, gateCount = 7, gapHeight = 1.42, spacing = 4.6, swing = 2.8, minSwing = 0.75),
    )

    fun params(difficulty: Double): Params = params(Tier.of(difficulty))

    /** The largest rise and drop the bird can manage in `freeTime` seconds. */
    data class Reach(val up: Double, val down: Double)

    /** The largest rise and drop (in gap centre, counting both gaps' bobbing) the bird can manage in `freeTime` seconds. */
    fun reach(freeTime: Double): Reach {
        val t = max(0.0, freeTime - FlutterTuning.SETTLE_TIME)
        return Reach(FlutterTuning.CLIMB_RATE * t, FlutterTuning.DROP_RATE * t)
    }

    /** With `bonuses` off (no time bank to pay into) there is no bonus diamond; the gates are the same. */
    fun generate(difficulty: Double, rng: SeededRNG, bonuses: Boolean = true): FlutterPuzzle {
        val p = params(difficulty)
        val tune = FlutterTuning
        val gates = mutableListOf<FlutterGate>()
        var previousY = tune.START_Y
        var previousAmplitude = 0.0

        for (index in 0 until p.gateCount) {
            val x = tune.BIRD_X + p.speed * p.leadIn + index * p.spacing
            val amplitude = 0.0
            val phase = 0.0
            val low = tune.EDGE_MARGIN + p.gapHeight / 2 + amplitude
            val high = tune.VIEW_HEIGHT - tune.EDGE_MARGIN - p.gapHeight / 2 - amplitude

            val entry = (x - tune.PIPE_WIDTH / 2 - tune.HIT_RADIUS - tune.BIRD_X) / p.speed
            val exit = if (index == 0) 0.0 else (x - p.spacing + tune.PIPE_WIDTH / 2 + tune.HIT_RADIUS - tune.BIRD_X) / p.speed
            val reach = reach(entry - exit)
            val bob = amplitude + previousAmplitude
            val up = max(0.0, min(if (index == 0) Double.POSITIVE_INFINITY else p.swing, reach.up - bob))
            val down = max(0.0, min(if (index == 0) Double.POSITIVE_INFINITY else p.swing, reach.down - bob))
            val lo = max(low, previousY - down)
            val hi = min(high, previousY + up)

            val y: Double
            if (index == 0) {
                y = lerp(lo, hi, rng.unit())
            } else {
                // A real swing: at least the tier's minimum share of its swing, up or down, where it fits.
                val magnitude = lerp(p.swing * p.minSwing, p.swing, rng.unit())
                val roomUp = hi - previousY
                val roomDown = previousY - lo
                var goUp = rng.chance(0.5)
                // Turn round when the chosen way is too short and the other way has more room.
                if (goUp && roomUp < magnitude && roomDown > roomUp) {
                    goUp = false
                } else if (!goUp && roomDown < magnitude && roomUp > roomDown) {
                    goUp = true
                }
                y = min(max(previousY + (if (goUp) magnitude else -magnitude), lo), hi)
            }
            gates.add(FlutterGate(x, y, p.gapHeight, amplitude, phase))
            previousY = y
            previousAmplitude = amplitude
        }

        // The bonus: a diamond tucked under the top lip or over the bottom lip of a later gate.
        val bonusGate = 1 + (rng.unit() * (p.gateCount - 1)).toInt()
        val side = if (rng.chance(0.5)) 1.0 else -1.0
        val bonus = FlutterBonus(bonusGate, side * (p.gapHeight / 2 - tune.BONUS_INSET))
        return FlutterPuzzle(p.speed, gates, if (bonuses) bonus else null, p.hover)
    }
}
