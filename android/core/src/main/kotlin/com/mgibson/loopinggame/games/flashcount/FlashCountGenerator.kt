package com.mgibson.loopinggame.games.flashcount

import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import com.mgibson.loopinggame.core.lerp
import kotlin.math.ceil
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.sqrt

/** The shapes that can flash. Each is drawn inside its item's bounding circle. */
enum class FlashCountKind(
    /** Plural name for the headline ("Count the stars"). */
    val plural: String,
) {
    STAR("stars"),
    CIRCLE("circles"),
    SQUARE("squares"),
    TRIANGLE("triangles"),
    HEART("hearts"),
    DIAMOND("diamonds"),
}

/** One shape on the field. */
data class FlashCountItem(
    val kind: FlashCountKind,
    /** Index into the view's palette (`0 until FlashCountPuzzle.COLOR_COUNT`). */
    val color: Int,
    /** Centre in field units (`0...WIDTH` × `0...HEIGHT`, y down). */
    val x: Double,
    val y: Double,
    /** Bounding radius in field units: the shape is drawn entirely inside this circle. */
    val radius: Double,
    /** Slight tilt in radians. Always 0 for circles. */
    val rotation: Double,
)

/** One round: the shapes, which kind to count, and how long they stay on screen. */
data class FlashCountPuzzle(
    val items: List<FlashCountItem>,
    val targetKind: FlashCountKind,
    /** The colour every target shares, or null when targets come in mixed colours. */
    val targetColor: Int?,
    /** Seconds the shapes are on screen. */
    val flashDuration: Double,
) {
    /** The answer: how many items are of the target kind. */
    val count: Int get() = items.count { it.kind == targetKind }
    val hasDistractors: Boolean get() = items.any { it.kind != targetKind }

    companion object {
        /** Field size in abstract units. The view scales it uniformly to fit. */
        const val WIDTH = 1.0
        const val HEIGHT = 0.8
        const val COLOR_COUNT = 7
        /** Clear space between any two shapes' bounding circles. */
        const val MIN_GAP = 0.02
        /** Clear space between a shape's bounding circle and the field edge. */
        const val EDGE_MARGIN = 0.012
    }
}

object FlashCountGenerator {
    /** How distractor colours relate to the targets' colour. */
    enum class ColorRule {
        /** No distractors: every shape gets any colour. */
        MIXED,
        /** Targets share one colour and no distractor uses it. */
        TARGET_COLOR_RESERVED,
    }

    data class Parameters(
        val targets: IntRange,
        val distractors: IntRange,
        /** How many other kinds the distractors are drawn from. */
        val distractorKinds: Int,
        val flashDuration: Double,
        /** Bounding radius range in field units (the field is 1 wide). */
        val radius: ClosedFloatingPointRange<Double>,
        val colorRule: ColorRule,
    )

    /** Largest tilt either way, in radians (about 17°). */
    const val MAX_ROTATION = 0.3

    /*
     * Tier table (tune here)
     *
     * | Tier | Targets | Distractors      | Flash | Radius      | Colours                      |
     * |------|---------|------------------|-------|-------------|------------------------------|
     * | 1    | 4–8     | none             | 1.3s  | 0.075–0.105 | mixed                        |
     * | 2    | 6–10    | none             | 1.0s  | 0.065–0.095 | mixed                        |
     * | 3    | 6–10    | 3–5 of 2 kinds   | 0.9s  | 0.055–0.085 | targets one colour, reserved |
     * | 4    | 7–11    | 4–6 of 3 kinds   | 0.8s  | 0.050–0.075 | targets one colour, reserved |
     * | 5    | 7–11    | 5–7 of 3 kinds   | 0.75s | 0.050–0.070 | targets one colour, reserved |
     * | 6    | 7–11    | 6–8 of 4 kinds   | 0.7s  | 0.050–0.065 | targets one colour, reserved |
     *
     * Tiers 5 and 6 keep tier 4's target count (more than 11 can't be counted in a flash) and get harder
     * through more distractors, smaller shapes and a shorter flash. Distractors never wear the targets'
     * colour: telling small shapes apart by outline alone in a 0.7s flash was too hard.
     */
    fun parameters(difficulty: Double): Parameters {
        val tier = Tier.of(difficulty)
        val reserved = ColorRule.TARGET_COLOR_RESERVED
        return Parameters(
            targets = tier.pick(4..8, 6..10, 6..10, 7..11, 7..11, 7..11),
            distractors = tier.pick(0..0, 0..0, 3..5, 4..6, 5..7, 6..8),
            distractorKinds = tier.pick(0, 0, 2, 3, 3, 4),
            flashDuration = tier.pick(1.3, 1.0, 0.9, 0.8, 0.75, 0.7),
            radius = tier.pick(0.075..0.105, 0.065..0.095, 0.055..0.085, 0.05..0.075, 0.05..0.07, 0.05..0.065),
            colorRule = tier.pick(ColorRule.MIXED, ColorRule.MIXED, reserved, reserved, reserved, reserved),
        )
    }

