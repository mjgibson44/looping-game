package com.mgibson.loopinggame.games.islandgolf

import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import com.mgibson.loopinggame.core.Vec2
import com.mgibson.loopinggame.core.lerp
import com.mgibson.loopinggame.core.roundedAway
import kotlin.math.PI
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.sin

/**
 * One island-green par 3. Coordinates are in yards: the tee is at the origin and +y runs up the hole
 * (the view flips it so the green is at the top). Aim angles are in degrees, 0 straight up the hole and
 * positive to the right. Points are [Vec2]s.
 */
data class IslandGolfPuzzle(
    val greenCenter: Vec2,
    /** Mean radius of the green (yards). */
    val greenRadius: Double,
    val lobes: List<Lobe>,
    val pin: Vec2,
    val club: Club,
    /** Speed in mph. */
    val windSpeed: Double,
    /** The compass heading the wind blows toward (0 = down the hole, 90 = right). */
    val windDirection: Double,
    /** The swing meter's marker takes this many times as long to cross (1 from tier 3; slower on the first tiers). */
    val meterSlowdown: Double = 1.0,
) {
    /** A bump on the green's outline: the radius is scaled by `1 + amplitude · sin(k·θ + phase)`. */
    data class Lobe(val k: Int, val amplitude: Double, val phase: Double)

    data class Club(
        val name: String,
        /** Carry at full power (yards). */
        val yards: Double,
    )

    /**
     * The bullseye around the pin: coming to rest inside it earns a bonus. Never smaller than about twice
     * the cup, so it stays a real target on the small greens of the top tiers.
     */
    val bullseyeRadius: Double get() = max(CUP_RADIUS * 2.2, greenRadius * 0.25)

    fun isInBullseye(p: Vec2): Boolean = p.distance(pin) <= bullseyeRadius

    val pinDistance: Double get() = hypot(pin.x, pin.y)
    /** Aim (degrees) that points straight at the pin. */
    val pinAim: Double get() = atan2(pin.x, pin.y) * 180 / PI

    /** The green's edge distance from its centre in a direction (radians, math convention). */
    fun greenRadius(angle: Double): Double =
        greenRadius * lobes.fold(1.0) { acc, lobe -> acc + lobe.amplitude * sin(lobe.k * angle + lobe.phase) }

    fun isOnGreen(p: Vec2): Boolean {
        val dx = p.x - greenCenter.x
        val dy = p.y - greenCenter.y
        return hypot(dx, dy) <= greenRadius(atan2(dy, dx))
    }

    /**
     * How far the green's edge is from the pin, heading out through `p` (a point on the green). It
     * searches outward from `p`, so the answer is never short of `p`'s own distance.
     */
    fun edgeDistance(p: Vec2): Double {
        val d = p.distance(pin)
        if (d <= 1e-9) return greenRadius
        val ux = (p.x - pin.x) / d
        val uy = (p.y - pin.y) / d
        fun on(t: Double) = isOnGreen(Vec2(pin.x + ux * t, pin.y + uy * t))
        val stride = greenRadius * 0.02
        var inside = d
        var outside = d + stride
        while (on(outside) && outside < d + greenRadius * 4) {
            inside = outside
            outside += stride
        }
        repeat(30) {
            val mid = (inside + outside) / 2
            if (on(mid)) inside = mid else outside = mid
        }
        return inside
    }

    /** Wind as a field vector in mph (x right, y up the hole). */
    val windVector: Vec2
        get() {
            val r = windDirection * PI / 180
            return Vec2(sin(r) * windSpeed, cos(r) * windSpeed)
        }

    companion object {
        /** The clubs on offer, longest first (carry yards from retro-golf's bag). */
        val bag: List<Club> = listOf(
            Club("3 Wood", 225.0),
            Club("5 Wood", 205.0),
            Club("4 Iron", 190.0),
            Club("5 Iron", 180.0),
            Club("6 Iron", 170.0),
            Club("7 Iron", 160.0),
            Club("8 Iron", 145.0),
            Club("9 Iron", 130.0),
            Club("Wedge", 115.0),
        )

        /** A ball that lands or rolls this close to the pin drops in for a hole in one (yards). */
        const val CUP_RADIUS = 1.5
    }
}

