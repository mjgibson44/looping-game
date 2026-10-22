package com.mgibson.loopinggame.games.icecoldbeer

import com.mgibson.loopinggame.core.MiniGameID
import com.mgibson.loopinggame.core.MiniGameRegistry
import com.mgibson.loopinggame.core.MiniGameRules
import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import com.mgibson.loopinggame.core.Vec2
import com.mgibson.loopinggame.core.lerp
import com.mgibson.loopinggame.games.icecoldbeer.IceColdBeerModel.Loss
import com.mgibson.loopinggame.games.icecoldbeer.IceColdBeerModel.Outcome
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlin.test.fail

class IceColdBeerTest {
    private val difficulties = listOf(0.2, 0.36, 0.52, 0.68, 0.84, 1.0)
    private val dt = 1.0 / 120
    private val reward = MiniGameRegistry.info(MiniGameID.ICE_COLD_BEER).reward

    private fun puzzle(seed: Long, difficulty: Double): IceColdBeerPuzzle =
        IceColdBeerGenerator.make(difficulty, SeededRNG(seed))

    private fun handmade(holes: List<Vec2> = emptyList(), target: Vec2 = Vec2(0.5, 1.15), startX: Double = 0.5) =
        IceColdBeerPuzzle(holes, target, startX, gravity = 3.0, clearance = 0.03)

    // Generator

    @Test fun generatorIsDeterministic() {
        assertEquals(puzzle(7, 0.35), puzzle(7, 0.35))
        assertNotEquals(puzzle(7, 0.35), puzzle(8, 0.35))
    }

    @Test fun tierTableMatchesSpec() {
        val rows = Tier.entries.map { IceColdBeerGenerator.settings(it) }
        assertEquals(listOf(10, 12, 14, 16, 18, 20), rows.map { it.holeCount })
        assertEquals(listOf(1, 2, 2, 3, 3, 4), rows.map { it.blockers })
        assertEquals(listOf(0.050, 0.046, 0.042, 0.038, 0.034, 0.031), rows.map { it.clearance })
        assertEquals(listOf(0.20, 0.19, 0.18, 0.17, 0.16, 0.15), rows.map { it.minSpacing })
        assertEquals(1.5, IceColdBeerPuzzle.FRICTION)
        assertEquals(Tier.entries.map { it.difficulty }, difficulties)
        // The ball handles the same at every tier; only the board changes.
        for (tier in Tier.entries) assertEquals(IceColdBeerGenerator.GRAVITY, puzzle(3, tier.difficulty).gravity)
    }

    @Test fun boardsAreValidAndSolvable() {
        for (difficulty in difficulties) {
            val settings = IceColdBeerGenerator.settings(difficulty)
            val spacing = settings.minSpacing
            for (seed in 0L until 200L) {
                val p = puzzle(seed, difficulty)
                assertEquals(settings.holeCount, p.holes.size, "seed $seed")
                assertTrue(p.target.y in IceColdBeerPuzzle.targetBand)
                assertTrue(p.target.x in 0.1..0.9)
                val all = p.holes + p.target
                for (i in all.indices) {
                    assertTrue(all[i].x in 0.0..IceColdBeerPuzzle.WIDTH)
                    assertTrue(all[i].y <= IceColdBeerPuzzle.HEIGHT)
                    for (j in i + 1 until all.size) assertTrue(all[i].distance(all[j]) >= spacing - 1e-9)
                }
                assertTrue(p.holes.all { it.y >= IceColdBeerPuzzle.HOLE_FLOOR })
                assertNotNull(IceColdBeerGenerator.path(p), "no corridor for seed $seed d $difficulty")

                // The bonus hole: about halfway up, spaced like a hole, and on a corridor of its own.
                val bonus = p.bonus ?: fail("no bonus hole for seed $seed d $difficulty")
                assertTrue(bonus.y in IceColdBeerPuzzle.bonusBand)
                assertTrue(bonus.x in 0.1..0.9)
                assertTrue(all.all { it.distance(bonus) >= spacing - 1e-9 })
                assertNotNull(IceColdBeerGenerator.path(p, p.start, bonus))
                assertNotNull(IceColdBeerGenerator.path(p, bonus, p.target))
            }
        }
    }

    @Test fun pathRespectsClearance() {
        for (seed in 0L until 100L) {
            val p = puzzle(seed, 1.0)
            val path = IceColdBeerGenerator.path(p)!!
            val keepOut = IceColdBeerPuzzle.CAPTURE_RADIUS + p.clearance
            for (point in path.dropLast(1)) assertTrue(p.holes.all { it.distance(point) >= keepOut - 1e-9 })
            assertEquals(p.start, path.first())
            assertEquals(p.target, path.last())
        }
    }