    fun generate(difficulty: Double, rng: SeededRNG): FlashCountPuzzle {
        val params = parameters(difficulty)
        val targetKind = rng.pick(FlashCountKind.entries)
        val targetCount = rng.nextInt(params.targets)
        val distractorCount = rng.nextInt(params.distractors)
        val otherKinds = rng.shuffled(FlashCountKind.entries.filter { it != targetKind }).take(max(1, params.distractorKinds))
        val targetColor = rng.nextInt(FlashCountPuzzle.COLOR_COUNT)

        val looks = mutableListOf<Pair<FlashCountKind, Int>>()
        repeat(targetCount) {
            val color = if (params.colorRule == ColorRule.MIXED) rng.nextInt(FlashCountPuzzle.COLOR_COUNT) else targetColor
            looks.add(targetKind to color)
        }
        for (index in 0 until distractorCount) {
            // Cycle through the distractor kinds so each one shows up.
            val kind = otherKinds[index % otherKinds.size]
            val color = when (params.colorRule) {
                ColorRule.MIXED -> rng.nextInt(FlashCountPuzzle.COLOR_COUNT)
                ColorRule.TARGET_COLOR_RESERVED -> otherColor(targetColor, rng)
            }
            looks.add(kind to color)
        }
        rng.shuffle(looks)

        val spots = layout(looks.size, params.radius, rng)
        val items = looks.zip(spots).map { (look, spot) ->
            val rotation = if (look.first == FlashCountKind.CIRCLE) 0.0 else lerp(-MAX_ROTATION, MAX_ROTATION, rng.unit())
            FlashCountItem(look.first, look.second, spot.x, spot.y, spot.radius, rotation)
        }
        return FlashCountPuzzle(
            items = items,
            targetKind = targetKind,
            targetColor = if (params.colorRule == ColorRule.MIXED) null else targetColor,
            flashDuration = params.flashDuration,
        )
    }

    /**
     * A distractor colour that isn't the targets' colour or a neighbouring hue in the palette (red beside
     * orange or pink), so the targets stand out at a glance.
     */
    private fun otherColor(color: Int, rng: SeededRNG): Int =
        (color + rng.nextInt(2..(FlashCountPuzzle.COLOR_COUNT - 2))) % FlashCountPuzzle.COLOR_COUNT

    // Layout

    /** A placed bounding circle in field units. */
    data class Spot(val x: Double, val y: Double, val radius: Double)

    const val LAYOUT_ATTEMPTS = 60
    const val TRIES_PER_ITEM = 120

    /**
     * Bounding circles that never overlap (with `MIN_GAP` between them) and sit inside the field. Random
     * sizes and positions; falls back to a plain grid at the smallest size if the random scatter keeps
     * failing (practically never: tests check many seeds).
     */
    fun layout(count: Int, radius: ClosedFloatingPointRange<Double>, rng: SeededRNG): List<Spot> {
        repeat(LAYOUT_ATTEMPTS) {
            val radii = List(count) { lerp(radius.start, radius.endInclusive, rng.unit()) }
                // Biggest first: they're the hardest to fit.
                .sortedDescending()
            scatter(radii, rng)?.let { return it }
        }
        return gridLayout(count, radius.start, rng)
    }

    private fun scatter(radii: List<Double>, rng: SeededRNG): List<Spot>? {
        val margin = FlashCountPuzzle.EDGE_MARGIN
        val placed = mutableListOf<Spot>()
        for (r in radii) {
            var found: Spot? = null
            for (i in 0 until TRIES_PER_ITEM) {
                val spot = Spot(
                    lerp(r + margin, FlashCountPuzzle.WIDTH - r - margin, rng.unit()),
                    lerp(r + margin, FlashCountPuzzle.HEIGHT - r - margin, rng.unit()),
                    r,
                )
                if (placed.all { isClear(it, spot) }) {
                    found = spot
                    break
                }
            }
            placed.add(found ?: return null)
        }
        return placed
    }

    /**
     * Cell centres of a grid with enough cells, all at one radius. Always valid for every tier's largest
     * count at its smallest radius.
     */
    fun gridLayout(count: Int, radius: Double, rng: SeededRNG): List<Spot> {
        if (count <= 0) return emptyList()
        val w = FlashCountPuzzle.WIDTH
        val h = FlashCountPuzzle.HEIGHT
        val cols = max(1, ceil(sqrt(count * w / h)).toInt())
        val rows = ceil(count.toDouble() / cols).toInt()
        val cellWidth = w / cols
        val cellHeight = h / rows
        val cells = rng.shuffled((0 until cols * rows).toList()).take(count)
        return cells.map { cell -> Spot((cell % cols + 0.5) * cellWidth, (cell / cols + 0.5) * cellHeight, radius) }
    }

    fun isClear(a: Spot, b: Spot): Boolean = hypot(a.x - b.x, a.y - b.y) >= a.radius + b.radius + FlashCountPuzzle.MIN_GAP
}
