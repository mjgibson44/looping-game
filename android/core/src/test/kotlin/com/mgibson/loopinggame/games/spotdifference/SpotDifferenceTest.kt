package com.mgibson.loopinggame.games.spotdifference

import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class SpotDifferenceTest {
    private val difficulties = listOf(0.2, 0.36, 0.52, 0.68, 0.84, 1.0)

    private fun puzzles(difficulty: Double, count: Int = 150): List<SpotDifferencePuzzle> =
        (0 until count).map { seed -> SpotDifferenceGenerator.make(difficulty, SeededRNG(seed * 7919L + 13)) }

    @Test fun targetAppearsExactlyOnce() {
        for (difficulty in difficulties) {
            val params = SpotDifferenceGenerator.Parameters.of(difficulty)
            for (puzzle in puzzles(difficulty)) {
                assertTrue(puzzle.columns == params.columns && puzzle.rows == params.rows)
                assertEquals(params.columns * params.rows, puzzle.cells.size)
                assertEquals(1, puzzle.cells.count { it == puzzle.target })
                assertEquals(puzzle.target, puzzle.cells[puzzle.targetIndex])
            }
        }
    }

    @Test fun everyComboUsesDistinctPaletteColours() {
        for (difficulty in difficulties) {
            val params = SpotDifferenceGenerator.Parameters.of(difficulty)
            val expectedColours = params.colorCount
            for (puzzle in puzzles(difficulty)) {
                assertEquals(expectedColours, puzzle.colors.size)
                assertEquals(expectedColours, puzzle.colors.toSet().size)
                assertEquals(params.ringCount, puzzle.target.rings.size)
                for (cell in puzzle.cells) {
                    assertEquals(params.ringCount, cell.rings.size)
                    assertTrue(cell.hasDistinctColors)
                    assertTrue(cell.rings.all { it in puzzle.colors })
                }
            }
        }
    }

    @Test fun tierTableMatchesSpec() {
        val rows = Tier.entries.map { SpotDifferenceGenerator.Parameters.of(it.difficulty) }
        assertEquals(listOf(5, 6, 7, 8, 8, 8), rows.map { it.columns })
        assertEquals(listOf(5, 6, 7, 8, 8, 9), rows.map { it.rows })
        assertEquals(listOf(3, 4, 4, 4, 4, 4), rows.map { it.colorCount })
        assertEquals(listOf(3, 3, 3, 3, 4, 4), rows.map { it.ringCount })
        assertEquals(listOf(0.40, 0.50, 0.60, 0.65, 0.60, 0.60), rows.map { it.oneRingWeight })
        assertTrue(rows.all { it.colorCount <= SpotDifferenceGenerator.PALETTE_SIZE && it.ringCount <= it.colorCount })
        assertTrue(rows.all { it.columns <= SpotDifferenceGenerator.MAX_COLUMNS && it.rows <= SpotDifferenceGenerator.MAX_ROWS })
        // Fewer items at the start, never fewer as the tiers go up.
        val cells = rows.map { it.columns * it.rows }
        assertEquals(cells.sorted(), cells)
        assertEquals(25, cells.first())
        // (The palette lives in the UI; SpotDifferenceView checks it has PALETTE_SIZE colours.)
    }

    @Test fun harderPuzzlesHaveMoreOneRingDecoys() {
        fun oneRingShare(difficulty: Double): Double {
            var near = 0
            var total = 0
            for (puzzle in puzzles(difficulty, 200)) {
                for ((index, cell) in puzzle.cells.withIndex()) {
                    if (index == puzzle.targetIndex) continue
                    total += 1
                    if (cell.distance(puzzle.target) == 1) near += 1
                }
            }
            return near.toDouble() / total
        }
        assertTrue(oneRingShare(Tier.FOUR.difficulty) > oneRingShare(Tier.TWO.difficulty))
    }

    @Test fun decoysIncludeNearMisses() {
        for (puzzle in puzzles(0.35, 150)) {
            val decoys = puzzle.cells.filterIndexed { index, _ -> index != puzzle.targetIndex }
            assertTrue(decoys.any { it.distance(puzzle.target) == 1 || it.isPermutationOf(puzzle.target) })
        }
    }

    @Test fun generationIsDeterministic() {
        val first = SpotDifferenceGenerator.make(0.5, SeededRNG(42))
        val second = SpotDifferenceGenerator.make(0.5, SeededRNG(42))
        assertEquals(first.cells, second.cells)
        assertEquals(first.target, second.target)
    }

    @Test fun tappingTheMatchWins() {
        val model = SpotDifferenceModel(SpotDifferenceGenerator.make(0.35, SeededRNG(5)))
        model.tap(model.puzzle.targetIndex)
        assertEquals(SpotDifferenceModel.Outcome.WON, model.outcome)
    }

    @Test fun tappingADecoyLosesAndFurtherTapsAreIgnored() {
        val model = SpotDifferenceModel(SpotDifferenceGenerator.make(0.35, SeededRNG(6)))
        val wrong = if (model.puzzle.targetIndex == 0) 1 else 0
        model.tap(wrong)
        assertEquals(SpotDifferenceModel.Outcome.LOST, model.outcome)
        model.tap(model.puzzle.targetIndex)
        assertEquals(SpotDifferenceModel.Outcome.LOST, model.outcome)
        assertEquals(wrong, model.tappedIndex)
    }
}
