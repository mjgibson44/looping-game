package com.mgibson.loopinggame.games.echo

import com.mgibson.loopinggame.core.MiniGameID
import com.mgibson.loopinggame.core.MiniGameRegistry
import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Sound
import com.mgibson.loopinggame.core.Tier
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class EchoTest {
    private val difficulties = listOf(0.2, 0.36, 0.52, 0.68, 0.84, 1.0)

    private fun puzzle(seed: Long, difficulty: Double): EchoPuzzle = EchoGenerator.make(difficulty, SeededRNG(seed))

    private fun makeModel(seed: Long = 3, difficulty: Double = 0.2) = EchoModel(puzzle(seed, difficulty))

    /** Steps the game clock at the game loop's 120 Hz until `time`. */
    private fun advance(model: EchoModel, time: Double) {
        while (model.time < time && model.outcome == EchoModel.Outcome.PLAYING) model.step(1.0 / 120)
    }

    private fun watched(seed: Long = 3, difficulty: Double = 0.2): EchoModel {
        val model = makeModel(seed, difficulty)
        while (model.phase == EchoModel.Phase.WATCHING) model.step(1.0 / 120)
        return model
    }

    // Generator

    @Test fun generatorIsDeterministic() {
        assertEquals(puzzle(7, 1.0), puzzle(7, 1.0))
        val sequences = (0L until 50L).map { puzzle(it, 1.0).sequence }.toSet()
        assertTrue(sequences.size > 40, "different seeds give different sequences")
    }

    @Test fun tierTableGetsSteadilyHarder() {
        val rows = Tier.entries.map { EchoGenerator.settings(it) }
        assertEquals(listOf(5, 6, 6, 7, 7, 8), rows.map { it.length })
        assertEquals(listOf(0.40, 0.38, 0.35, 0.33, 0.31, 0.29), rows.map { it.stepDuration })
        for ((easier, harder) in rows.zipWithNext()) {
            assertTrue(harder.length >= easier.length)
            assertTrue(harder.stepDuration < easier.stepDuration)
        }
    }

    @Test fun generatorInvariants() {
        for (difficulty in difficulties) {
            val settings = EchoGenerator.settings(difficulty)
            for (seed in 0L until 600L) {
                val p = puzzle(seed, difficulty)
                assertEquals(settings.length, p.sequence.size)
                assertEquals(settings.stepDuration, p.stepDuration)
                assertTrue(p.sequence.all { it in 0 until EchoPuzzle.PAD_COUNT })
                for (i in 2 until p.sequence.size) {
                    assertFalse(p.sequence[i] == p.sequence[i - 1] && p.sequence[i] == p.sequence[i - 2], "never three in a row")
                }
            }
        }
    }

    @Test fun usesEveryPadAcrossSeeds() {
        val seen = mutableSetOf<Int>()
        for (seed in 0L until 100L) seen += puzzle(seed, 0.2).sequence
        assertEquals((0 until 4).toSet(), seen)
    }

    @Test fun padsHaveDistinctNotesAndColours() {
        assertEquals(EchoPuzzle.PAD_COUNT, EchoPuzzle.padNotes.size)
        assertEquals(EchoPuzzle.PAD_COUNT, EchoPuzzle.padNotes.toSet().size)
        assertTrue(EchoPuzzle.padNotes.all { it < Sound.noteCount })
        assertEquals(EchoPuzzle.PAD_COUNT, EchoPalette.colors.size)
        assertEquals(EchoPuzzle.PAD_COUNT, EchoPalette.colors.toSet().size)
    }

    /** The reward covers the playback, a second to start, ~0.6s per tap and the win pause, at every tier. */
    @Test fun rewardCoversTheLongestWin() {
        val reward = MiniGameRegistry.info(MiniGameID.ECHO).reward
        for (difficulty in difficulties) {
            val p = puzzle(1, difficulty)
            val winTime = p.playbackDuration + 1.0 + 0.6 * p.sequence.size + EchoModel.WIN_HOLD
            assertTrue(winTime < reward - 1, "a clear margin under the reward")
        }
    }

    // Playback

    @Test fun playbackLightsEachPadInTurnThenSwitchesToRepeat() {
        val model = makeModel(difficulty = 1.0)
        val p = model.puzzle
        assertEquals(EchoModel.Phase.WATCHING, model.phase)

        advance(model, EchoPuzzle.LEAD_IN / 2)
        assertNull(model.litPad, "nothing plays during the lead-in")
        assertEquals(0, model.stepsStarted)

        val gap = p.stepDuration - p.litDuration
        for ((index, pad) in p.sequence.withIndex()) {
            advance(model, p.onset(index) + p.litDuration / 2)
            assertEquals(EchoModel.Phase.WATCHING, model.phase)
            assertEquals(pad, model.litPad)
            assertEquals(index + 1, model.stepsStarted)

            advance(model, p.onset(index) + p.litDuration + gap / 2)
            assertNull(model.litPad, "a dark gap between steps")
        }

        advance(model, p.playbackDuration - 0.02)
        assertEquals(EchoModel.Phase.WATCHING, model.phase)
        advance(model, p.playbackDuration + 0.02)
        assertEquals(EchoModel.Phase.REPEATING, model.phase)
        assertEquals(p.sequence.size, model.stepsStarted)
        assertNull(model.litPad)
    }

    @Test fun oneLongStepStartsEveryStep() {
        val model = makeModel()
        model.step(10.0)
        assertEquals(EchoModel.Phase.REPEATING, model.phase)
        assertEquals(model.puzzle.sequence.size, model.stepsStarted)
    }

    // Input

    @Test fun tapsAreIgnoredWhileWatching() {
        val model = makeModel()
        val first = model.puzzle.sequence[0]
        advance(model, model.puzzle.onset(0) + 0.05)
        assertFalse(model.press(first))
        assertTrue(model.entered.isEmpty())
        assertEquals(EchoModel.Outcome.PLAYING, model.outcome)
    }

    @Test fun repeatingTheSequenceWins() {
        for (difficulty in difficulties) {
            val model = watched(5, difficulty)
            for ((index, pad) in model.puzzle.sequence.withIndex()) {
                assertEquals(EchoModel.Outcome.PLAYING, model.outcome)
                assertTrue(model.press(pad))
                assertEquals(index + 1, model.entered.size)
                assertEquals(pad, model.litPad, "a tapped pad lights")
            }
            assertEquals(EchoModel.Outcome.WON, model.outcome)
            assertFalse(model.press(0))
        }
    }

    @Test fun wrongPadLosesAtOnceAndShowsTheExpectedPad() {
        val model = watched(difficulty = 1.0)
        val sequence = model.puzzle.sequence
        model.press(sequence[0])
        assertEquals(EchoModel.Outcome.PLAYING, model.outcome)
        assertNull(model.expectedPad)

        val wrong = (sequence[1] + 1) % EchoPuzzle.PAD_COUNT
        model.press(wrong)
        assertEquals(EchoModel.Outcome.LOST, model.outcome)
        assertEquals(wrong, model.wrongPad)
        assertEquals(sequence[1], model.expectedPad)
        assertEquals(listOf(sequence[0]), model.entered)
        assertFalse(model.press(sequence[1]))
    }

    @Test fun tappedPadLightsBrieflyOnTheGameClock() {
        val model = watched()
        val pad = model.puzzle.sequence[0]
        model.press(pad)
        val pressedAt = model.time
        advance(model, pressedAt + EchoModel.PRESS_FLASH / 2)
        assertEquals(pad, model.litPad)
        advance(model, pressedAt + EchoModel.PRESS_FLASH + 0.05)
        assertNull(model.litPad)
    }

    @Test fun outOfRangePadsAreIgnored() {
        val model = watched()
        assertFalse(model.press(-1))
        assertFalse(model.press(EchoPuzzle.PAD_COUNT))
        assertEquals(EchoModel.Outcome.PLAYING, model.outcome)
    }

    // Layout

    @Test fun touchesMapToTheQuadrant() {
        assertEquals(0, EchoLayout.pad(10.0, 10.0, 300.0))
        assertEquals(1, EchoLayout.pad(290.0, 10.0, 300.0))
        assertEquals(2, EchoLayout.pad(10.0, 290.0, 300.0))
        assertEquals(3, EchoLayout.pad(290.0, 290.0, 300.0))
        assertEquals(2, EchoLayout.pad(149.0, 151.0, 300.0), "a gap touch goes to the nearer pad")
    }
}
