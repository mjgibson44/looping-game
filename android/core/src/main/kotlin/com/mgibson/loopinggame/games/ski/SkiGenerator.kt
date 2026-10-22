package com.mgibson.loopinggame.games.ski

import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import com.mgibson.loopinggame.core.lerp
import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min

/**
 * World units: the slope is `WIDTH` units wide and course y grows downhill, from the start (y = 0) to the
 * finish line. The skier is at course y = `distance`; the view shows `LOOKAHEAD` units of course ahead of
 * the skier and `SKIER_FROM_BOTTOM` units behind.
 */
object SkiTuning {
    const val WIDTH = 6.0
    /** Visible course height. The canvas is `WIDTH × VIEW_HEIGHT` units. */
    const val VIEW_HEIGHT = 10.5
    /** The skier sits this far above the bottom of the view. */
    const val SKIER_FROM_BOTTOM = 2.4
    const val LOOKAHEAD = VIEW_HEIGHT - SKIER_FROM_BOTTOM

    /** Collision radius of the skier. */
    const val SKIER_HIT_RADIUS = 0.18
    /** The slider steers the skier's target x within `MIN_X..MAX_X`. */
    const val MIN_X = 0.55
    const val MAX_X = WIDTH - 0.55
    /** The skier slides toward the target no faster than this (units/s). */
    const val MAX_LATERAL_SPEED = 4.4
    /** The course never needs more than this fraction of `MAX_LATERAL_SPEED` along the racing line. */
    const val REACH_FRACTION = 0.6
    /** A gate counts when the skier's centre is at least this far inside the poles. */
    const val PASS_INSET = 0.1

    /**
     * Seconds from the start to the first gate (from tier 3; the first tiers give longer, see
     * `SkiGenerator.Params.leadIn`).
     */
    const val LEAD_IN = 1.5
    /** Seconds from the last gate to the finish line. */
    const val FINISH_TAIL = 0.6
    /**
     * No obstacles in the first stretch of course: this many seconds of skiing, so there's a moment to get
     * ready at any speed (from tier 3; see `SkiGenerator.Params.startClearTime`).
     */
    const val START_CLEAR_TIME = 1.2

    /** Where obstacles may start (units down the course) at this tier's speed. */
    fun startClear(p: SkiGenerator.Params): Double = p.speed * p.startClearTime
    /**
     * Obstacles keep at least this far (edge to centre) from a gate's poles and the line between them, and
     * from the finish line.
     */
    const val GATE_CLEARANCE = 0.3
    /** Minimum gap between two obstacles' edges. */
    const val OBSTACLE_SPACING = 0.12

    /**
     * Bonus diamonds: pick-up radius, seconds each one adds, and the clearance obstacles keep from the line
     * that collects them.
     */
    const val DIAMOND_RADIUS = 0.18
    const val DIAMOND_SECONDS = 2.0
    const val DIAMOND_MARGIN = 0.1
    /** Reaching a diamond and then the gate takes this fraction of `MAX_LATERAL_SPEED`: possible, but only just. */
    const val DIAMOND_REACH = 0.85

    /** A trail point is recorded every this many units of course (for the ski tracks). */
    const val TRAIL_SPACING = 0.06
    /** Time constant (s) for the smoothed lean used to draw the skis and spray. */
    const val LEAN_SMOOTHING = 0.1
    /** Points duel: radius of the dot drawn at each gate's centre. */
    const val AIM_DOT_RADIUS = 0.07
}

data class SkiPoint(val x: Double, val y: Double)

data class SkiGate(
    /** Centre between the poles. */
    val x: Double,
    val y: Double,
    /** Distance between the two poles. */
    val opening: Double,
) {
    val leftPole: Double get() = x - opening / 2
    val rightPole: Double get() = x + opening / 2

    /** Whether a skier crossing the gate line at `skierX` passes through. */
    fun admits(skierX: Double): Boolean = abs(skierX - x) <= opening / 2 - SkiTuning.PASS_INSET

    /**
     * Points duel: how well a skier crossing at `skierX` took the gate. 1 dead centre, 0 at the edge of
     * what passes (`admits`).
     */
    fun accuracy(skierX: Double): Double {
        val limit = opening / 2 - SkiTuning.PASS_INSET
        if (limit <= 0) return 1.0
        return min(1.0, max(0.0, 1 - abs(skierX - x) / limit))
    }
}

