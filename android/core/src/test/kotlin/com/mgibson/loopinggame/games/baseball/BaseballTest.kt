package com.mgibson.loopinggame.games.baseball

import com.mgibson.loopinggame.core.MiniGameID
import com.mgibson.loopinggame.core.MiniGameRegistry
import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotEquals
import kotlin.test.assertTrue
import kotlin.test.fail

class BaseballTest {
    private val difficulties = listOf(0.2, 0.36, 0.52, 0.68, 0.84, 1.0) // one per tier
    private val dt = 1.0 / 120

    private fun puzzle(seed: Long, difficulty: Double): BaseballPuzzle =
        BaseballGenerator.make(difficulty, SeededRNG(seed))

    /** Swings so the contact moment lands `offset` seconds after the ball arrives. */
    private fun play(puzzle: BaseballPuzzle, offset: Double = 0.0): BaseballModel {
        val model = BaseballModel(puzzle)
        var steps = 0
        while (model.outcome == BaseballModel.Outcome.PLAYING && steps < 120 * 60) {
            if (model.canSwing && model.pitchTime >= model.pitch.arrival - BaseballModel.CONTACT_DELAY + offset) {
                model.swing()
            }
            model.step(dt)
            steps++
        }
        return model
    }

    // Generator

    @Test fun generatorIsDeterministic() {
        assertEquals(puzzle(5, 1.0), puzzle(5, 1.0))
        assertNotEquals(puzzle(5, 1.0), puzzle(6, 1.0))
    }

    @Test fun tierTableMatchesSpec() {
        val rows = Tier.entries.map { BaseballGenerator.settings(it) }
        assertEquals(listOf(1, 1, 1, 1, 1, 1), rows.map { it.hitsNeeded })
        assertEquals(listOf(0.055, 0.047, 0.038, 0.034, 0.031, 0.028), rows.map { it.window })
        assertEquals(listOf(0.0, 0.25, 0.35, 0.4, 0.45, 0.5), rows.map { it.changeupChance })
        assertEquals(listOf(0.8, 0.5, 0.0, 0.0, 0.0, 0.0), rows.map { it.firstWindup })
        assertEquals(listOf(0.0, 0.0, 0.3, 0.4, 0.45, 0.5), rows.map { it.curveChance })
        val uppers = rows.map { it.fastball.endInclusive }
        assertEquals(uppers.sortedDescending(), uppers, "pitches get faster")
    }

    @Test fun pitchesAreHittable() {
        for (difficulty in difficulties) {
            val settings = BaseballGenerator.settings(difficulty)
            for (seed in 0L until 500L) {
                val p = puzzle(seed, difficulty)
                assertEquals(p.hitsNeeded + p.strikesAllowed - 1, p.pitches.size)
                assertEquals(3, p.strikesAllowed)
                for ((index, pitch) in p.pitches.withIndex()) {
                    val extra = if (index == 0) settings.firstWindup else 0.0
                    assertTrue(pitch.windup - extra in BaseballGenerator.windup)
                    if (index == 0 && extra > 0) assertEquals(BaseballPuzzle.Pitch.Kind.FASTBALL, pitch.kind, "a straight first pitch")
                    when (pitch.kind) {
                        BaseballPuzzle.Pitch.Kind.CHANGEUP -> {
                            val base = pitch.travel / BaseballGenerator.CHANGEUP_FACTOR
                            assertTrue(base >= settings.fastball.start - 1e-9 && base <= settings.fastball.endInclusive + 1e-9)
                        }
                        else -> assertTrue(pitch.travel in settings.fastball)
                    }
                    if (pitch.kind != BaseballPuzzle.Pitch.Kind.CURVE) assertEquals(0.0, pitch.drift)
                    // The batter always has more than a swing's worth of time to react after release.
                    assertTrue(pitch.travel > BaseballModel.CONTACT_DELAY * 4)
                }
            }
        }
    }

    @Test fun tier1PitchesAreStraightFastballs() {
        for (seed in 0L until 100L) {
            assertTrue(puzzle(seed, Tier.ONE.difficulty).pitches.all { it.kind == BaseballPuzzle.Pitch.Kind.FASTBALL })
        }
    }

