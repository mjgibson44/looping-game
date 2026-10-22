package com.mgibson.loopinggame.games.icecoldbeer

import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import com.mgibson.loopinggame.core.Vec2
import com.mgibson.loopinggame.core.lerp
import com.mgibson.loopinggame.core.roundToIntAway
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

/**
 * One Ice Cold Beer board. Coordinates are abstract: x runs 0...width left to right and y runs
 * 0...height **bottom to top** (the view flips it). The bar spans the full width and each end slides
 * on a vertical rail at x = 0 and x = width. Points are [Vec2]s.
 */
data class IceColdBeerPuzzle(
    /** Ordinary holes (the ball is lost if it drops into one). */
    val holes: List<Vec2>,
    /** The lit hole in the top band. */
    val target: Vec2,
    /** Where the ball starts along the bar (the bar starts level at the bottom). */
    val startX: Double,
    /** Gravity in units/s², before the rolling factor. */
    val gravity: Double,
    /** Free-space margin the generator's path check guaranteed around every hole's capture circle. */
    val clearance: Double,
    /**
     * The optional bonus hole about halfway up, or null if none could be placed. Sinking the ball in it
     * awards `BONUS_SECONDS` and the ball carries on along the bar; it never ends the round.
     */
    val bonus: Vec2? = null,
) {
    val start: Vec2 get() = Vec2(startX, BAR_MIN)

    companion object {
        const val WIDTH = 1.0
        const val HEIGHT = 1.3
        const val HOLE_RADIUS = 0.05
        /** The ball drops once its centre is within `HOLE_RADIUS - CAPTURE_TOLERANCE` of a hole centre. */
        const val CAPTURE_TOLERANCE = 0.012
        const val CAPTURE_RADIUS = HOLE_RADIUS - CAPTURE_TOLERANCE
        const val BALL_RADIUS = 0.034
        /** Lowest and highest positions of each bar end. */
        const val BAR_MIN = 0.06
        const val BAR_MAX = HEIGHT - 0.04
        /** Maximum height difference between the two ends. */
        const val MAX_TILT = 0.3
        /** Speed of a bar end at full stick deflection (units/s). */
        const val END_SPEED = 0.5
        /** Solid-sphere rolling factor: a = 5/7 · g · sinθ. */
        const val ROLLING_FACTOR = 5.0 / 7.0
        /**
         * Linear rolling resistance (1/s). Enough that a counter-tilt brings the ball back, but low
         * enough that it still carries some momentum and needs catching.
         */
        const val FRICTION = 1.5
        /** Seconds the bonus hole is worth. */
        const val BONUS_SECONDS = 3.0
        /** The band the bonus hole is placed in, around halfway up the board. */
        val bonusBand = 0.58..0.72
        /** The band the target is placed in. */
        val targetBand = (HEIGHT - 0.2)..(HEIGHT - 0.1)
        /** Ordinary holes stay above this so the start area is clear. */
        const val HOLE_FLOOR = 0.22
    }
}

object IceColdBeerGenerator {
    data class Settings(
        /** Ordinary holes on the board. */
        val holeCount: Int,
        /** Holes deliberately dropped near the straight line from start to target. */
        val blockers: Int,
        /** Free-space margin the path check guarantees around every hole's capture circle. */
        val clearance: Double,
        /** Poisson-disc minimum distance between hole centres. */
        val minSpacing: Double,
    )

    /**
     * Gravity in units/s² (before the rolling factor). The same at every tier so the ball always handles
     * the same way; only the board gets harder.
     */
    const val GRAVITY = 6.0

    /**
     * Per-tier board settings. Higher tiers pack in more holes, put more of them on the direct line and
     * leave narrower corridors.
     */
    fun settings(tier: Tier): Settings = tier.pick(
        //       holes  blockers  clearance  spacing
        Settings(10, 1, 0.050, 0.20),
        Settings(12, 2, 0.046, 0.19),
        Settings(14, 2, 0.042, 0.18),
        Settings(16, 3, 0.038, 0.17),
        Settings(18, 3, 0.034, 0.16),
        Settings(20, 4, 0.031, 0.15),
    )

    fun settings(difficulty: Double): Settings = settings(Tier.of(difficulty))

    // Fire (hardcore)

    /** Seconds after play starts before the fire begins to rise. */
    const val FIRE_DELAY = 2.0
    /** Where the fire's flame tips start: just below the bottom edge, so it creeps into view. */
    const val FIRE_START = -0.04

