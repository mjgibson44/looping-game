package com.mgibson.loopinggame.games.spaceshipdefense

import com.mgibson.loopinggame.core.MiniGameID
import com.mgibson.loopinggame.core.MiniGameRegistry
import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class SpaceshipDefenseTest {
    private val difficulties = listOf(0.2, 0.36, 0.52, 0.68, 0.84, 1.0) // one per tier
    private val dt = 1.0 / 120
    private val playing = SpaceshipDefenseModel.Outcome.PLAYING
    private val won = SpaceshipDefenseModel.Outcome.WON
    private val lost = SpaceshipDefenseModel.Outcome.LOST

    private fun puzzle(seed: Long, difficulty: Double) = SpaceshipDefenseGenerator.make(difficulty, SeededRNG(seed))

    // Generator

    @Test fun generatorIsDeterministic() {
        assertEquals(puzzle(42, 0.35), puzzle(42, 0.35))
        assertNotEquals(puzzle(42, 0.35), puzzle(43, 0.35))
    }

    @Test fun tierTableMatchesSpec() {
        val rows = Tier.entries.map { SpaceshipDefenseGenerator.settings(it) }
        assertEquals(listOf(7, 8, 9, 10, 10, 10), rows.map { it.count })
        assertEquals(listOf(0.42, 0.49, 0.6, 0.68, 0.75, 0.82), rows.map { it.speed })
        assertEquals(listOf(0.55, 0.48, 0.4, 0.35, 0.32, 0.3), rows.map { it.baseGap })
        assertEquals(listOf(1.2, 0.8, 0.0, 0.0, 0.0, 0.0), rows.map { it.grace })
        assertEquals(listOf(0.078, 0.072, 0.066, 0.06, 0.056, 0.052), rows.map { it.radius })
        for (tier in Tier.entries) {
            val p = puzzle(1, tier.difficulty)
            val row = rows[tier.rawValue - 1]
            assertEquals(row.count, p.count)
            assertTrue(p.spawns.drop(1).all { it.speed == row.speed })
            assertTrue(p.spawns.all { it.radius == row.radius })
        }
    }

    @Test fun theFirstAsteroidDriftsInSlowerOnTheFirstTiers() {
        for (tier in Tier.entries) {
            val settings = SpaceshipDefenseGenerator.settings(tier)
            val p = puzzle(3, tier.difficulty)
            val first = p.spawns[0]
            val normalArrival = first.time + SpaceshipDefensePuzzle.travelDistance(first.radius) / settings.speed
            assertTrue(abs(p.arrivalTime(first) - (normalArrival + settings.grace)) < 1e-9, "tier ${tier.rawValue}")
            assertEquals(SpaceshipDefenseGenerator.LEAD_IN, first.time, "it shows up straight away")
        }
    }

    @Test fun spawnScheduleIsSurvivable() {
        for (difficulty in difficulties) {
            for (seed in 0L until 600) {
                val p = puzzle(seed, difficulty)
                assertTrue(p.count in 7..10)
                assertTrue(p.spawns.first().time >= SpaceshipDefenseGenerator.LEAD_IN)
                for (spawn in p.spawns) {
                    assertTrue(spawn.aim >= 0 && spawn.aim < 1)
                    assertTrue(spawn.speed > 0)
                }
                // Any asteroid can be reached from any heading before it lands (the field can be cleared
                // early, which brings the next one in while the ship points anywhere).
                for (spawn in p.spawns) {
                    assertTrue(p.arrivalTime(spawn) - spawn.time >= p.requiredGap(0.0, 0.5))
                }
                for (i in 1 until p.count) {
                    val a = p.spawns[i - 1]
                    val b = p.spawns[i]
                    assertTrue(b.time > a.time, "spawns are staggered")
                    // Arrivals keep spawn order and are separated by at least the time needed to swing the
                    // slider across, wait for the next shot and let the bullet fly the full range.
                    val gap = p.arrivalTime(b) - p.arrivalTime(a)
                    assertTrue(gap >= p.requiredGap(a.aim, b.aim) - 1e-9, "seed $seed d $difficulty i $i")
                    assertTrue(SpaceshipDefensePuzzle.circularDistance(a.aim, b.aim) >= SpaceshipDefensePuzzle.MIN_SEPARATION - 1e-9)
                }
            }
        }
    }

    @Test fun roundLengthIsReasonable() {
        for (seed in 0L until 200) {
            val lastSpawn = puzzle(seed, Tier.ONE.difficulty).spawns.last().time
            assertTrue(lastSpawn > 2 && lastSpawn < 10, "last spawn at $lastSpawn")
        }
    }

    // Model

    private fun singleAsteroid(aim: Double, time: Double = 0.0, radius: Double = 0.09, speed: Double = 0.2) =
        SpaceshipDefensePuzzle(
            spawns = listOf(SpaceshipDefensePuzzle.Spawn(time, aim, speed, radius, listOf(1.0, 1.0, 1.0), 0.0)),
            fireInterval = 0.35, bulletSpeed = 2.2, bulletRange = 0.95,
        )

    private fun spawn(time: Double, aim: Double) = SpaceshipDefensePuzzle.Spawn(time, aim, 0.2, 0.09, listOf(1.0), 0.0)

    @Test fun asteroidHittingShipLoses() {
        // Ship faces up (aim 0), the asteroid comes from below and nobody turns.
        val model = SpaceshipDefenseModel(singleAsteroid(0.5))
        var steps = 0
        while (model.outcome == playing && steps < 120 * 20) {
            model.step(dt)
            steps++
        }
        assertEquals(lost, model.outcome)
        assertEquals(0, model.destroyed)
        val expected = SpaceshipDefensePuzzle.travelDistance(0.09) / 0.2
        assertTrue(abs(model.time - expected) < 0.02)
    }

    @Test fun noCollisionBeforeContact() {
        val model = SpaceshipDefenseModel(singleAsteroid(0.5))
        val contact = SpaceshipDefensePuzzle.travelDistance(0.09) / 0.2
        while (model.time < contact - 0.05) model.step(dt)
        assertEquals(playing, model.outcome)
        assertEquals(1, model.asteroids.size)
    }

    @Test fun aimedGunDestroysAsteroidAndWins() {
        val model = SpaceshipDefenseModel(singleAsteroid(0.3))
        model.setAim(0.3)
        var steps = 0
        while (model.outcome == playing && steps < 120 * 20) {
            model.step(dt)
            steps++
        }
        assertEquals(won, model.outcome)
        assertEquals(1, model.destroyed)
        assertTrue(model.time < 2)
        assertTrue(model.explosions.isNotEmpty())
    }

    @Test fun bulletsHaveFiniteRange() {
        // Aim at an empty direction: bullets must vanish once they leave the range.
        val model = SpaceshipDefenseModel(singleAsteroid(0.5, time = 100.0))
        repeat(120 * 3) { model.step(dt) }
        val maxAlive = ((0.95 / 2.2) / 0.35).toInt() + 1
        assertTrue(model.bullets.size <= maxAlive)
        assertTrue(model.bullets.all { hypot(it.x, it.y) <= 0.95 })
    }

    @Test fun slightlyOffAimStillHitsButFarOffMisses() {
        // Within the hit tolerance near the rim.
        val near = SpaceshipDefenseModel(singleAsteroid(0.3))
        near.setAim(0.3 + 0.01) // 3.6°
        repeat(120 * 2) { near.step(dt) }
        assertEquals(1, near.destroyed)

        val far = SpaceshipDefenseModel(singleAsteroid(0.3))
        far.setAim(0.3 + 0.12) // 43°
        repeat(120 * 2) { far.step(dt) }
        assertEquals(0, far.destroyed)
    }

    @Test fun aimWrapsAndFreezesAfterOutcome() {
        val model = SpaceshipDefenseModel(singleAsteroid(0.5))
        model.setAim(1.25)
        assertTrue(abs(model.aim - 0.25) < 1e-9)
        model.turn(-0.5)
        assertTrue(abs(model.aim - 0.75) < 1e-9)
        repeat(10) { model.turn(0.3) } // keep spinning round
        assertTrue(abs(model.aim - 0.75) < 1e-9)
        model.setAim(0.0)
        while (model.outcome == playing) model.step(dt)
        model.turn(0.2)
        assertEquals(0.0, model.aim)
    }

    @Test fun clearingTheFieldBringsTheNextAsteroidForward() {
        val p = SpaceshipDefensePuzzle(listOf(spawn(0.0, 0.0), spawn(4.0, 0.0)), null, 0.2, 3.0, 0.95)
        val model = SpaceshipDefenseModel(p)
        while (model.destroyed == 0) model.step(dt)
        val killedAt = model.time
        assertTrue(killedAt < 1)
        while (model.spawned < 2) model.step(dt)
        assertTrue(model.time - killedAt <= SpaceshipDefenseModel.CLEARED_FIELD_BEAT + 0.03)
    }

    // Scripted player

    /** Aims at the nearest asteroid, turning the shorter way round no faster than a quick swipe (540°/s). */
    private fun playWithBot(puzzle: SpaceshipDefensePuzzle, turnRate: Double = SpaceshipDefensePuzzle.ASSUMED_TURN_RATE): SpaceshipDefenseModel {
        val model = SpaceshipDefenseModel(puzzle)
        var steps = 0
        while (model.outcome == playing && steps < 120 * 120) {
            val target = model.asteroids.minByOrNull { it.distance }
            if (target != null) {
                var delta = (target.aim - model.aim) % 1
                if (delta > 0.5) delta -= 1
                if (delta < -0.5) delta += 1
                val maxMove = turnRate * dt
                model.turn(min(max(delta, -maxMove), maxMove))
            }
            model.step(dt)
            steps++
        }
        return model
    }

    @Test fun nearestThreatBotWins() {
        for (difficulty in difficulties) {
            for (seed in 0L until 300) {
                val model = playWithBot(puzzle(seed, difficulty))
                assertEquals(won, model.outcome, "seed $seed difficulty $difficulty")
                assertEquals(model.puzzle.count, model.destroyed)
            }
        }
    }

    @Test fun botFinishesInsideTheReward() {
        // The asteroids set the pace, so a competent defence must take at most the reward less 3s.
        val budget = MiniGameRegistry.info(MiniGameID.SPACESHIP_DEFENSE).reward - 3
        for (tier in Tier.entries) {
            var longest = 0.0
            for (seed in 0L until 200) {
                longest = max(longest, playWithBot(puzzle(seed, tier.difficulty)).time)
            }
            assertTrue(longest <= budget, "tier ${tier.rawValue} longest ${longest}s")
        }
    }

    // Bonus rock

    @Test fun everyRoundHasAnEarlyBonusRockThatNeverThreatensTheShip() {
        for (difficulty in difficulties) {
            for (seed in 0L until 300) {
                val p = puzzle(seed, difficulty)
                val bonus = assertNotNull(p.bonus)
                assertTrue(bonus.appearsWith in 1..p.count / 2)
                val corner = SpaceshipDefensePuzzle.circularDistance(bonus.aim, 0.125) <= 0.03 + 1e-9 ||
                    SpaceshipDefensePuzzle.circularDistance(bonus.aim, 0.875) <= 0.03 + 1e-9
                assertTrue(corner, "seed $seed")
                var age = 0.0
                while (age <= SpaceshipDefensePuzzle.BONUS_DURATION + 1e-9) {
                    val pos = assertNotNull(p.bonusPosition(min(age, SpaceshipDefensePuzzle.BONUS_DURATION)))
                    assertTrue(hypot(pos.x, pos.y) >= SpaceshipDefensePuzzle.BONUS_DISTANCE - 1e-9)
                    assertTrue(pos.y < 0.2, "stays up in the corner")
                    age += 0.05
                }
                // It starts and ends just outside the rim, so it floats in and out.
                val start = p.bonusPosition(0.0)!!
                assertTrue(hypot(start.x, start.y) > SpaceshipDefensePuzzle.PLAY_RADIUS)
            }
        }
    }

    /** One slow asteroid from below, so there's plenty of time, and a bonus rock top right. */
    private fun bonusOnly() = SpaceshipDefensePuzzle(
        spawns = listOf(SpaceshipDefensePuzzle.Spawn(0.0, 0.5, 0.05, 0.08, listOf(1.0), 0.0)),
        bonus = SpaceshipDefensePuzzle.BonusRock(0, 0.125, 1.0, listOf(1.0, 1.0, 1.0)),
        fireInterval = SpaceshipDefenseGenerator.FIRE_INTERVAL,
        bulletSpeed = SpaceshipDefenseGenerator.BULLET_SPEED,
        bulletRange = SpaceshipDefenseGenerator.BULLET_RANGE,
    )

    @Test fun shootingTheBonusRockEarnsTheBonusOnce() {
        val model = SpaceshipDefenseModel(bonusOnly())
        val flight = SpaceshipDefensePuzzle.BONUS_DISTANCE / model.puzzle.bulletSpeed
        for (i in 0 until 120 * 3) {
            // Lead the rock: aim where it will be when a bullet gets there.
            val age = model.bonusAge
            val lead = age?.let { model.puzzle.bonusPosition(it + flight) }
            if (lead != null) model.setAim(atan2(lead.x, -lead.y) / (2 * PI))
            model.step(dt)
            if (model.bonusEarned) break
        }
        assertTrue(model.bonusEarned)
        assertNull(model.bonusPosition, "a hit rock is gone")
        assertEquals(0, model.destroyed, "the bonus rock isn't one of the asteroids")
        assertEquals(playing, model.outcome)
    }

    @Test fun missedBonusRockLeavesWithoutCost() {
        val model = SpaceshipDefenseModel(bonusOnly())
        model.setAim(0.3) // away from both the rock and the slow asteroid
        model.step(dt)
        assertNotNull(model.bonusPosition)
        while (model.time < SpaceshipDefensePuzzle.BONUS_DURATION + 0.1) model.step(dt)
        assertNull(model.bonusPosition)
        assertFalse(model.bonusEarned)
        assertEquals(playing, model.outcome)
        // It never comes back.
        repeat(120 * 3) { model.step(dt) }
        assertNull(model.bonusPosition)
    }

    @Test fun idleShipLoses() {
        for (seed in 0L until 50) {
            val model = SpaceshipDefenseModel(puzzle(seed, 0.35))
            while (model.outcome == playing && model.time < 60) model.step(dt)
            assertEquals(lost, model.outcome)
        }
    }

    // Rules without bonuses

    @Test fun noBonusRockWithoutBonuses() {
        for (difficulty in difficulties) {
            for (seed in 0L until 100) {
                val plain = SpaceshipDefenseGenerator.make(difficulty, SeededRNG(seed), bonuses = false)
                assertNull(plain.bonus)
                assertNull(plain.bonusPosition(0.5))
                assertEquals(puzzle(seed, difficulty).spawns, plain.spawns, "same asteroids")
            }
        }
    }

    // Points duel

    @Test fun shotQualityRunsFromSpawnToShip() {
        val r = 0.07
        assertTrue(SpaceshipDefenseModel.CLOSER_SCORES_MORE)
        assertTrue(abs(SpaceshipDefenseModel.shotQuality(SpaceshipDefensePuzzle.SHIP_RADIUS + r, r) - 1) < 1e-12)
        assertTrue(abs(SpaceshipDefenseModel.shotQuality(SpaceshipDefensePuzzle.PLAY_RADIUS + r, r)) < 1e-12)
        val middle = SpaceshipDefensePuzzle.PLAY_RADIUS + r - SpaceshipDefensePuzzle.travelDistance(r) / 2
        assertTrue(abs(SpaceshipDefenseModel.shotQuality(middle, r) - 0.5) < 1e-12)
        assertEquals(0.0, SpaceshipDefenseModel.shotQuality(5.0, r))
        assertEquals(1.0, SpaceshipDefenseModel.shotQuality(0.0, r))
    }

    /** Plays one asteroid from aim 0.3, pointing away from it until it is `distance` from the ship. */
    private fun shootSingle(holdUntil: Double): SpaceshipDefenseModel {
        val model = SpaceshipDefenseModel(singleAsteroid(0.3))
        model.setAim(0.8)
        var steps = 0
        while (model.outcome == playing && steps < 120 * 20) {
            val rock = model.asteroids.firstOrNull()
            if (rock != null && rock.distance <= holdUntil) model.setAim(0.3)
            model.step(dt)
            steps++
        }
        return model
    }

    @Test fun lettingAnAsteroidComeCloserScoresMore() {
        val early = shootSingle(10.0)
        val late = shootSingle(0.4)
        assertTrue(early.outcome == won && late.outcome == won)
        assertTrue(early.shotQualities.size == 1 && late.shotQualities.size == 1)
        assertTrue(early.quality < 0.3, "shot near the rim: ${early.quality}")
        assertTrue(late.quality > 0.7, "shot close in: ${late.quality}")
        assertEquals(early.shotQualities[0], early.quality)
    }

    @Test fun botWinQualityIsTheAverageShot() {
        for (difficulty in difficulties) {
            for (seed in 0L until 50) {
                val model = playWithBot(puzzle(seed, difficulty))
                assertEquals(won, model.outcome)
                assertEquals(model.puzzle.count, model.shotQualities.size)
                assertTrue(model.shotQualities.all { it in 0.0..1.0 })
                val mean = model.shotQualities.sum() / model.puzzle.count
                assertTrue(abs(model.quality - mean) < 1e-12)
            }
        }
    }

    @Test fun lossQualityIsTheShareDestroyed() {
        // The first comes from above, where the ship points; the second from below is never faced.
        val p = SpaceshipDefensePuzzle(listOf(spawn(0.0, 0.0), spawn(0.5, 0.5), spawn(30.0, 0.25)), null, 0.2, 3.0, 0.95)
        val model = SpaceshipDefenseModel(p)
        while (model.outcome == playing && model.time < 20) model.step(dt)
        assertEquals(lost, model.outcome)
        assertEquals(1, model.destroyed)
        assertTrue(abs(model.quality - 1.0 / 3) < 1e-12)
    }
}
