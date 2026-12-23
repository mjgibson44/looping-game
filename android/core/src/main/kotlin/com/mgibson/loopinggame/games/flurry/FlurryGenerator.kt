package com.mgibson.loopinggame.games.flurry

import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import com.mgibson.loopinggame.core.lerp
import com.mgibson.loopinggame.games.flashcount.FlashCountKind
import kotlin.math.abs

/**
 * One shape crossing the field. Shapes move along lanes: every shape in a lane goes the same way at the
 * same speed, spaced so none ever overlaps another, and lanes never overlap each other.
 */
data class FlurryItem(
    /** The same shapes as Flash Count. */
    val kind: FlashCountKind,
    val lane: Int,
    /** Centre height in field units (`0...HEIGHT`, y down). */
    val y: Double,
    /** Bounding radius in field units: the shape is drawn inside this circle. */
    val radius: Double,
    /** Fixed tilt in radians. Always 0 for circles. */
    val rotation: Double,
    /** Seconds after the flurry starts that the shape begins to come in from the edge. */
    val spawn: Double,
    /** Field units a second. Negative moves right to left. */
    val speed: Double,
) {
    /** Where the centre starts: just off the edge it comes in from. */
    val startX: Double get() = if (speed < 0) FlurryPuzzle.WIDTH + radius else -radius

    /** Centre x at `t` seconds into the flurry. */
    fun x(t: Double): Double = startX + speed * (t - spawn)

    /** When the shape has fully left the far edge. */
    val exitTime: Double get() = spawn + (FlurryPuzzle.WIDTH + 2 * radius) / abs(speed)

    /** True while any part of the shape is on the field. */
    fun isVisible(t: Double): Boolean = t > spawn && t < exitTime
}

data class FlurryPuzzle(val items: List<FlurryItem>, val targetKind: FlashCountKind, val lanes: Int) {
    /** The answer: how many items are of the target kind. */
    val count: Int get() = items.count { it.kind == targetKind }

    /** Seconds from the flurry's start until the last shape has gone. */
    val duration: Double get() = items.maxOfOrNull { it.exitTime } ?: 0.0

    companion object {
        /** Field size in abstract units. The view scales it uniformly to fit. */
        const val WIDTH = 1.0
        const val HEIGHT = 0.8
        /** Clear space between two shapes in a lane. */
        const val MIN_GAP = 0.04
        /** Clear space between shapes in neighbouring lanes (half of it at each lane edge). */
        const val LANE_GAP = 0.02

        fun laneHeight(lanes: Int): Double = HEIGHT / lanes
    }
}

object FlurryGenerator {
    data class Parameters(
        val targets: IntRange,
        val distractors: IntRange,
        /** How many other kinds the distractors are drawn from. */
        val distractorKinds: Int,
        val lanes: Int,
        /** Shapes start coming in over this many seconds. */
        val window: Double,
        /** Seconds a shape takes to cross the field, picked per lane. */
        val crossTime: ClosedFloatingPointRange<Double>,
        /** Some lanes run left to right. */
        val mixedDirections: Boolean,
        val radius: ClosedFloatingPointRange<Double>,
        /** Square and diamond can share a round (a tilted square looks a lot like a diamond in motion). */
        val allowsLookalikes: Boolean,
    )

    /** Largest tilt either way, in radians (about 14°). */
    const val MAX_ROTATION = 0.25

    /*
     * Tier table (tune here, and in the Swift version)
     *
     * | Tier | Targets | Distractors      | Lanes | Window | Cross     | Directions | Radius      |
     * |------|---------|------------------|-------|--------|-----------|------------|-------------|
     * | 1    | 5–7     | 5–7 of 2 kinds   | 4     | 2.4s   | 1.35–1.6s | one way    | 0.065–0.080 |
     * | 2    | 6–8     | 7–9 of 2 kinds   | 4     | 2.6s   | 1.3–1.55s | one way    | 0.065–0.080 |
     * | 3    | 7–9     | 8–11 of 3 kinds  | 5     | 2.8s   | 1.25–1.5s | one way    | 0.055–0.065 |
     * | 4    | 7–10    | 9–12 of 3 kinds  | 5     | 3.0s   | 1.2–1.5s  | both ways  | 0.055–0.065 |
     * | 5    | 8–11    | 11–14 of 3 kinds | 5     | 3.2s   | 1.15–1.4s | both ways  | 0.055–0.065 |
     * | 6    | 9–12    | 12–16 of 4 kinds | 6     | 3.4s   | 1.1–1.35s | both ways  | 0.050–0.055 |
     *
     * The shapes to count are drawn in the accent orange, the rest in ink. Square and diamond only meet
     * from tier 5. The longest round (lead-in + window + slowest crossing + win beat) stays within
     * reward - 3.
     */
    fun parameters(difficulty: Double): Parameters {
        val tier = Tier.of(difficulty)
        return Parameters(
            targets = tier.pick(5..7, 6..8, 7..9, 7..10, 8..11, 9..12),
            distractors = tier.pick(5..7, 7..9, 8..11, 9..12, 11..14, 12..16),
            distractorKinds = tier.pick(2, 2, 3, 3, 3, 4),
            lanes = tier.pick(4, 4, 5, 5, 5, 6),
            window = tier.pick(2.4, 2.6, 2.8, 3.0, 3.2, 3.4),
            crossTime = tier.pick(1.35..1.6, 1.3..1.55, 1.25..1.5, 1.2..1.5, 1.15..1.4, 1.1..1.35),
            mixedDirections = tier >= Tier.FOUR,
            radius = tier.pick(0.065..0.08, 0.065..0.08, 0.055..0.065, 0.055..0.065, 0.055..0.065, 0.05..0.055),
            allowsLookalikes = tier >= Tier.FIVE,
        )
    }

