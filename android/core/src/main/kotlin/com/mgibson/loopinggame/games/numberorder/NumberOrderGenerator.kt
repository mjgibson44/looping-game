package com.mgibson.loopinggame.games.numberorder

import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import com.mgibson.loopinggame.core.lerp
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.sin

/**
 * A number shown on a floating shape, stored exactly as a fraction so ordering never depends on
 * floating-point rounding.
 */
data class NumberOrderValue(
    val numerator: Int,
    /** Always positive. 1 for integers, 10 for decimals, the reduced denominator for fractions. */
    val denominator: Int,
    val style: Style,
) {
    enum class Style { INTEGER, FRACTION, DECIMAL }

    val value: Double get() = numerator.toDouble() / denominator.toDouble()
    val isNegative: Boolean get() = numerator < 0

    /** Unicode minus reads better than a hyphen at large sizes. */
    val sign: String get() = if (numerator < 0) "−" else ""

    /**
     * Single-line text. Fractions are drawn stacked by the view, using [sign], [numerator] and
     * [denominator] directly.
     */
    val text: String
        get() {
            val n = abs(numerator)
            return when (style) {
                Style.INTEGER -> sign + "$n"
                Style.FRACTION -> sign + "$n/$denominator"
                Style.DECIMAL -> sign + "${n / denominator}.${n % denominator}"
            }
        }

    companion object {
        fun integer(n: Int) = NumberOrderValue(n, 1, Style.INTEGER)

        /** Tenths, shown as e.g. `−1.5`. */
        fun tenths(n: Int) = NumberOrderValue(n, 10, Style.DECIMAL)

        /** A fraction in lowest terms. */
        fun fraction(n: Int, d: Int): NumberOrderValue {
            val g = gcd(abs(n), d)
            return NumberOrderValue(n / g, d / g, Style.FRACTION)
        }

        private fun gcd(a: Int, b: Int): Int = if (b == 0) max(a, 1) else gcd(b, a % b)
    }
}

/**
 * One round: the numbers, where their shapes start and how they drift.
 *
 * The field is `WIDTH` × `HEIGHT` abstract units (y down). Every shape collides as a circle of `RADIUS`.
 */
data class NumberOrderPuzzle(
    val items: List<Item>,
    /** true: tap smallest to largest. false: largest to smallest. */
    val ascending: Boolean,
) {
    data class Item(
        val value: NumberOrderValue,
        val x: Double,
        val y: Double,
        val vx: Double,
        val vy: Double,
        /** Cosmetic: index into the view's shape list. */
        val shape: Int,
        /** Cosmetic: index into the view's colour list. */
        val color: Int,
    )

    val count: Int get() = items.size

    /** Item indices in the order they must be tapped. */
    val order: List<Int>
        get() {
            val sorted = items.indices.sortedBy { items[it].value.value }
            return if (ascending) sorted else sorted.reversed()
        }

    companion object {
        const val WIDTH = 1.0
        const val HEIGHT = 1.2
        const val RADIUS = 0.1
        const val SHAPE_COUNT = 4
        const val COLOR_COUNT = 6
    }
}

object NumberOrderGenerator {
    data class Settings(
        /** Shapes on the field. */
        val count: Int,
        /** Range for whole numbers. */
        val integers: IntRange,
        /** How many of the numbers are fractions (e.g. ¾, −5/4). */
        val fractions: Int,
        /** How many are decimals in tenths (e.g. 0.5, −2.3). */
        val decimals: Int,
        /** At least this many numbers are negative. */
        val minNegatives: Int,
        /** Denominators fractions are drawn from (before reducing). */
        val denominators: List<Int>,
        /** Any two numbers differ by at least this much, so no comparison is a coin flip. */
        val minGap: Double,
        /** Drift speed in units per second. */
        val speed: Double,
    )

    // Tuning table (one row per difficulty tier)

    /** Per-tier settings. Edit here to tune. */
    fun settings(tier: Tier): Settings = tier.pick(
        /* tier 1 */ Settings(5, 1..20, 0, 0, 0, emptyList(), 1.0, 0.1),
        /* tier 2 */ Settings(6, -12..15, 0, 0, 2, emptyList(), 1.0, 0.13),
        /* tier 3 */ Settings(6, -9..9, 2, 0, 2, listOf(2, 3, 4), 0.25, 0.15),
        /* tier 4 */ Settings(7, -9..9, 2, 2, 2, listOf(2, 3, 4, 5, 8), 0.15, 0.18),
        /* tier 5 */ Settings(7, -5..5, 3, 2, 3, listOf(2, 3, 4, 5, 6, 8), 0.12, 0.2),
        /* tier 6 */ Settings(8, -3..3, 3, 3, 3, listOf(2, 3, 4, 5, 6, 8), 0.1, 0.22),
    )

