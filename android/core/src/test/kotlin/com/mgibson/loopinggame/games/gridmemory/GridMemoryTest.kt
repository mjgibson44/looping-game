package com.mgibson.loopinggame.games.gridmemory

import com.mgibson.loopinggame.core.MiniGameID
import com.mgibson.loopinggame.core.MiniGameRegistry
import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import com.mgibson.loopinggame.games.gridmemory.GridMemoryModel.Outcome
import com.mgibson.loopinggame.games.gridmemory.GridMemoryModel.Phase
import com.mgibson.loopinggame.games.gridmemory.GridMemoryModel.TapResult
import com.mgibson.loopinggame.games.gridmemory.GridMemoryModel.TileState
import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class GridMemoryTest {
    private val difficulties = listOf(0.2, 0.36, 0.52, 0.68, 0.84, 1.0)

    private fun puzzle(seed: Long, difficulty: Double): GridMemoryPuzzle =
        GridMemoryGenerator.make(difficulty, SeededRNG(seed))

    private fun recalling(seed: Long = 3, difficulty: Double = 0.35): GridMemoryModel {
        val model = GridMemoryModel(puzzle(seed, difficulty))
        while (model.phase == Phase.STUDYING) model.step(1.0 / 120)
        return model
    }

    /** A tile that was never lit. */
    private fun unlitTile(model: GridMemoryModel): Int =
        (0 until model.puzzle.cellCount).first { it !in model.puzzle.lit }

    // Generator

    @Test fun generatorIsDeterministic() {
        assertEquals(puzzle(7, 1.0), puzzle(7, 1.0))
        assertEquals(puzzle(7, 0.35), puzzle(7, 0.35))
        val others = (8L until 20L).map { puzzle(it, 1.0) }
        assertTrue(others.any { it != puzzle(7, 1.0) })
    }

    @Test fun tierTableMatchesSpec() {
        val rows = Tier.entries.map { GridMemoryGenerator.settings(it) }
        assertEquals(listOf(5, 5, 5, 5, 6, 6), rows.map { it.size })
        assertEquals(listOf(7, 8, 7, 8, 9, 10), rows.map { it.litCount })
        assertEquals(listOf(0, 0, 3, 4, 4, 5), rows.map { it.decoyCount })
        assertEquals(listOf(3, 3, 3, 3, 3, 3), rows.map { it.maxPerLine })
        assertEquals(listOf(1.5, 1.6, 1.8, 1.9, 2.0, 2.0), rows.map { it.studyDuration })
        for (row in rows) {
            assertTrue(row.size <= GridMemoryGenerator.MAX_SIZE)
            assertTrue(row.maxPerLine < row.size, "a full row or column is never possible")
            assertTrue(row.litCount <= row.maxPerLine * row.size, "the line limit leaves room for every tile")
            assertTrue(row.litCount + row.decoyCount < row.size * row.size)
        }
        for ((lower, upper) in rows.zipWithNext()) {
            assertTrue(upper.litCount + upper.decoyCount >= lower.litCount + lower.decoyCount)
            assertTrue(upper.size >= lower.size)
        }
    }

    @Test fun aWinFitsInsideTheReward() {
        // The study time, then a steady 0.45s per lit tile, must beat the reward at every tier.
        val reward = MiniGameRegistry.info(MiniGameID.GRID_MEMORY).reward
        for (tier in Tier.entries) {
            val row = GridMemoryGenerator.settings(tier)
            assertTrue(row.studyDuration + row.litCount * 0.45 < reward - 2, "tier ${tier.rawValue}")
        }
    }

    @Test fun generatorInvariants() {
        for (difficulty in difficulties) {
            val settings = GridMemoryGenerator.settings(difficulty)
            for (seed in 0L until 200L) {
                val p = puzzle(seed, difficulty)
                assertEquals(settings.size, p.size)
                assertEquals(settings.decoyCount, p.decoys.size)
                assertEquals(p.decoys.size, p.decoys.toSet().size, "decoys are unique")
                assertEquals(p.decoys.sorted(), p.decoys)
                assertTrue(p.decoys.none { it in p.lit }, "a decoy is never lit")
                assertTrue(p.decoys.all { it in 0 until p.cellCount })
                assertEquals(settings.studyDuration, p.studyDuration)
                assertEquals(settings.litCount, p.lit.size)
                assertEquals(p.lit.size, p.lit.toSet().size, "lit tiles are unique")
                assertEquals(p.lit.sorted(), p.lit)
                assertTrue(p.lit.all { it in 0 until p.cellCount }, "lit tiles are inside the grid")
                for (line in 0 until p.size) {
                    assertTrue(p.lit.count { p.row(it) == line } <= settings.maxPerLine)
                    assertTrue(p.lit.count { p.column(it) == line } <= settings.maxPerLine)
                }
            }
        }
    }

    @Test fun layoutsVaryAcrossSeeds() {
        val layouts = (0L until 200L).map { puzzle(it, 0.35).lit }.toSet()
        assertTrue(layouts.size > 120)
        // Every tile gets lit by some seed.
        assertEquals(25, layouts.flatten().toSet().size)
    }

    // Model

    @Test fun patternIsHiddenUntilTheClockStarts() {
        val model = GridMemoryModel(puzzle(1, 0.35))
        val lit = model.puzzle.lit[0]
        assertFalse(model.isPatternVisible)
        assertEquals(TileState.HIDDEN, model.state(lit))
        model.step(1.0 / 120)
        assertTrue(model.isPatternVisible)
        assertEquals(TileState.LIT, model.state(lit))
        assertEquals(TileState.HIDDEN, model.state(unlitTile(model)))
    }

    @Test fun studyPhaseLastsTheStudyDuration() {
        val model = GridMemoryModel(puzzle(1, 0.35))
        assertEquals(1.0, model.studyRemainingFraction)
        model.step(model.puzzle.studyDuration / 2)
        assertEquals(Phase.STUDYING, model.phase)
        assertTrue(abs(model.studyRemainingFraction - 0.5) < 0.01)
        while (model.phase == Phase.STUDYING) model.step(1.0 / 120)
        assertEquals(Phase.RECALL, model.phase)
        assertTrue(abs(model.elapsed - model.puzzle.studyDuration) < 0.02)
        assertEquals(0.0, model.studyRemainingFraction)
        assertFalse(model.isPatternVisible)
        assertTrue(model.puzzle.lit.all { model.state(it) == TileState.HIDDEN })
        // Further steps do nothing.
        model.step(5.0)
        assertEquals(Phase.RECALL, model.phase)
        assertEquals(Outcome.PLAYING, model.outcome)
    }

    @Test fun startingEarlyEndsTheStudyPhase() {
        val model = GridMemoryModel(puzzle(3, 0.35))
        // Not before the tiles have been shown (the run's Ready beat).
        model.startEarly()
        assertEquals(Phase.STUDYING, model.phase)
        model.step(0.3)
        model.startEarly()
        assertEquals(Phase.RECALL, model.phase)
        assertFalse(model.isPatternVisible)
        assertTrue(model.puzzle.lit.all { model.state(it) == TileState.HIDDEN })
        assertEquals(TapResult.FOUND, model.tap(model.puzzle.lit[0]))
        // The study clock no longer matters.
        model.step(model.puzzle.studyDuration)
        assertEquals(Phase.RECALL, model.phase)
    }

    @Test fun tapsAreIgnoredWhileStudying() {
        val model = GridMemoryModel(puzzle(2, 0.35))
        assertEquals(TapResult.IGNORED, model.tap(model.puzzle.lit[0]))
        model.step(0.1)
        assertEquals(TapResult.IGNORED, model.tap(model.puzzle.lit[0]))
        assertEquals(TapResult.IGNORED, model.tap(unlitTile(model)))
        assertTrue(model.found.isEmpty())
        assertEquals(Outcome.PLAYING, model.outcome)
    }

    @Test fun tappingEveryLitTileWinsInAnyOrder() {
        for (difficulty in difficulties) {
            for (seed in 0L until 20L) {
                val base = recalling(seed, difficulty)
                val lit = base.puzzle.lit
                val orders = listOf(lit, lit.reversed(), lit.sortedBy { (it * 7) % 11 })
                for (order in orders) {
                    val model = base.copy()
                    for ((count, index) in order.withIndex()) {
                        assertEquals(Outcome.PLAYING, model.outcome)
                        assertEquals(TapResult.FOUND, model.tap(index))
                        assertEquals(count + 1, model.found.size)
                        assertEquals(TileState.FOUND, model.state(index))
                    }
                    assertEquals(Outcome.WON, model.outcome)
                    assertEquals(0, model.remainingCount)
                }
            }
        }
    }

    @Test fun aWrongTapLosesAndRevealsTheMissedTiles() {
        val model = recalling()
        val first = model.puzzle.lit[0]
        model.tap(first)
        val wrong = unlitTile(model)
        assertEquals(TapResult.WRONG, model.tap(wrong))
        assertEquals(Outcome.LOST, model.outcome)
        assertEquals(wrong, model.wrongTile)
        assertEquals(TileState.WRONG, model.state(wrong))
        assertEquals(TileState.FOUND, model.state(first))
        for (index in model.puzzle.lit.drop(1)) assertEquals(TileState.MISSED, model.state(index))
        // The round is over: nothing else counts.
        assertEquals(TapResult.IGNORED, model.tap(model.puzzle.lit[1]))
        assertEquals(setOf(first), model.found)
        assertEquals(Outcome.LOST, model.outcome)
    }

    @Test fun tappingAFoundTileAgainIsHarmless() {
        val model = recalling()
        val lit = model.puzzle.lit
        assertEquals(TapResult.FOUND, model.tap(lit[0]))
        assertEquals(TapResult.REPEATED, model.tap(lit[0]))
        assertEquals(TapResult.REPEATED, model.tap(lit[0]))
        assertEquals(1, model.found.size)
        assertEquals(Outcome.PLAYING, model.outcome)
        for (index in lit.drop(1)) model.tap(index)
        assertEquals(Outcome.WON, model.outcome)
        assertEquals(TapResult.IGNORED, model.tap(lit[0]))
        assertEquals(Outcome.WON, model.outcome)
    }

    @Test fun decoysShowWhileStudyingAndLoseWhenTapped() {
        val model = GridMemoryModel(puzzle(4, 1.0))
        assertTrue(model.hasDecoys)
        val decoy = model.puzzle.decoys[0]
        assertEquals(TileState.HIDDEN, model.state(decoy)) // nothing shows before the clock starts
        model.step(1.0 / 120)
        assertEquals(TileState.DECOY, model.state(decoy))
        assertEquals(TileState.LIT, model.state(model.puzzle.lit[0]))
        while (model.phase == Phase.STUDYING) model.step(1.0 / 120)
        assertEquals(TileState.HIDDEN, model.state(decoy))
        model.tap(model.puzzle.lit[0])
        assertEquals(TapResult.WRONG, model.tap(decoy))
        assertEquals(Outcome.LOST, model.outcome)
        assertEquals(TileState.WRONG, model.state(decoy))
    }

    @Test fun roundsWithDecoysStillWinOnTheLitTilesAlone() {
        val model = recalling(9, 1.0)
        for (index in model.puzzle.lit) assertEquals(TapResult.FOUND, model.tap(index))
        assertEquals(Outcome.WON, model.outcome)
        assertFalse(recalling(9, Tier.TWO.difficulty).hasDecoys)
    }

    @Test fun tapsOffTheGridAreIgnored() {
        val model = recalling()
        assertEquals(TapResult.IGNORED, model.tap(-1))
        assertEquals(TapResult.IGNORED, model.tap(model.puzzle.cellCount))
        assertEquals(Outcome.PLAYING, model.outcome)
    }
}