    fun lookalike(kind: FlashCountKind): FlashCountKind? = when (kind) {
        FlashCountKind.SQUARE -> FlashCountKind.DIAMOND
        FlashCountKind.DIAMOND -> FlashCountKind.SQUARE
        else -> null
    }

    fun generate(difficulty: Double, rng: SeededRNG): FlurryPuzzle {
        val params = parameters(difficulty)
        val targetKind = rng.pick(FlashCountKind.entries)
        val targetCount = rng.nextInt(params.targets)
        val distractorCount = rng.nextInt(params.distractors)
        val banned = if (params.allowsLookalikes) null else lookalike(targetKind)
        val otherKinds = rng.shuffled(FlashCountKind.entries.filter { it != targetKind && it != banned })
            .take(params.distractorKinds)
        val kinds = MutableList(targetCount) { targetKind }
        // Cycle through the distractor kinds so each one shows up.
        for (index in 0 until distractorCount) kinds.add(otherKinds[index % otherKinds.size])
        rng.shuffle(kinds)

        // Deal the shapes round the lanes (from a shuffled start) so lane sizes differ by at most one.
        val laneCount = params.lanes
        val firstLane = rng.nextInt(0 until laneCount)
        val laneKinds = List(laneCount) { mutableListOf<FlashCountKind>() }
        for ((index, kind) in kinds.withIndex()) laneKinds[(firstLane + index) % laneCount].add(kind)

        val laneHeight = FlurryPuzzle.laneHeight(laneCount)
        val maxRadius = params.radius.endInclusive
        val items = mutableListOf<FlurryItem>()
        val firstDirection = rng.chance(0.5)
        for (lane in 0 until laneCount) {
            val crossTime = lerp(params.crossTime.start, params.crossTime.endInclusive, rng.unit())
            // Every shape in the lane moves at the speed that takes the largest one across in `crossTime`.
            val magnitude = (FlurryPuzzle.WIDTH + 2 * maxRadius) / crossTime
            val leftToRight = params.mixedDirections && ((lane % 2 == 0) == firstDirection)
            val speed = if (leftToRight) magnitude else -magnitude
            val spawns = spawnTimes(
                laneKinds[lane].size, params.window, (2 * maxRadius + FlurryPuzzle.MIN_GAP) / magnitude, rng,
            )
            val top = lane * laneHeight
            for ((kind, spawn) in laneKinds[lane].zip(spawns)) {
                val radius = lerp(params.radius.start, params.radius.endInclusive, rng.unit())
                val inset = radius + FlurryPuzzle.LANE_GAP / 2
                val y = lerp(top + inset, top + laneHeight - inset, rng.unit())
                val rotation = if (kind == FlashCountKind.CIRCLE) 0.0 else lerp(-MAX_ROTATION, MAX_ROTATION, rng.unit())
                items.add(FlurryItem(kind, lane, y, radius, rotation, spawn, speed))
            }
        }
        return FlurryPuzzle(items.sortedBy { it.spawn }, targetKind, laneCount)
    }

    /**
     * `count` start times in `0...window`, in order, at least `spacing` apart. If they can't all fit,
     * they're squeezed to an even spacing across the window (no tier gets near that).
     */
    fun spawnTimes(count: Int, window: Double, spacing: Double, rng: SeededRNG): List<Double> {
        if (count <= 0) return emptyList()
        val slack = window - (count - 1) * spacing
        if (slack < 0) {
            val step = if (count > 1) window / (count - 1) else 0.0
            return List(count) { it * step }
        }
        return List(count) { rng.unit() * slack }.sorted().mapIndexed { index, offset -> offset + index * spacing }
    }
}
