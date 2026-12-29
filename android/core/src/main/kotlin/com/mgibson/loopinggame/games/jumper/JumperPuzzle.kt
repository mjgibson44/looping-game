package com.mgibson.loopinggame.games.jumper

import kotlin.math.max
import kotlin.math.sqrt

/**
 * World units: the player is 1 unit tall standing, the ground is y = 0, and the
 * visible strip is `VIEW_WIDTH` units wide. The world scrolls left at the puzzle's speed
 * (which can build up during a round).
 */
object JumperTuning {
    const val VIEW_WIDTH = 9.0
    /**
     * The least world height the canvas shows (`-GROUND_DEPTH ... VIEW_HEIGHT - GROUND_DEPTH`); a taller
     * canvas shows more sky.
     */
    const val VIEW_HEIGHT = 5.0
    const val GROUND_DEPTH = 0.5

    /** Player centre x on screen (fixed). */
    const val PLAYER_X = 1.8
    const val PLAYER_WIDTH = 0.6
    const val PLAYER_HIT_HALF_WIDTH = 0.2
    const val STAND_HEIGHT = 1.0
    const val STAND_HIT_HEIGHT = 0.9
    const val DUCK_HEIGHT = 0.55
    const val DUCK_HIT_HEIGHT = 0.45
    /** Each tap on Duck keeps the player down exactly this long (holding doesn't extend it). */
    const val DUCK_DURATION = 0.55

    /**
     * Fixed jump: from where you stand it rises `JUMP_PEAK` and comes back to the same height
     * after `JUMP_DURATION`. Gravity carries it further down when it lands lower.
     */
    const val JUMP_DURATION = 0.5
    const val JUMP_PEAK = 1.4
    const val GRAVITY = 8 * JUMP_PEAK / (JUMP_DURATION * JUMP_DURATION)
    const val JUMP_SPEED = 4 * JUMP_PEAK / JUMP_DURATION
    /** Pressing Duck in mid-air drops the player at this speed (units/s). */
    const val FAST_FALL_SPEED = 16.0
    /** A Jump tapped in the air up to this long before landing jumps again on landing. */
    const val JUMP_BUFFER = 0.1

    /** Walls stand on the ground and must be jumped. Their hitbox is this much lower than drawn. */
    const val WALL_HEIGHT = 0.55
    const val WALL_FORGIVENESS = 0.1
    /** A tall wall can't be cleared from the ground; it stands behind a platform you jump onto first. */
    const val TALL_WALL_HEIGHT = 1.7
    /** Platforms are blocks you land on (and can stand on). */
    const val PLATFORM_HEIGHT = 0.8
    /** Platform runs: pillars standing in pits, at heights in this range (the first one lower). */
    val pillarHeights = 0.35..1.0
    val firstPillarHeights = 0.45..0.85
    /** High obstacles hang from the top down to `HIGH_BOTTOM` and must be ducked. */
    const val HIGH_BOTTOM = 0.75
    /** A ceiling hangs just above head height: run under it, but don't jump. */
    const val CEILING_BOTTOM = 1.25
    /** Hanging hitboxes start this much below their drawn edge. */
    const val HANGING_FORGIVENESS = 0.07
    /** Horizontal forgiveness on each side of every obstacle. */
    const val HIT_INSET = 0.1
    /** Landing on (or reaching) a floor up to this far below its top counts as standing on it. */
    const val SNAP_TOLERANCE = 0.1
    /** Ground reaches this far into each side of a pit. */
    const val PIT_INSET = 0.1
    /** Falling this far into a pit loses. */
    const val FALL_DEPTH = 0.3

    /**
     * Seconds before the first action is needed (from tier 3; the first tiers give longer, see
     * `JumperGenerator.Params.leadIn`).
     */
    const val LEAD_IN = 0.85
    /** Seconds after the last obstacle clears before the level counts as won. */
    const val FINISH_MARGIN = 0.2
}

enum class JumperObstacleKind {
    /** On the ground, jump over it (a tall one only from a platform). */
    WALL,
    /** Hangs low from the top, duck under it. */
    HIGH,
    /** Hangs just above head height, don't jump under it. */
    CEILING,
    /** A block to land on (a pillar when it stands between pits). */
    PLATFORM,
    /** A gap in the ground to jump across. */
    PIT,
}

data class JumperObstacle(
    val kind: JumperObstacleKind,
    /** World x of the left edge. Screen x = `x - scroll`. */
    val x: Double,
    val width: Double,
    /** Wall and platform: top. High and ceiling: bottom edge. Pit: unused. */
    val height: Double = defaultHeight(kind),
) {
    companion object {
        fun defaultHeight(kind: JumperObstacleKind): Double = when (kind) {
            JumperObstacleKind.WALL -> JumperTuning.WALL_HEIGHT
            JumperObstacleKind.HIGH -> JumperTuning.HIGH_BOTTOM
            JumperObstacleKind.CEILING -> JumperTuning.CEILING_BOTTOM
            JumperObstacleKind.PLATFORM -> JumperTuning.PLATFORM_HEIGHT
            JumperObstacleKind.PIT -> 0.0
        }
    }
}