    // Model

    @Test fun perfectTimingWins() {
        for (difficulty in difficulties) {
            for (seed in 0L until 200L) {
                val model = play(puzzle(seed, difficulty))
                assertEquals(BaseballModel.Outcome.WON, model.outcome, "seed $seed")
                assertEquals(0, model.strikes)
                assertEquals(model.puzzle.hitsNeeded, model.hits)
            }
        }
    }

    @Test fun timingJustInsideTheWindowStillHits() {
        val p = puzzle(2, 0.35)
        assertEquals(BaseballModel.Outcome.WON, play(p, -p.window * 0.8).outcome)
        assertEquals(BaseballModel.Outcome.WON, play(p, p.window * 0.8 - dt).outcome)
    }

    @Test fun swingingTooEarlyOrTooLateStrikesOut() {
        val p = puzzle(2, 0.35)
        val early = play(p, -0.3)
        assertEquals(BaseballModel.Outcome.LOST, early.outcome)
        assertTrue(early.hits == 0 && early.strikes == 3)
        val late = play(p, 0.2)
        assertEquals(BaseballModel.Outcome.LOST, late.outcome)
        assertEquals(0, late.hits)
    }

    @Test fun slightlyMistimedContactFoulsAndCountsAsAStrike() {
        val p = puzzle(2, 0.35)
        for (offset in listOf(-p.window * 1.5, p.window * 1.5)) {
            val model = BaseballModel(p)
            while (model.result == null) {
                if (model.canSwing && model.pitchTime >= model.pitch.arrival - BaseballModel.CONTACT_DELAY + offset) {
                    model.swing()
                }
                model.step(dt)
            }
            if (model.result !is BaseballModel.Result.Foul) fail("expected a foul at offset $offset, got ${model.result}")
            assertTrue(model.strikes == 1 && model.hits == 0)
            repeat(30) { model.step(dt) }
            // Foul balls fly outside the foul lines.
            val ball = model.battedBall!!
            val angle = atan2(ball.x - 0.5, BaseballPuzzle.CONTACT_Y - ball.y)
            assertTrue(abs(angle) > BaseballModel.FOUL_LINE_ANGLE)
        }
    }

    @Test fun fairHitsStayInsideTheFoulLines() {
        var timing = -1.0
        while (timing <= 1.0 + 1e-9) {
            assertTrue(abs(BaseballModel.sprayAngle(timing)) < BaseballModel.FOUL_LINE_ANGLE)
            timing += 0.1
        }
        timing = 1.01
        while (timing <= BaseballModel.FOUL_WINDOW_FACTOR) {
            assertTrue(abs(BaseballModel.sprayAngle(timing)) > BaseballModel.FOUL_LINE_ANGLE)
            assertTrue(abs(BaseballModel.sprayAngle(-timing)) > BaseballModel.FOUL_LINE_ANGLE)
            timing += 0.1
        }
    }

    @Test fun notSwingingIsAStrike() {
        val model = BaseballModel(puzzle(3, 0.35))
        while (model.result == null) model.step(dt)
        assertEquals(BaseballModel.Result.Strike, model.result)
        assertEquals(1, model.strikes)
        // A called strike lands once the ball reaches the catcher.
        assertTrue(model.pitchedBall!!.y >= BaseballPuzzle.CATCHER_Y)
        while (model.outcome == BaseballModel.Outcome.PLAYING) model.step(dt)
        assertEquals(BaseballModel.Outcome.LOST, model.outcome)
    }

    @Test fun earlyHitsArePulledAndLateHitsGoTheOtherWay() {
        val p = puzzle(8, 0.35)
        fun firstHit(offset: Double): BaseballModel {
            val model = BaseballModel(p)
            while (model.result == null) {
                if (model.canSwing && model.pitchTime >= model.pitch.arrival - BaseballModel.CONTACT_DELAY + offset) {
                    model.swing()
                }
                model.step(dt)
            }
            repeat(30) { model.step(dt) }
            return model
        }
        val early = firstHit(-p.window * 0.7)
        val late = firstHit(p.window * 0.7 - dt)
        assertTrue(early.battedBall!!.x < 0.5)
        assertTrue(late.battedBall!!.x > 0.5)
        assertTrue(early.battedBall!!.y < BaseballPuzzle.CONTACT_Y)
    }

