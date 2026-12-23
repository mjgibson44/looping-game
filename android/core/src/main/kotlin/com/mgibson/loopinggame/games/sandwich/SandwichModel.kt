package com.mgibson.loopinggame.games.sandwich

import kotlin.math.max

/**
 * Study phase: the finished sandwich is on screen for `studyDuration`, driven by [step].
 * Build phase: it's hidden and the player taps the fillings in order from the bottom bun up.
 * The top bun goes on by itself after the last filling. A wrong ingredient loses.
 */
class SandwichModel(
    val puzzle: SandwichPuzzle,
    /** The study phase lasts until [startEarly] (Puzzle Precision), with no time limit. */
    val untimedStudy: Boolean = false,
) {
    enum class Phase { STUDYING, BUILDING }
    enum class Outcome { PLAYING, WON, LOST }

    var elapsed = 0.0
        private set
    var phase = Phase.STUDYING
        private set
    var built: List<SandwichIngredient> = emptyList()
        private set
    /** The ingredient tapped out of order, if the round was lost that way. */
    var wrong: SandwichIngredient? = null
        private set
    var outcome = Outcome.PLAYING
        private set

    /** 1 when the sandwich first appears, falling to 0 when it's taken apart. */
    val studyRemainingFraction: Double
        get() = if (phase != Phase.STUDYING) 0.0 else max(0.0, 1 - elapsed / puzzle.studyDuration)

    fun step(dt: Double) {
        if (phase != Phase.STUDYING) return
        elapsed += dt
        if (!untimedStudy && elapsed >= puzzle.studyDuration) phase = Phase.BUILDING
    }

    /** The player is ready before the study time runs out. */
    fun startEarly() {
        if (phase == Phase.STUDYING) phase = Phase.BUILDING
    }

    fun tap(ingredient: SandwichIngredient) {
        if (phase != Phase.BUILDING || outcome != Outcome.PLAYING) return
        if (ingredient == puzzle.layers[built.size]) {
            built = built + ingredient
            if (built.size == puzzle.layers.size) outcome = Outcome.WON
        } else {
            wrong = ingredient
            outcome = Outcome.LOST
        }
    }
}
