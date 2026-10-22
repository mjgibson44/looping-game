package com.mgibson.loopinggame.games.spaceshipdefense

import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import com.mgibson.loopinggame.core.Vec2
import com.mgibson.loopinggame.core.lerp
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * One round of Spaceship Defense: when and where each asteroid appears, plus the gun tuning.
 *
 * Geometry is in abstract units: the ship sits at the origin and the play area is a disc of radius
 * [PLAY_RADIUS] (1). Directions are expressed as an **aim** in 0 until 1, a fraction of a turn: 0
 * points up, 0.25 right, 0.5 down, 0.75 left (clockwise on screen).
 */
data class SpaceshipDefensePuzzle(
    val spawns: List<Spawn>,
    val bonus: BonusRock? = null,
    /** Seconds between automatic shots. */
    val fireInterval: Double,
    /** Bullet speed (units per second). */
    val bulletSpeed: Double,
    /** Bullets disappear once they are this far from the centre. */
    val bulletRange: Double,
) {
    data class Spawn(
        /** Seconds from the start of the round. */
        val time: Double,
        /** Direction the asteroid comes from, as an aim in 0 until 1. */
        val aim: Double,
        /** Inward drift speed (units per second). */
        val speed: Double,
        /** Collision radius. */
        val radius: Double,
        /** Cosmetic: radius multipliers for a lumpy outline (not used for collisions). */
        val shape: List<Double>,
        /** Cosmetic: rotation speed in radians per second. */
        val spin: Double,
    )

    /**
     * A small bonus rock that floats across a top corner of the field for a moment. Shooting it earns
     * [BONUS_SECONDS]; it never comes near the ship, so letting it go costs nothing.
     */
    data class BonusRock(
        /** It enters as asteroid number `appearsWith` (0-based) spawns. */
        val appearsWith: Int,
        /** Direction of the corner, as an aim in 0 until 1 (near 0.125 top right or 0.875 top left). */
        val aim: Double,
        /** +1 drifts clockwise across the corner, −1 anticlockwise. */
        val direction: Double,
        /** Cosmetic: radius multipliers for a lumpy outline. */
        val shape: List<Double>,
    )

    /** Where the bonus rock is `age` seconds after it appears. */
    fun bonusPosition(age: Double): Vec2? {
        val bonus = bonus ?: return null
        if (age < 0 || age > BONUS_DURATION) return null
        val heading = heading(bonus.aim)
        val along = (age / BONUS_DURATION * 2 - 1) * bonusHalfChord * bonus.direction
        return Vec2(
            cos(heading) * BONUS_DISTANCE - sin(heading) * along,
            sin(heading) * BONUS_DISTANCE + cos(heading) * along,
        )
    }

    val count: Int get() = spawns.size

    /** Time at which the given spawn would hit the ship if left alone. */
    fun arrivalTime(spawn: Spawn): Double = spawn.time + travelDistance(spawn.radius) / spawn.speed

    /**
     * The minimum gap between two consecutive arrivals so that a player turning at [ASSUMED_TURN_RATE]
     * can always line up and destroy the second after dealing with the first. The ship turns either
     * way, so this uses the shorter way round.
     */
    fun requiredGap(from: Double, to: Double): Double =
        circularDistance(from, to) / ASSUMED_TURN_RATE + fireInterval + bulletRange / bulletSpeed + REACTION_MARGIN

    companion object {
        const val PLAY_RADIUS = 1.0
        const val SHIP_RADIUS = 0.07
        const val BULLET_RADIUS = 0.025
        /** Assumed human turning speed used to guarantee survivable spawns: 540° per second. */
        const val ASSUMED_TURN_RATE = 1.5
        /** Extra slack added on top of the strict turn + fire + bullet-flight time between arrivals. */
        const val REACTION_MARGIN = 0.1
        /** Minimum circular separation (as a fraction of a full turn) between consecutive asteroids. */
        const val MIN_SEPARATION = 0.08

        const val BONUS_RADIUS = 0.04
        /** The bonus rock crosses the field along a chord this far from the centre. */
        const val BONUS_DISTANCE = 0.8
        /** Seconds from entering the rim to leaving it. */
        const val BONUS_DURATION = 2.2
        const val BONUS_SECONDS = 2.0

        /** Half the length of the bonus rock's chord, from just outside the rim to just outside it again. */
        val bonusHalfChord: Double
            get() = sqrt((PLAY_RADIUS + BONUS_RADIUS) * (PLAY_RADIUS + BONUS_RADIUS) - BONUS_DISTANCE * BONUS_DISTANCE)

        /** Distance an asteroid drifts from its spawn point until it touches the ship. */
        fun travelDistance(radius: Double): Double = (PLAY_RADIUS + radius) - (SHIP_RADIUS + radius)

        /** Screen-space heading in radians for an aim value (y axis pointing down, so this rotates clockwise). */
        fun heading(aim: Double): Double = -PI / 2 + aim * 2 * PI

        /** Shortest separation between two aims on the circle, in turns (0...0.5). */
        fun circularDistance(a: Double, b: Double): Double {
            val d = abs(a - b) % 1
            return min(d, 1 - d)
        }
    }
}

