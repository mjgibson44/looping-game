package com.mgibson.loopinggame.games.gridmath

import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import kotlin.math.max
import kotlin.math.min

/** A square grid of positive values and a target. At least one subset of cells sums to the target. */
data class GridMathPuzzle(
    /** Cells per row and column (3 or 4). */
    val size: Int = 3,
    /** Row-major, size × size values. Always positive. */
    val values: List<Int>,
    /** Never equal to a single cell's value (so every answer needs 2+ taps). */
    val target: Int,
    /** The subset the generator built the target from. Any other subset with the same sum also wins. */
    val solution: Set<Int>,
) {
    init {
        require(values.size == size * size)
    }

    val cellCount: Int get() = size * size

    /**
     * True when adding some of the unselected cells to `selection` reaches the target exactly, so the
     * selection is still part of at least one answer. The empty selection asks whether the puzzle has an
     * answer at all (the target is positive, so the empty subset never counts).
     *
     * Every cell is positive, so a sum past the target can never come back down. Otherwise it's a
     * subset-sum over the unselected cells, bounded by the gap left: at most cells × target steps.
     */
    fun canComplete(selection: Set<Int>): Boolean {
        val gap = target - selection.sumOf { values[it] }
        if (gap <= 0) return gap == 0
        // reachable[s]: some subset of the cells seen so far adds up to s.
        val reachable = BooleanArray(gap + 1)
        reachable[0] = true
        for (cell in 0 until cellCount) {
            if (cell in selection || values[cell] > gap) continue
            for (s in gap downTo values[cell]) {
                if (reachable[s - values[cell]]) reachable[s] = true
            }
            if (reachable[gap]) return true
        }
        return reachable[gap]
    }
}

object GridMathGenerator {
    data class Parameters(
        /** The grid is gridSize × gridSize. */
        val gridSize: Int,
        /** Cell values (decoys aside). */
        val values: IntRange,
        /** Number of cells in the built solution. */
        val solutionSizes: IntRange,
        /** The target always lands in this range. */
        val targetRange: IntRange,
        /**
         * Near-miss decoys: cells just under the target (target − 1 down to target − (smallest value − 1)).
         * They look like a great start, but what's left to add is smaller than any cell, so they're never
         * part of an answer and tapping one loses.
         */
        val nearMisses: Int,
    )

    // Tier table (tune here)
    //
    // Every cell is positive, so a selection that passes the target can never come back down.
    // | Tier | Grid | Cell values | Answer uses | Target | Near-miss decoys |
    // |------|------|-------------|-------------|--------|------------------|
    // | 1    | 3×3  | 1–9         | 3 cells     | 10–20  | 0                |
    // | 2    | 3×3  | 2–12        | 3 cells     | 15–28  | 1                |
    // | 3    | 3×3  | 3–15        | 3–4 cells   | 20–36  | 1                |
    // | 4    | 4×4  | 3–18        | 3–4 cells   | 24–44  | 2                |
    // | 5    | 4×4  | 4–22        | 3–5 cells   | 30–52  | 2                |
    // | 6    | 4×4  | 5–25        | 4–5 cells   | 36–60  | 3                |
    //
    // Every tier must stay constructible: for each solution size k, k × values must overlap the
    // target range (the fallback relies on it). Player-paced: a quick player finds an answer in
    // about 4–6s, inside the 8s reward. One tap that can't be part of an answer loses.
    fun parameters(difficulty: Double): Parameters {
        val tier = Tier.of(difficulty)
        return Parameters(
            gridSize = tier.pick(3, 3, 3, 4, 4, 4),
            values = tier.pick(1..9, 2..12, 3..15, 3..18, 4..22, 5..25),
            solutionSizes = tier.pick(3..3, 3..3, 3..4, 3..4, 3..5, 4..5),
            targetRange = tier.pick(10..20, 15..28, 20..36, 24..44, 30..52, 36..60),
            nearMisses = tier.pick(0, 1, 1, 2, 2, 3),
        )
    }

    const val MAX_ATTEMPTS = 2000

    /**
     * Rolls a full grid and a solution subset, retrying until the subset's sum lands in the target range
     * and no single cell equals it. Then turns a few cells outside the solution into near misses.
     */
    fun generate(difficulty: Double, rng: SeededRNG): GridMathPuzzle {
        val params = parameters(difficulty)
        val cellCount = params.gridSize * params.gridSize
        repeat(MAX_ATTEMPTS) {
            val values = List(cellCount) { rng.nextInt(params.values) }
            val size = rng.nextInt(params.solutionSizes)
            val solution = rng.shuffled((0 until cellCount).toList()).take(size).toSet()
            val target = solution.sumOf { values[it] }
            if (target in params.targetRange && target !in values) {
                return withNearMisses(GridMathPuzzle(params.gridSize, values, target, solution), params, rng)
            }
        }
        return withNearMisses(fallback(params, rng), params, rng)
    }

    /**
     * Replaces up to `nearMisses` cells outside the solution with values a little under the target. The
     * gap left (1 ... smallest value − 1) is smaller than every other cell, and a near miss plus any other
     * cell overshoots, so no answer can use one.
     */
    private fun withNearMisses(puzzle: GridMathPuzzle, params: Parameters, rng: SeededRNG): GridMathPuzzle {
        val maxGap = params.values.first - 1
        if (params.nearMisses <= 0 || maxGap < 1) return puzzle
        val values = puzzle.values.toMutableList()
        val spare = rng.shuffled((0 until puzzle.cellCount).filter { it !in puzzle.solution })
        for (cell in spare.take(params.nearMisses)) {
            values[cell] = puzzle.target - rng.nextInt(1..maxGap)
        }
        return GridMathPuzzle(puzzle.size, values, puzzle.target, puzzle.solution)
    }

    /**
     * Practically never reached. Builds the solution from parts that add up to a chosen target, then
     * fills the rest at random (avoiding the target value).
     */
    private fun fallback(params: Parameters, rng: SeededRNG): GridMathPuzzle {
        val cellCount = params.gridSize * params.gridSize
        val lo = params.values.first
        val hi = params.values.last
        val size = params.solutionSizes.firstOrNull { k ->
            k * lo <= params.targetRange.last && k * hi >= params.targetRange.first
        } ?: params.solutionSizes.first
        val target = rng.nextInt(max(params.targetRange.first, size * lo)..min(params.targetRange.last, size * hi))
        // Spread the target over `size` parts within the value range.
        val parts = MutableList(size) { lo }
        var remaining = target - size * lo
        while (remaining > 0) {
            val i = rng.nextInt(size)
            if (parts[i] < hi) {
                parts[i] += 1
                remaining -= 1
            }
        }
        val cells = rng.shuffled((0 until cellCount).toList())
        val values = MutableList(cellCount) { 0 }
        for ((cell, part) in cells.zip(parts)) values[cell] = part
        for (cell in cells.drop(size)) {
            do {
                values[cell] = rng.nextInt(params.values)
            } while (values[cell] == target)
        }
        // A solution part can only equal the target when size is 1, which no tier allows.
        return GridMathPuzzle(params.gridSize, values, target, cells.take(size).toSet())
    }
}
