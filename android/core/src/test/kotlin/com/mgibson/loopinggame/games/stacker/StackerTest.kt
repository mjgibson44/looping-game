package com.mgibson.loopinggame.games.stacker

import com.mgibson.loopinggame.core.MiniGameID
import com.mgibson.loopinggame.core.MiniGameRegistry
import com.mgibson.loopinggame.core.MiniGameRules
import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import com.mgibson.loopinggame.core.roundToIntAway
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class StackerTest {
    private fun puzzle(difficulty: Double = 0.35, seed: Long = 1): StackerPuzzle =
        StackerGenerator.make(difficulty, SeededRNG(seed))

    /** Glides the block in small steps until it sits squarely on `left`, so a drop locks exactly there. */
    private fun move(model: StackerModel, left: Int) {
        var steps = 0
        while (steps < 5000 && abs(model.position - left) >= 0.06) {
            model.step(1.0 / 240)
            steps++
        }
        assertEquals(left, model.current.left)
    }

    @Test fun blockJumpsOneCellPerStepInterval() {
        val model = StackerModel(puzzle())
        val interval = model.puzzle.stepInterval(0)
        val start = model.current.left
        model.step(interval * 0.45)
        assertEquals(start, model.current.left) // no partial movement
        model.step(interval * 0.1)
        assertEquals(1, abs(model.current.left - start))
        model.step(interval * 0.9)
        assertEquals(1, abs(model.current.left - start))
    }

    @Test fun dropLocksExactlyTheDrawnCell() {
        val model = StackerModel(puzzle())
        val interval = model.puzzle.stepInterval(0)
        var fraction = 0.0
        while (fraction < 6.0) {
            val copy = model.copy()
            copy.step(interval * fraction)
            val drawn = copy.current.left
            copy.drop()
            assertEquals(drawn, copy.placed[0].left)
            fraction += 0.07
        }
    }

    @Test fun generatorInvariantsAcrossSeeds() {
        for (seed in 0 until 600) {
            val difficulty = (seed % 11) / 10.0
            val p = puzzle(difficulty, seed.toLong())
            assertEquals(StackerPuzzle.ROWS, p.startsFromLeft.size)
            for (row in 0 until StackerPuzzle.ROWS) {
                val interval = p.stepInterval(row)
                assertTrue(interval >= p.minStepInterval)
                assertTrue(interval <= 0.21)
                if (row > 0) assertTrue(interval <= p.stepInterval(row - 1))
            }
        }
    }

    @Test fun generatorIsDeterministic() {
        assertEquals(puzzle(seed = 42), puzzle(seed = 42))
    }

    @Test fun schedulePerTier() {
        val ones = List(10) { 1 }
        val expected = listOf(
            listOf(3, 3, 3, 2, 2, 2, 1, 1, 1, 1), listOf(3, 3, 2, 2, 2, 1, 1, 1, 1, 1), listOf(2, 2, 2, 1, 1, 1, 1, 1, 1, 1),
            ones, ones, ones,
        )
        assertEquals(expected, Tier.entries.map { puzzle(it.difficulty).widthSchedule })
    }

    @Test fun everyRowGetsFasterTierByTier() {
        val puzzles = Tier.entries.map { puzzle(it.difficulty) }
        for ((easier, harder) in puzzles.zipWithNext()) {
            for (row in 0 until StackerPuzzle.ROWS) {
                assertTrue(harder.stepInterval(row) < easier.stepInterval(row))
                assertTrue(harder.scheduledWidth(row) <= easier.scheduledWidth(row))
            }
        }
    }

    /**
     * A perfect stack at the best column, each row dropped the moment it lines up. That's the game's own
     * pace (the block has to travel there), so even the slowest seed must leave 3s of the reward.
     */
    @Test fun scriptedPerfectWinFitsInTheReward() {
        val reward = MiniGameRegistry.info(MiniGameID.STACKER).reward
        for (tier in Tier.entries) {
            val dt = 1.0 / 120
            var slowest = 0.0
            for (seed in 0L until 150L) {
                val p = puzzle(tier.difficulty, seed)
                var best = Double.POSITIVE_INFINITY
                for (left in 0..(StackerPuzzle.COLUMNS - 3)) {
                    val model = StackerModel(p)
                    var time = 0.0
                    var steps = 0
                    while (model.outcome == StackerModel.Outcome.PLAYING && steps < 20_000) {
                        if (model.current.left == left) {
                            model.drop()
                        } else {
                            model.step(dt)
                            time += dt
                        }
                        steps++
                    }
                    assertEquals(StackerModel.Outcome.WON, model.outcome)
                    assertEquals(StackerModel.PERFECT_BONUS, model.earnedBonus)
                    best = min(best, time)
                }
                slowest = max(slowest, best)
            }
            assertTrue(slowest <= reward - 3, "tier ${tier.rawValue} slowest perfect win $slowest")
        }
    }

    @Test fun anyTrimLosesTheBonusButCanStillWin() {
        val model = StackerModel(puzzle())
        move(model, 3)
        model.drop()
        move(model, 4)
        model.drop() // trims one cell
        assertFalse(model.isPerfect)
        repeat(StackerPuzzle.ROWS - 2) {
            move(model, 4)
            model.drop()
        }
        assertEquals(StackerModel.Outcome.WON, model.outcome)
        assertEquals(0.0, model.earnedBonus)
    }

    @Test fun blockBouncesBetweenEdges() {
        val model = StackerModel(puzzle())
        val seen = mutableSetOf<Int>()
        repeat(4000) {
            model.step(1.0 / 120)
            assertTrue(model.position >= 0)
            assertTrue(model.position <= (StackerPuzzle.COLUMNS - model.width).toDouble())
            seen += model.position.roundToIntAway()
        }
        assertEquals((0..(StackerPuzzle.COLUMNS - 3)).toSet(), seen)
    }

    @Test fun trimmingNarrowsTheNextRow() {
        val model = StackerModel(puzzle())
        move(model, 3)
        model.drop() // row 0: 3..5
        move(model, 4)
        val result = model.drop() // row 1: 4..6 → keeps 4..5
        assertEquals(StackerModel.DropResult(kept = 2, trimmed = 1), result)
        assertEquals(StackerModel.Segment(4, 2), model.placed[1])
        assertEquals(listOf(6), model.trimmed.map { it.column })
        assertEquals(2, model.current.width)
    }

    @Test fun missingEntirelyLoses() {
        val model = StackerModel(puzzle())
        move(model, 0)
        model.drop()
        move(model, 7)
        val result = model.drop()
        assertEquals(StackerModel.DropResult(kept = 0, trimmed = 3), result)
        assertEquals(StackerModel.Outcome.LOST, model.outcome)
        assertEquals(1, model.placed.size)
        assertNull(model.drop())
    }

    @Test fun hardcoreBlockRunsOffTheFarEdge() {
        val rules = MiniGameRules(bonuses = false, hardcore = true)
        for (tier in Tier.entries) {
            for (seed in 0L until 20L) {
                val model = StackerModel(puzzle(tier.difficulty, seed), rules)
                val interval = model.puzzle.stepInterval(0)
                val dt = 1.0 / 240
                var time = 0.0
                while (model.outcome == StackerModel.Outcome.PLAYING && time < 10) {
                    model.step(dt)
                    time += dt
                }
                assertEquals(StackerModel.Outcome.LOST, model.outcome)
                assertTrue(model.ranOff)
                assertTrue(abs(time - ((StackerPuzzle.COLUMNS - model.width) + 0.5) * interval) < 0.01)
            }
        }
    }

    @Test fun qualityIsTheAverageShareOfEachDropKept() {
        val model = StackerModel(puzzle())
        move(model, 3)
        model.drop() // 3..5
        move(model, 4)
        model.drop() // 4..6 keeps 2 of 3
        move(model, 5)
        model.drop() // 5..6 keeps 1 of 2
        repeat(StackerPuzzle.ROWS - 3) {
            move(model, 5)
            model.drop()
        }
        assertEquals(StackerModel.Outcome.WON, model.outcome)
        assertTrue(abs(model.quality - (8 + 2.0 / 3 + 0.5) / 10) < 1e-9)
    }
}
