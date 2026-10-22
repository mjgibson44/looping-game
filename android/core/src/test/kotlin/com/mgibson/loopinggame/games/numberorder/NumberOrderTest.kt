package com.mgibson.loopinggame.games.numberorder

import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import kotlin.math.abs
import kotlin.math.max
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotEquals
import kotlin.test.assertTrue

class NumberOrderTest {
    private val difficulties = listOf(0.2, 0.36, 0.52, 0.68, 0.84, 1.0) // one per tier

    private fun puzzle(seed: Long, difficulty: Double): NumberOrderPuzzle =
        NumberOrderGenerator.make(difficulty, SeededRNG(seed))

    // Values

    @Test fun valuesFormatAndCompareExactly() {
        assertEquals("−7", NumberOrderValue.integer(-7).text)
        assertEquals("12", NumberOrderValue.integer(12).text)
        assertEquals("0.5", NumberOrderValue.tenths(5).text)
        assertEquals("−2.3", NumberOrderValue.tenths(-23).text)
        val half = NumberOrderValue.fraction(-4, 8)
        assertTrue(half.numerator == -1 && half.denominator == 2)
        assertEquals("−1/2", half.text)
        assertEquals(0.75, NumberOrderValue.fraction(3, 4).value)
    }

    // Generator

    @Test fun generatorIsDeterministic() {
        assertEquals(puzzle(9, 0.75), puzzle(9, 0.75))
        assertNotEquals(puzzle(9, 0.75), puzzle(10, 0.75))
    }

    @Test fun tierTableMatchesSpec() {
        val rows = Tier.entries.map { NumberOrderGenerator.settings(it) }
        assertEquals(listOf(5, 6, 6, 7, 7, 8), rows.map { it.count })
        assertEquals(listOf(0, 2, 2, 2, 3, 3), rows.map { it.minNegatives })
        assertEquals(listOf(0, 0, 2, 2, 3, 3), rows.map { it.fractions })
        assertEquals(listOf(0, 0, 0, 2, 2, 3), rows.map { it.decimals })
        assertEquals(listOf(0.1, 0.13, 0.15, 0.18, 0.2, 0.22), rows.map { it.speed })
        assertEquals(rows.map { it.minGap }.sortedDescending(), rows.map { it.minGap }, "values get closer together")
    }

    @Test fun generatorInvariants() {
        for (difficulty in difficulties) {
            val settings = NumberOrderGenerator.settings(difficulty)
            var sawAscending = false
            var sawDescending = false
            for (seed in 0L until 500L) {
                val p = puzzle(seed, difficulty)
                assertEquals(settings.count, p.count)
                val values = p.items.map { it.value }
                assertTrue(values.count { it.isNegative } >= settings.minNegatives, "seed $seed")
                assertEquals(settings.fractions, values.count { it.style == NumberOrderValue.Style.FRACTION })
                assertEquals(settings.decimals, values.count { it.style == NumberOrderValue.Style.DECIMAL })
                // No near-ties.
                for (i in values.indices) for (j in i + 1 until values.size) {
                    assertTrue(abs(values[i].value - values[j].value) >= settings.minGap - 1e-9, "seed $seed")
                }
                for (value in values.filter { it.style == NumberOrderValue.Style.FRACTION }) {
                    assertTrue(value.denominator > 1, "fractions are never whole numbers")
                    assertTrue(abs(value.value) < 2)
                }
                for (value in values.filter { it.style == NumberOrderValue.Style.INTEGER }) {
                    assertTrue(value.numerator in settings.integers)
                }
                // Shapes start inside the field.
                val r = NumberOrderPuzzle.RADIUS
                for (item in p.items) {
                    assertTrue(item.x >= r - 1e-9 && item.x <= NumberOrderPuzzle.WIDTH - r + 1e-9)
                    assertTrue(item.y >= r - 1e-9 && item.y <= NumberOrderPuzzle.HEIGHT - r + 1e-9)
                }
                // The order really is sorted in the asked direction.
                val ordered = p.order.map { p.items[it].value.value }
                assertEquals(if (p.ascending) ordered.sorted() else ordered.sortedDescending(), ordered)
                if (p.ascending) sawAscending = true else sawDescending = true
            }
            assertTrue(sawAscending && sawDescending)
        }
    }