/** How far the world has scrolled: a starting speed plus a steady speed-up. */
data class JumperMotion(val speed: Double, val acceleration: Double = 0.0) {
    fun scroll(t: Double): Double = speed * t + acceleration * t * t / 2
    fun speed(t: Double): Double = speed + acceleration * t

    /** When the world has scrolled `distance` (inverse of `scroll`). */
    fun timeAtScroll(distance: Double): Double {
        if (acceleration <= 0) return distance / speed
        return (-speed + sqrt(speed * speed + 2 * acceleration * distance)) / acceleration
    }
}

/** One planned input: the generator's perfect run. */
data class JumperInput(val time: Double, val isDuck: Boolean) {
    fun shifted(offset: Double): JumperInput = copy(time = time + offset)

    companion object {
        fun jump(at: Double) = JumperInput(at, false)
        fun duck(at: Double) = JumperInput(at, true)
    }
}

/**
 * Jump/duck combos: a wall and an overhead bar (a `HIGH` block) so close together that the second
 * action has to follow the first straight away.
 */
data class JumperCombo(
    val pattern: Pattern,
    /** One per beat: indices into `JumperPuzzle.obstacles` (a wall for a jump, a `HIGH` bar for a duck)… */
    val obstacles: List<Int>,
    /** …and into `JumperPuzzle.plan`. */
    val inputs: List<Int>,
    /**
     * One per change of action: seconds from landing until the bar arrives (jump → duck), or from
     * leaving the bar until the planned jump (duck → jump).
     */
    val gaps: List<Double>,
) {
    enum class Beat { JUMP, DUCK }

    enum class Pattern(val beats: List<Beat>) {
        /** Jump a wall, then duck under a bar as you land. */
        JUMP_DUCK(listOf(Beat.JUMP, Beat.DUCK)),
        /** Duck under a bar, then jump a wall straight out of the duck. */
        DUCK_JUMP(listOf(Beat.DUCK, Beat.JUMP)),
        JUMP_DUCK_JUMP(listOf(Beat.JUMP, Beat.DUCK, Beat.JUMP)),
        DUCK_JUMP_DUCK(listOf(Beat.DUCK, Beat.JUMP, Beat.DUCK)),
    }
}

/**
 * A platform run: pillars at different heights standing in pits, jumped one after another.
 * Missing a jump drops you into a pit.
 */
data class JumperRun(
    /** Indices into `JumperPuzzle.obstacles`: the pillars (`PLATFORM`), in order… */
    val pillars: List<Int>,
    /** …and the pits: before the first pillar, between each pair, and after the last (one more). */
    val pits: List<Int>,
    /**
     * Indices into `JumperPuzzle.plan`: the jump off the ground, then off each pillar (one more than
     * the pillars). They follow each other in the plan.
     */
    val inputs: List<Int>,
    /** Per pillar: seconds from landing on it until the planned jump off it. */
    val stands: List<Double>,
    /**
     * Per pillar: a wider pad where you wait `stand` before jumping (otherwise a skinny pillar you
     * jump off as soon as you land).
     */
    val waits: List<Boolean>,
    /** The run's inputs only have to be this close to the plan (tighter than the rest of the level). */
    val tolerance: Double,
    /**
     * Per input: how far (s) it can move later, or earlier, before the jump can't work: you land past
     * the pillar or short of it, step off its edge, or tap so early before landing that the tap is lost.
     */
    val late: List<Double>,
    val early: List<Double>,
)

class JumperPuzzle(
    val motion: JumperMotion,
    obstacles: List<JumperObstacle>,
    /** Elapsed seconds at which the player has cleared everything. */
    val finishTime: Double,
    /** Inputs that win, with room to spare (see `JumperGenerator.TIMING_TOLERANCE`). */
    val plan: List<JumperInput> = emptyList(),
    /** The jump/duck combos in the level, in order. */
    val combos: List<JumperCombo> = emptyList(),
    /** The platform runs in the level, in order. */
    val runs: List<JumperRun> = emptyList(),
) {
    /** Sorted by x. */
    val obstacles: List<JumperObstacle> = obstacles.sortedBy { it.x }

    val speed: Double get() = motion.speed
    fun scroll(t: Double): Double = motion.scroll(t)

    /** Time interval during which the obstacle's hitbox overlaps the player's hitbox horizontally. */
    fun contactInterval(obstacle: JumperObstacle): ClosedFloatingPointRange<Double> {
        val t = JumperTuning
        val start = motion.timeAtScroll(max(0.0, obstacle.x + t.HIT_INSET - (t.PLAYER_X + t.PLAYER_HIT_HALF_WIDTH)))
        val end = motion.timeAtScroll(max(0.0, obstacle.x + obstacle.width - t.HIT_INSET - (t.PLAYER_X - t.PLAYER_HIT_HALF_WIDTH)))
        return start..end
    }

    /** World x of the finish line. */
    val finishX: Double get() = JumperTuning.PLAYER_X + scroll(finishTime)

    /**
     * Per plan input: how far off the plan it may be (a run's own tolerance, otherwise
     * `JumperGenerator.TIMING_TOLERANCE`).
     */
    val tolerances: List<Double>
        get() {
            val result = MutableList(plan.size) { JumperGenerator.TIMING_TOLERANCE }
            for (run in runs) {
                for (index in run.inputs) result[index] = run.tolerance
            }
            return result
        }
}
