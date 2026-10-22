package com.mgibson.loopinggame.games.islandgolf

import com.mgibson.loopinggame.core.MiniGameID
import com.mgibson.loopinggame.core.MiniGameRegistry
import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import com.mgibson.loopinggame.core.Vec2
import com.mgibson.loopinggame.core.roundToIntAway
import com.mgibson.loopinggame.core.roundedAway
import com.mgibson.loopinggame.games.islandgolf.IslandGolfModel.Outcome
import com.mgibson.loopinggame.games.islandgolf.IslandGolfModel.Phase
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.sin
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

class IslandGolfTest {
    private val difficulties = listOf(0.2, 0.36, 0.52, 0.68, 0.84, 1.0) // one per tier
    private val dt = 1.0 / 120

    private fun puzzle(seed: Long, difficulty: Double): IslandGolfPuzzle =
        IslandGolfGenerator.make(difficulty, SeededRNG(seed))

    /**
     * The aim and power that leave the ball on `target` (the pin by default) with a pure strike, found by
     * correcting the shot a few times (the wind makes it non-linear).
     */
    private fun perfectSwing(p: IslandGolfPuzzle, target: Vec2 = p.pin): Pair<Double, Double> {
        val distance = hypot(target.x, target.y)
        var aim = atan2(target.x, target.y) * 180 / PI
        var power = distance / (1 + IslandGolfModel.rollFraction(distance)) / p.club.yards
        repeat(40) {
            // Aim past the cup so the ball's own stopping point is what converges.
            val rest = IslandGolfModel.shot(p, aim, power, 0.0).end
            val a = aim * PI / 180
            val carry = distance / (1 + IslandGolfModel.rollFraction(distance))
            val ex = target.x * carry / distance - rest.x
            val ey = target.y * carry / distance - rest.y
            val along = ex * sin(a) + ey * cos(a)
            val lateral = ex * cos(a) - ey * sin(a)
            power += along / p.club.yards / 1.0225
            aim += lateral / distance * 180 / PI
        }
        return aim to power
    }

    /**
     * Plays the hole through the meter: whole-degree aim taps, then taps on the frames where the marker
     * reaches the wanted power and comes back through `accuracyTarget`.
     */
    private fun play(p: IslandGolfPuzzle, aim: Double, power: Double, accuracyTarget: Double = IslandGolfModel.SWEET_SPOT): IslandGolfModel {
        val model = IslandGolfModel(p)
        val taps = aim.roundToIntAway()
        repeat(abs(taps)) { model.nudgeAim(if (taps > 0) 1.0 else -1.0) }
        val powerMarker = IslandGolfModel.SWEET_SPOT * (1 - power)
        model.tapSwing()
        var steps = 0
        while (model.outcome == Outcome.PLAYING && steps < 120 * 30) {
            model.step(dt)
            if (model.phase == Phase.BACKSWING && model.marker <= powerMarker) model.tapSwing()
            if (model.phase == Phase.DOWNSWING && model.marker >= accuracyTarget) model.tapSwing()
            steps++
        }
        return model
    }

    // Generator

    @Test fun generatorIsDeterministic() {
        assertEquals(puzzle(2, 0.75), puzzle(2, 0.75))
        assertNotEquals(puzzle(2, 0.75), puzzle(3, 0.75))
    }

    @Test fun tierTableMatchesSpec() {
        val rows = Tier.entries.map { IslandGolfGenerator.settings(it) }
        assertEquals(listOf(14.0, 12.5, 11.0, 10.0, 9.2, 8.5), rows.map { it.greenRadius })
        assertEquals(listOf(95.0, 110.0, 125.0, 140.0, 150.0, 155.0), rows.map { it.distance.start })
        assertEquals(listOf(0.0, 6.0, 9.0, 12.0, 14.0, 15.0), rows.map { it.wind.endInclusive })
    }

