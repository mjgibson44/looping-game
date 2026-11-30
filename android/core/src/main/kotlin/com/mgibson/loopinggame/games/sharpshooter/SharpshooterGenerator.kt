package com.mgibson.loopinggame.games.sharpshooter

import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import com.mgibson.loopinggame.core.Vec2
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.sin

/**
 * One round of Sharpshooter: the targets in the order they pop up, and the round's limits.
 *
 * The range is a square in abstract units, 0...1 across and down (y down), with the crosshair starting
 * in the middle. Each target comes with a few candidate spots; the model puts it on the first one that
 * is clear of the targets already up and of the crosshair, so targets never overlap when they appear.
 */
data class SharpshooterPuzzle(
    val targets: List<Target>,
    /** How many targets are up at once. Hitting one brings up the next. */
    val visible: Int,
    val radius: Double,
    /** Shots beyond one per target. Running short of shots for the targets left loses. */
    val spareShots: Int,
    /** Seconds on the clock. */
    val timeLimit: Double,
    /** The clock waits this long, or until the first move or shot, before it starts. */
    val grace: Double,
    val bonus: Bonus? = null,
) {
    data class Target(
        /** Where it may appear, best first. */
        val spots: List<Vec2>,
        /** Drift in units per second (it bounces off the range's edges). */
        val velocity: Vec2,
    )

    /** A small bonus target that shows for a moment after the `afterHits`-th hit. */
    data class Bonus(val afterHits: Int, val spots: List<Vec2>)

    val count: Int get() = targets.size
    val shots: Int get() = count + spareShots

    companion object {
        val CROSSHAIR_START = Vec2(0.5, 0.5)
        /** Crosshair speed at full stick, in units per second. */
        const val AIM_SPEED = 1.6
        /** The crosshair's centre stays this far inside the range's edges, so it never leaves it. */
        const val CROSSHAIR_MARGIN = 0.04
        /** A new target keeps this far from the crosshair, so it is never already in the sights. */
        const val MIN_FROM_CROSSHAIR = 0.22
        /** Space left between two targets' rims. */
        const val GAP = 0.06
        const val BONUS_RADIUS = 0.045
        const val BONUS_DURATION = 2.0
        const val BONUS_SECONDS = 2.0
        /** Candidate spots per target. */
        const val SPOTS = 8
    }
}

object SharpshooterGenerator {
    data class Settings(
        val count: Int,
        val visible: Int,
        val radius: Double,
        /** Target drift speed (units per second); 0 is still. */
        val speed: Double,
        val spareShots: Int,
        val timeLimit: Double,
        val grace: Double = 0.0,
    )

    /**
     * Per-tier settings. A round lasts at most `grace + timeLimit`, which stays inside the reward less
     * 3s. Tiers 1 and 2 hold the clock until the player first moves or fires (`grace`).
     */
    fun settings(tier: Tier): Settings = tier.pick(
        Settings(count = 5, visible = 1, radius = 0.09, speed = 0.0, spareShots = 3, timeLimit = 7.0, grace = 1.0),
        Settings(count = 6, visible = 2, radius = 0.08, speed = 0.0, spareShots = 3, timeLimit = 7.4, grace = 0.6),
        Settings(count = 6, visible = 2, radius = 0.074, speed = 0.08, spareShots = 2, timeLimit = 8.0),
        Settings(count = 6, visible = 3, radius = 0.068, speed = 0.12, spareShots = 2, timeLimit = 8.0),
        Settings(count = 7, visible = 3, radius = 0.062, speed = 0.16, spareShots = 2, timeLimit = 8.0),
        Settings(count = 7, visible = 3, radius = 0.056, speed = 0.2, spareShots = 1, timeLimit = 8.0),
    )

    fun settings(difficulty: Double): Settings = settings(Tier.of(difficulty))

    /** With `bonuses` off there is no bonus target; the rest of the round is the same. */
    fun make(difficulty: Double, rng: SeededRNG, bonuses: Boolean = true): SharpshooterPuzzle {
        val s = settings(difficulty)
        val targets = List(s.count) {
            val spots = spots(s.radius, rng)
            val angle = rng.unit() * 2 * PI
            SharpshooterPuzzle.Target(spots, Vec2(cos(angle) * s.speed, sin(angle) * s.speed))
        }
        val bonus = SharpshooterPuzzle.Bonus(
            afterHits = rng.nextInt(1..maxOf(1, s.count / 2)),
            spots = spots(SharpshooterPuzzle.BONUS_RADIUS, rng),
        )
        return SharpshooterPuzzle(
            targets = targets, visible = s.visible, radius = s.radius, spareShots = s.spareShots,
            timeLimit = s.timeLimit, grace = s.grace, bonus = if (bonuses) bonus else null,
        )
    }

    /** Random spots that keep a target of `radius` inside the range. */
    private fun spots(radius: Double, rng: SeededRNG): List<Vec2> {
        val lo = radius + 0.02
        val hi = 1 - lo
        return List(SharpshooterPuzzle.SPOTS) { Vec2(lo + (hi - lo) * rng.unit(), lo + (hi - lo) * rng.unit()) }
    }
}