enum class SkiObstacleKind { TREE, ROCK }

data class SkiObstacle(
    val kind: SkiObstacleKind,
    val x: Double,
    val y: Double,
    /** Collision radius. */
    val radius: Double,
    /** Outline radius factors for rocks (empty for trees). */
    val shape: List<Double>,
)

/** A soft snow mound, purely decorative. */
data class SkiBump(val x: Double, val y: Double, val size: Double)

data class SkiPuzzle(
    /** Downhill speed (units/s). */
    val speed: Double,
    /** Sorted by y. */
    val gates: List<SkiGate>,
    val obstacles: List<SkiObstacle>,
    /** Points between gates where the racing line swings round a boulder sitting on the straight line. */
    val detours: List<SkiPoint> = emptyList(),
    /** Bonus diamonds just outside some gates. Optional and risky. */
    val diamonds: List<SkiPoint> = emptyList(),
    /** Forest edge trees beyond the slider's reach. Drawn only, never hit. */
    val decor: List<SkiObstacle> = emptyList(),
    val bumps: List<SkiBump> = emptyList(),
    val finishY: Double,
) {
    /** The racing line: start, every gate centre (and detour), then straight down to the finish. */
    val waypoints: List<SkiPoint>
    /** The racing line with a swerve out to every diamond. */
    val bonusWaypoints: List<SkiPoint>

    init {
        val start = SkiPoint(SkiTuning.WIDTH / 2, 0.0)
        val line = (gates.map { SkiPoint(it.x, it.y) } + detours).sortedBy { it.y }
        val last = line.lastOrNull() ?: start
        val finish = if (finishY > last.y) listOf(SkiPoint(gates.lastOrNull()?.x ?: last.x, finishY)) else emptyList()
        waypoints = listOf(start) + line + finish
        bonusWaypoints = listOf(start) + (line + diamonds).sortedBy { it.y } + finish
    }

    /** Seconds from the start to the finish line. */
    val duration: Double get() = finishY / speed

    /** The racing line's x at course y (piecewise linear between waypoints). */
    fun pathX(y: Double): Double = xAt(y, waypoints)

    /** Shortest distance from a point to the racing line. */
    fun distanceToPath(x: Double, y: Double): Double = distance(x, y, waypoints)

    /** Lateral speed (units/s) the racing line needs between waypoints `index - 1` and `index`. */
    fun lateralSpeed(intoWaypoint: Int): Double = lateralSpeed(waypoints[intoWaypoint - 1], waypoints[intoWaypoint])

    fun lateralSpeed(from: SkiPoint, to: SkiPoint): Double = abs(to.x - from.x) / ((to.y - from.y) / speed)

    companion object {
        fun xAt(y: Double, points: List<SkiPoint>): Double {
            val first = points.firstOrNull() ?: return SkiTuning.WIDTH / 2
            if (y <= first.y) return first.x
            for ((a, b) in points.zipWithNext()) {
                if (y > b.y) continue
                if (b.y <= a.y) return b.x
                return a.x + (b.x - a.x) * (y - a.y) / (b.y - a.y)
            }
            return points.last().x
        }

        fun distance(x: Double, y: Double, points: List<SkiPoint>): Double {
            var best = Double.POSITIVE_INFINITY
            for ((a, b) in points.zipWithNext()) best = min(best, segmentDistance(x, y, a, b))
            return best
        }

        fun segmentDistance(x: Double, y: Double, from: SkiPoint, to: SkiPoint): Double {
            val dx = to.x - from.x
            val dy = to.y - from.y
            val lengthSquared = dx * dx + dy * dy
            val t = if (lengthSquared == 0.0) 0.0 else min(max(((x - from.x) * dx + (y - from.y) * dy) / lengthSquared, 0.0), 1.0)
            return hypot(x - (from.x + dx * t), y - (from.y + dy * t))
        }
    }
}

