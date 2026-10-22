package com.mgibson.loopinggame.games.deer

import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import com.mgibson.loopinggame.core.lerp

/** One drive: when the deer jumps out, how long there is to brake, and which verge it comes from. */
data class DeerPuzzle(
    /** Seconds of driving before the deer appears. */
    val deerAt: Double,
    /** Seconds from the deer appearing to it reaching the car: the time there is to react. */
    val window: Double,
    /** The deer runs in from the left; otherwise from the right. */
    val fromLeft: Boolean,
)

object DeerGenerator {
    // Tier table (tune here)
    //
    // | Tier | Reaction window |
    // |------|-----------------|
    // | 1    | 350ms           |
    // | 2    | 325ms           |
    // | 3    | 300ms           |
    // | 4    | 275ms           |
    // | 5    | 250ms           |
    // | 6    | 230ms           |
    //
    // The car drives faster as the window shrinks (the deer always appears the same distance ahead),
    // so the higher tiers look harder too.
    fun window(tier: Tier): Double = tier.pick(0.35, 0.325, 0.3, 0.275, 0.25, 0.23)

    /** Seconds of driving before the deer, so the moment can't be anticipated. */
    val delay: ClosedFloatingPointRange<Double> = 1.0..3.2

    fun make(difficulty: Double, rng: SeededRNG): DeerPuzzle = DeerPuzzle(
        deerAt = lerp(delay.start, delay.endInclusive, rng.unit()),
        window = window(Tier.of(difficulty)),
        fromLeft = rng.chance(0.5),
    )
}
