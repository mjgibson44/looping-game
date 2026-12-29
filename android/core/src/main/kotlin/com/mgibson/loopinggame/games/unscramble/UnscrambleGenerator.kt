package com.mgibson.loopinggame.games.unscramble

import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier

/** One word to unscramble. `letters` are the tiles in their scrambled order; a tile's index is its id. */
data class UnscramblePuzzle(
    val word: String,
    val letters: List<Char>,
    /** Every listed word that uses exactly these letters (the word itself included). Any of them wins. */
    val accepted: Set<String>,
) {
    val length: Int get() = letters.size
    val scrambled: String get() = letters.joinToString("")
}

object UnscrambleGenerator {
    data class Settings(val length: Int, val bands: List<UnscrambleWords.Band>)

    // Tuning table (one row per difficulty tier)

    /** Per-tier settings. Edit here to tune. */
    fun settings(tier: Tier): Settings {
        val core = UnscrambleWords.Band.CORE
        val extra = UnscrambleWords.Band.EXTRA
        //                    letters  word bands
        return tier.pick(
            /* tier 1 */ Settings(4, listOf(core, extra)),
            /* tier 2 */ Settings(5, listOf(core)),
            /* tier 3 */ Settings(5, listOf(core, extra)),
            /* tier 4 */ Settings(6, listOf(core, extra)),
            /* tier 5 */ Settings(7, listOf(core)),
            /* tier 6 */ Settings(7, listOf(core, extra)),
        )
    }

    fun settings(difficulty: Double): Settings = settings(Tier.of(difficulty))

    fun pool(settings: Settings): List<String> = settings.bands.flatMap { UnscrambleWords.words(settings.length, it) }

    fun make(difficulty: Double, rng: SeededRNG): UnscramblePuzzle {
        val pool = pool(settings(difficulty))
        val word = pool[rng.nextInt(pool.size)]
        return make(word, rng)
    }

    /** Scrambles `word`, trying shuffles until one gives nothing away (see [isFairScramble]). */
    fun make(word: String, rng: SeededRNG): UnscramblePuzzle {
        val accepted = UnscrambleWords.anagrams(word)
        val original = word.toList()
        var letters = original
        for (attempt in 0 until 500) {
            letters = shuffled(original, rng)
            if (isFairScramble(letters, accepted)) break
        }
        if (!isFairScramble(letters, accepted)) {
            // Unreachable for the listed words; a rotation at least never reads as the answer.
            letters = original.drop(1) + original[0]
        }
        return UnscramblePuzzle(word, letters, accepted)
    }

    /**
     * A scramble is fair when it isn't an accepted word, starts differently from every accepted word
     * (so the first two letters are never both right), ends differently too, and leaves at most a
     * third of the letters in their right place.
     */
    fun isFairScramble(letters: List<Char>, accepted: Set<String>): Boolean {
        if (accepted.contains(letters.joinToString(""))) return false
        for (answer in accepted) {
            val target = answer.toList()
            if (commonPrefix(letters, target) > 1) return false
            if (letters.lastOrNull() == target.lastOrNull()) return false
            val inPlace = letters.zip(target).count { it.first == it.second }
            if (inPlace > letters.size / 3) return false
        }
        return true
    }

    fun commonPrefix(a: List<Char>, b: List<Char>): Int = a.zip(b).takeWhile { it.first == it.second }.size

    /** Fisher–Yates from the back, as iOS has it here (the standard library's shuffle walks from the front). */
    private fun shuffled(letters: List<Char>, rng: SeededRNG): List<Char> {
        val result = letters.toMutableList()
        for (i in result.lastIndex downTo 1) {
            val j = rng.nextInt(0..i)
            result[i] = result[j].also { result[j] = result[i] }
        }
        return result
    }
}