object SkiGenerator {
    data class Params(
        /** Downhill speed (units/s). */
        val speed: Double,
        val gateCount: Int,
        /** Distance between a gate's poles. */
        val opening: Double,
        /** Seconds between consecutive gates. */
        val gapTime: ClosedFloatingPointRange<Double>,
        /** How far each gate centre sits left or right of the slope's centre line. */
        val offset: ClosedFloatingPointRange<Double>,
        val obstacleCount: Int,
        /** Extra clearance (beyond both radii) between obstacles and the racing line. */
        val corridorMargin: Double,
        /** Chance a gate sits on the same side as the previous one instead of alternating. */
        val sameSideChance: Double,
        /** Chance of a boulder right on the straight line between two gates (the racing line swings round it). */
        val lineRockChance: Double,
        /**
         * Where that boulder prefers to sit along the gap (0 = previous gate, 1 = next gate). Later means a
         * late swerve just before the gate.
         */
        val lineRockAt: Double,
        /** Chance each gate after the first gets a rock just in front of it, beside the racing line. */
        val guardChance: Double,
        /** Most bonus diamonds on a course. */
        val diamonds: Int,
        /** Seconds from the start to the first gate, and of clear slope before the first obstacle. */
        val leadIn: Double = SkiTuning.LEAD_IN,
        val startClearTime: Double = SkiTuning.START_CLEAR_TIME,
    )

    /**
     * Per-tier settings. Edit here to tune.
     * - speed: downhill speed (units/s; the slope is 6 units wide)
     * - gates: number of gates
     * - open: distance between the poles (units)
     * - gap: seconds between gates
     * - offset: gate centre's distance from the slope's centre line (always more than half the opening, so
     *   going straight misses the first gate)
     * - obst: trees and rocks on the course
     * - corridor: clearance between obstacles and the racing line, beyond both radii (units)
     * - same: chance two gates in a row sit on the same side
     * - line: chance of a boulder on the straight line between two gates, and where along the gap
     * - guard: chance of a rock just in front of each gate, beside the racing line
     * - gems: most bonus diamonds
     * - lead: seconds to the first gate, and of clear slope at the start (longer on tiers 1 and 2, to get
     *   oriented)
     * Every course is over within `MAX_DURATION`.
     */
    fun params(tier: Tier): Params =
        //               speed  gates  open  gap           offset       obst  corridor  same  line@  guard  gems  lead
        tier.pick(
            /* tier 1 */ Params(4.9, 5, 1.25, 0.95..1.05, 0.8..1.3, 18, 0.32, 0.1, 0.5, 0.45, 0.2, 1, 2.1, 1.8),
            /* tier 2 */ Params(5.4, 5, 1.15, 0.9..1.0, 0.75..1.3, 24, 0.3, 0.1, 0.65, 0.5, 0.35, 1, 1.9, 1.6),
            /* tier 3 */ Params(6.0, 6, 1.1, 0.8..0.86, 0.7..1.2, 31, 0.3, 0.15, 0.75, 0.55, 0.5, 2),
            /* tier 4 */ Params(6.4, 6, 1.05, 0.78..0.85, 0.65..1.2, 35, 0.28, 0.15, 0.85, 0.6, 0.65, 2),
            /* tier 5 */ Params(6.8, 6, 1.0, 0.76..0.84, 0.6..1.2, 40, 0.27, 0.2, 0.92, 0.65, 0.8, 2),
            /* tier 6 */ Params(7.2, 6, 0.95, 0.74..0.82, 0.6..1.15, 44, 0.26, 0.2, 1.0, 0.7, 0.95, 2),
        )

    fun params(difficulty: Double): Params = params(Tier.of(difficulty))

    /** Every course is skied within this many seconds (the reward minus 3). */
    const val MAX_DURATION = 7.0
    const val PLACEMENT_ATTEMPTS = 60
    const val TREE_SHARE = 0.6
    /** Share of the non-blocker obstacles placed just outside the racing line's clear corridor. */
    const val LINE_HUGGING_SHARE = 0.5
    val treeRadius: ClosedFloatingPointRange<Double> = 0.3..0.42
    val rockRadius: ClosedFloatingPointRange<Double> = 0.2..0.3
    val boulderRadius: ClosedFloatingPointRange<Double> = 0.28..0.36

    /** A course from the top of the slope to the finish line. Without `bonuses` it has no diamonds. */
    fun generate(difficulty: Double, rng: SeededRNG, bonuses: Boolean = true): SkiPuzzle {
        var p = params(difficulty)
        if (!bonuses) p = p.copy(diamonds = 0)
        return build(p, rng)
    }

    private fun lerpIn(range: ClosedFloatingPointRange<Double>, t: Double) = lerp(range.start, range.endInclusive, t)

