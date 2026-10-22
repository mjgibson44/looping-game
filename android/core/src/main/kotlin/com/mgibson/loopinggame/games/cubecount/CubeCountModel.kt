package com.mgibson.loopinggame.games.cubecount

import com.mgibson.loopinggame.core.DigitAnswer
import com.mgibson.loopinggame.core.PadToken

/**
 * Type the count on the pad. Each digit is checked as it's typed ([DigitAnswer]): a wrong digit loses,
 * and the last right digit wins.
 */
class CubeCountModel(val puzzle: CubeCountPuzzle) {
    enum class Outcome { PLAYING, WON, LOST }

    var entry: List<PadToken> = emptyList()
        private set
    var outcome: Outcome = Outcome.PLAYING
        private set

    fun press(token: PadToken) {
        if (outcome != Outcome.PLAYING || token !is PadToken.Digit) return
        entry = entry + token
        outcome = when (DigitAnswer.check(entry, puzzle.count)) {
            DigitAnswer.Verdict.PARTIAL -> Outcome.PLAYING
            DigitAnswer.Verdict.CORRECT -> Outcome.WON
            DigitAnswer.Verdict.WRONG -> Outcome.LOST
        }
    }
}
