package com.mgibson.loopinggame.games.cubecount

import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

enum class CubeCountStyle {
    TERRACES, PYRAMID, TOWERS, L_SHAPE, STEPS, BLOCKS,
    /** Monotone staircase rising toward the back corner. Always fair; used only as a fallback. */
    STAIRCASE;

    companion object {
        val primary = listOf(TERRACES, PYRAMID, TOWERS, L_SHAPE, STEPS, BLOCKS)
    }
}

/** A heightmap of solid cube columns on a size × size footprint. */
data class CubeCountPuzzle(
    val size: Int,
    /** Row-major: index = y * size + x. */
    val heights: List<Int>,
    val style: CubeCountStyle,
) {
    val count: Int get() = heights.sum()

    /** 0 outside the footprint. */
    fun height(x: Int, y: Int): Int = if (x < 0 || y < 0 || x >= size || y >= size) 0 else heights[y * size + x]
}

object CubeCountGenerator {
    /** Smallest and largest count any tier can produce (two digits on the pad). */
    val absoluteCountRange = 12..36

    data class Parameters(
        val size: Int,
        val maxHeight: Int,
        val countRange: IntRange,
        /** Chance a puzzle is forced to the TOWERS style (otherwise every primary style is equally likely). */
        val towerBias: Double,
        /** Shortest tower the TOWERS style builds. */
        val minTowerHeight: Int,
    )

    // Tier table (tune here)
    //
    // | Tier | Cubes | Base | Max height | Tower bias | Min tower |
    // |------|-------|------|------------|------------|-----------|
    // | 1    | 12–18 | 4×4  | 4          | 0          | 2         |
    // | 2    | 15–22 | 5×5  | 4          | 0          | 2         |
    // | 3    | 18–26 | 5×5  | 5          | 0          | 2         |
    // | 4    | 22–30 | 6×6  | 5          | 0.2        | 3         |
    // | 5    | 25–33 | 6×6  | 6          | 0.3        | 3         |
    // | 6    | 28–36 | 6×6  | 6          | 0.4        | 3         |
    //
    // Counting is player-paced: the top tier's 36 cubes take a quick counter about 8s, inside the 11s reward.
    fun parameters(difficulty: Double): Parameters {
        val tier = Tier.of(difficulty)
        return Parameters(
            size = tier.pick(4, 5, 5, 6, 6, 6),
            maxHeight = tier.pick(4, 4, 5, 5, 6, 6),
            countRange = tier.pick(12..18, 15..22, 18..26, 22..30, 25..33, 28..36),
            towerBias = tier.pick(0.0, 0.0, 0.0, 0.2, 0.3, 0.4),
            minTowerHeight = tier.pick(2, 2, 2, 3, 3, 3),
        )
    }

    const val MAX_ATTEMPTS = 40
    /** Swaps [repaired] may make before an attempt is given up. */
    const val MAX_REPAIRS = 16

    fun generate(difficulty: Double, rng: SeededRNG): CubeCountPuzzle {
        val params = parameters(difficulty)
        repeat(MAX_ATTEMPTS) {
            val style = if (rng.chance(params.towerBias)) CubeCountStyle.TOWERS else rng.pick(CubeCountStyle.primary)
            val target = rng.nextInt(params.countRange)
            val grid = CubeCountHeightGrid(params.size, params.maxHeight)
            build(style, grid, target, params, rng)
            grid.adjust(target, rng)
            if (grid.count != target || grid.nonEmptyColumns < 3) return@repeat
            // Fairness depends on which way the pile faces, so try its four mirror images, then
            // repair the first one if none is fair as built.
            val flips = rng.shuffled(listOf(0, 1, 2, 3))
            for (flip in flips) {
                val puzzle = CubeCountPuzzle(params.size, grid.mirrored(flip), style)
                if (CubeCountFairness.isFair(puzzle)) return puzzle
            }
            repaired(CubeCountPuzzle(params.size, grid.mirrored(flips[0]), style))?.let { return it }
        }
        // Fallback: always fair by construction.
        val target = rng.nextInt(params.countRange)
        val grid = CubeCountHeightGrid(params.size, params.maxHeight)
        buildStaircase(grid, target, rng)
        return CubeCountPuzzle(params.size, grid.heights.toList(), CubeCountStyle.STAIRCASE)
    }

    /** Cells in front of a column (toward the viewer) that can hide it or its foot, nearest first. */
    private val frontOffsets = listOf(1 to 1, 1 to 0, 0 to 1, 2 to 1, 1 to 2, 2 to 2, 2 to 0, 0 to 2)