    /** Lays out a course of `p.gateCount` gates from the top of the slope to the finish line. */
    private fun build(p: Params, rng: SeededRNG): SkiPuzzle {
        val centre = SkiTuning.WIDTH / 2
        val maxLateral = SkiTuning.REACH_FRACTION * SkiTuning.MAX_LATERAL_SPEED

        // Gates: mostly alternating sides. Each gate's offset is capped so the straight line from the
        // previous gate needs at most `maxLateral` sideways.
        val gates = mutableListOf<SkiGate>()
        var side = if (rng.chance(0.5)) 1.0 else -1.0
        var previousOffset = 0.0
        var y = p.speed * p.leadIn
        // Per gap: whether to try a boulder on the straight line. Half of those gaps keep the same side,
        // where the swing round a boulder always fits; on an alternating swing it only sometimes does.
        val rockGaps = mutableListOf<Boolean>()
        for (index in 0 until p.gateCount) {
            val upper: Double
            if (index == 0) {
                upper = min(p.offset.endInclusive, maxLateral * p.leadIn)
            } else {
                val gap = lerpIn(p.gapTime, rng.unit())
                y += p.speed * gap
                val rock = rng.chance(p.lineRockChance)
                rockGaps += rock
                if (rng.chance(p.sameSideChance) || (rock && rng.chance(0.5))) {
                    // Same side: the line moves at most offset.upper - offset.lower sideways.
                    upper = p.offset.endInclusive
                } else {
                    side = -side
                    upper = min(p.offset.endInclusive, maxLateral * gap - previousOffset)
                }
            }
            val offset = lerp(p.offset.start, max(p.offset.start, upper), rng.unit())
            gates += SkiGate(centre + side * offset, y, p.opening)
            previousOffset = offset
        }
        val finishY = y + p.speed * SkiTuning.FINISH_TAIL

        // Where obstacles may go: from `startClear` to just before the finish.
        val lowY = SkiTuning.startClear(p)
        val highY = finishY - 0.4

        // Boulders right on the straight line between gates, with the racing line swinging round them.
        var rocks = mutableListOf<Pair<SkiPoint, SkiObstacle>>()
        for ((index, pair) in gates.zipWithNext().withIndex()) {
            if (!rockGaps[index]) continue
            lineRock(pair.first, pair.second, p, lowY, rng)?.let { rocks += it }
        }
        var course = SkiPuzzle(p.speed, gates, emptyList(), detours = rocks.map { it.first }, finishY = finishY)
        val obstacles = mutableListOf<SkiObstacle>()
        rocks = rocks.filter { rock ->
            val boulder = rock.second
            if (boulder.y < lowY || boulder.y > highY ||
                !fits(boulder.x, boulder.y, boulder.radius, course, p.corridorMargin, obstacles)
            ) return@filter false
            obstacles += boulder
            true
        }.toMutableList()
        val detours = rocks.map { it.first }
        course = SkiPuzzle(p.speed, gates, emptyList(), detours = detours, finishY = finishY)

        // Diamonds: just outside the far pole of a gate, a little before it. Grabbing one means swinging
        // wide and cutting back into the gate at nearly full speed.
        val diamonds = mutableListOf<SkiPoint>()
        // Gates are tried in random order until the course has its diamonds, so busy courses still get some.
        for (gate in rng.shuffled(gates.drop(1))) {
            if (diamonds.size >= p.diamonds) continue
            val previous = course.waypoints.lastOrNull { it.y < gate.y - 1e-9 } ?: continue
            val away = if (gate.x == previous.x) (if (rng.chance(0.5)) 1.0 else -1.0) else (if (gate.x > previous.x) 1.0 else -1.0)
            val out = gate.opening / 2 + lerp(0.25, 0.4, rng.unit())
            val diamond = SkiPoint(
                gate.x + away * out,
                gate.y - p.speed * out / (SkiTuning.DIAMOND_REACH * SkiTuning.MAX_LATERAL_SPEED),
            )
            val into = listOf(previous, diamond, SkiPoint(gate.x, gate.y))
            if (diamond.x < SkiTuning.MIN_X + 0.05 || diamond.x > SkiTuning.MAX_X - 0.05 || diamond.y - previous.y <= 0.5 ||
                course.lateralSpeed(previous, diamond) > 0.9 * SkiTuning.MAX_LATERAL_SPEED ||
                course.distanceToPath(diamond.x, diamond.y) < 0.5 ||
                !obstacles.all {
                    SkiPuzzle.distance(it.x, it.y, into) >= it.radius + SkiTuning.SKIER_HIT_RADIUS + SkiTuning.DIAMOND_MARGIN
                }
            ) continue
            diamonds += diamond
        }
        course = SkiPuzzle(p.speed, gates, emptyList(), detours = detours, diamonds = diamonds, finishY = finishY)

        // Other obstacles: rejection sampling, keeping clear of the racing line, gates and each other.
        fun place(candidate: (Double) -> Pair<Double, Double>) {
            repeat(PLACEMENT_ATTEMPTS) {
                val isTree = rng.chance(TREE_SHARE)
                val range = if (isTree) treeRadius else rockRadius
                val radius = lerpIn(range, rng.unit())
                val (x, oy) = candidate(radius)
                if (x <= 0.2 || x >= SkiTuning.WIDTH - 0.2 || oy < lowY || oy > highY ||
                    !fits(x, oy, radius, course, p.corridorMargin, obstacles)
                ) return@repeat
                val shape = if (isTree) emptyList() else rockShape(rng)
                obstacles += SkiObstacle(if (isTree) SkiObstacleKind.TREE else SkiObstacleKind.ROCK, x, oy, radius, shape)
                return
            }
        }
        // Blockers: one just past each gate, straight below it, where a skier who keeps going the same way
        // ends up. Pushed sideways off the line if it would sit on it.
        for ((gate, next) in gates.zipWithNext()) {
            if (obstacles.size >= p.obstacleCount) continue
            place {
                val by = gate.y + (next.y - gate.y) * lerp(0.35, 0.65, rng.unit())
                val away = if (next.x > gate.x) -1.0 else 1.0
                (gate.x + away * lerp(0.0, 0.5, rng.unit())) to by
            }
        }
        // Guards: a rock just in front of a gate, right beside the racing line, so the skier has to thread
        // into the gate.
        for (gate in gates.drop(1)) {
            if (obstacles.size >= p.obstacleCount || !rng.chance(p.guardChance)) continue
            place { radius ->
                val gy = gate.y - lerp(0.5, 1.1, rng.unit())
                val s = if (rng.chance(0.5)) -1.0 else 1.0
                val gap = radius + SkiTuning.SKIER_HIT_RADIUS + p.corridorMargin + lerp(0.0, 0.15, rng.unit())
                (course.pathX(gy) + s * gap) to gy
            }
        }
        // The rest: about half hug the racing line, the others anywhere on the slope.
        var failures = 0
        while (obstacles.size < p.obstacleCount && failures < 3) {
            val before = obstacles.size
            if (rng.chance(LINE_HUGGING_SHARE)) {
                place { radius ->
                    val ry = lerp(lowY, highY, rng.unit())
                    val s = if (rng.chance(0.5)) -1.0 else 1.0
                    val gap = radius + SkiTuning.SKIER_HIT_RADIUS + p.corridorMargin + lerp(0.02, 0.6, rng.unit())
                    (course.pathX(ry) + s * gap) to ry
                }
            } else {
                place { lerp(0.2, SkiTuning.WIDTH - 0.2, rng.unit()) to lerp(lowY, highY, rng.unit()) }
            }
            if (obstacles.size == before) failures += 1
        }

        // Decoration (drawn only): forest edges beyond the slider's reach, and snow mounds. They cover
        // what's on screen at the start and the finish.
        val decorFrom = -SkiTuning.SKIER_FROM_BOTTOM - 1
        val decorTo = finishY + SkiTuning.LOOKAHEAD + 1
        val decor = mutableListOf<SkiObstacle>()
        for (edge in listOf(-1.0, 1.0)) {
            var dy = decorFrom
            while (dy < decorTo) {
                val radius = lerp(0.32, 0.48, rng.unit())
                val inset = lerp(0.15, 0.55, rng.unit())
                val x = if (edge < 0) -inset else SkiTuning.WIDTH + inset
                val overlaps = obstacles.any { hypot(it.x - x, it.y - dy) < it.radius + radius }
                if (!overlaps) decor += SkiObstacle(SkiObstacleKind.TREE, x, dy, radius, emptyList())
                dy += lerp(0.9, 1.8, rng.unit())
            }
        }
        val bumps = mutableListOf<SkiBump>()
        var by = -SkiTuning.SKIER_FROM_BOTTOM
        while (by < finishY + SkiTuning.LOOKAHEAD) {
            val x = lerp(0.3, SkiTuning.WIDTH - 0.3, rng.unit())
            val size = lerp(0.35, 0.8, rng.unit())
            bumps += SkiBump(x, by, size)
            by += lerp(0.6, 1.4, rng.unit())
        }

        return SkiPuzzle(p.speed, gates, obstacles.toList(), detours, diamonds.toList(), decor.toList(), bumps.toList(), finishY)
    }

