package com.mgibson.loopinggame.core

enum class PadSymbol { DIAMOND, SQUARE, CIRCLE, TRIANGLE }

/** One key on the number pad: a digit or a shape. */
sealed class PadToken {
    data class Digit(val value: Int) : PadToken()
    data class Symbol(val symbol: PadSymbol) : PadToken()
}

/**
 * A number typed one digit at a time against a known answer. Each digit is checked as it's typed: a
 * wrong digit fails straight away, and the last right digit completes the answer, so there's no
 * Confirm key.
 */
object DigitAnswer {
    enum class Verdict {
        /** Every digit so far is right, but there are more to type. */
        PARTIAL,
        CORRECT,
        WRONG,
    }

    fun check(entry: List<PadToken>, answer: Int): Verdict {
        val expected = answer.toString()
        if (entry.size > expected.length) return Verdict.WRONG
        for ((token, character) in entry.zip(expected.toList())) {
            if (token !is PadToken.Digit || token.value.toString() != character.toString()) return Verdict.WRONG
        }
        return if (entry.size == expected.length) Verdict.CORRECT else Verdict.PARTIAL
    }
}