    /**
     * How fast the fire rises (units/s), per tier. It catches a ball sinking the lowest possible lit hole
     * no sooner than the round's reward in seconds (tests check it), so it hurries the player rather than
     * racing them. A careful scripted player wins with the fire ~2 s behind at worst.
     *
     * | Tier | rise/s | catches a ball at the hole |
     * |------|--------|----------------------------|
     * |  1   | 0.072  | 16.8 s                     |
     * |  2   | 0.076  | 16.1 s                     |
     * |  3   | 0.080  | 15.4 s                     |
     * |  4   | 0.084  | 14.7 s                     |
     * |  5   | 0.088  | 14.1 s                     |
     * |  6   | 0.092  | 13.6 s                     |
     */
    fun fireRate(tier: Tier): Double = tier.pick(0.072, 0.076, 0.080, 0.084, 0.088, 0.092)

    /** Seconds from the start of a board until the fire's tips reach `height`, at a steady `tier`. */
    fun fireTime(height: Double, tier: Tier): Double = FIRE_DELAY + max(0.0, height - FIRE_START) / fireRate(tier)

    /**
     * The board for one round. With `withBonus` false (no bonuses in this mode) there's no bonus hole,
     * and the other holes don't leave room for one.
     */
    fun make(difficulty: Double, rng: SeededRNG, withBonus: Boolean = true): IceColdBeerPuzzle {
        val settings = settings(difficulty)
        val count = settings.holeCount
        val spacing = settings.minSpacing
        val clearance = settings.clearance
        val gravity = GRAVITY
        val blockerCount = settings.blockers

        var fallback: IceColdBeerPuzzle? = null
        repeat(500) {
            val target = Vec2(
                lerp(0.15, 0.85, rng.unit()),
                lerp(IceColdBeerPuzzle.targetBand.start, IceColdBeerPuzzle.targetBand.endInclusive, rng.unit()),
            )
            val startX = lerp(0.25, 0.75, rng.unit())
            // The lit hole is never straight above the start.
            if (abs(target.x - startX) < 0.3) return@repeat
            val bonus = if (withBonus) bonusSpot(target, startX, rng) else null
            val holes = placeHoles(count, spacing, target, bonus, startX, blockerCount, rng)
            if (holes.size != count) return@repeat
            val puzzle = IceColdBeerPuzzle(holes, target, startX, gravity, clearance)
            if (fallback == null) fallback = puzzle
            if (path(puzzle) == null) return@repeat
            if (bonus == null) return puzzle
            // The bonus must be reachable from the start, and the target from it; otherwise try the next
            // board. It never blocks the way, since rolling into it doesn't end the round.
            if (path(puzzle, puzzle.start, bonus) != null && path(puzzle, bonus, target) != null) {
                return puzzle.copy(bonus = bonus)
            }
        }
        // Practically unreachable (tests check thousands of seeds); return something playable-looking.
        return fallback ?: IceColdBeerPuzzle(emptyList(), Vec2(0.5, 1.15), 0.5, gravity, clearance)
    }

    /**
     * A spot for the bonus hole about halfway up, off to one side of the straight line from the start to
     * the target, so going for it is a detour through the holes.
     */
    private fun bonusSpot(target: Vec2, startX: Double, rng: SeededRNG): Vec2 {
        val band = IceColdBeerPuzzle.bonusBand
        var spot = Vec2(0.5, (band.start + band.endInclusive) / 2)
        for (i in 0 until 40) {
            spot = Vec2(
                lerp(0.12, IceColdBeerPuzzle.WIDTH - 0.12, rng.unit()),
                lerp(band.start, band.endInclusive, rng.unit()),
            )
            val f = (spot.y - IceColdBeerPuzzle.BAR_MIN) / (target.y - IceColdBeerPuzzle.BAR_MIN)
            if (abs(spot.x - lerp(startX, target.x, f)) >= 0.2) break
        }
        return spot
    }

    /**
     * Dart-throwing Poisson-disc sampling, seeded with a few "blocker" holes on the direct line. Holes
     * keep their spacing from the target and the bonus hole too.
     */
    private fun placeHoles(
        count: Int, spacing: Double, target: Vec2, bonus: Vec2?, startX: Double, blockers: Int, rng: SeededRNG,
    ): List<Vec2> {
        val xRange = 0.06..(IceColdBeerPuzzle.WIDTH - 0.06)
        val yRange = IceColdBeerPuzzle.HOLE_FLOOR..(IceColdBeerPuzzle.HEIGHT - 0.06)
        val placed = mutableListOf(target).apply { if (bonus != null) add(bonus) }
        val holes = mutableListOf<Vec2>()

        fun accept(p: Vec2): Boolean {
            if (p.x !in xRange || p.y !in yRange) return false
            if (!placed.all { it.distance(p) >= spacing }) return false
            placed.add(p)
            holes.add(p)
            return true
        }

        // Holes directly above the start, so raising the bar level never works on its own.
        for (y in listOf(0.4, 0.75)) {
            for (i in 0 until 20) {
                val p = Vec2(startX + (rng.unit() - 0.5) * 0.06, y + (rng.unit() - 0.5) * 0.08)
                if (accept(p)) break
            }
        }

        for (k in 0 until blockers) {
            val f = 0.3 + 0.5 * (k + 0.5) / blockers
            for (i in 0 until 20) {
                val p = Vec2(
                    lerp(startX, target.x, f) + (rng.unit() - 0.5) * 0.08,
                    lerp(IceColdBeerPuzzle.HOLE_FLOOR, target.y, f) + (rng.unit() - 0.5) * 0.08,
                )
                if (accept(p)) break
            }
        }

        var attempts = 0
        while (holes.size < count && attempts < 4000) {
            attempts += 1
            val p = Vec2(
                lerp(xRange.start, xRange.endInclusive, rng.unit()),
                lerp(yRange.start, yRange.endInclusive, rng.unit()),
            )
            accept(p)
        }
        return holes
    }