    @Test fun holesAreFairAndReachable() {
        for (difficulty in difficulties) {
            val settings = IslandGolfGenerator.settings(difficulty)
            for (seed in 0L until 500L) {
                val p = puzzle(seed, difficulty)
                assertTrue(p.pinDistance in settings.distance)
                assertTrue(p.windSpeed in settings.wind)
                assertTrue(p.isOnGreen(p.pin), "the pin is on the green")
                assertTrue(!p.isOnGreen(Vec2.zero), "the tee is across the water")
                // The pin is never straight up, so the aim always needs a nudge.
                assertTrue(abs(p.pinAim) >= settings.pinAngle.start - 1e-9)
                // The club can reach with room to spare, even into the wind.
                val (aim, power) = perfectSwing(p)
                assertTrue(power > 0.5 && power < 0.97, "seed $seed power $power")
                val shot = IslandGolfModel.shot(p, aim.roundedAway(), power, 0.0)
                assertTrue(shot.restsOnGreen, "seed $seed d $difficulty rest ${shot.rest} pin ${p.pin} aim $aim power $power")
            }
        }
    }

    @Test fun calmPinMarkerIsExact() {
        val p = puzzle(4, Tier.ONE.difficulty)
        assertEquals(0.0, p.windSpeed)
        val model = IslandGolfModel(p)
        val power = (IslandGolfModel.SWEET_SPOT - model.pinMarker) / IslandGolfModel.SWEET_SPOT
        val shot = IslandGolfModel.shot(p, p.pinAim, power, 0.0)
        assertTrue(shot.rest.distance(p.pin) < 0.01)
    }

    // Physics

    @Test fun accuracyCurvesTheBallAndLongerClubsCurveMore() {
        val p = puzzle(1, Tier.ONE.difficulty)
        val pure = IslandGolfModel.shot(p, 0.0, 0.8, 0.0)
        val early = IslandGolfModel.shot(p, 0.0, 0.8, 0.1)
        val late = IslandGolfModel.shot(p, 0.0, 0.8, -0.1)
        assertTrue(abs(pure.end.x) < 1e-9)
        assertTrue(early.end.x > 0 && late.end.x < 0)
        assertTrue(abs(early.end.x + late.end.x) < 1e-9, "symmetric")

        val wedge = p.copy(club = IslandGolfPuzzle.Club("Wedge", 115.0), windSpeed = 0.0, windDirection = 0.0)
        val wood = p.copy(club = IslandGolfPuzzle.Club("3 Wood", 225.0), windSpeed = 0.0, windDirection = 0.0)
        val short = IslandGolfModel.shot(wedge, 0.0, 1.0, 0.1)
        val long = IslandGolfModel.shot(wood, 0.0, 0.5, 0.1)
        assertTrue(long.end.x / long.carry > short.end.x / short.carry)
    }

    @Test fun windPushesTheBall() {
        val p = puzzle(1, 0.35)
        fun with(speed: Double, direction: Double) = p.copy(windSpeed = speed, windDirection = direction)
        val calm = IslandGolfModel.shot(with(0.0, 0.0), 0.0, 0.8, 0.0)
        val tail = IslandGolfModel.shot(with(10.0, 0.0), 0.0, 0.8, 0.0)
        val head = IslandGolfModel.shot(with(10.0, 180.0), 0.0, 0.8, 0.0)
        val right = IslandGolfModel.shot(with(10.0, 90.0), 0.0, 0.8, 0.0)
        assertTrue(tail.carry > calm.carry && head.carry < calm.carry)
        assertTrue(right.end.x > 0)
    }

    @Test fun missingTheGreenLosesAndHittingItWins() {
        val p = puzzle(6, 0.35)
        val (aim, power) = perfectSwing(p)
        val good = play(p, aim, power)
        assertEquals(Outcome.WON, good.outcome)
        assertEquals(true, good.shot?.restsOnGreen)

        val short = play(p, aim, power * 0.6)
        assertEquals(Outcome.LOST, short.outcome)
        assertEquals(false, short.shot?.landsOnGreen)

        val wide = play(p, aim + 20, power)
        assertEquals(Outcome.LOST, wide.outcome)
    }

