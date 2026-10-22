package com.mgibson.loopinggame.games.deer

import com.mgibson.loopinggame.core.MiniGameID
import com.mgibson.loopinggame.core.MiniGameRegistry
import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class DeerTest {
    private val dt = 1.0 / 120

    private fun puzzle(seed: Long, tier: Tier): DeerPuzzle = DeerGenerator.make(tier.difficulty, SeededRNG(seed))

    /** Drives until the deer has been out for `reaction` seconds, then brakes. */
    private fun drive(puzzle: DeerPuzzle, brakeAfter: Double?): DeerModel {
        val model = DeerModel(puzzle)
        var steps = 0
        while (model.outcome == DeerModel.Outcome.PLAYING && steps < 120 * 20) {
            if (brakeAfter != null && model.brakedAt == null && model.time >= puzzle.deerAt + brakeAfter) model.brake()
            model.step(dt)
            steps++
        }
        return model
    }

    @Test fun windowRunsFrom350To230Milliseconds() {
        assertEquals(listOf(0.35, 0.325, 0.3, 0.275, 0.25, 0.23), Tier.entries.map { DeerGenerator.window(it) })
    }

    @Test fun generatorIsDeterministicAndVaried() {
        assertEquals(puzzle(3, Tier.TWO), puzzle(3, Tier.TWO))
        val delays = (0L until 100L).map { puzzle(it, Tier.ONE).deerAt }.toSet()
        assertTrue(delays.size > 90)
        val sides = (0L until 100L).map { puzzle(it, Tier.ONE).fromLeft }
        assertTrue(true in sides && false in sides)
        for (seed in 0L until 200L) assertTrue(puzzle(seed, Tier.SIX).deerAt in DeerGenerator.delay)
    }

    @Test fun brakingInTimeWins() {
        for (tier in Tier.entries) {
            for (seed in 0L until 20L) {
                val p = puzzle(seed, tier)
                // Even a brake a frame before the deer arrives stops short.
                for (reaction in listOf(0.15, p.window - 2 * dt)) {
                    val model = drive(p, reaction)
                    assertEquals(DeerModel.Outcome.WON, model.outcome, "seed $seed reaction $reaction")
                    assertFalse(model.hit)
                    assertTrue(model.deerZ > DeerTuning.HOOD_Z)
                }
            }
        }
    }

    @Test fun brakingLateOrNeverLoses() {
        for (tier in Tier.entries) {
            val p = puzzle(1, tier)
            for (reaction in listOf(null, p.window + 2 * dt)) {
                val model = drive(p, reaction)
                assertEquals(DeerModel.Outcome.LOST, model.outcome)
                assertTrue(model.hit)
                assertTrue(abs(model.time - (p.deerAt + p.window)) < 2 * dt)
            }
        }
    }

    @Test fun brakingBeforeTheDeerLoses() {
        val model = DeerModel(puzzle(2, Tier.ONE))
        model.step(0.5)
        model.brake()
        assertTrue(model.tooSoon)
        assertEquals(DeerModel.Outcome.LOST, model.outcome)
        assertFalse(model.hit)
    }

    /**
     * The deer runs in from the edge of the view rather than appearing on the road: its middle starts
     * just out of view with its head (about a metre ahead) in view, and it crosses the car's path as the
     * window ends.
     */
    @Test fun deerRunsInFromTheEdgeOfTheView() {
        for (fromLeft in listOf(true, false)) {
            val model = DeerModel(DeerPuzzle(deerAt = 1.0, window = 0.3, fromLeft = fromLeft))
            model.step(1.0)
            assertTrue(model.deerVisible)
            val offset = abs(model.deerX)
            assertTrue(offset / model.deerZ > DeerTuning.VIEW_HALF_WIDTH)
            assertTrue((offset - 1) / model.deerZ < DeerTuning.VIEW_HALF_WIDTH)
            // Towards the car, reaching its path as the window closes.
            var before = model.deerX
            repeat(35) {
                model.step(0.3 / 36)
                assertTrue(if (fromLeft) model.deerX > before else model.deerX < before)
                before = model.deerX
            }
            assertTrue(abs(model.deerX) < 0.3)
        }
    }

    /** A fixed-length game: the longest drive (latest deer, slowest exit) fits in `reward - 3`. */
    @Test fun fitsInsideTheReward() {
        val reward = MiniGameRegistry.info(MiniGameID.DEER).reward
        for (tier in Tier.entries) {
            for (fromLeft in listOf(true, false)) {
                val p = DeerPuzzle(DeerGenerator.delay.endInclusive, DeerGenerator.window(tier), fromLeft)
                val model = drive(p, p.window - 2 * dt)
                assertEquals(DeerModel.Outcome.WON, model.outcome)
                assertTrue(model.time <= reward - 3, "tier ${tier.rawValue}")
            }
        }
    }

    @Test fun qualityRewardsAQuickBrake() {
        val p = DeerPuzzle(deerAt = 1.0, window = 0.3, fromLeft = true)
        val quick = drive(p, 0.12)
        val late = drive(p, 0.28)
        assertEquals(1.0, quick.quality)
        assertTrue(late.quality > 0 && late.quality < 0.25)
    }
}
