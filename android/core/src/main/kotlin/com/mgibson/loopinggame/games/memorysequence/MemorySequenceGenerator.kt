package com.mgibson.loopinggame.games.memorysequence

import com.mgibson.loopinggame.core.PadSymbol
import com.mgibson.loopinggame.core.PadToken
import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import kotlin.math.ceil
import kotlin.math.max
import kotlin.math.min

data class MemorySequencePuzzle(
    val tokens: List<PadToken>,
    /** Seconds the whole sequence stays on screen before it's hidden. */
    val studyDuration: Double,
) {
    /** Number of tokens to memorize (varies by tier). */
    val length: Int get() = tokens.size
}

object MemorySequenceGenerator {
    /** The one shape used as a separator. The pad shows a single key for it. */
    val separator = PadSymbol.TRIANGLE
    val alphabet: List<PadToken> = (0..9).map { PadToken.Digit(it) } + PadToken.Symbol(separator)

    /** Digits come in groups of at most this many, separated by a single shape. */
    const val MAX_GROUP = 4
    /** Longest sequence any tier produces (the view is sized for this on an iPhone SE). */
    const val MAX_LENGTH = 12

    data class Parameters(
        /** Total tokens, digits and shapes. */
        val length: Int,
        val studyDuration: Double,
    )

    /**
     * | Tier | Tokens | Study time |
     * |------|--------|------------|
     * | 1    | 7      | 5.5s       |
     * | 2    | 8      | 5.5s       |
     * | 3    | 9      | 5.0s       |
     * | 4    | 10     | 5.0s       |
     * | 5    | 11     | 5.0s       |
     * | 6    | 12     | 4.5s       |
     *
     * The full study time plus typing every token at a steady 0.4s each stays under the 10s reward
     * at every tier (the longest is tier 5: 5.0s + 4.4s). "Start typing" cuts the study time short.
     */
    fun parameters(difficulty: Double): Parameters {
        val tier = Tier.of(difficulty)
        return Parameters(
            length = tier.pick(7, 8, 9, 10, 11, 12),
            studyDuration = tier.pick(5.5, 5.5, 5.0, 5.0, 5.0, 4.5),
        )
    }

    /**
     * Group counts that fit `length` tokens: each group has 1...MAX_GROUP digits, and there is at
     * least one separator. Picks the smallest two valid counts (e.g. 3–4 groups for 10 tokens), so
     * groups stay around 2–3 digits long.
     */
    fun groupCounts(length: Int): IntRange {
        // g groups use g - 1 separators, leaving length - g + 1 digits, which must be in g...MAX_GROUP * g.
        val fewest = max(2, ceil((length + 1).toDouble() / (MAX_GROUP + 1)).toInt())
        val most = (length + 1) / 2
        return fewest..min(most, fewest + 1)
    }

    /**
     * Sequences shaped like `4821▲539▲17`: groups of 1–4 digits separated by single shapes.
     * Shapes never start or end the sequence and never sit next to each other.
     */
    fun generate(difficulty: Double, rng: SeededRNG): MemorySequencePuzzle {
        val params = parameters(difficulty)
        val length = params.length
        val groupCount = rng.nextInt(groupCounts(length))
        val digitCount = length - (groupCount - 1)

        // Random group sizes in 1...MAX_GROUP that add up to `digitCount`.
        val sizes = IntArray(groupCount) { 1 }
        var remaining = digitCount - groupCount
        while (remaining > 0) {
            val index = rng.nextInt(groupCount)
            if (sizes[index] < MAX_GROUP) {
                sizes[index] += 1
                remaining -= 1
            }
        }

        val tokens = mutableListOf<PadToken>()
        for ((groupIndex, size) in sizes.withIndex()) {
            if (groupIndex > 0) tokens.add(PadToken.Symbol(separator))
            repeat(size) {
                var digit: PadToken
                do {
                    digit = PadToken.Digit(rng.nextInt(0..9))
                    // Never three identical digits in a row.
                } while (tokens.size >= 2 && tokens[tokens.size - 1] == digit && tokens[tokens.size - 2] == digit)
                tokens.add(digit)
            }
        }
        return MemorySequencePuzzle(tokens.toList(), params.studyDuration)
    }
}