    private fun rockShape(rng: SeededRNG): List<Double> = List(7) { lerp(0.78, 1.08, rng.unit()) }

    /**
     * A boulder on the straight line from gate `a` to gate `b`, and the point beside it the racing line
     * swings through instead. Null when no swing fits within the lateral speed limit.
     */
    private fun lineRock(a: SkiGate, b: SkiGate, p: Params, minY: Double, rng: SeededRNG): Pair<SkiPoint, SkiObstacle>? {
        val maxLateral = SkiTuning.REACH_FRACTION * SkiTuning.MAX_LATERAL_SPEED
        val radius = lerpIn(boulderRadius, rng.unit())
        val shape = rockShape(rng)
        // Near the tier's preferred spot first, then a little either side.
        val at = p.lineRockAt
        var fractions = listOf(at, at - 0.05, at + 0.05, at - 0.1, at + 0.1, at - 0.15).map { min(0.8, max(0.3, it)) }
        val shift = (rng.unit() * 3).toInt()
        fractions = fractions.subList(shift, 3) + fractions.subList(0, shift) + fractions.subList(3, fractions.size)
        val sides = if (rng.chance(0.5)) listOf(1.0, -1.0) else listOf(-1.0, 1.0)
        val from = SkiPoint(a.x, a.y)
        val to = SkiPoint(b.x, b.y)
        for (f in fractions) {
            val bx = a.x + (b.x - a.x) * f
            val by = a.y + (b.y - a.y) * f
            if (by < minY) continue
            for (side in sides) {
                var d = radius + SkiTuning.SKIER_HIT_RADIUS + p.corridorMargin
                while (d < 1.8) {
                    val detour = SkiPoint(bx + side * d, by)
                    if (detour.x < SkiTuning.MIN_X + 0.2 || detour.x > SkiTuning.MAX_X - 0.2) break
                    val clearance = SkiPuzzle.distance(bx, by, listOf(from, detour, to)) - radius - SkiTuning.SKIER_HIT_RADIUS
                    if (clearance >= p.corridorMargin) {
                        val speedIn = abs(detour.x - a.x) / ((by - a.y) / p.speed)
                        val speedOut = abs(b.x - detour.x) / ((b.y - by) / p.speed)
                        if (speedIn <= maxLateral && speedOut <= maxLateral) {
                            return detour to SkiObstacle(SkiObstacleKind.ROCK, bx, by, radius, shape)
                        }
                        break // swinging wider only needs more speed
                    }
                    d += 0.05
                }
            }
        }
        return null
    }