    /**
     * Moves tall columns away from the viewer until the picture has one reading. Each step finds the
     * first cell that breaks the fairness rule and swaps its height with the tallest taller column just
     * in front of it. Swaps keep the count and the set of column heights, and every one moves cubes
     * strictly backward, so the loop always ends. Null if it gets stuck.
     */
    fun repaired(puzzle: CubeCountPuzzle): CubeCountPuzzle? {
        val n = puzzle.size
        val heights = puzzle.heights.toMutableList()
        for (attempt in 0..MAX_REPAIRS) {
            val current = CubeCountPuzzle(n, heights.toList(), puzzle.style)
            val cell = CubeCountFairness.problem(current) ?: return current
            val x = cell % n
            val y = cell / n
            val front = frontOffsets
                .map { (x + it.first) to (y + it.second) }
                .filter { it.first < n && it.second < n }
                .map { it.second * n + it.first }
            // The first of equal maxima, like Swift's `max(by:)`.
            var taller: Int? = null
            for (f in front) if (taller == null || heights[f] > heights[taller]) taller = f
            if (taller == null || heights[taller] <= heights[cell]) return null
            val tmp = heights[cell]
            heights[cell] = heights[taller]
            heights[taller] = tmp
        }
        return null
    }

    // Styles

    fun build(style: CubeCountStyle, grid: CubeCountHeightGrid, target: Int, params: Parameters, rng: SeededRNG) {
        when (style) {
            CubeCountStyle.TERRACES -> buildTerraces(grid, target, rng)
            CubeCountStyle.PYRAMID -> buildPyramid(grid, rng)
            CubeCountStyle.TOWERS -> buildTowers(grid, params.minTowerHeight, rng)
            CubeCountStyle.L_SHAPE -> buildLShape(grid, rng)
            CubeCountStyle.STEPS -> buildSteps(grid, rng)
            CubeCountStyle.BLOCKS -> buildBlocks(grid, target, rng)
            CubeCountStyle.STAIRCASE -> buildStaircase(grid, target, rng)
        }
    }

    private val directions = listOf(1 to 0, -1 to 0, 0 to 1, 0 to -1)

    /** A random walk that drops a cube wherever it goes: clumpy, organic terraces. */
    private fun buildTerraces(grid: CubeCountHeightGrid, target: Int, rng: SeededRNG) {
        val n = grid.size
        var x = rng.nextInt(n)
        var y = rng.nextInt(n)
        var guardSteps = 0
        while (grid.count < target && guardSteps < 2000) {
            guardSteps++
            if (grid[x, y] < grid.maxHeight) grid[x, y] = grid[x, y] + 1
            if (rng.chance(0.7)) {
                val (dx, dy) = rng.pick(directions)
                x = min(n - 1, max(0, x + dx))
                y = min(n - 1, max(0, y + dy))
            }
        }
    }

    /** Pyramid (diamond rings) or ziggurat (square rings) around a peak. */
    private fun buildPyramid(grid: CubeCountHeightGrid, rng: SeededRNG) {
        val n = grid.size
        val cx = rng.nextInt(n)
        val cy = rng.nextInt(n)
        val peak = rng.nextInt(max(2, grid.maxHeight - 1)..grid.maxHeight)
        val ziggurat = rng.chance(0.5)
        for (y in 0 until n) {
            for (x in 0 until n) {
                val dx = abs(x - cx)
                val dy = abs(y - cy)
                val distance = if (ziggurat) max(dx, dy) else dx + dy
                grid[x, y] = max(0, peak - distance)
            }
        }
    }

    /** A handful of separate towers, each at least `minHeight` tall. */
    private fun buildTowers(grid: CubeCountHeightGrid, minHeight: Int, rng: SeededRNG) {
        val n = grid.size
        val towerCount = rng.nextInt(3..min(7, n + 1))
        val cells = rng.shuffled((0 until n * n).toList()).take(towerCount)
        for (cell in cells) {
            grid.heights[cell] = rng.nextInt(min(minHeight, grid.maxHeight)..grid.maxHeight)
        }
    }

    /** Two walls meeting at a corner, one or two cubes thick. */
    private fun buildLShape(grid: CubeCountHeightGrid, rng: SeededRNG) {
        val n = grid.size
        val thickness = rng.nextInt(1..2)
        val cx = rng.nextInt(0..(n - thickness))
        val cy = rng.nextInt(0..(n - thickness))
        val base = rng.nextInt(1..grid.maxHeight)
        val armX = rng.nextInt(2..n)
        val armY = rng.nextInt(2..n)
        val flipX = rng.chance(0.5)
        val flipY = rng.chance(0.5)
        for (i in 0 until armX) {
            for (t in 0 until thickness) {
                val x = if (flipX) cx - i else cx + i
                val wobble = rng.nextInt(-1..1)
                grid.setClamped(x, cy + t, base + wobble)
            }
        }
        for (i in 0 until armY) {
            for (t in 0 until thickness) {
                val y = if (flipY) cy - i else cy + i
                val wobble = rng.nextInt(-1..1)
                grid.setClamped(cx + t, y, base + wobble)
            }
        }
    }

