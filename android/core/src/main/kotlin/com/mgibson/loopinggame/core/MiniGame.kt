package com.mgibson.loopinggame.core

enum class MiniGameID(val rawValue: String) {
    CUBE_COUNT("cubeCount"),
    MEMORY_SEQUENCE("memorySequence"),
    GRID_MATH("gridMath"),
    PICTURE_SELECT("pictureSelect"),
    STACKER("stacker"),
    TETRIS_PLACEMENT("tetrisPlacement"),
    JUMPER("jumper"),
    TARGET_PRACTICE("targetPractice"),
    SPOT_DIFFERENCE("spotDifference"),
    SPACESHIP_DEFENSE("spaceshipDefense"),
    ICE_COLD_BEER("iceColdBeer"),
    ROAD_CROSSING("roadCrossing"),
    NUMBER_ORDER("numberOrder"),
    BASEBALL("baseball"),
    ISLAND_GOLF("islandGolf"),
    SANDWICH("sandwich"),
    PATHFINDER("pathfinder"),
    PIANO("piano"),
    FLASH_COUNT("flashCount"),
    GRID_MEMORY("gridMemory"),
    SKI("ski"),
    BRICKS("bricks"),
    UNSCRAMBLE("unscramble"),
    FLUTTER("flutter"),
    ECHO("echo"),
    BEAT_TAP("beatTap"),
    LEDGES("ledges"),
    DEER("deer"),
    INNER_CLOCK("innerClock"),
    FLURRY("flurry"),
    KEEP_COUNT("keepCount");

    companion object {
        fun fromRaw(raw: String): MiniGameID? = entries.firstOrNull { it.rawValue == raw }
    }
}

enum class MiniGameResult { SUCCESS, FAILURE }

/** Rule changes the run's mode makes to a game. A game that has nothing to change ignores them. */
data class MiniGameRules(
    /**
     * Bonus targets and finishing bonuses are offered. Off where there's no time bank to pay them into
     * (the Lives style): hide bonus targets and hints and never call `bonus`.
     */
    val bonuses: Boolean = true,
    /**
     * Lives Expert's harsher rules. Stacker: a block that reaches the far edge without being dropped
     * loses. Ice Cold Beer: fire rises from the bottom and burns the ball if it catches it.
     */
    val hardcore: Boolean = false,
    /** Expert difficulty (Timed or Lives). Stacker: the block doesn't bounce back. */
    val expert: Boolean = false,
    /**
     * Points scoring: the game is scored by how well it was played, not just won or lost. A game with
     * its own measure reports it with `MiniGameContext.score` right before it finishes.
     */
    val scored: Boolean = false,
    /**
     * Puzzle Precision: a game with something to memorize leaves it up until the player taps to start
     * answering (Memory Sequence, Sandwich, Grid Memory), with no study bar.
     */
    val untimedStudy: Boolean = false,
) {
    companion object {
        val standard = MiniGameRules()
    }
}

/** Everything a mini game receives from the run (or practice mode). */
class MiniGameContext(
    /** 0.0 (easiest) ... 1.0 (hardest). Games map this onto their own parameters. */
    val difficulty: Double,
    /** Seed for this round's puzzle. Use `makeRNG()` and never the system RNG for layout decisions. */
    val seed: Long,
    /** Report the outcome. Safe to call more than once; only the first call counts. */
    val finish: (MiniGameResult) -> Unit,
    /** Take time from the bank without ending the game. */
    val penalize: (Double) -> Unit,
    /**
     * Earn bonus seconds without ending the game (a bonus target hit, a perfect round). Call it the
     * moment the bonus is earned; it plays the bonus sound. The seconds are paid only if the game is
     * then won, so award a finishing bonus before calling `finish(SUCCESS)`.
     */
    val bonus: (Double) -> Unit = {},
    val rules: MiniGameRules = MiniGameRules.standard,
    /**
     * Points scoring: how well the game was played, 0...1, reported right before `finish`. On a win
     * it's the quality of the win (1 is perfect); on a loss, how far the player got before losing.
     */
    val score: (Double) -> Unit = {},
) {
    fun makeRNG(): SeededRNG = SeededRNG(seed)

    val tier: Tier get() = Tier.of(difficulty)
}

/** A game's identity, name and reward. The Compose view for each game is looked up by [id] in the UI. */
data class MiniGameInfo(
    val id: MiniGameID,
    val title: String,
    /** Seconds added to the time bank on success. */
    val reward: Double,
    /**
     * Hides the run's clock while the game is on screen, for a game where the clock would give the answer
     * away (Inner Clock).
     */
    val hidesClock: Boolean = false,
)
