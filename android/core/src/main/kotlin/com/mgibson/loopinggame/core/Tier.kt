package com.mgibson.loopinggame.core

/**
 * Difficulty tiers. The run moves up a tier as the streak grows; every game reads its settings from
 * the current tier.
 */
enum class Tier(val rawValue: Int) {
    ONE(1), TWO(2), THREE(3), FOUR(4), FIVE(5), SIX(6);

    /** Representative 0...1 difficulty for this tier, passed to games as `ctx.difficulty`. */
    val difficulty: Double
        get() = pick(0.2, 0.36, 0.52, 0.68, 0.84, 1.0)

    /** Seconds a loss costs. It grows with the tier so a run at the top tiers ends sooner. */
    val failurePenalty: Double
        get() = pick(8.0, 9.0, 10.0, 11.0, 12.0, 13.0)

    /**
     * Share of a game's reward a win pays at this tier. It never drops below 0.8, so a fixed-length
     * game (at most `reward - 3` seconds long) still adds more time than it took.
     */
    val rewardScale: Double
        get() = pick(1.0, 0.96, 0.92, 0.88, 0.84, 0.8)

    /** What a win of a game with this base reward adds at this tier, in whole seconds. */
    fun reward(base: Double): Double = (base * rewardScale).roundedAway()

    /** Picks the value for this tier: `tier.pick(t1, t2, t3, t4, t5, t6)`. */
    fun <T> pick(one: T, two: T, three: T, four: T, five: T, six: T): T = when (this) {
        ONE -> one
        TWO -> two
        THREE -> three
        FOUR -> four
        FIVE -> five
        SIX -> six
    }

    companion object {
        /**
         * Wins in this run needed to reach each tier. The gaps start at 8 and grow by 2 a tier
         * (8, 10, 12, 14, 16).
         */
        val thresholds: Map<Tier, Int> = mapOf(ONE to 0, TWO to 8, THREE to 18, FOUR to 30, FIVE to 44, SIX to 60)

        fun forScore(score: Int): Tier = entries.lastOrNull { score >= thresholds.getValue(it) } ?: ONE

        fun fromRaw(value: Int): Tier? = entries.firstOrNull { it.rawValue == value }

        /** The tier a 0...1 difficulty falls in (inverse of `difficulty`). Swift's `Tier(difficulty:)`. */
        fun of(difficulty: Double): Tier = when {
            difficulty < 0.28 -> ONE
            difficulty < 0.44 -> TWO
            difficulty < 0.60 -> THREE
            difficulty < 0.76 -> FOUR
            difficulty < 0.92 -> FIVE
            else -> SIX
        }
    }
}

/**
 * How hard a run is right now. Levels 1...6 are the tiers; the one-life dailies and Practice go past 6
 * ([DailyKind.level]). Past 6 there are no harder settings to read, so every game keeps its tier 6
 * settings and the whole game runs faster, while a win pays less and a loss costs more. It is shown to
 * the player as "Tier 7", "Tier 8"...
 */
class RunLevel(number: Int) : Comparable<RunLevel> {
    constructor(tier: Tier) : this(tier.rawValue)

    /** 1...[TOP]. */
    val number: Int = number.coerceIn(1, TOP)

    /** The tier the games read their settings from. */
    val tier: Tier get() = Tier.fromRaw(number.coerceAtMost(Tier.SIX.rawValue)) ?: Tier.SIX

    /** Steps past tier 6. */
    val over: Int get() = (number - Tier.SIX.rawValue).coerceAtLeast(0)

    /** How fast every game's clock runs: 8% faster for each step past tier 6. */
    val speed: Double get() = 1 + 0.08 * over

    /**
     * Share of a game's reward a win pays. Past tier 6 it keeps dropping 4% a step, to 60% at the
     * least. A fixed-length game is at most `reward - 3` seconds long and runs `speed` times faster, so
     * a win still adds more time than it took.
     */
    val rewardScale: Double get() = maxOf(0.6, tier.rewardScale - 0.04 * over)

    fun reward(base: Double): Double = (base * rewardScale).roundedAway()

    /** Seconds a loss costs: a second more for each step past tier 6. */
    val failurePenalty: Double get() = tier.failurePenalty + over

    override fun compareTo(other: RunLevel): Int = number.compareTo(other.number)
    override fun equals(other: Any?): Boolean = other is RunLevel && other.number == number
    override fun hashCode(): Int = number
    override fun toString(): String = "RunLevel($number)"

    companion object {
        /** The highest level: tier 6 at about one and a half times the speed. */
        const val TOP = 12
    }
}

/** Maps progress in a run to a 0...1 difficulty via the tier. */
object DifficultyCurve {
    /** Tier 1's difficulty. */
    val baseline: Double = Tier.ONE.difficulty

    fun difficulty(forScore: Int): Double = Tier.forScore(forScore).difficulty
}
