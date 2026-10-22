package com.mgibson.loopinggame.games.flashcount

import com.mgibson.loopinggame.core.MiniGameID
import com.mgibson.loopinggame.core.MiniGameRegistry
import com.mgibson.loopinggame.core.PadSymbol
import com.mgibson.loopinggame.core.PadToken
import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.min
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class FlashCountTest {
    private val difficulties = listOf(0.2, 0.36, 0.52, 0.68, 0.84, 1.0) // one per tier
    private val dt = 1.0 / 120
    private val seedCount = 400

    private fun puzzle(seed: Long, difficulty: Double) = FlashCountGenerator.generate(difficulty, SeededRNG(seed))

    private fun inBounds(x: Double, y: Double, r: Double): Boolean {
        val m = FlashCountPuzzle.EDGE_MARGIN - 1e-9
        return x - r >= m && y - r >= m && x + r <= FlashCountPuzzle.WIDTH - m && y + r <= FlashCountPuzzle.HEIGHT - m
    }

    // Generator

    @Test fun generatorIsDeterministic() {
        for (difficulty in difficulties) assertEquals(puzzle(7, difficulty), puzzle(7, difficulty))
        assertNotEquals(puzzle(7, 0.75), puzzle(8, 0.75))
    }

    @Test fun puzzlesVaryAcrossSeeds() {
        val layouts = (0L until 200).map { seed -> puzzle(seed, 0.35).items.map { it.x } }.toSet()
        assertTrue(layouts.size > 190)
    }

    @Test fun tierTableMatchesSpec() {
        val rows = Tier.entries.map { FlashCountGenerator.parameters(it.difficulty) }
        assertEquals(listOf(4..8, 6..10, 6..10, 7..11, 7..11, 7..11), rows.map { it.targets })
        assertEquals(listOf(0..0, 0..0, 3..5, 4..6, 5..7, 6..8), rows.map { it.distractors })
        assertEquals(listOf(0, 0, 2, 3, 3, 4), rows.map { it.distractorKinds })
        assertEquals(listOf(1.3, 1.0, 0.9, 0.8, 0.75, 0.7), rows.map { it.flashDuration })
        val reserved = FlashCountGenerator.ColorRule.TARGET_COLOR_RESERVED
        assertEquals(
            listOf(FlashCountGenerator.ColorRule.MIXED, FlashCountGenerator.ColorRule.MIXED, reserved, reserved, reserved, reserved),
            rows.map { it.colorRule },
        )
        for (row in rows) {
            assertTrue(row.radius.start >= 0.05) // about 17pt on an iPhone SE
            assertTrue(row.distractorKinds < FlashCountKind.entries.size)
            // Every count fits the two-digit pad.
            assertTrue(row.targets.last <= 99 && row.targets.first >= 1)
        }
    }

    @Test fun generatorInvariants() {
        for (difficulty in difficulties) {
            val params = FlashCountGenerator.parameters(difficulty)
            for (seed in 0L until seedCount) {
                val p = puzzle(seed, difficulty)
                val targets = p.items.filter { it.kind == p.targetKind }
                val distractors = p.items.filter { it.kind != p.targetKind }

                assertTrue(p.count in params.targets, "seed $seed")
                assertEquals(p.count, targets.size)
                assertTrue(distractors.size in params.distractors, "seed $seed")
                assertEquals(distractors.isNotEmpty(), p.hasDistractors)
                assertEquals(params.flashDuration, p.flashDuration)

                // Distractors are only ever other kinds, spread over the tier's number of kinds.
                val distractorKinds = distractors.map { it.kind }.toSet()
                assertFalse(p.targetKind in distractorKinds)
                assertEquals(min(params.distractorKinds, distractors.size), distractorKinds.size, "seed $seed")

                for (item in p.items) {
                    assertTrue(item.radius in params.radius, "seed $seed")
                    assertTrue(inBounds(item.x, item.y, item.radius), "seed $seed")
                    assertTrue(item.color in 0 until FlashCountPuzzle.COLOR_COUNT)
                    assertTrue(abs(item.rotation) <= FlashCountGenerator.MAX_ROTATION + 1e-9)
                    if (item.kind == FlashCountKind.CIRCLE) assertEquals(0.0, item.rotation)
                }

                // No two shapes overlap, and there's a visible gap between them.
                for (i in p.items.indices) {
                    for (j in i + 1 until p.items.size) {
                        val a = p.items[i]
                        val b = p.items[j]
                        assertTrue(hypot(a.x - b.x, a.y - b.y) >= a.radius + b.radius + FlashCountPuzzle.MIN_GAP - 1e-9,
                            "seed $seed difficulty $difficulty")
                    }
                }

                when (params.colorRule) {
                    FlashCountGenerator.ColorRule.MIXED -> assertNull(p.targetColor)
                    FlashCountGenerator.ColorRule.TARGET_COLOR_RESERVED -> {
                        val targetColor = assertNotNull(p.targetColor)
                        assertTrue(targets.all { it.color == targetColor })
                        assertTrue(distractors.all { it.color != targetColor }, "seed $seed")
                        // Nor a neighbouring hue (the palette runs round the colour wheel).
                        val n = FlashCountPuzzle.COLOR_COUNT
                        assertTrue(distractors.all { d ->
                            val gap = abs(d.color - targetColor)
                            min(gap, n - gap) >= 2
                        }, "seed $seed")
                    }
                }
            }
        }
    }

    @Test fun lowTiersHaveNoDistractorsAndHighTiersDo() {
        for (seed in 0L until 100) {
            assertFalse(puzzle(seed, Tier.ONE.difficulty).hasDistractors)
            assertFalse(puzzle(seed, Tier.TWO.difficulty).hasDistractors)
            assertTrue(puzzle(seed, Tier.THREE.difficulty).hasDistractors)
            assertTrue(puzzle(seed, Tier.FOUR.difficulty).hasDistractors)
            assertTrue(puzzle(seed, Tier.SIX.difficulty).hasDistractors)
        }
    }

    @Test fun timedPhasesFitInsideTheReward() {
        // Lead-in, flash and win beat are fixed; only typing the answer is up to the player.
        val reward = MiniGameRegistry.info(MiniGameID.FLASH_COUNT).reward
        for (tier in Tier.entries) {
            val flash = FlashCountGenerator.parameters(tier.difficulty).flashDuration
            val fixed = FlashCountModel.LEAD_IN_DURATION + flash + FlashCountModel.WIN_REVEAL_DURATION
            assertTrue(fixed <= reward - 3, "tier ${tier.rawValue}")
        }
    }

    @Test fun varietyAcrossSeeds() {
        val targetKinds = mutableSetOf<FlashCountKind>()
        var sawMixedColours = false
        for (seed in 0L until 300) {
            val easy = puzzle(seed, Tier.ONE.difficulty)
            targetKinds.add(easy.targetKind)
            if (easy.items.map { it.color }.toSet().size > 1) sawMixedColours = true
        }
        assertEquals(FlashCountKind.entries.toSet(), targetKinds)
        assertTrue(sawMixedColours)
    }

    @Test fun gridFallbackFitsTheLargestRound() {
        for (difficulty in difficulties) {
            val params = FlashCountGenerator.parameters(difficulty)
            val count = params.targets.last + params.distractors.last
            val spots = FlashCountGenerator.gridLayout(count, params.radius.start, SeededRNG(1))
            assertEquals(count, spots.size)
            for (spot in spots) assertTrue(inBounds(spot.x, spot.y, spot.radius))
            for (i in spots.indices) {
                for (j in i + 1 until spots.size) assertTrue(FlashCountGenerator.isClear(spots[i], spots[j]))
            }
        }
    }

    // Model

    /** `targets` stars and `distractors` circles in a tidy row layout. */
    private fun makeModel(targets: Int, distractors: Int = 0, flash: Double = 1.0): FlashCountModel {
        val items = (0 until targets + distractors).map { i ->
            FlashCountItem(
                if (i < targets) FlashCountKind.STAR else FlashCountKind.CIRCLE, 0,
                0.08 + (i % 8) * 0.12, 0.1 + (i / 8) * 0.2, 0.04, 0.0,
            )
        }
        return FlashCountModel(FlashCountPuzzle(items, FlashCountKind.STAR, null, flash))
    }

    /** Steps until the phase changes; returns the time that took. */
    private fun runPhase(model: FlashCountModel): Double {
        val start = model.phase
        var elapsed = 0.0
        var steps = 0
        while (model.phase == start && steps < 10_000) {
            model.step(dt)
            elapsed += dt
            steps++
        }
        return elapsed
    }

    private fun enter(value: Int, model: FlashCountModel) {
        for (character in value.toString()) model.press(PadToken.Digit(character.digitToInt()))
    }

    @Test fun phasesRunLeadInThenFlashThenInput() {
        val model = makeModel(6, flash = 0.9)
        assertEquals(FlashCountModel.Phase.LEAD_IN, model.phase)
        assertTrue(model.isTimed)
        assertFalse(model.hasStarted)
        assertEquals(0, model.countdownBeat)

        val leadIn = runPhase(model)
        assertTrue(abs(leadIn - FlashCountModel.LEAD_IN_DURATION) <= dt * 1.5)
        assertEquals(FlashCountModel.Phase.SHOWING, model.phase)

        val flash = runPhase(model)
        assertTrue(abs(flash - 0.9) <= dt * 1.5)
        assertEquals(FlashCountModel.Phase.INPUT, model.phase)
        assertFalse(model.isTimed)
        assertTrue(model.acceptsInput)

        // Input waits for the player however long it takes.
        model.step(30.0)
        assertEquals(FlashCountModel.Phase.INPUT, model.phase)
    }

    @Test fun countdownTicksOncePerBeat() {
        val model = makeModel(5)
        val beats = mutableListOf<Int>()
        while (model.phase == FlashCountModel.Phase.LEAD_IN) {
            model.step(dt)
            if (model.countdownBeat != (beats.lastOrNull() ?: 0)) beats.add(model.countdownBeat)
        }
        // The last change is back to 0 when the lead-in ends.
        assertEquals((1..FlashCountModel.COUNTDOWN_BEATS).toList() + 0, beats)
    }

    @Test fun aLongFrameCarriesThroughPhases() {
        val model = makeModel(5, flash = 1.0)
        model.step(FlashCountModel.LEAD_IN_DURATION + 0.25)
        assertEquals(FlashCountModel.Phase.SHOWING, model.phase)
        assertTrue(abs(model.phaseTime - 0.25) < 1e-9)
        model.step(5.0)
        assertEquals(FlashCountModel.Phase.INPUT, model.phase)
    }

    @Test fun zeroOrNegativeStepsDoNothing() {
        val model = makeModel(5)
        model.step(0.0)
        model.step(-1.0)
        assertEquals(FlashCountModel.Phase.LEAD_IN, model.phase)
        assertFalse(model.hasStarted)
    }

    @Test fun inputIsIgnoredBeforeTheInputPhase() {
        val model = makeModel(7)
        model.press(PadToken.Digit(7))
        assertTrue(model.entry.isEmpty())
        assertEquals(FlashCountModel.Outcome.PLAYING, model.outcome)

        runPhase(model)
        assertEquals(FlashCountModel.Phase.SHOWING, model.phase)
        model.press(PadToken.Digit(7))
        assertTrue(model.entry.isEmpty())
        assertEquals(FlashCountModel.Outcome.PLAYING, model.outcome)

        runPhase(model)
        model.press(PadToken.Digit(7))
        assertEquals(listOf<PadToken>(PadToken.Digit(7)), model.entry)
    }

    @Test fun correctAnswerWinsOnTheLastDigit() {
        val model = makeModel(12, distractors = 4)
        assertEquals(12, model.puzzle.count)
        runPhase(model)
        runPhase(model)
        model.press(PadToken.Digit(1))
        assertEquals(FlashCountModel.Outcome.PLAYING, model.outcome) // a right first digit waits for the next
        assertTrue(model.acceptsInput)
        model.press(PadToken.Digit(2))
        assertEquals(FlashCountModel.Outcome.WON, model.outcome)
        assertEquals(FlashCountModel.Phase.REVEAL, model.phase)
        assertFalse(model.isComplete)

        val reveal = runPhase(model)
        assertTrue(abs(reveal - FlashCountModel.WIN_REVEAL_DURATION) <= dt * 1.5)
        assertTrue(model.isComplete)
        assertEquals(FlashCountModel.Outcome.WON, model.outcome)
    }

    @Test fun aWrongFirstDigitLosesAfterShowingTheAnswer() {
        val model = makeModel(9, distractors = 3)
        runPhase(model)
        runPhase(model)
        model.press(PadToken.Digit(1)) // counted the circles too: 12
        assertEquals(FlashCountModel.Outcome.LOST, model.outcome)
        assertEquals(FlashCountModel.Phase.REVEAL, model.phase)
        assertTrue(model.isTimed)
        assertFalse(model.acceptsInput)

        val reveal = runPhase(model)
        assertTrue(abs(reveal - FlashCountModel.LOSS_REVEAL_DURATION) <= dt * 1.5)
        assertTrue(model.isComplete)
        assertFalse(model.isTimed)

        // Locked after the result.
        model.press(PadToken.Digit(9))
        assertEquals(listOf<PadToken>(PadToken.Digit(1)), model.entry)
        assertEquals(FlashCountModel.Outcome.LOST, model.outcome)
    }

    @Test fun aWrongSecondDigitLoses() {
        val model = makeModel(12)
        runPhase(model)
        runPhase(model)
        model.press(PadToken.Digit(1))
        model.press(PadToken.Digit(3))
        assertEquals(FlashCountModel.Outcome.LOST, model.outcome)
    }

    @Test fun shapeKeysAreIgnored() {
        val model = makeModel(8)
        runPhase(model)
        runPhase(model)
        model.press(PadToken.Symbol(PadSymbol.CIRCLE))
        assertTrue(model.entry.isEmpty())
        assertEquals(FlashCountModel.Outcome.PLAYING, model.outcome)
        model.press(PadToken.Digit(8))
        assertEquals(FlashCountModel.Outcome.WON, model.outcome)
    }

    @Test fun generatedRoundsAreWinnable() {
        for (difficulty in difficulties) {
            for (seed in 0L until 20) {
                val model = FlashCountModel(puzzle(seed, difficulty))
                runPhase(model)
                runPhase(model)
                assertEquals(FlashCountModel.Phase.INPUT, model.phase)
                enter(model.puzzle.count, model)
                assertEquals(FlashCountModel.Outcome.WON, model.outcome, "seed $seed")
            }
        }
    }
}