    @Test fun meterBotWins() {
        for (difficulty in difficulties) {
            var wins = 0
            for (seed in 0L until 200L) {
                val p = puzzle(seed, difficulty)
                val (aim, power) = perfectSwing(p)
                if (play(p, aim, power).outcome == Outcome.WON) wins++
            }
            // Frame timing costs the bot a yard or two; it should still hold the green nearly always.
            assertTrue(wins >= 196, "d $difficulty: $wins of 200")
        }
    }

    @Test fun doingNothingOnTheMeterIsAMishit() {
        val model = IslandGolfModel(puzzle(1, 0.35))
        model.tapSwing()
        while (model.outcome == Outcome.PLAYING) model.step(dt)
        assertEquals(Outcome.LOST, model.outcome)
        assertEquals(true, model.shot?.whiff)
        // The backswing bounced off the left edge before running out.
        assertTrue(model.time > IslandGolfModel.BACKSWING_DURATION)
    }

    @Test fun aimIsLockedOnceTheSwingStarts() {
        val model = IslandGolfModel(puzzle(1, 0.35))
        model.nudgeAim(2.0)
        assertEquals(2.0, model.aim)
        model.tapSwing()
        model.nudgeAim(5.0)
        assertEquals(2.0, model.aim)
    }

    // Bonuses

    @Test fun bullseyeIsAroundThePinAndOnTheGreen() {
        for (difficulty in difficulties) {
            for (seed in 0L until 200L) {
                val p = puzzle(seed, difficulty)
                assertTrue(p.isInBullseye(p.pin))
                assertTrue(p.bullseyeRadius >= IslandGolfPuzzle.CUP_RADIUS * 2)
                // The whole bullseye ring lies on the green.
                for (step in 0 until 16) {
                    val a = step / 16.0 * 2 * PI
                    val edge = Vec2(p.pin.x + cos(a) * p.bullseyeRadius, p.pin.y + sin(a) * p.bullseyeRadius)
                    assertTrue(p.isOnGreen(edge), "seed $seed")
                }
            }
        }
    }

    @Test fun aPureStrikeAtThePinIsAHoleInOne() {
        for (difficulty in difficulties) {
            for (seed in 0L until 100L) {
                val p = puzzle(seed, difficulty)
                val (aim, power) = perfectSwing(p)
                val shot = IslandGolfModel.shot(p, aim, power, 0.0)
                assertTrue(shot.holed && shot.restsOnGreen && !shot.bullseye, "seed $seed")
                assertEquals(p.pin, shot.rest)
            }
        }
    }

    @Test fun aPureStrikeBesideThePinIsABullseye() {
        for (difficulty in difficulties) {
            var bullseyes = 0
            for (seed in 0L until 100L) {
                val p = puzzle(seed, difficulty)
                // Halfway between the cup's edge and the ring's, to the side of the line to the pin, so the
                // roll-out runs past the cup rather than over it.
                val side = (IslandGolfPuzzle.CUP_RADIUS + p.bullseyeRadius) / 2
                val length = p.pinDistance
                val target = Vec2(p.pin.x + p.pin.y / length * side, p.pin.y - p.pin.x / length * side)
                val (aim, power) = perfectSwing(p, target)
                val shot = IslandGolfModel.shot(p, aim, power, 0.0)
                assertTrue(shot.restsOnGreen)
                // Rolling over the cup on the way still counts as holed (the bigger bonus).
                assertTrue(shot.bullseye || shot.holed, "seed $seed")
                if (shot.bullseye) bullseyes++
            }
            assertTrue(bullseyes >= 60, "d $difficulty: $bullseyes of 100")
        }
    }