    /** A staircase along one axis or the diagonal, over a sub-rectangle of the footprint. */
    private fun buildSteps(grid: CubeCountHeightGrid, rng: SeededRNG) {
        val n = grid.size
        val w = rng.nextInt(2..n)
        val d = rng.nextInt(2..n)
        val ox = rng.nextInt(0..(n - w))
        val oy = rng.nextInt(0..(n - d))
        val axis = rng.nextInt(0..2)
        val ascending = rng.chance(0.5)
        val start = rng.nextInt(1..2)
        for (y in 0 until d) {
            for (x in 0 until w) {
                var t = when (axis) {
                    0 -> x
                    1 -> y
                    else -> (x + y) / 2
                }
                val span = if (axis == 0) w - 1 else if (axis == 1) d - 1 else (w + d - 2) / 2
                if (!ascending) t = span - t
                grid.setClamped(ox + x, oy + y, start + t)
            }
        }
    }

    /** Rectangular boxes stacked on each other. */
    private fun buildBlocks(grid: CubeCountHeightGrid, target: Int, rng: SeededRNG) {
        val n = grid.size
        var guardSteps = 0
        while (grid.count < target && guardSteps < 40) {
            guardSteps++
            val w = rng.nextInt(1..min(3, n))
            val d = rng.nextInt(1..min(3, n))
            val ox = rng.nextInt(0..(n - w))
            val oy = rng.nextInt(0..(n - d))
            val boxHeight = rng.nextInt(1..2)
            for (y in oy until oy + d) {
                for (x in ox until ox + w) grid.setClamped(x, y, grid[x, y] + boxHeight)
            }
        }
    }

    /**
     * Heights never increase toward the viewer (+x, +y), so every top and every exposed side is in
     * plain sight. Grown one cube at a time to hit the exact target.
     */
    fun buildStaircase(grid: CubeCountHeightGrid, target: Int, rng: SeededRNG) {
        val n = grid.size
        while (grid.count < target) {
            val candidates = mutableListOf<Int>()
            for (y in 0 until n) {
                for (x in 0 until n) {
                    val h = grid[x, y]
                    if (h >= grid.maxHeight) continue
                    if (x > 0 && grid[x - 1, y] <= h) continue
                    if (y > 0 && grid[x, y - 1] <= h) continue
                    candidates += y * n + x
                }
            }
            if (candidates.isEmpty()) return
            grid.heights[rng.pick(candidates)] += 1
        }
    }
}

/** Mutable heightmap used while building a puzzle. */
class CubeCountHeightGrid(val size: Int, val maxHeight: Int) {
    val heights: IntArray = IntArray(size * size)

    val count: Int get() = heights.sum()
    val nonEmptyColumns: Int get() = heights.count { it > 0 }

    operator fun get(x: Int, y: Int): Int = heights[y * size + x]
    operator fun set(x: Int, y: Int, value: Int) { heights[y * size + x] = value }

    /** Mirror image: bit 0 flips x, bit 1 flips y. (Swapping x and y never changes fairness: the view is symmetric.) */
    fun mirrored(flip: Int): List<Int> {
        val result = heights.toMutableList()
        for (y in 0 until size) {
            for (x in 0 until size) {
                val sx = if (flip and 1 != 0) size - 1 - x else x
                val sy = if (flip and 2 != 0) size - 1 - y else y
                result[y * size + x] = heights[sy * size + sx]
            }
        }
        return result
    }

    fun setClamped(x: Int, y: Int, value: Int) {
        if (x < 0 || y < 0 || x >= size || y >= size) return
        this[x, y] = min(maxHeight, max(0, value))
    }

    /** Nudges single cubes on or off until the total matches, keeping the overall shape. */
    fun adjust(target: Int, rng: SeededRNG) {
        while (count > target) {
            val filled = heights.indices.filter { heights[it] > 0 }
            // Prefer trimming the tallest columns so the silhouette stays tidy.
            val tallest = filled.maxOfOrNull { heights[it] } ?: 0
            val pool = if (rng.chance(0.6)) filled.filter { heights[it] == tallest } else filled
            if (pool.isEmpty()) return
            heights[rng.pick(pool)] -= 1
        }
        while (count < target) {
            val growable = heights.indices.filter { cell ->
                if (heights[cell] >= maxHeight) return@filter false
                if (heights[cell] > 0) return@filter true
                val x = cell % size
                val y = cell / size
                listOf(1 to 0, -1 to 0, 0 to 1, 0 to -1).any { (dx, dy) ->
                    val nx = x + dx
                    val ny = y + dy
                    nx >= 0 && ny >= 0 && nx < size && ny < size && this[nx, ny] > 0
                }
            }
            val pool = growable.ifEmpty { heights.indices.filter { heights[it] < maxHeight } }
            if (pool.isEmpty()) return
            heights[rng.pick(pool)] += 1
        }
    }
}
