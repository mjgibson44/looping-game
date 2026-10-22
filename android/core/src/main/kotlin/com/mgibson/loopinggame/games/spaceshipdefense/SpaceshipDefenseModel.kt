package com.mgibson.loopinggame.games.spaceshipdefense

import com.mgibson.loopinggame.core.Vec2
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

/**
 * Deterministic simulation for Spaceship Defense. The ship sits at the origin and auto-fires along its
 * heading; asteroids drift straight inward from the rim. A small bonus rock crosses a top corner once
 * per round: shooting it earns a bonus, missing it costs nothing.
 */
class SpaceshipDefenseModel(val puzzle: SpaceshipDefensePuzzle) {
    enum class Outcome { PLAYING, WON, LOST }

    data class Asteroid(
        val id: Int,
        val aim: Double,
        val radius: Double,
        val speed: Double,
        val shape: List<Double>,
        val spin: Double,
        val distance: Double,
        val rotation: Double = 0.0,
    ) {
        val position: Vec2
            get() {
                val heading = SpaceshipDefensePuzzle.heading(aim)
                return Vec2(cos(heading) * distance, sin(heading) * distance)
            }
    }

    data class Bullet(val x: Double, val y: Double, val dx: Double, val dy: Double)

    data class Explosion(
        val x: Double,
        val y: Double,
        val size: Double,
        val age: Double = 0.0,
        /** The bonus rock's, drawn in the bonus colour. */
        val bonus: Boolean = false,
    )

    /** Heading as a fraction of a turn in 0 until 1 (0 = up, clockwise). */
    var aim = 0.0
        private set
    var time = 0.0
        private set
    /** Clock the spawn schedule runs on. It jumps ahead whenever the field is cleared early. */
    var spawnClock = 0.0
        private set
    var asteroids: List<Asteroid> = emptyList()
        private set
    var bullets: List<Bullet> = emptyList()
        private set
    var explosions: List<Explosion> = emptyList()
        private set
    var spawned = 0
        private set
    var destroyed = 0
        private set
    /** Points duel: [shotQuality] of each asteroid destroyed, in the order they were. */
    var shotQualities: List<Double> = emptyList()
        private set
    var outcome = Outcome.PLAYING
        private set
    /** Seconds since the bonus rock appeared, while it is on the field. */
    var bonusAge: Double? = null
        private set
    private var bonusAppeared = false
    /** The bonus rock was shot. The view awards the bonus once when this turns true. */
    var bonusEarned = false
        private set
    /** Counts down to the next shot. The first shot comes shortly after the round starts. */
    private var fireCooldown = 0.2

    val heading: Double get() = SpaceshipDefensePuzzle.heading(aim)

    /** Where the bonus rock is, while it is on the field. */
    val bonusPosition: Vec2? get() = bonusAge?.let { puzzle.bonusPosition(it) }

    /** Points the ship at `value` turns, wrapping round so the ship can spin endlessly. */
    fun setAim(value: Double) {
        if (outcome != Outcome.PLAYING) return
        val wrapped = value % 1
        aim = if (wrapped < 0) wrapped + 1 else wrapped
    }

    /** Rotates the ship by `turns` (positive is clockwise). */
    fun turn(turns: Double) = setAim(aim + turns)

    fun step(dt: Double) {
        if (outcome != Outcome.PLAYING) {
            ageExplosions(dt)
            return
        }
        time += dt
        spawnClock += dt
        ageExplosions(dt)
        skipAheadIfCleared()
        spawnDue()
        moveBonusRock(dt)

        asteroids = asteroids.map { it.copy(distance = it.distance - it.speed * dt, rotation = it.rotation + it.spin * dt) }

        fireCooldown -= dt
        if (fireCooldown <= 0) {
            fire()
            fireCooldown += puzzle.fireInterval
        }

        moveBulletsAndResolveHits(dt)

        if (destroyed == puzzle.count) {
            outcome = Outcome.WON
            return
        }

        val shipRadius = SpaceshipDefensePuzzle.SHIP_RADIUS
        if (asteroids.any { it.distance <= shipRadius + it.radius }) {
            explosions = explosions + Explosion(0.0, 0.0, shipRadius * 1.6)
            outcome = Outcome.LOST
        }
    }

    /** Points duel quality: on a win, the average [shotQuality] over the asteroids; otherwise the share destroyed. */
    val quality: Double
        get() {
            if (puzzle.count <= 0) return 0.0
            val count = puzzle.count.toDouble()
            if (outcome != Outcome.WON) return destroyed / count
            return shotQualities.sum() / count
        }

