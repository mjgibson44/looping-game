package com.mgibson.loopinggame.games.ledges

import com.mgibson.loopinggame.core.MiniGameID
import com.mgibson.loopinggame.core.MiniGameRegistry
import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotEquals
import kotlin.test.assertTrue

class LedgesTest {
    private fun puzzle(seed: Long, tier: Tier): LedgesPuzzle = LedgesGenerator.make(tier.difficulty, SeededRNG(seed))

    /** Steps the clock at 120 Hz until `time` or the round ends. */
    private fun advance(model: LedgesModel, time: Double) {
        var steps = 0
        while (model.time < time && model.outcome == LedgesModel.Outcome.PLAYING && steps < 5_000) {
            model.step(1.0 / 120)
            steps++
        }
    }

    /** Moves your column to `target`, one level per tap. */
    private fun moveTo(model: LedgesModel, target: Int) {
        repeat(10) {
            if (model.level != target) model.move(if (target > model.level) 1 else -1)
        }
    }

    // Generator

    @Test fun tierTableGetsHarder() {
        val rows = Tier.entries.map { LedgesGenerator.settings(it) }
        assertEquals(listOf(1.3, 1.0, 0.5, 0.5, 0.5, 0.5), rows.map { it.leadIn }, "longer to get oriented on tiers 1 and 2")
        for ((easier, harder) in rows.zipWithNext()) {
            assertTrue(harder.columnTime < easier.columnTime)
            assertTrue(harder.columns >= easier.columns)
            assertTrue(harder.levels >= easier.levels)
            assertTrue(harder.maxStep >= easier.maxStep)
        }
        assertTrue(rows.all { it.maxStep == 2 }, "a column is never more than 2 levels from the next")
    }

    @Test fun puzzlesAreWellFormed() {
        for (tier in Tier.entries) {
            val settings = LedgesGenerator.settings(tier)
            var changes = 0
            for (seed in 0L until 200L) {
                val p = puzzle(seed, tier)
                val free = LedgesTuning.FREE_EDGES
                assertTrue(p.heights.size == settings.columns + free && p.levels == settings.levels)
                assertTrue(p.heights.all { it in 0 until p.levels })
                assertTrue(p.heights.take(free + 1).all { it == p.heights[0] }, "a level lead-up")
                assertNotEquals(p.heights[free], p.heights[free + 1], "the first edge after the lead-up needs a move")
                for ((a, b) in p.heights.drop(free).zipWithNext()) {
                    assertTrue(abs(b - a) <= settings.maxStep)
                    if (a != b) changes += 1
                }
            }
            assertTrue(changes > 200 * (settings.columns - 1) * 7 / 10, "most edges need a move (tier $tier)")
        }
    }

    @Test fun roundFitsInsideTheReward() {
        val reward = MiniGameRegistry.info(MiniGameID.LEDGES).reward
        for (tier in Tier.entries) {
            val p = puzzle(1, tier)
            assertTrue(p.finishTime <= reward - 3 + 1e-9, "tier ${tier.rawValue}: ${p.finishTime}s")
        }
    }

    @Test fun generatorIsDeterministic() {
        assertEquals(puzzle(4, Tier.FOUR), puzzle(4, Tier.FOUR))
        val layouts = (0L until 50L).map { puzzle(it, Tier.FOUR).heights }.toSet()
        assertTrue(layouts.size > 45)
    }

    // Model

    @Test fun aPlayerWhoLinesUpEachEdgeWins() {
        for (tier in Tier.entries) {
            for (seed in 0L until 100L) {
                val model = LedgesModel(puzzle(seed, tier))
                while (model.outcome == LedgesModel.Outcome.PLAYING && model.column < model.lastColumn) {
                    // Line up the next column right after stepping across, then wait for the edge.
                    moveTo(model, model.puzzle.heights[model.column + 1])
                    advance(model, model.puzzle.edgeTime(model.column) + 0.001)
                }
                advance(model, model.puzzle.finishTime + 0.01)
                assertEquals(LedgesModel.Outcome.WON, model.outcome, "seed $seed")
                assertEquals(model.puzzle.heights.drop(1), model.leftHeights)
            }
        }
    }

    @Test fun standingStillCrashesAtTheFirstEdgeAfterTheLeadUp() {
        for (tier in Tier.entries) {
            val model = LedgesModel(puzzle(3, tier))
            advance(model, 10.0)
            assertEquals(LedgesModel.Outcome.LOST, model.outcome)
            assertEquals(LedgesTuning.FREE_EDGES, model.crashedEdge, "the lead-up needs nothing")
            assertTrue(model.time >= model.puzzle.edgeTime(LedgesTuning.FREE_EDGES))
        }
    }

    @Test fun movingIsClampedAndStopsWhenTheRoundEnds() {
        val p = LedgesPuzzle(listOf(1, 0, 2), 3, 0.5)
        val model = LedgesModel(p)
        assertTrue(model.move(-1) && model.level == 0)
        assertFalse(model.move(-1), "already at the bottom")
        advance(model, p.edgeTime(0) + 0.01)
        assertEquals(1, model.column)
        val up1 = model.move(1)
        val up2 = model.move(1)
        assertTrue(up1 && up2 && model.level == 2)
        assertFalse(model.move(1), "already at the top")
        advance(model, p.finishTime + 0.01)
        assertEquals(LedgesModel.Outcome.WON, model.outcome)
        assertFalse(model.move(-1), "no moves after the round")
    }

    @Test fun theWrongHeightCrashesAtTheEdge() {
        val p = LedgesPuzzle(listOf(1, 2, 2), 4, 0.5)
        val model = LedgesModel(p)
        model.move(1)
        model.move(1) // one too high
        advance(model, p.edgeTime(0) - 0.01)
        assertEquals(LedgesModel.Outcome.PLAYING, model.outcome, "fine until the edge arrives")
        advance(model, p.edgeTime(0) + 0.01)
        assertTrue(model.outcome == LedgesModel.Outcome.LOST && model.crashedEdge == 0)
    }

    @Test fun yourPlatformSlidesToItsNewLevel() {
        val p = LedgesPuzzle(listOf(1, 2), 4, 0.5)
        val model = LedgesModel(p)
        model.move(1)
        assertEquals(1.0, model.drawnHeight(0))
        model.step(LedgesTuning.MOVE_TIME / 2)
        assertTrue(abs(model.drawnHeight(0) - 1.5) < 1e-9)
        model.step(LedgesTuning.MOVE_TIME)
        assertEquals(2.0, model.drawnHeight(0))
        assertEquals(2.0, model.drawnHeight(1), "columns ahead are fixed")
    }
}
