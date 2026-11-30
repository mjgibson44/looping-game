package com.mgibson.loopinggame.games.sharpshooter

import com.mgibson.loopinggame.core.MiniGameID
import com.mgibson.loopinggame.core.MiniGameRegistry
import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import com.mgibson.loopinggame.core.Vec2
import kotlin.math.hypot
import kotlin.math.min
import kotlin.math.sqrt
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class SharpshooterTest {
    private val dt = 1.0 / 120
    private val won = SharpshooterModel.Outcome.WON
    private val lost = SharpshooterModel.Outcome.LOST
    private val playing = SharpshooterModel.Outcome.PLAYING

    private fun puzzle(seed: Long, tier: Tier, bonuses: Boolean = true) =
        SharpshooterGenerator.make(tier.difficulty, SeededRNG(seed), bonuses)

    /** A still target at `at`, with nothing else in the round. */
    private fun single(at: Vec2, count: Int = 1, spare: Int = 0, limit: Double = 5.0) = SharpshooterPuzzle(
        targets = List(count) { SharpshooterPuzzle.Target(listOf(at), Vec2(0.0, 0.0)) },
        visible = 1, radius = 0.08, spareShots = spare, timeLimit = limit, grace = 0.0,
    )

    /** Steers at `goal` the way a thumb would: hard when far, gently when close. */
    private fun SharpshooterModel.steer(goal: Vec2) {
        val dx = goal.x - crosshair.x
        val dy = goal.y - crosshair.y
        val d = hypot(dx, dy)
        if (d < 1e-6) { setStick(0.0, 0.0); return }
        val push = min(1.0, sqrt(d / 0.25))
        setStick(dx / d * push, dy / d * push)
    }

    /**
     * A competent player: takes `reaction` seconds to spot each new target, steers to the nearest one,
     * fires once the crosshair is well inside it and taps no faster than every 0.15s. Returns the
     * seconds on the clock when the round ended.
     */
    private fun play(model: SharpshooterModel, reaction: Double = 0.3): Double {
        var wait = reaction + 0.1
        var cooldown = 0.0
        var steps = 0
        while (model.outcome == playing && steps < 120 * 30) {
            wait -= dt
            cooldown -= dt
            val target = model.targets.minByOrNull { it.position.distance(model.crosshair) }
            if (wait <= 0 && target != null) {
                // Leads a moving target by the crosshair's lag behind it.
                model.steer(target.position + target.velocity * (0.25 / SharpshooterPuzzle.AIM_SPEED))
                if (target.position.distance(model.crosshair) < model.puzzle.radius * 0.5 && cooldown <= 0) {
                    val before = model.hits
                    model.fire()
                    cooldown = 0.15
                    if (model.hits > before) wait = reaction
                }
            } else {
                model.setStick(0.0, 0.0)
            }
            model.step(dt)
            steps += 1
        }
        return model.clock
    }

    // Generator

    @Test fun generatorIsDeterministic() {
        assertEquals(puzzle(42, Tier.THREE), puzzle(42, Tier.THREE))
        assertNotEquals(puzzle(42, Tier.THREE), puzzle(43, Tier.THREE))
    }

    @Test fun tierTableMatchesSpec() {
        val rows = Tier.entries.map { SharpshooterGenerator.settings(it) }
        assertEquals(listOf(5, 6, 6, 6, 7, 7), rows.map { it.count })
        assertEquals(listOf(1, 2, 2, 3, 3, 3), rows.map { it.visible })
        assertEquals(listOf(0.09, 0.08, 0.074, 0.068, 0.062, 0.056), rows.map { it.radius })
        assertEquals(listOf(0.0, 0.0, 0.08, 0.12, 0.16, 0.2), rows.map { it.speed })
        assertEquals(listOf(3, 3, 2, 2, 2, 1), rows.map { it.spareShots })
        assertEquals(listOf(1.0, 0.6, 0.0, 0.0, 0.0, 0.0), rows.map { it.grace })
    }

    @Test fun roundFitsInsideTheReward() {
        val reward = MiniGameRegistry.info(MiniGameID.SHARPSHOOTER).reward
        for (tier in Tier.entries) {
            val s = SharpshooterGenerator.settings(tier)
            assertTrue(s.grace + s.timeLimit <= reward - 3 + 1e-9, "tier ${tier.rawValue}")
        }
    }

    @Test fun spotsStayInsideTheRange() {
        for (tier in Tier.entries) for (seed in 0L until 200) {
            val p = puzzle(seed, tier)
            for (target in p.targets) for (spot in target.spots) {
                assertTrue(spot.x - p.radius >= 0 && spot.x + p.radius <= 1)
                assertTrue(spot.y - p.radius >= 0 && spot.y + p.radius <= 1)
            }
            val bonus = assertNotNull(p.bonus)
            assertTrue(bonus.afterHits in 1 until p.count)
            assertNull(puzzle(seed, tier, bonuses = false).bonus)
        }
    }

    // Model

    @Test fun newTargetsAreClearOfEachOtherAndTheCrosshair() {
        for (tier in Tier.entries) for (seed in 0L until 200) {
            val model = SharpshooterModel(puzzle(seed, tier))
            assertEquals(min(model.puzzle.visible, model.puzzle.count), model.targets.size)
            for (t in model.targets) assertTrue(t.position.distance(model.crosshair) > model.puzzle.radius)
            val ts = model.targets
            for (i in ts.indices) for (j in i + 1 until ts.size) {
                assertTrue(ts[i].position.distance(ts[j].position) > 2 * model.puzzle.radius, "seed $seed tier $tier")
            }
        }
    }

    @Test fun aCompetentPlayerWinsEveryTierWithTimeToSpare() {
        for (tier in Tier.entries) {
            var worst = 0.0
            var total = 0.0
            for (seed in 0L until 300) {
                val model = SharpshooterModel(puzzle(seed, tier))
                val clock = play(model)
                assertEquals(won, model.outcome, "seed $seed tier ${tier.rawValue}")
                worst = maxOf(worst, clock)
                total += clock
            }
            val limit = SharpshooterGenerator.settings(tier).timeLimit
            println("tier ${tier.rawValue}: mean ${"%.2f".format(total / 300)}s worst ${"%.2f".format(worst)}s of $limit")
            assertTrue(worst <= limit - 2, "tier ${tier.rawValue} worst $worst")
        }
    }

    @Test fun movingTargetsStayInsideTheRange() {
        val model = SharpshooterModel(puzzle(5, Tier.SIX))
        repeat(120 * 6) {
            model.step(dt)
            for (t in model.targets) {
                assertTrue(t.position.x >= model.puzzle.radius - 1e-9 && t.position.x <= 1 - model.puzzle.radius + 1e-9)
                assertTrue(t.position.y >= model.puzzle.radius - 1e-9 && t.position.y <= 1 - model.puzzle.radius + 1e-9)
            }
        }
    }

    @Test fun stickMovesTheCrosshairFasterWhenPushedFurther() {
        val full = SharpshooterModel(single(Vec2(0.9, 0.9)))
        val half = SharpshooterModel(single(Vec2(0.9, 0.9)))
        full.setStick(1.0, 0.0)
        half.setStick(0.5, 0.0)
        repeat(12) { full.step(dt); half.step(dt) }
        val fullMove = full.crosshair.x - 0.5
        val halfMove = half.crosshair.x - 0.5
        assertEquals(SharpshooterPuzzle.AIM_SPEED * 0.1, fullMove, 1e-9)
        assertEquals(fullMove / 4, halfMove, 1e-9)
        assertEquals(0.5, full.crosshair.y, 1e-12)
    }

    @Test fun crosshairStaysOnTheRange() {
        val model = SharpshooterModel(single(Vec2(0.9, 0.9)))
        model.setStick(-1.0, -1.0)
        repeat(240) { model.step(dt) }
        val edge = SharpshooterPuzzle.CROSSHAIR_MARGIN
        assertEquals(Vec2(edge, edge), model.crosshair)
    }

    @Test fun hittingTheLastTargetWins() {
        val model = SharpshooterModel(single(Vec2(0.8, 0.5)))
        model.setStick(1.0, 0.0)
        while (model.crosshair.x < 0.8) model.step(dt)
        model.setStick(0.0, 0.0)
        model.fire()
        assertEquals(won, model.outcome)
        assertEquals(1, model.hits)
        assertEquals(1.0, model.quality)
    }

    @Test fun aMissCostsAShotAndRunningShortLoses() {
        val model = SharpshooterModel(single(Vec2(0.85, 0.5), count = 1, spare = 1))
        model.fire()
        assertEquals(playing, model.outcome)
        assertEquals(1, model.shotsLeft)
        assertEquals(SharpshooterModel.MarkKind.MISS, model.marks.last().kind)
        model.fire()
        assertEquals(lost, model.outcome)
        assertEquals(0.0, model.quality)
    }

    @Test fun theClockRunningOutLoses() {
        val model = SharpshooterModel(single(Vec2(0.85, 0.5), limit = 2.0))
        model.setStick(0.0, 0.0)
        repeat(239) { model.step(dt) }
        assertEquals(playing, model.outcome)
        model.step(dt)
        model.step(dt)
        assertEquals(lost, model.outcome)
    }

    @Test fun theClockWaitsForTheFirstMoveDuringTheGracePeriod() {
        val model = SharpshooterModel(puzzle(1, Tier.ONE))
        repeat(60) { model.step(dt) }
        assertEquals(0.0, model.clock)
        model.setStick(0.5, 0.0)
        repeat(60) { model.step(dt) }
        assertEquals(0.5, model.clock, 1e-9)

        val idle = SharpshooterModel(puzzle(1, Tier.ONE))
        repeat(240) { idle.step(dt) }
        assertEquals(2.0 - idle.puzzle.grace, idle.clock, 1e-6)
    }

    @Test fun theBonusTargetShowsAfterItsHitAndPaysWhenShot() {
        val base = puzzle(9, Tier.ONE)
        val bonus = assertNotNull(base.bonus)
        val model = SharpshooterModel(base)
        var steps = 0
        while (model.hits < bonus.afterHits && steps < 120 * 10) {
            val target = model.targets.first()
            model.steer(target.position)
            if (target.position.distance(model.crosshair) < 0.02) model.fire()
            model.step(dt)
            steps++
        }
        val at = assertNotNull(model.bonusPosition)
        while (at.distance(model.crosshair) > 0.01) { model.steer(at); model.step(dt) }
        model.fire()
        assertTrue(model.bonusEarned)
        assertNull(model.bonusPosition)
        assertEquals(bonus.afterHits, model.hits, "the bonus shot isn't a target hit")
    }

    @Test fun theBonusTargetLeavesOnItsOwn() {
        val model = SharpshooterModel(single(Vec2(0.8, 0.5), count = 2).copy(
            bonus = SharpshooterPuzzle.Bonus(1, listOf(Vec2(0.2, 0.2))),
        ))
        model.setStick(1.0, 0.0)
        while (model.crosshair.x < 0.8) model.step(dt)
        model.setStick(0.0, 0.0)
        model.fire()
        assertNotNull(model.bonusPosition)
        repeat((SharpshooterPuzzle.BONUS_DURATION * 120).toInt() + 2) { model.step(dt) }
        assertNull(model.bonusPosition)
        assertEquals(playing, model.outcome)
    }
}