    /**
     * Whether an obstacle at (x, y) keeps clear of the racing line (by both radii plus `margin`), the
     * swerves out to the diamonds, every gate, the finish line and the obstacles already placed.
     */
    fun fits(x: Double, y: Double, radius: Double, course: SkiPuzzle, margin: Double, others: List<SkiObstacle>): Boolean {
        if (course.distanceToPath(x, y) < radius + SkiTuning.SKIER_HIT_RADIUS + margin) return false
        if (course.diamonds.isNotEmpty() &&
            SkiPuzzle.distance(x, y, course.bonusWaypoints) < radius + SkiTuning.SKIER_HIT_RADIUS + SkiTuning.DIAMOND_MARGIN
        ) return false
        for (gate in course.gates) {
            val left = SkiPoint(gate.leftPole, gate.y)
            val right = SkiPoint(gate.rightPole, gate.y)
            if (SkiPuzzle.segmentDistance(x, y, left, right) < radius + SkiTuning.GATE_CLEARANCE) return false
        }
        if (abs(y - course.finishY) < radius + SkiTuning.GATE_CLEARANCE) return false
        for (other in others) {
            if (hypot(other.x - x, other.y - y) < other.radius + radius + SkiTuning.OBSTACLE_SPACING) return false
        }
        return true
    }
}