    @Test fun oneSwingPerPitch() {
        val model = BaseballModel(puzzle(1, 0.35))
        model.swing()
        val start = model.swingStart
        model.step(0.5)
        model.swing()
        assertEquals(start, model.swingStart)
    }

    @Test fun batSweepsThroughThePlateAtContact() {
        val model = BaseballModel(puzzle(1, 0.35))
        assertEquals(BaseballModel.BAT_REST_ANGLE, model.batAngle)
        model.swing()
        model.step(BaseballModel.CONTACT_DELAY)
        assertTrue(abs(model.batAngle) < 1e-9)
    }

    @Test fun perfectContactGoesDownTheMiddle() {
        val p = puzzle(2, Tier.ONE.difficulty)
        val perfect = play(p)
        assertEquals(BaseballModel.Outcome.WON, perfect.outcome)
        assertTrue(perfect.hitDownTheMiddle)
        // Half the fair window off still hits fair, but wide of the cone.
        val pulled = play(p, -p.window * 0.5)
        assertEquals(BaseballModel.Outcome.WON, pulled.outcome)
        assertFalse(pulled.hitDownTheMiddle)
    }

    @Test fun middleConeIsANarrowPartOfFairTerritory() {
        assertTrue(BaseballModel.MIDDLE_CONE_ANGLE < BaseballModel.FOUL_LINE_ANGLE / 3)
        assertTrue(BaseballModel.isDownTheMiddle(0.0))
        assertTrue(BaseballModel.isDownTheMiddle(0.2) && BaseballModel.isDownTheMiddle(-0.2))
        assertTrue(!BaseballModel.isDownTheMiddle(0.3) && !BaseballModel.isDownTheMiddle(-0.3))
        assertFalse(BaseballModel.isDownTheMiddle(1.5), "fouls never count")
    }

    @Test fun noBonusOnAFoulOrStrike() {
        val p = puzzle(2, Tier.ONE.difficulty)
        val model = BaseballModel(p)
        while (model.result == null) {
            if (model.canSwing && model.pitchTime >= model.pitch.arrival - BaseballModel.CONTACT_DELAY - p.window * 1.5) {
                model.swing()
            }
            model.step(dt)
        }
        assertFalse(model.hitDownTheMiddle)
    }

    @Test fun aWinFitsInsideTheReward() {
        // The pitches set the pace. A first-pitch hit, or a hit after one strike, must take at most the
        // reward less 3 seconds.
        val budget = MiniGameRegistry.info(MiniGameID.BASEBALL).reward - 3
        for (difficulty in difficulties) {
            for (seed in 0L until 300L) {
                val p = puzzle(seed, difficulty)
                assertTrue(play(p).time <= budget, "seed $seed")
                val model = BaseballModel(p)
                var steps = 0
                while (model.outcome == BaseballModel.Outcome.PLAYING && steps < 120 * 60) {
                    // Take the first pitch for a called strike, then hit the second.
                    if (model.pitchIndex == 1 && model.canSwing && model.pitchTime >= model.pitch.arrival - BaseballModel.CONTACT_DELAY) {
                        model.swing()
                    }
                    model.step(dt)
                    steps++
                }
                assertTrue(model.outcome == BaseballModel.Outcome.WON && model.strikes == 1)
                assertTrue(model.time <= budget, "seed $seed took ${model.time}s")
            }
        }
    }

    @Test fun atBatLengthIsReasonable() {
        for (tier in Tier.entries) {
            var total = 0.0
            for (seed in 0L until 100L) total += play(puzzle(seed, tier.difficulty)).time
            val average = total / 100
            assertTrue(average > 1 && average < 4, "tier ${tier.rawValue} average $average")
        }
    }

    // Scored

