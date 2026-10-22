package com.mgibson.loopinggame.games.baseball

import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import com.mgibson.loopinggame.core.Vec2
import com.mgibson.loopinggame.core.lerp

/**
 * One at-bat. Field coordinates are top-down and abstract: x 0...1 left to right, y 0...1 from the
 * pitcher (top) to the plate (bottom).
 */
data class BaseballPuzzle(
    /** Enough pitches for the longest possible at-bat (every hit but the last plus every strike). */
    val pitches: List<Pitch>,
    /** Hits needed to win. */
    val hitsNeeded: Int,
    /** Strikes that end the at-bat. */
    val strikesAllowed: Int,
    /** The bat's contact moment must be within this many seconds of the ball's arrival. */
    val window: Double,
) {
    data class Pitch(
        val kind: Kind,
        /**
         * Seconds of windup before the ball leaves the pitcher's hand. Varies so the release can't be
         * timed from the start of the pitch.
         */
        val windup: Double,
        /** Seconds from release until the ball reaches the contact point. */
        val travel: Double,
        /** Sideways drift at the contact point (curveballs). Cosmetic: the swing covers the plate. */
        val drift: Double,
    ) {
        enum class Kind { FASTBALL, CHANGEUP, CURVE }

        /** Pitch-clock time at which the ball reaches the contact point. */
        val arrival: Double get() = windup + travel
    }

    companion object {
        val releasePoint = Vec2(0.5, 0.16)
        /** Where the bat meets the ball, just in front of the plate. */
        const val CONTACT_Y = 0.8
        const val PLATE_Y = 0.86
        /** The pitch is over once the ball reaches the catcher. */
        const val CATCHER_Y = 0.98
    }
}

object BaseballGenerator {
    data class Settings(
        val hitsNeeded: Int,
        /** Seconds from release to the contact point for a fastball. */
        val fastball: ClosedFloatingPointRange<Double>,
        /** Share of pitches that are changeups, which travel `CHANGEUP_FACTOR` times slower. */
        val changeupChance: Double,
        /** Share of pitches that curve sideways (cosmetic, but distracting). */
        val curveChance: Double,
        /**
         * Timing window in seconds either side of perfect for a fair hit. Contact up to
         * `BaseballModel.FOUL_WINDOW_FACTOR` times further off fouls the ball away.
         */
        val window: Double,
        /** Extra windup on the first pitch, to get oriented. That pitch is always a fastball. */
        val firstWindup: Double = 0.0,
    )

    const val STRIKES_ALLOWED = 3
    val windup = 0.45..0.85
    const val CHANGEUP_FACTOR = 1.4
    val curveDrift = 0.06..0.12

    /** Per-tier settings. Edit here to tune. Tiers 1 and 2 open with a slower windup and a fastball. */
    fun settings(tier: Tier): Settings =
        //        hits  fastball      changeups  curves  window  first windup
        tier.pick(
            Settings(1, 0.66..0.8, 0.0, 0.0, 0.055, 0.8),
            Settings(1, 0.56..0.7, 0.25, 0.0, 0.047, 0.5),
            Settings(1, 0.46..0.6, 0.35, 0.3, 0.038),
            Settings(1, 0.4..0.52, 0.4, 0.4, 0.034),
            Settings(1, 0.38..0.49, 0.45, 0.45, 0.031),
            Settings(1, 0.37..0.46, 0.5, 0.5, 0.028),
        )

    fun settings(difficulty: Double): Settings = settings(Tier.of(difficulty))

    fun make(difficulty: Double, rng: SeededRNG): BaseballPuzzle {
        val settings = settings(difficulty)
        val count = settings.hitsNeeded + STRIKES_ALLOWED - 1
        val pitches = MutableList(count) { pitch(settings, rng) }
        if (settings.firstWindup > 0) {
            val first = pitches[0]
            val travel = if (first.kind == BaseballPuzzle.Pitch.Kind.CHANGEUP) first.travel / CHANGEUP_FACTOR else first.travel
            pitches[0] = BaseballPuzzle.Pitch(BaseballPuzzle.Pitch.Kind.FASTBALL, first.windup + settings.firstWindup, travel, 0.0)
        }
        return BaseballPuzzle(pitches, settings.hitsNeeded, STRIKES_ALLOWED, settings.window)
    }

    /** One pitch from a tier's settings. */
    fun pitch(settings: Settings, rng: SeededRNG): BaseballPuzzle.Pitch {
        val windupTime = lerp(windup.start, windup.endInclusive, rng.unit())
        var travel = lerp(settings.fastball.start, settings.fastball.endInclusive, rng.unit())
        var kind = BaseballPuzzle.Pitch.Kind.FASTBALL
        var drift = 0.0
        if (rng.chance(settings.changeupChance)) {
            kind = BaseballPuzzle.Pitch.Kind.CHANGEUP
            travel *= CHANGEUP_FACTOR
        } else if (rng.chance(settings.curveChance)) {
            kind = BaseballPuzzle.Pitch.Kind.CURVE
            drift = (if (rng.chance(0.5)) 1.0 else -1.0) * lerp(curveDrift.start, curveDrift.endInclusive, rng.unit())
        }
        return BaseballPuzzle.Pitch(kind, windupTime, travel, drift)
    }
}
