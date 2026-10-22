package com.mgibson.loopinggame.games.piano

import com.mgibson.loopinggame.core.MiniGameID
import com.mgibson.loopinggame.core.MiniGameRegistry
import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Sound
import com.mgibson.loopinggame.core.Tier
import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class PianoTest {
    private val difficulties = listOf(0.2, 0.36, 0.52, 0.68, 0.84, 1.0) // one per tier

    private fun puzzle(seed: Long, difficulty: Double): PianoPuzzle = PianoGenerator.make(difficulty, SeededRNG(seed))

    private fun makeModel(seed: Long = 3, difficulty: Double = 0.35) = PianoModel(puzzle(seed, difficulty))

    /** Steps the game clock at the game loop's 120 Hz until `time`. */
    private fun advance(model: PianoModel, time: Double) {
        while (model.time < time && model.outcome == PianoModel.Outcome.PLAYING) model.step(1.0 / 120)
    }

    private fun listened(seed: Long = 3, difficulty: Double = 0.35): PianoModel {
        val model = makeModel(seed, difficulty)
        while (model.phase == PianoModel.Phase.LISTENING) model.step(1.0 / 120)
        return model
    }

    // Generator

    @Test fun generatorIsDeterministic() {
        assertEquals(puzzle(7, 1.0), puzzle(7, 1.0))
        val tunes = (0L until 50L).map { puzzle(it, 1.0).notes }.toSet()
        assertTrue(tunes.size > 40, "different seeds give different tunes")
    }

    @Test fun tierTableMatchesSpec() {
        val rows = Tier.entries.map { PianoGenerator.settings(it) }
        assertEquals(listOf(5, 6, 7, 7, 7, 7), rows.map { it.keys })
        assertEquals(listOf(4, 5, 6, 7, 8, 9), rows.map { it.notes })
        assertEquals(listOf(0.55, 0.5, 0.45, 0.4, 0.37, 0.34), rows.map { it.noteDuration })
        for (row in rows) {
            assertTrue(row.keys <= Sound.noteCount)
            assertTrue(row.keys <= PianoGenerator.MAX_KEYS)
        }
    }

    @Test fun generatorInvariants() {
        for (difficulty in difficulties) {
            val settings = PianoGenerator.settings(difficulty)
            for (seed in 0L until 600L) {
                val p = puzzle(seed, difficulty)
                assertEquals(settings.keys, p.keyCount)
                assertEquals(settings.notes, p.notes.size)
                assertEquals(settings.noteDuration, p.noteDuration)
                assertTrue(p.notes.all { it in 0 until p.keyCount })
                for (i in 2 until p.notes.size) {
                    assertFalse(p.notes[i] == p.notes[i - 1] && p.notes[i] == p.notes[i - 2], "never three in a row")
                }
                assertTrue(p.playbackDuration > 2 && p.playbackDuration < 4)
            }
        }
    }

    @Test fun usesEveryKeyAcrossSeeds() {
        val seen = mutableSetOf<Int>()
        for (seed in 0L until 300L) seen.addAll(puzzle(seed, 1.0).notes)
        assertEquals((0 until PianoGenerator.MAX_KEYS).toSet(), seen)
    }

    @Test fun listeningFitsInsideTheReward() {
        // The tune plays itself, so the time a win takes beyond the player's own taps is fixed.
        val reward = MiniGameRegistry.info(MiniGameID.PIANO).reward
        for (tier in Tier.entries) {
            for (seed in 0L until 50L) {
                assertTrue(puzzle(seed, tier.difficulty).playbackDuration <= reward - 3, "tier ${tier.rawValue}")
            }
        }
    }

    // Playback

    @Test fun playbackLightsEachNoteInTurnThenSwitchesToInput() {
        val model = makeModel()
        val p = model.puzzle
        assertEquals(PianoModel.Phase.LISTENING, model.phase)

        advance(model, PianoPuzzle.LEAD_IN / 2)
        assertNull(model.litKey, "nothing plays during the lead-in")
        assertEquals(0, model.notesStarted)

        val gap = p.noteDuration - p.litDuration
        for ((index, note) in p.notes.withIndex()) {
            advance(model, p.onset(index) + p.litDuration / 2)
            assertEquals(PianoModel.Phase.LISTENING, model.phase)
            assertEquals(note, model.litKey)
            assertEquals(index + 1, model.notesStarted)
            assertTrue(abs((model.flash?.progress ?: -1.0) - 0.5) < 0.05)

            advance(model, p.onset(index) + p.litDuration + gap / 2)
            assertNull(model.litKey, "a dark gap between notes")
        }

        advance(model, p.playbackDuration - 0.02)
        assertEquals(PianoModel.Phase.LISTENING, model.phase)
        advance(model, p.playbackDuration + 0.02)
        assertEquals(PianoModel.Phase.INPUT, model.phase)
        assertEquals(p.notes.size, model.notesStarted)
        assertNull(model.litKey)
    }

    @Test fun litNoteMatchesTheSchedule() {
        val p = puzzle(11, 1.0)
        assertNull(p.litNote(0.0))
        assertEquals(0, p.litNote(PianoPuzzle.LEAD_IN + 0.01))
        assertEquals(2, p.litNote(p.onset(2) + 0.01))
        assertNull(p.litNote(p.onset(2) + p.litDuration + 0.01))
        assertNull(p.litNote(p.playbackDuration + 0.01))
    }

    @Test fun oneLongStepStartsEveryNote() {
        val model = makeModel()
        model.step(10.0)
        assertEquals(PianoModel.Phase.INPUT, model.phase)
        assertEquals(model.puzzle.notes.size, model.notesStarted)
    }

    // Input

    @Test fun inputIsIgnoredDuringPlayback() {
        val model = makeModel()
        val first = model.puzzle.notes[0]
        assertFalse(model.press(first))
        advance(model, model.puzzle.onset(0) + 0.05)
        assertFalse(model.press(first))
        assertTrue(model.entered.isEmpty())
        assertEquals(PianoModel.Outcome.PLAYING, model.outcome)
        assertNull(model.wrongKey)
    }

    @Test fun playingTheTuneBackWins() {
        for (difficulty in difficulties) {
            val model = listened(5, difficulty)
            for ((index, note) in model.puzzle.notes.withIndex()) {
                assertEquals(PianoModel.Outcome.PLAYING, model.outcome)
                assertTrue(model.press(note))
                assertEquals(index + 1, model.entered.size)
            }
            assertEquals(PianoModel.Outcome.WON, model.outcome)
            assertEquals(model.puzzle.notes, model.entered)
            assertFalse(model.press(0))
        }
    }

    @Test fun wrongKeyLosesAtOnceAndShowsTheExpectedKey() {
        val model = listened()
        val notes = model.puzzle.notes
        model.press(notes[0])
        assertEquals(PianoModel.Outcome.PLAYING, model.outcome)
        assertNull(model.expectedKey)

        val wrong = (notes[1] + 1) % model.puzzle.keyCount
        assertTrue(model.press(wrong))
        assertEquals(PianoModel.Outcome.LOST, model.outcome)
        assertEquals(wrong, model.wrongKey)
        assertEquals(notes[1], model.expectedKey)
        assertEquals(listOf(notes[0]), model.entered)

        assertFalse(model.press(notes[1]))
        assertEquals(listOf(notes[0]), model.entered)
    }

    @Test fun pressedKeyLightsBrieflyOnTheGameClock() {
        val model = listened()
        val note = model.puzzle.notes[0]
        model.press(note)
        assertEquals(note, model.litKey)
        val pressedAt = model.time
        advance(model, pressedAt + PianoModel.PRESS_FLASH / 2)
        assertEquals(note, model.litKey)
        advance(model, pressedAt + PianoModel.PRESS_FLASH + 0.05)
        assertNull(model.litKey)
    }

    @Test fun outOfRangeKeysAreIgnored() {
        val model = listened()
        val low = model.press(-1)
        val high = model.press(model.puzzle.keyCount)
        assertTrue(!low && !high)
        assertEquals(PianoModel.Outcome.PLAYING, model.outcome)
    }

    // Layout

    private fun key(x: Double) = PianoLayout.key(x, 300.0, 10.0, 5)

    @Test fun touchesMapToTheKeyUnderTheFinger() {
        // 5 keys, 52pt wide with 10pt gaps: key 0 is 0...52, key 1 is 62...114, ..., key 4 is 248...300.
        assertEquals(0, key(0.0))
        assertEquals(0, key(56.0))
        assertEquals(1, key(58.0))
        assertEquals(2, key(150.0))
        assertEquals(4, key(299.0))
        assertEquals(0, key(-5.0))
        assertEquals(4, key(400.0))
    }

    @Test fun blackKeysFollowThePianoPattern() {
        assertEquals(listOf(0, 1, 3, 4, 5, 7, 8), (0 until 10).filter { PianoLayout.hasBlackKey(it) })
        assertEquals(Sound.noteCount, PianoLayout.noteNames.size)
    }
}