object IslandGolfGenerator {
    data class Settings(
        /** Tee-to-pin distance (yards). */
        val distance: ClosedFloatingPointRange<Double>,
        /** Mean green radius (yards). */
        val greenRadius: Double,
        /** Wind speed range (mph). Zero means calm. */
        val wind: ClosedFloatingPointRange<Double>,
        /** How far off straight-up the pin can sit (degrees), so the aim always needs a nudge. */
        val pinAngle: ClosedFloatingPointRange<Double>,
        /**
         * How many times slower the swing meter runs than `IslandGolfModel.BACKSWING_DURATION` and
         * `DOWNSWING_DURATION`.
         */
        val meter: Double,
    )

    /** Per-tier settings. Edit here to tune. */
    fun settings(tier: Tier): Settings = tier.pick(
        //       distance       green  wind       pin angle  meter
        Settings(95.0..125.0, 14.0, 0.0..0.0, 3.0..8.0, 1.2),
        Settings(110.0..145.0, 12.5, 2.0..6.0, 3.0..9.0, 1.1),
        Settings(125.0..160.0, 11.0, 4.0..9.0, 3.0..10.0, 1.0),
        Settings(140.0..175.0, 10.0, 7.0..12.0, 3.0..10.0, 1.0),
        Settings(150.0..180.0, 9.2, 9.0..14.0, 3.0..11.0, 1.0),
        Settings(155.0..182.0, 8.5, 10.0..15.0, 3.0..12.0, 1.0),
    )

    fun settings(difficulty: Double): Settings = settings(Tier.of(difficulty))

    /**
     * The club for a distance: the shortest one that carries at least 8% further, so the right swing is
     * a little under full power. Falls back to the longest.
     */
    fun club(distance: Double): IslandGolfPuzzle.Club =
        IslandGolfPuzzle.bag.lastOrNull { it.yards >= distance * 1.08 } ?: IslandGolfPuzzle.bag[0]

    /**
     * How far the shot plays once the wind along the line to the pin is counted (a headwind plays
     * longer), using the same push as the shot physics.
     */
    fun playsLike(distance: Double, aim: Double, windSpeed: Double, windDirection: Double): Double {
        val along = windSpeed * cos((windDirection - aim) * PI / 180)
        val push = along * IslandGolfModel.WIND_YARDS_PER_MPH * distance / IslandGolfModel.WIND_REFERENCE_YARDS
        return distance - push
    }

    fun make(difficulty: Double, rng: SeededRNG): IslandGolfPuzzle = make(Tier.of(difficulty), rng)

    fun make(tier: Tier, rng: SeededRNG): IslandGolfPuzzle {
        val settings = settings(tier)
        val distance = lerp(settings.distance.start, settings.distance.endInclusive, rng.unit())
        val side = if (rng.chance(0.5)) 1.0 else -1.0
        val angle = side * lerp(settings.pinAngle.start, settings.pinAngle.endInclusive, rng.unit())
        val radians = angle * PI / 180
        val pin = Vec2(sin(radians) * distance, cos(radians) * distance)

        // The pin sits off-centre on the green, with the bullseye around it. It's at the back or a side,
        // never the front, so a ball landing short of it to roll up still lands on the green, and close
        // enough to the middle that the bullseye stays on the green.
        val r = settings.greenRadius
        val offsetAngle = lerp(-15.0, 195.0, rng.unit()) * PI / 180
        val offset = r * lerp(0.28, 0.38, rng.unit())
        val center = Vec2(pin.x - cos(offsetAngle) * offset, pin.y - sin(offsetAngle) * offset)

        val lobes = listOf(2, 3).map { k ->
            val amplitude = lerp(0.04, 0.1, rng.unit())
            IslandGolfPuzzle.Lobe(k, amplitude, rng.unit() * 2 * PI)
        }

        val windSpeed = lerp(settings.wind.start, settings.wind.endInclusive, rng.unit()).roundedAway()
        // The 8 compass points, like retro-golf, so the arrow is easy to read.
        val windDirection = rng.nextInt(0..7) * 45.0
        val effective = playsLike(distance, angle, windSpeed, windDirection)

        return IslandGolfPuzzle(center, r, lobes, pin, club(effective), windSpeed, windDirection, settings.meter)
    }
}
