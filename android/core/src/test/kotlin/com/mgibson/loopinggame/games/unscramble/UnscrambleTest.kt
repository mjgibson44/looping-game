package com.mgibson.loopinggame.games.unscramble

import com.mgibson.loopinggame.core.MiniGameID
import com.mgibson.loopinggame.core.MiniGameRegistry
import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class UnscrambleTest {
    private val difficulties = listOf(0.2, 0.36, 0.52, 0.68, 0.84, 1.0)

    private fun puzzle(seed: Long, difficulty: Double): UnscramblePuzzle =
        UnscrambleGenerator.make(difficulty, SeededRNG(seed))

    private fun puzzle(word: String, seed: Long = 1): UnscramblePuzzle = UnscrambleGenerator.make(word, SeededRNG(seed))

    /** Taps the scrambled tiles that spell `word`, in order. */
    private fun spell(word: String, model: UnscrambleModel) {
        for (letter in word) {
            val tile = model.puzzle.letters.indices.first { model.puzzle.letters[it] == letter && !model.isPlaced(it) }
            model.tapTile(tile)
        }
    }

    // Word list

    @Test fun listIsClean() {
        val all = UnscrambleWords.all
        assertTrue(all.size >= 400)
        assertEquals(all.size, all.toSet().size, "no duplicates")
        for (word in all) {
            assertTrue(word.length in UnscrambleWords.lengths, "$word is 4-7 letters")
            assertTrue(word.all { it in 'a'..'z' }, "$word is lowercase a-z")
        }
        for (length in UnscrambleWords.lengths) {
            for (band in UnscrambleWords.Band.entries) {
                val words = UnscrambleWords.words(length, band)
                assertTrue(words.size >= 40, "enough $length-letter $band words")
                assertTrue(words.all { it.length == length })
            }
        }
    }

    @Test fun anagramsAreIndexedBySignature() {
        for (word in UnscrambleWords.all) {
            val anagrams = UnscrambleWords.anagrams(word)
            assertTrue(anagrams.contains(word))
            assertTrue(anagrams.all { UnscrambleWords.signature(it) == UnscrambleWords.signature(word) })
        }
        assertEquals(setOf("zzzz"), UnscrambleWords.anagrams("zzzz"))
    }

    // Generator

    @Test fun generatorIsDeterministic() {
        assertEquals(puzzle(7, 1.0), puzzle(7, 1.0))
        val words = (0L until 50L).map { puzzle(it, 0.2).word }.toSet()
        assertTrue(words.size > 30, "different seeds give different words")
    }

    @Test fun tierTableGetsSteadilyHarder() {
        val rows = Tier.entries.map { UnscrambleGenerator.settings(it) }
        assertEquals(listOf(4, 5, 5, 6, 7, 7), rows.map { it.length })
        for ((easier, harder) in rows.zipWithNext()) {
            // Longer words, or the same length with the less common words added.
            assertTrue(harder.length > easier.length || (harder.length == easier.length && harder.bands.size > easier.bands.size))
        }
        for (row in rows) assertTrue(UnscrambleGenerator.pool(row).size >= 40)
    }

    @Test fun scrambleIsNeverSolved() {
        for (difficulty in difficulties) {
            val settings = UnscrambleGenerator.settings(difficulty)
            for (seed in 0L until 400L) {
                val p = puzzle(seed, difficulty)
                assertEquals(settings.length, p.word.length)
                assertTrue(UnscrambleGenerator.pool(settings).contains(p.word))
                assertEquals(UnscrambleWords.signature(p.word), UnscrambleWords.signature(p.scrambled), "same letters")
                assertTrue(p.accepted.contains(p.word))
                assertFalse(p.accepted.contains(p.scrambled), "${p.scrambled} is not already ${p.word}")
                assertTrue(UnscrambleGenerator.isFairScramble(p.letters, p.accepted))
            }
        }
    }

    @Test fun everyWordScramblesFairly() {
        for (word in UnscrambleWords.all) {
            for (seed in 0L until 4L) {
                val p = puzzle(word, seed)
                assertTrue(UnscrambleGenerator.isFairScramble(p.letters, p.accepted), "$word -> ${p.scrambled}")
                assertTrue(UnscrambleGenerator.commonPrefix(p.letters, word.toList()) <= 1)
                assertTrue(p.scrambled != word)
            }
        }
    }

    @Test fun fairnessRejectsGiveaways() {
        val accepted = setOf("planet")
        assertFalse(UnscrambleGenerator.isFairScramble("planet".toList(), accepted))
        assertFalse(UnscrambleGenerator.isFairScramble("plnate".toList(), accepted), "long correct prefix")
        assertFalse(UnscrambleGenerator.isFairScramble("anelpt".toList(), accepted), "right last letter")
        assertTrue(UnscrambleGenerator.isFairScramble("tenalp".toList(), accepted))
    }

    /**
     * Reading (1.5s), working it out (~0.6s a letter), tapping (~0.6s a letter) and the win pause stay
     * under the reward at every tier.
     */
    @Test fun rewardCoversAWin() {
        val reward = MiniGameRegistry.info(MiniGameID.UNSCRAMBLE).reward
        for (difficulty in difficulties) {
            val letters = UnscrambleGenerator.settings(difficulty).length.toDouble()
            val winTime = 1.5 + 0.6 * letters + 0.6 * letters + UnscrambleModel.WIN_HOLD
            assertTrue(winTime < reward)
        }
    }

    // Model

    @Test fun correctLettersMoveUpInOrder() {
        val model = UnscrambleModel(puzzle("planet"))
        assertEquals(List(6) { null }, model.slots)
        spell("pla", model)
        assertEquals("pla", model.answer)
        assertTrue(model.slots.filterNotNull().size == 3 && model.slots[3] == null)
        assertEquals(UnscrambleModel.Outcome.PLAYING, model.outcome)
        val p = model.slots[0]!!
        assertFalse(model.tapTile(p), "a placed tile can't be placed twice")
    }

    @Test fun spellingTheWordWins() {
        for (difficulty in difficulties) {
            val model = UnscrambleModel(puzzle(9, difficulty))
            spell(model.puzzle.word, model)
            assertEquals(UnscrambleModel.Outcome.WON, model.outcome)
            assertNull(model.wrongSlot)
            assertFalse(model.tapTile(0), "locked after the win")
        }
    }

    @Test fun anyListedAnagramWins() {
        // A made-up puzzle whose letters spell two accepted words.
        val p = UnscramblePuzzle("lemon", "nolme".toList(), setOf("lemon", "melon"))
        val model = UnscrambleModel(p)
        spell("melon", model)
        assertEquals(UnscrambleModel.Outcome.WON, model.outcome)
    }

    @Test fun aLetterOutOfSequenceLosesAtOnce() {
        val model = UnscrambleModel(puzzle("planet"))
        spell("pl", model)
        assertEquals(UnscrambleModel.Outcome.PLAYING, model.outcome)
        // "e" can't follow "pl" in "planet" (or any accepted anagram).
        val e = model.puzzle.letters.indices.first { model.puzzle.letters[it] == 'e' }
        assertTrue(model.tapTile(e))
        assertEquals(UnscrambleModel.Outcome.LOST, model.outcome)
        assertEquals(2, model.wrongSlot, "the wrong letter shows in the slot it was put in")
        val after = model.tapTile(model.puzzle.letters.indices.first { !model.isPlaced(it) })
        assertFalse(after, "nothing counts after the loss")
    }

    @Test fun aWrongFirstLetterLoses() {
        val p = UnscramblePuzzle("lemon", "nolme".toList(), setOf("lemon", "melon"))
        val model = UnscrambleModel(p)
        model.tapTile(0) // "n" starts neither word
        assertTrue(model.outcome == UnscrambleModel.Outcome.LOST && model.wrongSlot == 0)
    }

    @Test fun aLossRevealsTheWord() {
        val model = UnscrambleModel(puzzle("planet"))
        assertNull(model.solution)
        spell("pl", model)
        val kept = model.slots.subList(0, 2).toList()
        val e = model.puzzle.letters.indices.first { model.puzzle.letters[it] == 'e' }
        model.tapTile(e)
        assertEquals("planet", model.solution)
        assertFalse(model.isRevealed)
        model.revealAnswer()
        assertTrue(model.isRevealed)
        assertEquals("planet", model.answer)
        assertEquals(kept, model.slots.subList(0, 2), "the correct letters stay put")
        assertEquals(6, model.slots.filterNotNull().toSet().size, "every tile used once")
        assertEquals(UnscrambleModel.Outcome.LOST, model.outcome, "showing the word doesn't change the result")
    }

    @Test fun theRevealFollowsTheAnagramThePlayerStarted() {
        val p = UnscramblePuzzle("lemon", "nolme".toList(), setOf("lemon", "melon"))
        val model = UnscrambleModel(p)
        spell("me", model)
        model.tapTile(0) // "n" can't follow "me"
        assertEquals("melon", model.solution)
        model.revealAnswer()
        assertEquals("melon", model.answer)
    }

    @Test fun noRevealUnlessLost() {
        val model = UnscrambleModel(puzzle("planet"))
        spell("pla", model)
        model.revealAnswer()
        assertTrue(!model.isRevealed && model.answer == "pla")
    }
}
