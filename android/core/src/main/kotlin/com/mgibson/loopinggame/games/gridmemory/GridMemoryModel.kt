package com.mgibson.loopinggame.games.gridmemory

import kotlin.math.max

/**
 * Study phase: the lit tiles are face up for `studyDuration`, driven by [step], or until the player
 * calls [startEarly]. The clock starts on the first step, so nothing is shown while the game loop is
 * paused.
 * Recall phase: every tile is face down and the player taps the lit ones in any order. Each correct
 * tap turns that tile back up; a wrong tap (a decoy or a tile that was never shown) loses at once.
 * Wins when every lit tile is found.
 */
class GridMemoryModel(
    val puzzle: GridMemoryPuzzle,
    /** The study phase lasts until [startEarly] (Puzzle Precision), with no time limit. */
    val untimedStudy: Boolean = false,
) {
    enum class Phase { STUDYING, RECALL }
    enum class Outcome { PLAYING, WON, LOST }

    /** What a tap did, so the view can pick its feedback. */
    enum class TapResult {
        /** Not accepted: still studying, the round is over, or the index is off the grid. */
        IGNORED,
        /** A lit tile, found for the first time. */
        FOUND,
        /** A lit tile that was already found. Harmless. */
        REPEATED,
        /** A tile that was never lit. The round is lost. */
        WRONG,
    }

    /** How a tile should be drawn. */
    enum class TileState { HIDDEN, LIT, DECOY, FOUND, WRONG, MISSED }

    private val litSet: Set<Int> = puzzle.lit.toSet()
    private val decoySet: Set<Int> = puzzle.decoys.toSet()

    var elapsed: Double = 0.0
        private set
    var phase: Phase = Phase.STUDYING
        private set
    var found: Set<Int> = emptySet()
        private set
    var wrongTile: Int? = null
        private set
    var outcome: Outcome = Outcome.PLAYING
        private set

    fun copy(): GridMemoryModel = GridMemoryModel(puzzle, untimedStudy).also {
        it.elapsed = elapsed
        it.phase = phase
        it.found = found
        it.wrongTile = wrongTile
        it.outcome = outcome
    }

    /** Decoys in another colour are part of this round. */
    val hasDecoys: Boolean get() = puzzle.decoys.isNotEmpty()

    /** The lit tiles are face up: studying, and the clock has started. */
    val isPatternVisible: Boolean get() = phase == Phase.STUDYING && elapsed > 0

    /** 1 when the tiles first appear, falling to 0 when they flip over. */
    val studyRemainingFraction: Double
        get() = if (phase != Phase.STUDYING) 0.0 else max(0.0, 1 - elapsed / puzzle.studyDuration)

    /** Lit tiles not found yet. */
    val remainingCount: Int get() = puzzle.lit.size - found.size

    fun step(dt: Double) {
        if (phase != Phase.STUDYING) return
        elapsed += dt
        if (!untimedStudy && elapsed >= puzzle.studyDuration) phase = Phase.RECALL
    }

    /**
     * The player is ready before the study time runs out: flip the tiles over and start recall. Only once
     * the tiles have been shown, so the Ready beat can't be skipped past.
     */
    fun startEarly() {
        if (!isPatternVisible) return
        phase = Phase.RECALL
    }

    fun tap(index: Int): TapResult {
        if (phase != Phase.RECALL || outcome != Outcome.PLAYING || index !in 0 until puzzle.cellCount) return TapResult.IGNORED
        if (index in found) return TapResult.REPEATED
        if (index in litSet) {
            found = found + index
            if (found.size == puzzle.lit.size) outcome = Outcome.WON
            return TapResult.FOUND
        }
        wrongTile = index
        outcome = Outcome.LOST
        return TapResult.WRONG
    }

    fun state(index: Int): TileState {
        if (index == wrongTile) return TileState.WRONG
        if (index in found) return TileState.FOUND
        if (index in decoySet) return if (isPatternVisible) TileState.DECOY else TileState.HIDDEN
        if (index !in litSet) return TileState.HIDDEN
        if (isPatternVisible) return TileState.LIT
        if (outcome == Outcome.LOST) return TileState.MISSED
        return TileState.HIDDEN
    }
}
