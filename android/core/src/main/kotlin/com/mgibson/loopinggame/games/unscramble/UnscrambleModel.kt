package com.mgibson.loopinggame.games.unscramble

/**
 * Tapping a scrambled tile moves it into the next answer slot. Every tap must continue the word (or an
 * accepted anagram): a letter out of sequence is placed in red and loses the round at once. Filling
 * every slot can only spell an accepted word, so it wins. After a loss the view calls [revealAnswer]
 * so the player sees the word before the round ends.
 */
class UnscrambleModel(val puzzle: UnscramblePuzzle) {
    enum class Outcome { PLAYING, WON, LOST }

    /** The tile id in each answer slot, left to right; null for an empty slot. */
    var slots: List<Int?> = List(puzzle.length) { null }
        private set
    var outcome: Outcome = Outcome.PLAYING
        private set
    /** The answer slot holding the letter that lost the round, if one did. */
    var wrongSlot: Int? = null
        private set
    /** True once a lost round shows the answer in the slots. */
    var isRevealed = false
        private set

    /** Whether the scrambled tile `tile` has been moved up into the answer. */
    fun isPlaced(tile: Int): Boolean = slots.contains(tile)

    /** The letters in the answer row so far (empty slots skipped). */
    val answer: String get() = slots.filterNotNull().map { puzzle.letters[it] }.joinToString("")

    /**
     * Moves a scrambled tile up into the next slot. A letter that no accepted word continues with loses
     * the round. Returns false if nothing happened.
     */
    fun tapTile(tile: Int): Boolean {
        if (outcome != Outcome.PLAYING || tile !in puzzle.letters.indices || isPlaced(tile)) return false
        val slot = slots.indexOf(null)
        if (slot < 0) return false
        val attempt = answer + puzzle.letters[tile]
        slots = slots.toMutableList().also { it[slot] = tile }
        if (puzzle.accepted.none { it.startsWith(attempt) }) {
            wrongSlot = slot
            outcome = Outcome.LOST
        } else if (!slots.contains(null)) {
            outcome = Outcome.WON
        }
        return true
    }

    /**
     * The accepted word that continues the letters placed before the wrong one, preferring the
     * generated word. Null until the round is lost.
     */
    val solution: String?
        get() {
            val wrong = wrongSlot
            if (outcome != Outcome.LOST || wrong == null) return null
            val prefix = slots.subList(0, wrong).filterNotNull().map { puzzle.letters[it] }.joinToString("")
            if (puzzle.word.startsWith(prefix)) return puzzle.word
            return puzzle.accepted.sorted().firstOrNull { it.startsWith(prefix) } ?: puzzle.word
        }

    /**
     * After a loss, moves every tile into the slot that spells [solution]. The correct letters already
     * placed stay where they are.
     */
    fun revealAnswer() {
        val wrong = wrongSlot ?: return
        val solution = solution ?: return
        if (outcome != Outcome.LOST || isRevealed) return
        val answer: MutableList<Int?> = (slots.subList(0, wrong) + List(puzzle.length - wrong) { null }).toMutableList()
        val free = puzzle.letters.indices.filter { !answer.contains(it) }.toMutableList()
        for (slot in wrong until puzzle.length) {
            val index = free.indexOfFirst { puzzle.letters[it] == solution[slot] }
            if (index < 0) return
            answer[slot] = free.removeAt(index)
        }
        slots = answer
        isRevealed = true
    }

    companion object {
        /** Seconds between the end of the round and reporting it. It counts against the bank. */
        const val WIN_HOLD = 0.4
        const val LOSE_HOLD = 2.0
        /** Seconds after a loss before the tiles move to spell the answer (the wrong letter shakes first). */
        const val REVEAL_DELAY = 0.5
    }
}