    @Test fun pathCheckDetectsABlockedBoard() {
        // A wall of holes across the whole board below the target.
        val wall = (0..12).map { Vec2(it * 0.08, 0.6) }
        assertNull(IceColdBeerGenerator.path(handmade(holes = wall)))
        assertNotNull(IceColdBeerGenerator.path(handmade()))
    }

    // Physics

    /**
     * The ball keeps some momentum but stays catchable: a level bar settles it within a couple of seconds
     * and a counter-tilt sends it back within a second.
     */
    @Test fun ballHasLittleInertia() {
        val board = IceColdBeerPuzzle(emptyList(), Vec2(0.5, 1.15), 0.3, IceColdBeerGenerator.GRAVITY, 0.03)
        val model = IceColdBeerModel(board)
        repeat(72) { model.step(dt, 1.0, 0.0) }
        val speed = model.ballVX
        assertTrue(speed > 0.1)

        val coasting = model.copy()
        val from = coasting.ballX
        // Level the bar again (lower the left end back down), then let it roll out.
        while (coasting.leftY > coasting.rightY + 1e-6) coasting.step(dt, -1.0, 0.0)
        repeat(240) { coasting.step(dt, 0.0, 0.0) }
        assertTrue(abs(coasting.ballVX) < 0.03, "settles within a couple of seconds")
        assertTrue(coasting.ballX - from < 0.5)

        val reversing = model.copy()
        var frames = 0
        while (reversing.ballVX > 0 && frames < 600) {
            reversing.step(dt, -1.0, 1.0)
            frames++
        }
        assertTrue(frames * dt < 1.0)
    }

    @Test fun levelBarKeepsBallStill() {
        val model = IceColdBeerModel(handmade())
        repeat(240) { model.step(dt, 0.0, 0.0) }
        assertEquals(0.5, model.ballX)
        assertEquals(Outcome.PLAYING, model.outcome)
    }

    @Test fun ballRollsTowardTheLowEnd() {
        val raisedLeft = IceColdBeerModel(handmade())
        repeat(30) { raisedLeft.step(dt, 1.0, 0.0) }
        assertTrue(raisedLeft.tilt < 0)
        assertTrue(raisedLeft.ballX > 0.5)
        assertTrue(raisedLeft.ballVX > 0)

        val raisedRight = IceColdBeerModel(handmade())
        repeat(30) { raisedRight.step(dt, 0.0, 1.0) }
        assertTrue(raisedRight.tilt > 0)
        assertTrue(raisedRight.ballX < 0.5)
        assertTrue(raisedRight.ballVX < 0)
    }

    @Test fun steeperTiltAcceleratesFaster() {
        fun speed(stick: Double): Double {
            val model = IceColdBeerModel(handmade())
            repeat(60) { model.step(dt, 0.0, stick) }
            return abs(model.ballVX)
        }
        assertTrue(speed(1.0) > speed(0.5))
        assertTrue(speed(0.5) > speed(0.2))
    }

    @Test fun tiltAndRailsAreClamped() {
        val model = IceColdBeerModel(handmade(startX = 0.95))
        repeat(600) { model.step(dt, 1.0, -1.0) }
        assertTrue(model.leftY - model.rightY <= IceColdBeerPuzzle.MAX_TILT + 1e-9)
        assertTrue(model.rightY >= IceColdBeerPuzzle.BAR_MIN)

        val high = IceColdBeerModel(handmade(target = Vec2(0.1, 1.15), startX = 0.5))
        // Raise both ends together for longer than it takes to reach the top.
        repeat(120 * 5) { high.step(dt, 1.0, 1.0) }
        assertTrue(high.leftY <= IceColdBeerPuzzle.BAR_MAX)
        assertTrue(high.rightY <= IceColdBeerPuzzle.BAR_MAX)
        assertEquals(Outcome.PLAYING, high.outcome)
    }

    @Test fun rollingOffEitherEndLoses() {
        val left = IceColdBeerModel(handmade())
        while (left.outcome == Outcome.PLAYING && left.time < 10) left.step(dt, 0.0, 1.0)
        assertEquals(Outcome.LOST, left.outcome)
        assertEquals(Loss.OffLeft, left.loss)

        val right = IceColdBeerModel(handmade())
        while (right.outcome == Outcome.PLAYING && right.time < 10) right.step(dt, 1.0, 0.0)
        assertEquals(Outcome.LOST, right.outcome)
        assertEquals(Loss.OffRight, right.loss)
    }

