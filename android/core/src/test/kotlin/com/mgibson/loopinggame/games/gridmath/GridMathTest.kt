package com.mgibson.loopinggame.games.gridmath

import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class GridMathTest {
    private val difficulties = Tier.entries.map { it.difficulty }

    /** Every non-empty subset's bit mask and sum. */
    private fun subsetSums(values: List<Int>): List<Pair<Int, Int>> =
        (1 until (1 shl values.size)).map { mask ->
            mask to values.indices.sumOf { if (mask and (1 shl it) != 0) values[it] else 0 }
        }

    @Test fun generatorInvariantsHoldOverManySeeds() {
        for (difficulty in difficulties) {
            val params = GridMathGenerator.parameters(difficulty)
            for (seed in 0L until 200L) {
                val puzzle = GridMathGenerator.generate(difficulty, SeededRNG(seed))
                assertEquals(params.gridSize, puzzle.size)
                assertEquals(params.gridSize * params.gridSize, puzzle.values.size)
                assertTrue(puzzle.target in params.targetRange)
                // Positives only: no cell is ever zero or negative.
                assertTrue(puzzle.values.all { it > 0 }, "seed $seed difficulty $difficulty")
                // Cells are in the tier's range, apart from the near misses just under the target.
                val nearMisses = puzzle.values.filter { it !in params.values }
                assertTrue(nearMisses.size <= params.nearMisses)
                assertTrue(nearMisses.all { it < puzzle.target && it > puzzle.target - params.values.first })
                assertTrue(puzzle.solution.size in params.solutionSizes)
                assertEquals(puzzle.target, puzzle.solution.sumOf { puzzle.values[it] })
                // No single tap wins.
                assertFalse(puzzle.target in puzzle.values)
                // At least one subset (the built one) works, and the model's check agrees.
                assertTrue(puzzle.canComplete(emptySet()))
                assertTrue(puzzle.canComplete(puzzle.solution))
                for (cell in puzzle.solution) assertTrue(puzzle.canComplete(setOf(cell)))
            }
        }
    }

    @Test fun nearMissesAreNeverPartOfAnAnswer() {
        var seen = 0
        for (seed in 0L until 100L) {
            val difficulty = Tier.SIX.difficulty
            val params = GridMathGenerator.parameters(difficulty)
            val puzzle = GridMathGenerator.generate(difficulty, SeededRNG(seed))
            for (cell in puzzle.values.indices) {
                if (puzzle.values[cell] in params.values) continue
                seen += 1
                assertFalse(puzzle.canComplete(setOf(cell)))
            }
        }
        assertTrue(seen >= 250) // three per round at tier 6
    }

    @Test fun generatorIsDeterministic() {
        assertEquals(GridMathGenerator.generate(0.35, SeededRNG(42)), GridMathGenerator.generate(0.35, SeededRNG(42)))
    }

    @Test fun tierTableMatchesSpec() {
        val tiers = Tier.entries.map { GridMathGenerator.parameters(it.difficulty) }
        assertEquals(listOf(3, 3, 3, 4, 4, 4), tiers.map { it.gridSize })
        assertEquals(listOf(1..9, 2..12, 3..15, 3..18, 4..22, 5..25), tiers.map { it.values })
        assertEquals(listOf(3..3, 3..3, 3..4, 3..4, 3..5, 4..5), tiers.map { it.solutionSizes })
        assertEquals(listOf(10..20, 15..28, 20..36, 24..44, 30..52, 36..60), tiers.map { it.targetRange })
        assertEquals(listOf(0, 1, 1, 2, 2, 3), tiers.map { it.nearMisses })
        for (params in tiers) {
            assertTrue(params.values.first > 0)
            // Constructible for the fallback.
            assertTrue(params.solutionSizes.any { k ->
                k * params.values.first <= params.targetRange.last && k * params.values.last >= params.targetRange.first
            })
        }
        // Steadily harder: bigger numbers and targets, never fewer near misses.
        for ((lower, upper) in tiers.zipWithNext()) {
            assertTrue(upper.values.last > lower.values.last)
            assertTrue(upper.targetRange.first > lower.targetRange.first)
            assertTrue(upper.nearMisses >= lower.nearMisses)
        }
    }

    @Test fun selectingTheSolutionWins() {
        for (difficulty in difficulties) {
            val puzzle = GridMathGenerator.generate(difficulty, SeededRNG(7))
            val model = GridMathModel(puzzle)
            // Every prefix of an answer is still completable, so it never loses on the way.
            for (cell in puzzle.solution.sorted()) {
                assertEquals(GridMathModel.Outcome.PLAYING, model.outcome)
                model.toggle(cell)
            }
            assertEquals(GridMathModel.Outcome.WON, model.outcome)
        }
    }

    @Test fun anyMatchingSubsetWins() {
        val puzzle = GridMathPuzzle(values = listOf(3, 4, 2, 5, 1, 6, 9, 2, 8), target = 7, solution = setOf(0, 1))
        val model = GridMathModel(puzzle)
        model.toggle(3) // 5
        model.toggle(7) // +2 = 7, a different subset from the generator's
        assertEquals(GridMathModel.Outcome.WON, model.outcome)
    }

    @Test fun togglingDeselects() {
        val puzzle = GridMathPuzzle(values = listOf(3, 4, 2, 5, 1, 6, 9, 2, 8), target = 12, solution = setOf(6, 0))
        val model = GridMathModel(puzzle)
        model.toggle(8) // 8
        model.toggle(4) // 9: still fine, 9 + 3 = 12
        assertEquals(GridMathModel.Outcome.PLAYING, model.outcome)
        model.toggle(4) // back to 8
        assertEquals(setOf(8), model.selected)
        model.toggle(1) // 8 + 4 = 12
        assertEquals(GridMathModel.Outcome.WON, model.outcome)
        // Input after the win is ignored.
        model.toggle(0)
        assertEquals(setOf(8, 1), model.selected)
    }

    /** 9 needs 1 more and there's no 1; 6 needs 4, which 4 makes. */
    private val tight = GridMathPuzzle(values = listOf(9, 6, 4, 2, 3, 7, 8, 5, 11), target = 10, solution = setOf(1, 2))

    @Test fun aSelectionThatStillFitsAnAnswerKeepsPlaying() {
        val model = GridMathModel(tight)
        model.toggle(1) // 6: 6 + 4 = 10
        assertEquals(GridMathModel.Outcome.PLAYING, model.outcome)
        assertTrue(tight.canComplete(setOf(1)))
        model.toggle(2) // 6 + 4
        assertEquals(GridMathModel.Outcome.WON, model.outcome)
    }

    @Test fun aTapThatCantBePartOfAnyAnswerLosesAtOnce() {
        val model = GridMathModel(tight)
        model.toggle(0) // 9: nothing left adds exactly 1
        assertFalse(tight.canComplete(setOf(0)))
        assertEquals(GridMathModel.Outcome.LOST, model.outcome)
        assertEquals(0, model.wrongCell)
        // Locked after the loss.
        model.toggle(1)
        assertEquals(setOf(0), model.selected)
        assertEquals(GridMathModel.Outcome.LOST, model.outcome)
    }

    @Test fun goingPastTheTargetLosesAtOnce() {
        val model = GridMathModel(tight)
        model.toggle(4) // 3: 3 + 7 = 10
        assertEquals(GridMathModel.Outcome.PLAYING, model.outcome)
        model.toggle(6) // 3 + 8 = 11: past the target, and nothing comes back down
        assertEquals(GridMathModel.Outcome.LOST, model.outcome)
        assertEquals(6, model.wrongCell)
        assertFalse(tight.canComplete(setOf(8))) // 11 alone is already too much
    }

    @Test fun canCompleteMatchesBruteForce() {
        for (difficulty in difficulties.take(3)) {
            for (seed in 0L until 30L) {
                val puzzle = GridMathGenerator.generate(difficulty, SeededRNG(seed))
                val answers = subsetSums(puzzle.values).filter { it.second == puzzle.target }.map { it.first }
                assertTrue(answers.isNotEmpty())
                for (mask in 1 until (1 shl puzzle.cellCount)) {
                    if (Integer.bitCount(mask) > 3) continue
                    val selection = (0 until puzzle.cellCount).filter { mask and (1 shl it) != 0 }.toSet()
                    val expected = answers.any { it and mask == mask }
                    assertEquals(expected, puzzle.canComplete(selection))
                }
            }
        }
    }

    @Test fun emptySelectionNeverWins() {
        val puzzle = GridMathPuzzle(values = listOf(3, 1, 1, 1, 1, 1, 1, 1, 1), target = 4, solution = setOf(0, 1))
        val model = GridMathModel(puzzle)
        model.toggle(0)
        model.toggle(0)
        assertEquals(GridMathModel.Outcome.PLAYING, model.outcome)
        assertTrue(model.selected.isEmpty())
    }
}
