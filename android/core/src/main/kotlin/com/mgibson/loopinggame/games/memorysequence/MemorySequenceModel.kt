package com.mgibson.loopinggame.games.memorysequence

import com.mgibson.loopinggame.core.PadToken
import kotlin.math.max

/**
 * Show phase: the whole sequence is on screen for `studyDuration`, driven by [step].
 * Input phase: the sequence is hidden and the player re-enters it. Wins the moment the entry
 * equals the sequence; loses if a full-length entry is wrong.
 */
class MemorySequenceModel(
    val puzzle: MemorySequencePuzzle,
    /** The study phase lasts until [startEarly] (Puzzle Precision), with no time limit. */
    val untimedStudy: Boolean = false,
) {
    enum class Phase { SHOWING, INPUT }
    enum class Outcome { PLAYING, WON, LOST }

    var elapsed: Double = 0.0
        private set
    var phase: Phase = Phase.SHOWING
        private set
    var entry: List<PadToken> = emptyList()
        private set
    var outcome: Outcome = Outcome.PLAYING
        private set

    /** 1 when the sequence first appears, falling to 0 when it's hidden. */
    val studyRemainingFraction: Double
        get() {
            if (phase != Phase.SHOWING) return 0.0
            return max(0.0, 1 - elapsed / puzzle.studyDuration)
        }

    fun step(dt: Double) {
        if (phase != Phase.SHOWING) return
        elapsed += dt
        if (!untimedStudy && elapsed >= puzzle.studyDuration) phase = Phase.INPUT
    }

    /** The player is ready before the study time runs out: hide the sequence and start input. */
    fun startEarly() {
        if (phase != Phase.SHOWING) return
        phase = Phase.INPUT
    }

    fun enter(token: PadToken) {
        if (phase != Phase.INPUT || outcome != Outcome.PLAYING || entry.size >= puzzle.tokens.size) return
        entry = entry + token
        if (entry == puzzle.tokens) {
            outcome = Outcome.WON
        } else if (entry.size == puzzle.tokens.size) {
            outcome = Outcome.LOST
        }
    }

    fun delete() {
        if (phase != Phase.INPUT || outcome != Outcome.PLAYING || entry.isEmpty()) return
        entry = entry.dropLast(1)
    }
}