    @Test fun fallingIntoAHoleLoses() {
        val hole = Vec2(0.5, 0.5)
        val model = IceColdBeerModel(handmade(holes = listOf(hole)))
        var lastSafeY = model.ballY
        while (model.outcome == Outcome.PLAYING && model.time < 10) {
            lastSafeY = model.ballY
            model.step(dt, 1.0, 1.0)
        }
        assertEquals(Outcome.LOST, model.outcome)
        assertEquals(Loss.Hole(0), model.loss)
        // It only drops once the centre is inside hole radius minus the tolerance.
        assertTrue(hole.y - lastSafeY >= IceColdBeerPuzzle.CAPTURE_RADIUS - 1e-9)
        assertTrue(hole.y - model.ballY < IceColdBeerPuzzle.CAPTURE_RADIUS)
    }

    @Test fun passingBesideAHoleIsSafe() {
        // The ball's centre passes just outside the capture circle (it overlaps the hole visually).
        val hole = Vec2(0.5 + IceColdBeerPuzzle.CAPTURE_RADIUS + 0.004, 0.5)
        val model = IceColdBeerModel(handmade(holes = listOf(hole), target = Vec2(0.5, 0.9)))
        while (model.outcome == Outcome.PLAYING && model.time < 10) model.step(dt, 1.0, 1.0)
        assertEquals(Outcome.WON, model.outcome)
    }

    @Test fun reachingTheLitHoleWins() {
        val model = IceColdBeerModel(handmade(target = Vec2(0.5, 1.15)))
        while (model.outcome == Outcome.PLAYING && model.time < 10) model.step(dt, 1.0, 1.0)
        assertEquals(Outcome.WON, model.outcome)
        assertNull(model.loss)
        // Both ends at full speed: barMin → target height.
        val expected = (1.15 - IceColdBeerPuzzle.CAPTURE_RADIUS - IceColdBeerPuzzle.BAR_MIN) / IceColdBeerPuzzle.END_SPEED
        assertTrue(abs(model.time - expected) < 0.05)
    }

    @Test fun rollingIntoTheBonusHoleAwardsItOnceAndCarriesOn() {
        val p = handmade(target = Vec2(0.5, 1.15)).copy(bonus = Vec2(0.5, 0.65))
        val model = IceColdBeerModel(p)
        var collectedAt: Double? = null
        while (model.outcome == Outcome.PLAYING && model.time < 10) {
            model.step(dt, 1.0, 1.0)
            if (model.bonusCollected && collectedAt == null) collectedAt = model.ballY
        }
        assertTrue(model.bonusCollected)
        assertTrue(abs((collectedAt ?: 0.0) - (0.65 - IceColdBeerPuzzle.CAPTURE_RADIUS)) < 0.01)
        assertEquals(Outcome.WON, model.outcome)
    }

    @Test fun missingTheBonusHoleCostsNothing() {
        val p = handmade(target = Vec2(0.5, 1.15)).copy(bonus = Vec2(0.2, 0.65))
        val model = IceColdBeerModel(p)
        while (model.outcome == Outcome.PLAYING && model.time < 10) model.step(dt, 1.0, 1.0)
        assertFalse(model.bonusCollected)
        assertEquals(Outcome.WON, model.outcome)
    }

    @Test fun modelFreezesAfterOutcome() {
        val model = IceColdBeerModel(handmade(target = Vec2(0.5, 0.3)))
        while (model.outcome == Outcome.PLAYING) model.step(dt, 1.0, 1.0)
        val snapshot = Triple(model.leftY, model.rightY, model.time)
        model.step(dt, -1.0, 1.0)
        assertEquals(snapshot, Triple(model.leftY, model.rightY, model.time))
    }

    // Scripted player

    /**
     * Pulls the corridor's grid staircase taut: from each point, skips ahead to the farthest point still
     * in a straight, clear line, the way a player steers diagonally rather than in steps.
     */
    private fun smoothed(path: List<Vec2>, puzzle: IceColdBeerPuzzle): List<Vec2> {
        val keepOut = IceColdBeerPuzzle.CAPTURE_RADIUS + puzzle.clearance
        fun clear(a: Vec2, b: Vec2): Boolean {
            val samples = max(1, (a.distance(b) / 0.01).toInt())
            return (0..samples).all { k ->
                val f = k.toDouble() / samples
                val p = Vec2(lerp(a.x, b.x, f), lerp(a.y, b.y, f))
                puzzle.holes.all { it.distance(p) >= keepOut }
            }
        }
        val result = mutableListOf(path[0])
        var i = 0
        while (i < path.size - 1) {
            var j = path.size - 1
            while (j > i + 1 && !clear(path[i], path[j])) j -= 1
            result.add(path[j])
            i = j
        }
        return result
    }

