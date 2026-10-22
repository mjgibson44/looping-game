package com.mgibson.loopinggame.games.innerclock

import com.mgibson.loopinggame.core.MiniGameID
import com.mgibson.loopinggame.core.MiniGameRegistry
import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import com.mgibson.loopinggame.core.roundedAway
import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class InnerClockTest {
    private val dt = 1.0 / 120

    private fun puzzle(seed: Long, tier: Tier): InnerClockPuzzle =
        InnerClockGenerator.make(tier.difficulty, SeededRNG(seed))

    /** Starts the clock, then stops it after `seconds` (or never). */
    private fun play(puzzle: InnerClockPuzzle, stopAfter: Double?): InnerClockModel {
        val model = InnerClockModel(puzzle)
        model.step(0.4)
        model.tap()
        var steps = 0
        while (model.outcome == InnerClockModel.Outcome.PLAYING && steps < 120 * 20) {
            if (stopAfter != null && model.phase == InnerClockModel.Phase.COUNTING && model.elapsed >= stopAfter - dt / 2) model.tap()
            model.step(dt)
            steps++
        }
        return model
    }

    @Test fun targetsAreTenthsUpToFiveSeconds() {
        for (tier in Tier.entries) {
            val settings = InnerClockGenerator.settings(tier)
            for (seed in 0L until 300L) {
                val p = puzzle(seed, tier)
                assertTrue(p.target <= InnerClockGenerator.MAX_TARGET)
                assertTrue(p.target in settings.targets)
                assertTrue(abs(p.target * 10 - (p.target * 10).roundedAway()) < 1e-9)
                assertEquals(settings.tolerance, p.tolerance)
            }
        }
    }

    @Test fun toleranceStartsAt15PercentAndTightens() {
        val tolerances = Tier.entries.map { InnerClockGenerator.settings(it).tolerance }
        assertEquals(0.15, tolerances.first())
        assertTrue(tolerances.zipWithNext().all { (a, b) -> a > b })
    }

    @Test fun generatorIsDeterministicAndVaried() {
        assertEquals(puzzle(9, Tier.THREE), puzzle(9, Tier.THREE))
        assertTrue((0L until 200L).map { puzzle(it, Tier.FOUR).target }.toSet().size > 15)
    }

    @Test fun targetText() {
        assertEquals("3s", InnerClockPuzzle(3.0, 0.1).targetText)
        assertEquals("3.4s", InnerClockPuzzle(3.4, 0.1).targetText)
        val text = InnerClockPuzzle.format(3.625, 2)
        assertTrue(text == "3.62s" || text == "3.63s")
    }

    @Test fun stoppingInsideTheWindowWins() {
        val p = InnerClockPuzzle(4.0, 0.15)
        for (stop in listOf(4.0, 3.45, 4.55)) {
            assertEquals(InnerClockModel.Outcome.WON, play(p, stop).outcome, "stop $stop")
        }
        assertTrue(play(p, 4.0).isBullseye)
        // Within 2% of 4s is 3.92...4.08.
        assertTrue(play(p, 4.07).isBullseye)
        assertTrue(play(p, 3.93).isBullseye)
        assertFalse(play(p, 4.1).isBullseye)
        assertFalse(play(p, 3.9).isBullseye)
    }

    @Test fun stoppingOutsideTheWindowLoses() {
        val p = InnerClockPuzzle(4.0, 0.15)
        for (stop in listOf(3.3, 4.7)) {
            assertEquals(InnerClockModel.Outcome.LOST, play(p, stop).outcome, "stop $stop")
        }
    }

    @Test fun neverStoppingEndsJustPastTheWindow() {
        val p = InnerClockPuzzle(2.5, 0.15)
        val model = play(p, null)
        assertEquals(InnerClockModel.Outcome.LOST, model.outcome)
        assertTrue(model.stoppedAt!! > p.window.endInclusive)
        assertTrue(model.stoppedAt!! < p.window.endInclusive + 2 * dt)
    }

    @Test fun theClockWaitsForTheFirstTap() {
        val model = InnerClockModel(InnerClockPuzzle(3.0, 0.1))
        model.step(10.0)
        assertEquals(InnerClockModel.Phase.WAITING, model.phase)
        assertEquals(0.0, model.elapsed)
        assertEquals(InnerClockModel.Outcome.PLAYING, model.outcome)
    }

    /** The counting and the result take at most `reward - 3` seconds, at every tier. */
    @Test fun fitsInsideTheReward() {
        val reward = MiniGameRegistry.info(MiniGameID.INNER_CLOCK).reward
        for (tier in Tier.entries) {
            val settings = InnerClockGenerator.settings(tier)
            val longest = settings.targets.endInclusive * (1 + settings.tolerance) + InnerClockModel.REVEAL_DURATION
            assertTrue(longest <= reward - 3, "tier ${tier.rawValue}")
        }
    }

    @Test fun qualityFallsWithTheError() {
        val p = InnerClockPuzzle(4.0, 0.1)
        assertTrue(play(p, 4.0).quality > 0.95)
        val edge = play(p, 4.38).quality
        assertTrue(edge > 0 && edge < 0.2)
        assertEquals(0.0, play(p, 3.5).quality)
        assertEquals(0.0, play(p, null).quality)
    }
}