    @Test fun bonusIsPaidOnceTheBallStops() {
        val p = puzzle(6, Tier.ONE.difficulty)
        val (aim, power) = perfectSwing(p)
        val model = IslandGolfModel(p)
        val target = IslandGolfModel.SWEET_SPOT * (1 - power)
        val taps = aim.roundToIntAway()
        repeat(abs(taps)) { model.nudgeAim(if (taps > 0) 1.0 else -1.0) }
        model.tapSwing()
        while (model.phase != Phase.DONE) {
            assertNull(model.bonusSeconds)
            model.step(dt)
            if (model.phase == Phase.BACKSWING && model.marker <= target) model.tapSwing()
            if (model.phase == Phase.DOWNSWING && model.marker >= IslandGolfModel.SWEET_SPOT) model.tapSwing()
        }
        // Whole-degree aim taps rarely hole it; whatever it is, a stopped ball pays at most once.
        when {
            model.shot?.holed == true -> assertEquals(IslandGolfModel.HOLE_IN_ONE_BONUS, model.bonusSeconds)
            model.shot?.bullseye == true -> assertEquals(IslandGolfModel.BULLSEYE_BONUS, model.bonusSeconds)
            else -> assertNull(model.bonusSeconds)
        }
        assertTrue(IslandGolfModel.HOLE_IN_ONE_BONUS > IslandGolfModel.BULLSEYE_BONUS)

        val short = play(p, aim, power * 0.6)
        assertTrue(short.outcome == Outcome.LOST && short.bonusSeconds == null)
    }

    @Test fun swingAndFlightFitInsideTheReward() {
        // Everything after the aim taps runs on its own clock: the longest backswing (out to the left edge
        // and back to the sweet spot), the downswing, the flight, the roll and the pause.
        val m = IslandGolfModel
        for (tier in Tier.entries) {
            val model = IslandGolfModel(IslandGolfGenerator.make(tier, SeededRNG(1)))
            val longest = model.backswingTime * 2 + model.downswingTime + m.FLIGHT_DURATION + m.ROLL_DURATION + m.RESULT_PAUSE
            assertTrue(longest <= MiniGameRegistry.info(MiniGameID.ISLAND_GOLF).reward - 3, "tier ${tier.rawValue}: ${longest}s")
        }
    }

    @Test fun theMeterIsSlowerOnTheFirstTiers() {
        val meters = Tier.entries.map { IslandGolfGenerator.settings(it).meter }
        assertTrue(meters[0] > meters[1] && meters[1] > meters[2])
        assertTrue(meters.drop(2).all { it == 1.0 })
    }

    // Scored

    @Test fun qualityIsClosenessToThePin() {
        for (difficulty in difficulties) {
            for (seed in 0L until 100L) {
                val p = puzzle(seed, difficulty)
                assertEquals(1.0, IslandGolfModel.quality(p.pin, true, p))
                // Out from the pin in a few directions: 1 at the pin, falling linearly to 0 at the edge.
                for (step in 0 until 8) {
                    val a = step / 8.0 * 2 * PI
                    val probe = Vec2(p.pin.x + cos(a), p.pin.y + sin(a))
                    val edge = p.edgeDistance(probe)
                    assertTrue(edge > 1 && edge < p.greenRadius * 3, "seed $seed")
                    fun at(share: Double) = Vec2(p.pin.x + cos(a) * edge * share, p.pin.y + sin(a) * edge * share)
                    assertTrue(p.isOnGreen(at(0.999)) && !p.isOnGreen(at(1.001)), "seed $seed")
                    assertTrue(abs(IslandGolfModel.quality(at(0.5), false, p) - 0.5) < 1e-6)
                    assertTrue(abs(IslandGolfModel.quality(at(0.25), false, p) - 0.75) < 1e-6)
                    assertTrue(IslandGolfModel.quality(at(0.9999), false, p) < 0.01)
                }
            }
        }
    }

    @Test fun modelQualityFollowsTheShot() {
        val p = puzzle(6, 0.35)
        val (aim, power) = perfectSwing(p)
        val good = play(p, aim, power)
        assertEquals(Outcome.WON, good.outcome)
        val rest = good.shot!!.rest
        assertEquals(IslandGolfModel.quality(rest, good.shot!!.holed, p), good.quality)
        assertTrue(good.quality > 0.5)
        val short = play(p, aim, power * 0.6)
        assertTrue(short.outcome == Outcome.LOST && short.quality == 0.0)
        // A pure strike at the pin holes it: full marks.
        val shot = IslandGolfModel.shot(p, aim, power, 0.0)
        assertTrue(shot.holed && IslandGolfModel.quality(shot.rest, true, p) == 1.0)
    }
}
