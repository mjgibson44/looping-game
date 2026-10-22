package com.mgibson.loopinggame.games.spotdifference

import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import kotlin.math.min

/**
 * Concentric rings, outermost first, each an index into the view's palette. The colours are always
 * distinct within a combo so every ring is visible and swaps/reversals always produce a different combo.
 */
data class SpotDifferenceCombo(val rings: List<Int>) {
    val hasDistinctColors: Boolean get() = rings.toSet().size == rings.size

    /** Number of ring positions that differ. */
    fun distance(other: SpotDifferenceCombo): Int = rings.zip(other.rings).count { (a, b) -> a != b }

    /** Same set of colours in a different order (a swap or a reversal). */
    fun isPermutationOf(other: SpotDifferenceCombo): Boolean = this != other && rings.toSet() == other.rings.toSet()
}

data class SpotDifferencePuzzle(
    val columns: Int,
    val rows: Int,
    val target: SpotDifferenceCombo,
    /** Row-major, `columns * rows` cells. Exactly one equals `target`. */
    val cells: List<SpotDifferenceCombo>,
    val targetIndex: Int,
    /** The palette indices in play this round (subset of the full palette). */
    val colors: List<Int>,
)

object SpotDifferenceGenerator {
    /** Size of the full palette the view knows how to draw. */
    const val PALETTE_SIZE = 4
    /** The widest and tallest grids any tier uses (the view is sized for these on an iPhone SE). */
    const val MAX_COLUMNS = 8
    const val MAX_ROWS = 9

    data class Parameters(
        val columns: Int,
        val rows: Int,
        /** How many palette colours are used this round. */
        val colorCount: Int,
        /** Concentric rings per cell (all distinct colours, so at most `colorCount`). */
        val ringCount: Int,
        /** Relative weights for picking each decoy kind. */
        val oneRingWeight: Double,
        val permutationWeight: Double,
        val otherWeight: Double,
    ) {
        companion object {
            fun of(difficulty: Double): Parameters = parameters(Tier.of(difficulty))
        }
    }

    /**
     * Per-tier settings. Edit here to tune.
     * - grid: columns × rows, growing from 25 cells to 72
     * - colours: palette colours in play (max `PALETTE_SIZE`)
     * - rings: rings per cell
     * - oneRing / permutation / other: relative decoy weights. "One ring" decoys differ from the target in a
     *   single ring (the hardest to spot), "permutation" decoys reorder the target's colours, "other" is the rest.
     *   With as many rings as colours (tiers 1, 5 and 6) every decoy is a permutation.
     *
     * Player-paced: scanning the biggest grid takes a quick player about 6s, inside the 8s reward.
     */
    fun parameters(tier: Tier): Parameters = tier.pick(
        //                       grid   colours  rings  oneRing  permutation  other
        /* tier 1 */ Parameters(5, 5,   3,       3,     0.40,    0.30,        0.30),
        /* tier 2 */ Parameters(6, 6,   4,       3,     0.50,    0.30,        0.20),
        /* tier 3 */ Parameters(7, 7,   4,       3,     0.60,    0.30,        0.10),
        /* tier 4 */ Parameters(8, 8,   4,       3,     0.65,    0.30,        0.05),
        /* tier 5 */ Parameters(8, 8,   4,       4,     0.60,    0.30,        0.10),
        /* tier 6 */ Parameters(8, 9,   4,       4,     0.60,    0.30,        0.10),
    )

    /** Every ordered selection of `length` distinct values from `values`. */
    fun arrangements(values: List<Int>, length: Int): List<List<Int>> {
        if (length <= 0) return listOf(emptyList())
        val result = mutableListOf<List<Int>>()
        for ((index, value) in values.withIndex()) {
            val rest = values.toMutableList().also { it.removeAt(index) }
            for (tail in arrangements(rest, length - 1)) result.add(listOf(value) + tail)
        }
        return result
    }

    private class Bucket(val weight: Double, val combos: List<SpotDifferenceCombo>)

    fun make(difficulty: Double, rng: SeededRNG): SpotDifferencePuzzle {
        val params = Parameters.of(difficulty)
        val colors = rng.shuffled((0 until PALETTE_SIZE).toList()).take(params.colorCount)

        val ringCount = min(params.ringCount, colors.size)
        val target = SpotDifferenceCombo(rng.shuffled(colors).take(ringCount))

        // Every distinct-colour combo from the round's colours, bucketed by how close it is to the target.
        val oneRing = mutableListOf<SpotDifferenceCombo>()
        val permutations = mutableListOf<SpotDifferenceCombo>()
        val others = mutableListOf<SpotDifferenceCombo>()
        for (rings in arrangements(colors, ringCount)) {
            val combo = SpotDifferenceCombo(rings)
            if (combo == target) continue
            when {
                combo.isPermutationOf(target) -> permutations.add(combo)
                combo.distance(target) == 1 -> oneRing.add(combo)
                else -> others.add(combo)
            }
        }

        val buckets = listOf(
            Bucket(params.oneRingWeight, oneRing),
            Bucket(params.permutationWeight, permutations),
            Bucket(params.otherWeight, others),
        ).filter { it.combos.isNotEmpty() }
        val totalWeight = buckets.sumOf { it.weight }

        val count = params.columns * params.rows
        val targetIndex = rng.nextInt(count)
        val cells = ArrayList<SpotDifferenceCombo>(count)
        for (index in 0 until count) {
            if (index == targetIndex) {
                cells.add(target)
                continue
            }
            var roll = rng.unit() * totalWeight
            var bucket = buckets.last().combos
            for (candidate in buckets) {
                if (roll < candidate.weight) {
                    bucket = candidate.combos
                    break
                }
                roll -= candidate.weight
            }
            cells.add(bucket[rng.nextInt(bucket.size)])
        }

        return SpotDifferencePuzzle(params.columns, params.rows, target, cells.toList(), targetIndex, colors)
    }
}