    private fun ageExplosions(dt: Double) {
        explosions = explosions.map { it.copy(age = it.age + dt) }.filter { it.age < EXPLOSION_DURATION }
    }

    /**
     * After the first kill, an empty field brings the rest of the schedule forward (keeping the gaps
     * between the remaining asteroids) so the next one is at most a beat away.
     */
    private fun skipAheadIfCleared() {
        if (destroyed <= 0 || asteroids.isNotEmpty() || spawned >= puzzle.count) return
        spawnClock = max(spawnClock, puzzle.spawns[spawned].time - CLEARED_FIELD_BEAT)
    }

    private fun spawnDue() {
        while (spawned < puzzle.count && puzzle.spawns[spawned].time <= spawnClock) {
            val spawn = puzzle.spawns[spawned]
            asteroids = asteroids + Asteroid(
                spawned, spawn.aim, spawn.radius, spawn.speed, spawn.shape, spawn.spin,
                SpaceshipDefensePuzzle.PLAY_RADIUS + spawn.radius,
            )
            spawned++
        }
    }

    /** The bonus rock enters with its asteroid and leaves once it has crossed the corner. */
    private fun moveBonusRock(dt: Double) {
        val age = bonusAge
        val bonus = puzzle.bonus
        if (age != null) {
            val next = age + dt
            bonusAge = if (next <= SpaceshipDefensePuzzle.BONUS_DURATION) next else null
        } else if (!bonusAppeared && bonus != null && spawned > bonus.appearsWith) {
            bonusAppeared = true
            bonusAge = 0.0
        }
    }

    private fun fire() {
        val h = heading
        val nose = SpaceshipDefensePuzzle.SHIP_RADIUS
        bullets = bullets + Bullet(cos(h) * nose, sin(h) * nose, cos(h), sin(h))
    }

    private fun moveBulletsAndResolveHits(dt: Double) {
        val move = puzzle.bulletSpeed * dt
        val range = puzzle.bulletRange
        val survivors = ArrayList<Bullet>(bullets.size)
        for (old in bullets) {
            val bullet = old.copy(x = old.x + old.dx * move, y = old.y + old.dy * move)
            if (hypot(bullet.x, bullet.y) > range) continue
            val hit = asteroids.indexOfFirst { asteroid ->
                val p = asteroid.position
                hypot(p.x - bullet.x, p.y - bullet.y) <= asteroid.radius + SpaceshipDefensePuzzle.BULLET_RADIUS
            }
            if (hit >= 0) {
                val asteroid = asteroids[hit]
                asteroids = asteroids.filterIndexed { index, _ -> index != hit }
                val p = asteroid.position
                explosions = explosions + Explosion(p.x, p.y, asteroid.radius)
                destroyed++
                shotQualities = shotQualities + shotQuality(asteroid.distance, asteroid.radius)
                continue
            }
            val p = bonusPosition
            if (p != null && hypot(p.x - bullet.x, p.y - bullet.y) <= SpaceshipDefensePuzzle.BONUS_RADIUS + SpaceshipDefensePuzzle.BULLET_RADIUS) {
                explosions = explosions + Explosion(p.x, p.y, SpaceshipDefensePuzzle.BONUS_RADIUS, bonus = true)
                bonusAge = null
                bonusEarned = true
                continue
            }
            survivors.add(bullet)
        }
        bullets = survivors
    }

    companion object {
        const val EXPLOSION_DURATION = 0.45
        /**
         * Once the player clears the field, the next asteroid arrives this soon instead of on its
         * scheduled time, so fast shooting finishes the round faster.
         */
        const val CLEARED_FIELD_BEAT = 0.2

        /**
         * Which way round a shot is scored. True: the closer an asteroid got to the ship before it was
         * blown up, the more it scores (risk for reward). False flips it, so shooting them early scores.
         */
        const val CLOSER_SCORES_MORE = true

        /**
         * How close an asteroid of `radius` was when it was destroyed `distance` from the ship's centre:
         * 1 right at the ship (the distance where it would hit), falling linearly to 0 at its spawn
         * distance. Scored the way [CLOSER_SCORES_MORE] says.
         */
        fun shotQuality(distance: Double, radius: Double): Double {
            val spawnDistance = SpaceshipDefensePuzzle.PLAY_RADIUS + radius
            val closeness = min(1.0, max(0.0, (spawnDistance - distance) / SpaceshipDefensePuzzle.travelDistance(radius)))
            return if (CLOSER_SCORES_MORE) closeness else 1 - closeness
        }
    }
}