    @Test fun higherTiersUseFractionsAndDecimals() {
        val top = puzzle(1, Tier.SIX.difficulty)
        assertTrue(top.items.any { it.value.style == NumberOrderValue.Style.FRACTION })
        assertTrue(top.items.any { it.value.style == NumberOrderValue.Style.DECIMAL })
        val bottom = puzzle(1, Tier.ONE.difficulty)
        assertTrue(bottom.items.all { it.value.style == NumberOrderValue.Style.INTEGER && !it.value.isNegative })
    }

    // Model

    @Test fun tappingInOrderWins() {
        for (difficulty in difficulties) {
            val model = NumberOrderModel(puzzle(4, difficulty))
            repeat(120) { model.step(1.0 / 120) }
            for (id in model.order) {
                assertEquals(NumberOrderModel.Outcome.PLAYING, model.outcome)
                // Tap where the shape is right now, like a player would.
                val item = model.items[id]
                model.tap(item.x, item.y)
                model.step(1.0 / 120)
            }
            assertEquals(NumberOrderModel.Outcome.WON, model.outcome)
            assertEquals(model.order, model.tapped)
        }
    }

    @Test fun wrongTapLoses() {
        val model = NumberOrderModel(puzzle(4, 0.35))
        model.tapItem(model.order[1])
        assertEquals(NumberOrderModel.Outcome.LOST, model.outcome)
        assertEquals(model.order[1], model.wrongItem)
        model.tapItem(model.order[0])
        assertTrue(model.tapped.isEmpty())
    }

    @Test fun tappingEmptySpaceIsIgnored() {
        val item = NumberOrderPuzzle.Item(NumberOrderValue.integer(1), 0.2, 0.2, 0.0, 0.0, 0, 0)
        val model = NumberOrderModel(NumberOrderPuzzle(listOf(item), true))
        model.tap(0.8, 1.0)
        assertEquals(NumberOrderModel.Outcome.PLAYING, model.outcome)
        model.tap(0.2 + NumberOrderPuzzle.RADIUS, 0.2)
        assertEquals(NumberOrderModel.Outcome.WON, model.outcome)
    }

    @Test fun shapesStayInsideAndKeepTheirEnergy() {
        val model = NumberOrderModel(puzzle(11, 1.0))
        val r = NumberOrderPuzzle.RADIUS
        fun energy() = model.items.sumOf { it.vx * it.vx + it.vy * it.vy }
        val startEnergy = energy()
        repeat(120 * 20) {
            model.step(1.0 / 120)
            for (item in model.items) {
                assertTrue(item.x >= r - 1e-6 && item.x <= NumberOrderPuzzle.WIDTH - r + 1e-6)
                assertTrue(item.y >= r - 1e-6 && item.y <= NumberOrderPuzzle.HEIGHT - r + 1e-6)
            }
        }
        // Wall and equal-mass bounces are elastic: nothing grinds to a halt or runs away.
        assertTrue(abs(energy() - startEnergy) < 1e-9 * max(1.0, startEnergy))
    }

    @Test fun headOnShapesBounceApart() {
        val a = NumberOrderPuzzle.Item(NumberOrderValue.integer(1), 0.3, 0.6, 0.2, 0.0, 0, 0)
        val b = NumberOrderPuzzle.Item(NumberOrderValue.integer(2), 0.7, 0.6, -0.2, 0.0, 0, 1)
        val model = NumberOrderModel(NumberOrderPuzzle(listOf(a, b), true))
        repeat(120) { model.step(1.0 / 120) }
        assertTrue(model.items[0].vx < 0)
        assertTrue(model.items[1].vx > 0)
        assertTrue(model.items[1].x - model.items[0].x >= 2 * NumberOrderPuzzle.RADIUS - 1e-6)
    }
}
