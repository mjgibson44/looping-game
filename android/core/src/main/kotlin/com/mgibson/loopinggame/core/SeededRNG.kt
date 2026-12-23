package com.mgibson.loopinggame.core

import kotlin.math.abs
import kotlin.math.floor

/**
 * Deterministic SplitMix64 generator. Every puzzle generator takes one of these so a puzzle can be
 * reproduced from its seed (debugging, tests, practice mode). The state is a [Long] used as an
 * unsigned 64-bit value: the arithmetic wraps exactly like Swift's `&+` and `&*`.
 */
class SeededRNG(seed: Long) {
    private var state: Long = seed

    /** The next raw 64 bits (read them as unsigned). */
    fun next(): Long {
        state += -0x61c8864680b583ebL // 0x9E3779B97F4A7C15
        var z = state
        z = (z xor (z ushr 30)) * -0x40a7b892e31b1a47L // 0xBF58476D1CE4E5B9
        z = (z xor (z ushr 27)) * -0x6b2fb644ecceee15L // 0x94D049BB133111EB
        return z xor (z ushr 31)
    }

    /**
     * `next() % bound` with the 64 bits read as unsigned. Only for code whose Swift says
     * `rng.next() % UInt64(bound)`; `Int.random(in: 0..<bound)` is [nextInt], which draws differently.
     */
    fun nextModulo(bound: Int): Int {
        require(bound > 0) { "bound must be positive" }
        return java.lang.Long.remainderUnsigned(next(), bound.toLong()).toInt()
    }

    /**
     * Uniform in `0 until bound`, exactly as Swift's standard library draws it (`next(upperBound:)`,
     * Lemire's nearly divisionless method: the high half of a 128-bit product, with a rare redraw).
     * [nextInt], [pick] and [shuffle] are built on it, so the same seed gives the same puzzle on iOS
     * and Android. `parity/` checks that; don't swap in Kotlin's own shuffles or ranges.
     */
    private fun nextUpTo(bound: Long): Long {
        require(bound in 1..0xFFFF_FFFFL) { "bound must be positive and fit 32 bits" }
        var random = next()
        var low = random * bound
        if (java.lang.Long.compareUnsigned(low, bound) < 0) {
            val threshold = java.lang.Long.remainderUnsigned(-bound, bound)
            while (java.lang.Long.compareUnsigned(low, threshold) < 0) {
                random = next()
                low = random * bound
            }
        }
        return unsignedHigh(random, bound)
    }

    /**
     * The high 64 bits of `a * b`, with `a` read as unsigned and `b` below 2^32. (By hand, since
     * `Math.multiplyHigh` needs Android 12.)
     */
    private fun unsignedHigh(a: Long, b: Long): Long =
        ((a ushr 32) * b + ((a and 0xFFFF_FFFFL) * b ushr 32)) ushr 32

    /** A uniform Int in [range], bit-identical to Swift's `Int.random(in:using:)`. */
    fun nextInt(range: IntRange): Int {
        require(!range.isEmpty()) { "range must not be empty" }
        return (range.first + nextUpTo(range.last.toLong() - range.first + 1)).toInt()
    }

    /** Uniform in `0 until bound`, bit-identical to Swift's `Int.random(in: 0..<bound, using:)`. */
    fun nextInt(bound: Int): Int = nextUpTo(bound.toLong()).toInt()

    /** Uniform Double in 0 until 1. */
    fun unit(): Double = (next() ushr 11).toDouble() / (1L shl 53).toDouble()

    fun chance(probability: Double): Boolean = unit() < probability

    /** A random element, bit-identical to Swift's `randomElement(using:)`. */
    fun <T> pick(list: List<T>): T = list[nextInt(list.indices)]

    /** Shuffles in place, bit-identical to Swift's `shuffle(using:)` (which walks from the front). */
    fun <T> shuffle(list: MutableList<T>) {
        for (i in 0 until list.size - 1) {
            val j = i + nextInt(0 until list.size - i)
            val tmp = list[i]
            list[i] = list[j]
            list[j] = tmp
        }
    }

    fun <T> shuffled(list: List<T>): List<T> = list.toMutableList().also { shuffle(it) }

    /** A copy with the same state, for code that copied a Swift `SeededRNG` value. */
    fun copy(): SeededRNG = SeededRNG(0).also { it.state = state }
}

/** Linear interpolation used for mapping `difficulty` (0...1) to game parameters. `t` is clamped. */
fun lerp(a: Double, b: Double, t: Double): Double = a + (b - a) * t.coerceIn(0.0, 1.0)

/** Linear interpolation that rounds to the nearest integer. */
fun lerp(a: Int, b: Int, t: Double): Int = lerp(a.toDouble(), b.toDouble(), t).roundedAway().toInt()

/**
 * Swift's `rounded()`: to the nearest whole number, halves away from zero. (Kotlin's `round` rounds
 * halves to even, so `round(2.5)` is 2.0; this gives 3.0 like Swift.)
 */
fun Double.roundedAway(): Double = if (this < 0) -floor(-this + 0.5) else floor(this + 0.5)

/** Swift's `Int(x.rounded())`. */
fun Double.roundToIntAway(): Int = roundedAway().toInt()

/** True when two doubles are within [tolerance]. */
fun Double.near(other: Double, tolerance: Double = 1e-9): Boolean = abs(this - other) <= tolerance