    /**
     * Follows the generator's corridor with a "carrot" that only advances while the ball keeps up. Tilts
     * the bar around the ball to steer x and lifts the bar to steer y. Plays `model` until it's won or
     * lost, or `limit` seconds pass.
     */
    private fun runBot(
        model: IceColdBeerModel, viaBonus: Boolean = false, limit: Double = 30.0,
        watch: (IceColdBeerModel) -> Unit = {},
    ): IceColdBeerModel {
        val puzzle = model.puzzle
        var path = smoothed(IceColdBeerGenerator.path(puzzle)!!, puzzle)
        val bonus = puzzle.bonus
        if (viaBonus && bonus != null) {
            path = smoothed(IceColdBeerGenerator.path(puzzle, puzzle.start, bonus)!!, puzzle) +
                smoothed(IceColdBeerGenerator.path(puzzle, bonus, puzzle.target)!!, puzzle).drop(1)
        }
        val lengths = mutableListOf(0.0)
        for (i in 1 until path.size) lengths.add(lengths[i - 1] + path[i].distance(path[i - 1]))
        var s = 0.0
        fun carrot(s: Double): Vec2 {
            val i = lengths.indexOfFirst { it >= s }
            if (i <= 0) return if (s <= 0) path[0] else path.last()
            val f = (s - lengths[i - 1]) / max(lengths[i] - lengths[i - 1], 1e-9)
            return Vec2(lerp(path[i - 1].x, path[i].x, f), lerp(path[i - 1].y, path[i].y, f))
        }
        while (model.outcome == Outcome.PLAYING && model.time < limit) {
            if (model.ball.distance(carrot(s)) < 0.03) s = min(lengths.last(), s + 0.85 * dt)
            steer(model, carrot(s))
            watch(model)
        }
        return model
    }

    /** One step of the scripted player: tilts the bar around the ball to steer x toward `goal` and lifts the bar to steer y. */
    private fun steer(model: IceColdBeerModel, goal: Vec2) {
        fun clamp(v: Double, limit: Double) = min(max(v, -limit), limit)
        val tau = 0.05
        val gEff = model.puzzle.gravity * IceColdBeerPuzzle.ROLLING_FACTOR
        val ball = model.ball
        val vxWanted = clamp(4 * (goal.x - ball.x), 0.35)
        val axWanted = 6 * (vxWanted - model.ballVX)
        val slope = clamp(-(axWanted + IceColdBeerPuzzle.FRICTION * model.ballVX) / gEff, 0.25)
        val vyWanted = clamp(5 * (goal.y - ball.y), 0.47)
        val pivot = ball.y + vyWanted * tau
        val leftWanted = pivot - slope * ball.x
        val rightWanted = pivot + slope * (IceColdBeerPuzzle.WIDTH - ball.x)

        fun stick(wanted: Double, current: Double): Double {
            val rate = clamp((wanted - current) / (IceColdBeerPuzzle.END_SPEED * tau), 1.0)
            return if (rate >= 0) sqrt(rate) else -sqrt(-rate)
        }
        model.step(dt, stick(leftWanted, model.leftY), stick(rightWanted, model.rightY))
    }

    /**
     * A careful scripted player wins every board. The game's own pace (the bar rising to the target at
     * full speed) is a fraction of the reward; the careful player's typical win leaves 3s of it and even
     * its slowest fits inside it.
     */
    @Test fun scriptedPlayerSinksTheLitHole() {
        for (difficulty in difficulties) {
            val times = mutableListOf<Double>()
            for (seed in 0L until 100L) {
                val p = puzzle(seed, difficulty)
                val model = runBot(IceColdBeerModel(p))
                assertEquals(Outcome.WON, model.outcome, "seed $seed d $difficulty loss ${model.loss} t ${model.time}")
                times.add(model.time)
                assertTrue((p.target.y - IceColdBeerPuzzle.BAR_MIN) / IceColdBeerPuzzle.END_SPEED <= reward - 3)
            }
            times.sort()
            assertTrue(times[times.size / 2] <= reward - 3, "d $difficulty median ${times[times.size / 2]}")
            assertTrue(times.last() <= reward - 1, "d $difficulty max ${times.last()}")
        }
    }

