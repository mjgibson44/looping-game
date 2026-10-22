package com.mgibson.loopinggame.games.sandwich

import com.mgibson.loopinggame.core.MiniGameID
import com.mgibson.loopinggame.core.MiniGameRegistry
import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotEquals
import kotlin.test.assertTrue

class SandwichTest {
    private val difficulties = listOf(0.2, 0.36, 0.52, 0.68, 0.84, 1.0)

    private fun puzzle(seed: Long, difficulty: Double) = SandwichGenerator.make(difficulty, SeededRNG(seed))

    private fun building(seed: Long = 3, difficulty: Double = 0.35): SandwichModel {
        val model = SandwichModel(puzzle(seed, difficulty))
        while (model.phase == SandwichModel.Phase.STUDYING) model.step(1.0 / 120)
        return model
    }

    // Generator

    @Test fun generatorIsDeterministic() {
        assertEquals(puzzle(7, 1.0), puzzle(7, 1.0))
        assertNotEquals(puzzle(7, 1.0), puzzle(8, 1.0))
    }

    @Test fun tierTableMatchesSpec() {
        val rows = Tier.entries.map { SandwichGenerator.settings(it) }
        assertEquals(listOf(4, 5, 5, 6, 6, 6), rows.map { it.layers })
        assertEquals(listOf(6, 6, 9, 9, 9, 9), rows.map { it.gridSize })
        assertEquals(listOf(false, false, true, true, true, true), rows.map { it.repeats })
        assertEquals(listOf(4.5, 4.5, 5.0, 5.5, 5.0, 4.5), rows.map { it.studyDuration })
        assertEquals(Tier.entries, difficulties.map { Tier.of(it) })
    }

    /** Each tier asks for more: more fillings, a bigger grid, repeats, or less time to study. */
    @Test fun tiersGetHarder() {
        val rows = Tier.entries.map { SandwichGenerator.settings(it) }
        for ((easier, harder) in rows.zipWithNext()) {
            assertTrue(harder.layers >= easier.layers)
            assertTrue(harder.gridSize >= easier.gridSize)
            assertTrue(
                harder.layers > easier.layers || harder.gridSize > easier.gridSize ||
                    (harder.repeats && !easier.repeats) || harder.studyDuration < easier.studyDuration,
            )
        }
    }

    /**
     * The study phase runs on the game's clock (it can be cut short), so it must leave 3s of the reward;
     * with a brisk 0.6s per tap the whole win still comes in under the reward.
     */
    @Test fun winFitsInTheReward() {
        val reward = MiniGameRegistry.info(MiniGameID.SANDWICH).reward
        for (tier in Tier.entries) {
            val settings = SandwichGenerator.settings(tier)
            assertTrue(settings.studyDuration <= reward - 3)
            assertTrue(settings.studyDuration + settings.layers * 0.6 <= reward - 1)
        }
    }

    @Test fun generatorInvariants() {
        for (difficulty in difficulties) {
            val settings = SandwichGenerator.settings(difficulty)
            for (seed in 0L until 500) {
                val p = puzzle(seed, difficulty)
                assertEquals(settings.layers, p.layers.size)
                assertEquals(settings.gridSize, p.grid.size)
                assertEquals(0, p.grid.size % SandwichPuzzle.COLUMNS)
                assertEquals(p.grid.size, p.grid.toSet().size, "each ingredient appears once in the grid")
                assertTrue(p.layers.all { it in p.grid }, "every filling can be tapped")
                for (i in 1 until p.layers.size) {
                    assertNotEquals(p.layers[i - 1], p.layers[i], "never the same filling twice in a row")
                }
                if (!settings.repeats) assertEquals(p.layers.size, p.layers.toSet().size)
            }
        }
    }

    @Test fun gridSizesFitTheIngredientList() {
        for (tier in Tier.entries) assertTrue(SandwichGenerator.settings(tier).gridSize <= SandwichIngredient.entries.size)
    }

    // Model

    @Test fun studyPhaseEndsOnItsOwnOrEarly() {
        val model = SandwichModel(puzzle(1, 0.35))
        model.tap(model.puzzle.layers[0])
        assertTrue(model.built.isEmpty(), "taps are ignored while studying")
        model.step(model.puzzle.studyDuration / 2)
        assertEquals(SandwichModel.Phase.STUDYING, model.phase)
        assertTrue(abs(model.studyRemainingFraction - 0.5) < 0.01)
        model.startEarly()
        assertEquals(SandwichModel.Phase.BUILDING, model.phase)
        assertEquals(SandwichModel.Phase.BUILDING, building().phase)
    }

    @Test fun buildingInOrderWins() {
        for (difficulty in difficulties) {
            val model = building(difficulty = difficulty)
            for (layer in model.puzzle.layers) {
                assertEquals(SandwichModel.Outcome.PLAYING, model.outcome)
                model.tap(layer)
            }
            assertEquals(SandwichModel.Outcome.WON, model.outcome)
            assertEquals(model.puzzle.layers, model.built)
        }
    }

    @Test fun wrongIngredientLoses() {
        val model = building()
        model.tap(model.puzzle.layers[0])
        val wrong = model.puzzle.grid.first { it != model.puzzle.layers[1] }
        model.tap(wrong)
        assertEquals(SandwichModel.Outcome.LOST, model.outcome)
        assertEquals(wrong, model.wrong)
        model.tap(model.puzzle.layers[1])
        assertEquals(1, model.built.size)
    }
}
