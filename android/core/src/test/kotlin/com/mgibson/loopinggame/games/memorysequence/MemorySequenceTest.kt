package com.mgibson.loopinggame.games.memorysequence

import com.mgibson.loopinggame.core.MiniGameID
import com.mgibson.loopinggame.core.MiniGameRegistry
import com.mgibson.loopinggame.core.PadToken
import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class MemorySequenceTest {
    private val difficulties = Tier.entries.map { it.difficulty }

    private fun isSymbol(token: PadToken) = token is PadToken.Symbol

    @Test fun generatorInvariantsHoldOverManySeeds() {
        for (difficulty in difficulties) {
            val params = MemorySequenceGenerator.parameters(difficulty)
            for (seed in 0L until 200L) {
                val puzzle = MemorySequenceGenerator.generate(difficulty, SeededRNG(seed))
                val tokens = puzzle.tokens
                assertEquals(params.length, tokens.size)
                assertEquals(params.length, puzzle.length)
                assertTrue(tokens.size <= MemorySequenceGenerator.MAX_LENGTH)
                assertTrue(tokens.all { it in MemorySequenceGenerator.alphabet })
                // The one shape is used only as single separators between digit groups of 1...4.
                val symbols = tokens.filter(::isSymbol)
                assertTrue(symbols.isNotEmpty())
                assertEquals(setOf<PadToken>(PadToken.Symbol(MemorySequenceGenerator.separator)), symbols.toSet())
                assertFalse(isSymbol(tokens.first()) || isSymbol(tokens.last()))
                var run = 0
                for (token in tokens) {
                    if (isSymbol(token)) {
                        assertTrue(run >= 1)
                        run = 0
                    } else {
                        run += 1
                        assertTrue(run <= MemorySequenceGenerator.MAX_GROUP)
                    }
                }
                for (i in 2 until tokens.size) {
                    assertFalse(tokens[i] == tokens[i - 1] && tokens[i] == tokens[i - 2])
                }
                assertTrue(puzzle.studyDuration > 0)
            }
        }
    }

    @Test fun tierTableMatchesSpec() {
        val tiers = Tier.entries.map { MemorySequenceGenerator.parameters(it.difficulty) }
        assertEquals(listOf(7, 8, 9, 10, 11, 12), tiers.map { it.length })
        assertEquals(listOf(5.5, 5.5, 5.0, 5.0, 5.0, 4.5), tiers.map { it.studyDuration })
        // Steadily harder: never shorter, never more time to study.
        for ((lower, upper) in tiers.zipWithNext()) {
            assertTrue(upper.length >= lower.length)
            assertTrue(upper.studyDuration <= lower.studyDuration)
        }
    }

    @Test fun aWinFitsInsideTheReward() {
        // The whole study time, then a steady 0.4s per token, must beat the reward at every tier.
        val reward = MiniGameRegistry.info(MiniGameID.MEMORY_SEQUENCE).reward
        for (tier in Tier.entries) {
            val params = MemorySequenceGenerator.parameters(tier.difficulty)
            assertTrue(params.studyDuration + params.length * 0.4 < reward, "tier ${tier.rawValue}")
        }
    }

    @Test fun groupCountsAlwaysFitTheLength() {
        for (length in 6..MemorySequenceGenerator.MAX_LENGTH) {
            for (groups in MemorySequenceGenerator.groupCounts(length)) {
                val digits = length - (groups - 1)
                assertTrue(groups - 1 >= 1)
                assertTrue(digits >= groups && digits <= groups * MemorySequenceGenerator.MAX_GROUP)
            }
        }
    }

    @Test fun usesEveryTokenAcrossSeeds() {
        val seen = mutableSetOf<PadToken>()
        for (seed in 0L until 300L) {
            seen.addAll(MemorySequenceGenerator.generate(0.35, SeededRNG(seed)).tokens)
        }
        assertEquals(11, seen.size)
    }

    private fun makeModel(seed: Long = 3): MemorySequenceModel =
        MemorySequenceModel(MemorySequenceGenerator.generate(0.35, SeededRNG(seed)))

    private fun runShowPhase(model: MemorySequenceModel) {
        while (model.phase == MemorySequenceModel.Phase.SHOWING) model.step(1.0 / 120)
    }

    @Test fun sequenceIsShownForTheStudyDurationThenHidden() {
        val model = makeModel()
        assertEquals(1.0, model.studyRemainingFraction)
        model.step(model.puzzle.studyDuration / 2)
        assertEquals(MemorySequenceModel.Phase.SHOWING, model.phase)
        assertTrue(abs(model.studyRemainingFraction - 0.5) < 0.01)
        runShowPhase(model)
        assertEquals(MemorySequenceModel.Phase.INPUT, model.phase)
        assertEquals(0.0, model.studyRemainingFraction)
        assertTrue(abs(model.elapsed - model.puzzle.studyDuration) < 0.02)
    }

    @Test fun startingEarlySkipsTheRestOfTheStudyTime() {
        val model = makeModel()
        model.step(1.0)
        model.startEarly()
        assertEquals(MemorySequenceModel.Phase.INPUT, model.phase)
        assertEquals(0.0, model.studyRemainingFraction)
        model.enter(model.puzzle.tokens[0])
        assertEquals(listOf(model.puzzle.tokens[0]), model.entry)
    }

    @Test fun inputIsIgnoredWhileShowing() {
        val model = makeModel()
        model.enter(PadToken.Digit(1))
        assertTrue(model.entry.isEmpty())
    }

    @Test fun correctEntryWinsImmediately() {
        val model = makeModel()
        runShowPhase(model)
        for (token in model.puzzle.tokens.dropLast(1)) {
            model.enter(token)
            assertEquals(MemorySequenceModel.Outcome.PLAYING, model.outcome)
        }
        model.enter(model.puzzle.tokens.last())
        assertEquals(MemorySequenceModel.Outcome.WON, model.outcome)
    }

    @Test fun wrongFullEntryLoses() {
        val model = makeModel()
        runShowPhase(model)
        val tokens = model.puzzle.tokens.toMutableList()
        tokens[4] = if (tokens[4] == PadToken.Digit(0)) PadToken.Digit(1) else PadToken.Digit(0)
        for (token in tokens) model.enter(token)
        assertEquals(MemorySequenceModel.Outcome.LOST, model.outcome)
        model.enter(PadToken.Digit(5))
        assertEquals(model.puzzle.length, model.entry.size)
    }

    @Test fun deleteFixesAMistake() {
        val model = makeModel()
        runShowPhase(model)
        val target = model.puzzle.tokens
        model.enter(target[0])
        model.enter(if (target[1] == PadToken.Digit(0)) PadToken.Digit(1) else PadToken.Digit(0))
        model.delete()
        assertEquals(listOf(target[0]), model.entry)
        for (token in target.drop(1)) model.enter(token)
        assertEquals(MemorySequenceModel.Outcome.WON, model.outcome)
    }
}