object SpaceshipDefenseGenerator {
    /** Delay before the first asteroid appears. */
    const val LEAD_IN = 0.2
    const val FIRE_INTERVAL = 0.22
    const val BULLET_SPEED = 3.0
    const val BULLET_RANGE = 0.95

    data class Settings(
        /** Asteroids in the round. */
        val count: Int,
        /** Inward drift speed (units per second). */
        val speed: Double,
        /** Typical spacing between spawns before the survivability constraint (`requiredGap`) is applied. */
        val baseGap: Double,
        /** Asteroid collision radius. */
        val radius: Double,
        /**
         * Extra seconds the first asteroid takes to drift in, to get oriented: it appears at once but
         * moves slower, and every later one comes this much later.
         */
        val grace: Double = 0.0,
    )

    /**
     * Per-tier settings. Edit here to tune. A round lasts about 0.75s per asteroid for a quick defender,
     * so the counts stay low enough to finish inside the reward less 3s. Tiers 1 and 2 open with a slow
     * first asteroid (`grace`).
     */
    fun settings(tier: Tier): Settings = tier.pick(
        //       asteroids speed base gap radius grace
        Settings(7, 0.42, 0.55, 0.078, 1.2),
        Settings(8, 0.49, 0.48, 0.072, 0.8),
        Settings(9, 0.6, 0.4, 0.066),
        Settings(10, 0.68, 0.35, 0.06),
        Settings(10, 0.75, 0.32, 0.056),
        Settings(10, 0.82, 0.3, 0.052),
    )

    fun settings(difficulty: Double): Settings = settings(Tier.of(difficulty))

    /** With `bonuses` off (no time bank to pay into) there is no bonus rock; the asteroids are the same. */
    fun make(difficulty: Double, rng: SeededRNG, bonuses: Boolean = true): SpaceshipDefensePuzzle {
        val settings = settings(difficulty)
        val n = settings.count

        // Build with an empty spawn list first so `requiredGap` can use the gun tuning.
        val tuning = SpaceshipDefensePuzzle(emptyList(), null, FIRE_INTERVAL, BULLET_SPEED, BULLET_RANGE)

        val spawns = mutableListOf<SpaceshipDefensePuzzle.Spawn>()
        var time = LEAD_IN
        var previousAim = 0.0 // the ship starts pointing up
        for (index in 0 until n) {
            var aim = rng.unit()
            var attempts = 0
            while (index > 0 &&
                SpaceshipDefensePuzzle.circularDistance(aim, previousAim) < SpaceshipDefensePuzzle.MIN_SEPARATION &&
                attempts < 100
            ) {
                aim = rng.unit()
                attempts++
            }
            if (index > 0) {
                val jittered = settings.baseGap * (0.8 + 0.4 * rng.unit())
                time += max(jittered, tuning.requiredGap(previousAim, aim))
            }
            val shape = List(9) { 0.82 + 0.26 * rng.unit() }
            val spin = (if (rng.chance(0.5)) 1.0 else -1.0) * (0.4 + 0.8 * rng.unit())
            spawns.add(SpaceshipDefensePuzzle.Spawn(time, aim, settings.speed, settings.radius, shape, spin))
            previousAim = aim
        }

        // The grace period: the first asteroid drifts in slower and lands `grace` later, and the rest
        // keep their spacing behind it.
        if (settings.grace > 0) {
            val travel = SpaceshipDefensePuzzle.travelDistance(settings.radius)
            val slow = travel / (travel / settings.speed + settings.grace)
            for (index in spawns.indices) {
                val spawn = spawns[index]
                spawns[index] = if (index == 0) spawn.copy(speed = slow) else spawn.copy(time = spawn.time + settings.grace)
            }
        }

        // One bonus rock per round, early enough that there's time to go for it.
        val appearsWith = rng.nextInt(1..max(1, n / 2))
        val corner = (if (rng.chance(0.5)) 0.125 else 0.875) + lerp(-0.03, 0.03, rng.unit())
        val direction = if (rng.chance(0.5)) 1.0 else -1.0
        val bonus = SpaceshipDefensePuzzle.BonusRock(appearsWith, corner, direction, List(7) { 0.8 + 0.3 * rng.unit() })

        return SpaceshipDefensePuzzle(spawns, if (bonuses) bonus else null, FIRE_INTERVAL, BULLET_SPEED, BULLET_RANGE)
    }
}
