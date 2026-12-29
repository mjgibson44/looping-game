package com.mgibson.loopinggame.games.keepcount

import com.mgibson.loopinggame.core.MiniGameID
import com.mgibson.loopinggame.core.MiniGameRegistry
import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import com.mgibson.loopinggame.games.keepcount.KeepCountModel.Outcome
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

private const val DT = 1.0 / 120

class KeepCountTest {
    private val info = MiniGameRegistry.info(MiniGameID.KEEP_COUNT)

    private fun puzzle(seed: Long, tier: Tier) = KeepCountGenerator.make(tier.difficulty, SeededRNG(seed))

    private fun fixed(beats: Int = 8, audible: Int = 3, targets: List<Int> = listOf(8)) =
        KeepCountPuzzle(beats, 0.5, audible, targets, 0.3, 0.5)

    /** Plays the round, tapping at each of `taps` (seconds into the round), and runs it to the end. */
    private fun play(puzzle: KeepCountPuzzle, taps: List<Double>): KeepCountModel {
        val model = KeepCountModel(puzzle)
        val pending = taps.toMutableList()
        var steps = 0
        while (model.outcome == Outcome.PLAYING && steps < 120 * 30) {
            if (pending.isNotEmpty() && model.time >= pending.first() - DT / 2) {
                model.tap()
                pending.removeAt(0)
            }
            model.step(DT)
            steps += 1
        }
        return model
    }

    @Test fun hidesTheRunClock() = assertTrue(info.hidesClock)

    @Test fun puzzlesFollowTheTierTable() {
        for (tier in Tier.entries) {
            val s = KeepCountGenerator.settings(tier)
            for (seed in 0L until 300) {
                val p = puzzle(seed, tier)
                assertTrue(p.beats in s.beats)
                assertTrue(p.interval in s.interval)
                assertEquals(s.taps, p.targets.size)
                assertTrue(p.targets.zipWithNext().all { (a, b) -> a < b })
                assertTrue(p.targets.all { it > p.audible && it <= p.beats })
                // The second bar's first two beats are always heard.
                assertTrue(p.audible >= 2 && p.audible in s.heard)
                if (p.targets.size > 1) assertTrue(p.targets.all { it in KeepCountGenerator.twoTapBeats })
                // Windows never reach a neighbouring beat's.
                assertTrue(p.tolerance < 0.5)
            }
        }
    }

    @Test fun tappingOnEachTargetWins() {
        for (tier in Tier.entries) for (seed in 0L until 50) {
            val p = puzzle(seed, tier)
            val model = play(p, p.targets.map { p.timeOfTarget(it) })
            assertEquals(Outcome.WON, model.outcome, "$tier seed $seed")
            assertTrue(model.isBullseye)
            assertTrue(model.quality > 0.9)
        }
    }

    @Test fun aBeatOffLoses() {
        val p = fixed()
        assertEquals(Outcome.LOST, play(p, listOf(p.timeOfTarget(7))).outcome)
        val late = play(p, listOf(p.timeOfTarget(8) + 0.5))
        assertEquals(Outcome.LOST, late.outcome)
        assertEquals(8, late.missedTarget)
        // No tap at all loses once the window has closed.
        val none = play(p, emptyList())
        assertEquals(Outcome.LOST, none.outcome)
        assertNull(none.missedTap)
    }

    @Test fun insideTheWindowWins() {
        val p = fixed()
        val early = play(p, listOf(p.timeOfTarget(8) - 0.14))
        assertEquals(Outcome.WON, early.outcome)
        assertFalse(early.isBullseye)
        assertTrue(early.quality > 0 && early.quality < 0.15)
        assertEquals(Outcome.WON, play(p, listOf(p.timeOfTarget(8) + 0.14)).outcome)
        assertEquals(Outcome.LOST, play(p, listOf(p.timeOfTarget(8) + 0.16)).outcome)
    }

    @Test fun tapsWhileListeningAreIgnored() {
        val p = fixed(beats = 4, audible = 1, targets = listOf(4))
        assertEquals(Outcome.WON, play(p, listOf(0.6, 1.0, p.timeOfTarget(4))).outcome)
    }

    @Test fun twoTargetsNeedBothTaps() {
        val p = fixed(audible = 1, targets = listOf(5, 8))
        assertEquals(Outcome.WON, play(p, listOf(p.timeOfTarget(5), p.timeOfTarget(8))).outcome)
        val onlyLast = play(p, listOf(p.timeOfTarget(8)))
        assertEquals(Outcome.LOST to 5, onlyLast.outcome to onlyLast.missedTarget)
        val onlyFirst = play(p, listOf(p.timeOfTarget(5)))
        assertEquals(Outcome.LOST to 8, onlyFirst.outcome to onlyFirst.missedTarget)
        assertEquals(0.25, onlyFirst.quality)
    }

    @Test fun heardBeatsStopAfterTheAudiblePart() {
        val model = KeepCountModel(fixed(beats = 6, audible = 2, targets = listOf(6)))
        assertEquals(0, model.heardBeats)
        repeat((0.55 * 120).toInt()) { model.step(DT) }
        assertEquals(1, model.heardBeats)
        repeat(5 * 120) { model.step(DT) }
        assertEquals(8, model.heardBeats)
    }

    @Test fun fitsInsideTheReward() {
        for (tier in Tier.entries) {
            // The longest round: lead-in, both bars up to the last window, then the result.
            val s = KeepCountGenerator.settings(tier)
            val slowest = s.interval.endInclusive
            val longest = s.leadIn + (s.beats.last * 2 - 1) * slowest + slowest * s.tolerance + KeepCountModel.REVEAL_DURATION
            assertTrue(longest <= info.reward - 3)
            for (seed in 0L until 200) {
                assertTrue(puzzle(seed, tier).lastMoment + KeepCountModel.REVEAL_DURATION <= info.reward - 3)
            }
        }
    }
}