    /** Plays a scored at-bat, swinging at each pitch with the offset `offsets[pitchIndex]` (null takes the pitch). */
    private fun playScored(puzzle: BaseballPuzzle, offsets: List<Double?>): BaseballModel {
        val model = BaseballModel(puzzle, scored = true)
        var steps = 0
        while (model.outcome == BaseballModel.Outcome.PLAYING && steps < 120 * 60) {
            val offset = offsets.getOrNull(model.pitchIndex)
            if (model.canSwing && offset != null &&
                model.pitchTime >= model.pitch.arrival - BaseballModel.CONTACT_DELAY + offset
            ) {
                model.swing()
            }
            model.step(dt)
            steps++
        }
        return model
    }

    @Test fun pitchQualityIsCloseness() {
        assertEquals(1.0, BaseballModel.pitchQuality(BaseballModel.Result.Hit(0.0)))
        assertEquals(0.75, BaseballModel.pitchQuality(BaseballModel.Result.Hit(0.25)))
        assertEquals(0.5, BaseballModel.pitchQuality(BaseballModel.Result.Hit(-0.5)))
        assertEquals(0.0, BaseballModel.pitchQuality(BaseballModel.Result.Hit(1.0)))
        assertEquals(0.0, BaseballModel.pitchQuality(BaseballModel.Result.Foul(1.2)))
        assertEquals(0.0, BaseballModel.pitchQuality(BaseballModel.Result.Strike))
    }

    @Test fun scoredIsAlwaysThreePitches() {
        for (difficulty in difficulties) {
            for (seed in 0L until 100L) {
                val p = puzzle(seed, difficulty)
                assertTrue(p.pitches.size >= BaseballModel.SCORED_PITCHES)
                // Perfect timing on all three: three hits, won, nearly full marks (the 120 Hz step costs a
                // little timing).
                val perfect = playScored(p, listOf(0.0, 0.0, 0.0))
                assertEquals(BaseballModel.Outcome.WON, perfect.outcome, "seed $seed")
                assertTrue(perfect.hits == 3 && perfect.results.size == 3)
                assertTrue(perfect.quality > 0.6 && perfect.quality <= 1)
                val expected = perfect.results.sumOf { BaseballModel.pitchQuality(it) } / 3
                assertTrue(abs(perfect.quality - expected) < 1e-12)
                // One hit then two taken pitches: still three pitches, won, a third of the one hit.
                val one = playScored(p, listOf(0.0, null, null))
                assertTrue(one.outcome == BaseballModel.Outcome.WON && one.hits == 1 && one.results.size == 3)
                assertTrue(one.results.drop(1).all { it == BaseballModel.Result.Strike })
                assertTrue(abs(one.quality - BaseballModel.pitchQuality(one.results[0]) / 3) < 1e-12)
                // Two strikes, then a hit on the last pitch: won.
                val late = playScored(p, listOf(null, null, 0.0))
                assertTrue(late.outcome == BaseballModel.Outcome.WON && late.results.size == 3 && late.hits == 1)
            }
        }
    }

    @Test fun scoredWithoutAFairHitLoses() {
        val p = puzzle(2, 0.35)
        val taken = playScored(p, listOf(null, null, null))
        assertEquals(BaseballModel.Outcome.LOST, taken.outcome)
        assertEquals(List(3) { BaseballModel.Result.Strike }, taken.results)
        assertEquals(0.0, taken.quality)
        val fouls = playScored(p, listOf(p.window * 1.5, -p.window * 1.5, p.window * 1.5))
        assertTrue(fouls.outcome == BaseballModel.Outcome.LOST && fouls.results.size == 3 && fouls.hits == 0)
        assertEquals(0.0, fouls.quality)
    }

    @Test fun scoredRewardsTimingCloserToTheMiddle() {
        val p = puzzle(4, Tier.ONE.difficulty)
        val centred = playScored(p, listOf(0.0, 0.0, 0.0))
        val offCentre = playScored(p, listOf(p.window * 0.6, -p.window * 0.6, p.window * 0.6))
        assertEquals(BaseballModel.Outcome.WON, offCentre.outcome)
        assertTrue(centred.quality > offCentre.quality)
        assertTrue(offCentre.quality < 0.6)
    }

    @Test fun unscoredStillEndsOnTheFirstHit() {
        val model = play(puzzle(2, 0.35))
        assertTrue(!model.scored && model.outcome == BaseballModel.Outcome.WON && model.results.size == 1)
    }
}