    /** The bonus is a real option: the same player detouring through it collects it and still wins. */
    @Test fun scriptedPlayerCanTakeTheBonus() {
        for (difficulty in difficulties) {
            var wins = 0
            val seeds = 60
            for (seed in 0L until seeds.toLong()) {
                val model = runBot(IceColdBeerModel(puzzle(seed, difficulty)), viaBonus = true)
                if (model.outcome == Outcome.WON && model.bonusCollected) wins++
            }
            assertTrue(wins >= seeds * 9 / 10, "d $difficulty $wins/$seeds")
        }
    }

    // No bonuses

    private val noBonuses = MiniGameRules(bonuses = false)
    private val hardcore = MiniGameRules(bonuses = false, hardcore = true)

    @Test fun boardsWithoutBonusAreValidAndSolvable() {
        for (difficulty in difficulties) {
            val settings = IceColdBeerGenerator.settings(difficulty)
            for (seed in 0L until 200L) {
                val p = IceColdBeerGenerator.make(difficulty, SeededRNG(seed), withBonus = false)
                assertNull(p.bonus)
                assertEquals(settings.holeCount, p.holes.size, "seed $seed")
                assertNotNull(IceColdBeerGenerator.path(p), "no corridor for seed $seed d $difficulty")
            }
        }
    }

    @Test fun standardRulesHaveNoFire() {
        val model = IceColdBeerModel(handmade(), noBonuses)
        repeat(120 * 30) { model.step(dt, 0.0, 0.0) }
        assertFalse(model.hasFire)
        assertEquals(Outcome.PLAYING, model.outcome)
        assertEquals(IceColdBeerGenerator.FIRE_START, model.fireY)
    }

    // Fire

    @Test fun fireBurnsABallThatStaysDown() {
        for (tier in Tier.entries) {
            val model = IceColdBeerModel(handmade(), hardcore, tier)
            var lastFire = model.fireY
            while (model.outcome == Outcome.PLAYING && model.time < 30) {
                model.step(dt, 0.0, 0.0)
                // Nothing for the delay, then a steady climb.
                if (model.time <= IceColdBeerGenerator.FIRE_DELAY) assertEquals(IceColdBeerGenerator.FIRE_START, model.fireY)
                assertTrue(model.fireY >= lastFire)
                lastFire = model.fireY
            }
            assertEquals(Outcome.LOST, model.outcome)
            assertEquals(Loss.Burned, model.loss)
            val ballBottom = IceColdBeerPuzzle.BAR_MIN - IceColdBeerPuzzle.BALL_RADIUS
            val expected = IceColdBeerGenerator.fireTime(ballBottom, tier)
            assertTrue(abs(model.time - expected) < 2 * dt)
            // A beat to get going: it isn't instant.
            assertTrue(model.time >= 2)
        }
    }

    /**
     * The fire hurries the player without racing them: it doesn't reach the lit hole's band before the
     * round's reward in seconds at any tier, and a ball held at the top outlasts it for longer.
     */
    @Test fun fireLeavesTimeToReachTheTarget() {
        for (tier in Tier.entries) {
            val band = IceColdBeerPuzzle.targetBand.start - IceColdBeerPuzzle.CAPTURE_RADIUS - IceColdBeerPuzzle.BALL_RADIUS
            val reaches = IceColdBeerGenerator.fireTime(band, tier)
            assertTrue(reaches >= reward, "tier ${tier.rawValue} reaches after $reaches")
            if (tier != Tier.ONE) {
                val easier = Tier.fromRaw(tier.rawValue - 1)!!
                assertTrue(IceColdBeerGenerator.fireRate(tier) > IceColdBeerGenerator.fireRate(easier))
            }
        }
    }

    /** The same careful player as above wins every board with the fire chasing it, at every tier. */
    @Test fun scriptedPlayerOutrunsTheFire() {
        for (tier in Tier.entries) {
            val rate = IceColdBeerGenerator.fireRate(tier)
            // The least slack the bot had: how many seconds the fire was from catching the ball.
            var slack = Double.POSITIVE_INFINITY
            for (seed in 0L until 100L) {
                val p = IceColdBeerGenerator.make(tier.difficulty, SeededRNG(seed), withBonus = false)
                val model = runBot(IceColdBeerModel(p, hardcore, tier)) { m ->
                    if (m.outcome == Outcome.PLAYING && m.time > IceColdBeerGenerator.FIRE_DELAY) {
                        slack = min(slack, (m.ballY - IceColdBeerPuzzle.BALL_RADIUS - m.fireY) / rate)
                    }
                }
                assertEquals(Outcome.WON, model.outcome, "seed $seed tier ${tier.rawValue} loss ${model.loss} t ${model.time}")
            }
            assertTrue(slack > 1.5, "tier ${tier.rawValue} least slack $slack")
        }
    }
}