    fun settings(difficulty: Double): Settings = settings(Tier.of(difficulty))

    fun make(difficulty: Double, rng: SeededRNG): NumberOrderPuzzle {
        val settings = settings(difficulty)
        val values = makeValues(settings, rng)
        val positions = placeItems(values.size, rng)
        val shapes = values.indices.map { rng.nextInt(NumberOrderPuzzle.SHAPE_COUNT) }
        val colorStart = rng.nextInt(NumberOrderPuzzle.COLOR_COUNT)

        val items = values.mapIndexed { index, value ->
            val angle = rng.unit() * 2 * Math.PI
            val speed = settings.speed * lerp(0.8, 1.2, rng.unit())
            NumberOrderPuzzle.Item(
                value = value,
                x = positions[index].first,
                y = positions[index].second,
                vx = cos(angle) * speed,
                vy = sin(angle) * speed,
                shape = shapes[index],
                color = (colorStart + index) % NumberOrderPuzzle.COLOR_COUNT,
            )
        }
        return NumberOrderPuzzle(items, rng.chance(0.5))
    }

    // Numbers

    /**
     * Distinct numbers, at least `minGap` apart, with enough negatives. Shuffled so the kinds aren't
     * grouped.
     */
    fun makeValues(settings: Settings, rng: SeededRNG): List<NumberOrderValue> {
        val integerCount = settings.count - settings.fractions - settings.decimals
        val kinds = MutableList(integerCount) { NumberOrderValue.Style.INTEGER }
        repeat(settings.fractions) { kinds += NumberOrderValue.Style.FRACTION }
        repeat(settings.decimals) { kinds += NumberOrderValue.Style.DECIMAL }

        var fallback: List<NumberOrderValue> = emptyList()
        repeat(200) {
            rng.shuffle(kinds)
            val values = mutableListOf<NumberOrderValue>()
            for (kind in kinds) {
                for (attempt in 0 until 60) {
                    val candidate = randomValue(kind, settings, rng)
                    if (values.all { abs(it.value - candidate.value) >= settings.minGap - 1e-9 }) {
                        values += candidate
                        break
                    }
                }
            }
            if (values.size != settings.count) return@repeat
            if (fallback.isEmpty()) fallback = values
            if (values.count { it.isNegative } >= settings.minNegatives) return values
        }
        // Practically unreachable (tests check many seeds); still a valid, playable round.
        return fallback.ifEmpty { (1..settings.count).map { NumberOrderValue.integer(it) } }
    }

    private fun randomValue(style: NumberOrderValue.Style, settings: Settings, rng: SeededRNG): NumberOrderValue =
        when (style) {
            NumberOrderValue.Style.INTEGER -> NumberOrderValue.integer(rng.nextInt(settings.integers))
            NumberOrderValue.Style.FRACTION -> {
                // Proper or improper, between −2 and 2, never a whole number.
                val d = if (settings.denominators.isEmpty()) 2 else rng.pick(settings.denominators)
                var n: Int
                do {
                    n = rng.nextInt(-(2 * d - 1)..(2 * d - 1))
                } while (n % d == 0)
                NumberOrderValue.fraction(n, d)
            }
            NumberOrderValue.Style.DECIMAL -> {
                // Tenths between −2.9 and 2.9, never a whole number.
                var n: Int
                do {
                    n = rng.nextInt(-29..29)
                } while (n % 10 == 0)
                NumberOrderValue.tenths(n)
            }
        }

    // Layout

    /** Start positions that don't overlap (with a small gap) and stay inside the field. */
    fun placeItems(count: Int, rng: SeededRNG): List<Pair<Double, Double>> {
        val r = NumberOrderPuzzle.RADIUS
        val minDistance = 2 * r + 0.03
        val placed = mutableListOf<Pair<Double, Double>>()
        var attempts = 0
        while (placed.size < count) {
            attempts++
            val p = Pair(
                lerp(r, NumberOrderPuzzle.WIDTH - r, rng.unit()),
                lerp(r, NumberOrderPuzzle.HEIGHT - r, rng.unit()),
            )
            // After many misses accept anything; the model separates overlaps on the first step.
            if (attempts > 2000 || placed.all { hypot(it.first - p.first, it.second - p.second) >= minDistance }) {
                placed += p
            }
        }
        return placed
    }
}