    // Path check

    /** Grid spacing for the corridor search. */
    const val CELL = 0.02
    /** The search keeps the ball this far inside the rails... */
    const val SIDE_MARGIN = 0.04
    /** ...and this far below the top limit of the bar, so the bar can still tilt around the ball. */
    const val TOP_MARGIN = 0.05

    /**
     * A 4-connected BFS over a grid of ball-centre positions. A cell is free when every ordinary hole's
     * capture circle is at least `clearance` away. Returns the cell centres from the start to the target,
     * or null when the target is unreachable.
     */
    fun path(puzzle: IceColdBeerPuzzle): List<Vec2>? = path(puzzle, puzzle.start, puzzle.target)

    /** The same search between any two points on the board (used for the bonus hole's detour). */
    fun path(puzzle: IceColdBeerPuzzle, origin: Vec2, goal: Vec2): List<Vec2>? {
        val keepOut = IceColdBeerPuzzle.CAPTURE_RADIUS + puzzle.clearance
        return gridPath(
            SIDE_MARGIN..(IceColdBeerPuzzle.WIDTH - SIDE_MARGIN),
            IceColdBeerPuzzle.BAR_MIN..(IceColdBeerPuzzle.BAR_MAX - TOP_MARGIN),
            origin, goal,
        ) { p -> puzzle.holes.all { it.distance(p) >= keepOut } }
    }

    /**
     * A 4-connected BFS over a grid of ball-centre positions spaced `CELL` apart, covering `x` and `y`,
     * where `isFree` says whether the ball's centre may be at a point. Returns the cell centres from
     * `origin` to `goal` (starting and ending exactly at them), or null when `goal` is unreachable.
     */
    fun gridPath(
        x: ClosedFloatingPointRange<Double>, y: ClosedFloatingPointRange<Double>,
        origin: Vec2, goal: Vec2, isFree: (Vec2) -> Boolean,
    ): List<Vec2>? {
        val x0 = x.start
        val y0 = y.start
        val columns = ((x.endInclusive - x0) / CELL).toInt() + 1
        val rows = ((y.endInclusive - y0) / CELL).toInt() + 1

        fun point(c: Int, r: Int) = Vec2(x0 + c * CELL, y0 + r * CELL)
        val free = BooleanArray(columns * rows)
        for (r in 0 until rows) {
            for (c in 0 until columns) free[r * columns + c] = isFree(point(c, r))
        }
        fun nearest(p: Vec2): Pair<Int, Int> {
            val c = min(max(((p.x - x0) / CELL).roundToIntAway(), 0), columns - 1)
            val r = min(max(((p.y - y0) / CELL).roundToIntAway(), 0), rows - 1)
            return c to r
        }
        val (sc, sr) = nearest(origin)
        val (gc, gr) = nearest(goal)
        val startIndex = sr * columns + sc
        val goalIndex = gr * columns + gc
        if (!free[startIndex] || !free[goalIndex]) return null

        val parent = IntArray(columns * rows) { -1 }
        parent[startIndex] = startIndex
        val queue = IntArray(columns * rows)
        var tail = 0
        queue[tail++] = startIndex
        var head = 0
        val steps = arrayOf(0 to 1, 1 to 0, -1 to 0, 0 to -1)
        while (head < tail) {
            val index = queue[head]
            head += 1
            if (index == goalIndex) break
            val c = index % columns
            val r = index / columns
            for ((dc, dr) in steps) {
                val nc = c + dc
                val nr = r + dr
                if (nc < 0 || nc >= columns || nr < 0 || nr >= rows) continue
                val next = nr * columns + nc
                if (!free[next] || parent[next] != -1) continue
                parent[next] = index
                queue[tail++] = next
            }
        }
        if (parent[goalIndex] == -1) return null

        val cells = mutableListOf(goalIndex)
        while (cells.last() != startIndex) cells.add(parent[cells.last()])
        val result = cells.reversed().map { point(it % columns, it / columns) }.toMutableList()
        // Start exactly at the ball and end exactly at the hole.
        result[0] = origin
        result.add(goal)
        return result
    }
}
