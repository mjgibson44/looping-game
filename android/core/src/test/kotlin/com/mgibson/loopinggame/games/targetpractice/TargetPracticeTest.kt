package com.mgibson.loopinggame.games.targetpractice

import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import com.mgibson.loopinggame.core.Vec2
import com.mgibson.loopinggame.games.targetpractice.TargetPracticeModel.Outcome
import com.mgibson.loopinggame.games.targetpractice.TargetPracticeModel.Phase
import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class TargetPracticeTest {
    private val difficulties = listOf(0.2, 0.36, 0.52, 0.68, 0.84, 1.0) // one per tier
    private val seedCount = 500L
    private val dt = 1.0 / 120

    /** Fire one shot with the given settings and run until it resolves. */
    private fun shoot(model: TargetPracticeModel, angle: Double, power: Double): Boolean {
        val before = model.shots.size
        model.fire(angle, power)
        var steps = 0
        while (model.shots.size == before && model.outcome == Outcome.PLAYING && steps < 10_000) {
            model.step(dt)
            steps++
        }
        return model.shots.lastOrNull()?.hit == true
    }

    private fun settle(model: TargetPracticeModel) {
        var steps = 0
        while (model.phase == Phase.SETTLING && model.outcome == Outcome.PLAYING && steps < 10_000) {
            model.step(dt)
            steps++
        }
    }

    private fun generate(difficulty: Double, seed: Long, bonuses: Boolean = true) =
        TargetPracticeGenerator.generate(difficulty, SeededRNG(seed), bonuses)

    @Test fun generatorInvariants() {
        val tune = TargetPracticeTuning
        for (difficulty in difficulties) {
            val p = TargetPracticeGenerator.params(difficulty)
            for (seed in 0L until seedCount) {
                val puzzle = generate(difficulty, seed)
                assertEquals(p.targetHalfHeight, puzzle.targetHalfHeight)
                assertEquals(p.stripHalfHeight, puzzle.stripHalfHeight)
                assertTrue(puzzle.stripHalfHeight < puzzle.targetHalfHeight / 3, "the strip is a narrow part of the board")
                assertEquals(p.shots, puzzle.shots)
                assertTrue(puzzle.targetX in p.targetX && puzzle.targetY in p.targetY)
                assertTrue(puzzle.targetX - tune.TARGET_HALF_WIDTH > 4.5)
                assertTrue(puzzle.targetX + tune.TARGET_HALF_WIDTH < tune.FIELD_WIDTH)
                assertTrue(puzzle.targetY - puzzle.targetAmplitude - puzzle.targetHalfHeight > 0.3)
                assertTrue(puzzle.targetY + puzzle.targetAmplitude + puzzle.targetHalfHeight < tune.FIELD_HEIGHT)
                assertTrue(TargetPracticeGenerator.feasibleAngleSpan(puzzle.targetX, puzzle.targetY) >= p.minAngleSpan)
                val barrier = assertNotNull(puzzle.barrier)
                assertTrue(barrier.x > tune.BOW_X + 1 && barrier.x + barrier.width < puzzle.targetX - tune.TARGET_HALF_WIDTH - 0.5)
                assertTrue(barrier.top < tune.FIELD_HEIGHT - 1)
                assertTrue(TargetPracticeGenerator.clearAngleSpan(puzzle.targetX, puzzle.targetY, barrier) >= p.minClearSpan)
            }
        }
    }

    @Test fun barrierBlocksTheDirectShot() {
        // The flattest shot that would reach the target centre hits the barrier instead.
        for (difficulty in difficulties) {
            for (seed in 0L until 100L) {
                val puzzle = generate(difficulty, seed)
                var angle = TargetPracticeTuning.MIN_ANGLE
                var power: Double? = null
                while (power == null && angle < TargetPracticeTuning.MAX_ANGLE) {
                    power = TargetPracticeGenerator.exactPower(angle, puzzle.targetX, puzzle.targetY)
                    if (power == null) angle += 1
                }
                val model = TargetPracticeModel(puzzle)
                assertFalse(shoot(model, angle, power!!), "seed $seed")
                assertEquals(true, model.shots.lastOrNull()?.blocked, "seed $seed")
            }
        }
    }

    @Test fun targetShrinksWithDifficulty() {
        val rows = difficulties.map { TargetPracticeGenerator.params(it) }
        val heights = rows.map { it.targetHalfHeight }
        assertEquals(heights.sortedDescending(), heights)
        assertTrue(heights.first() > heights.last())
        val strips = rows.map { it.stripHalfHeight }
        assertEquals(strips.sortedDescending(), strips)
        assertEquals(strips.size, strips.toSet().size)
    }

    @Test fun tierTable() {
        data class Row(val tier: Tier, val height: Double, val strip: Double, val clearance: ClosedFloatingPointRange<Double>, val amplitude: Double)
        val expected = listOf(
            Row(Tier.ONE, 0.60, 0.12, 0.9..1.3, 0.0),
            Row(Tier.TWO, 0.50, 0.11, 1.2..1.6, 0.0),
            Row(Tier.THREE, 0.42, 0.10, 1.4..1.9, 0.0),
            Row(Tier.FOUR, 0.42, 0.09, 1.4..1.8, 0.9),
            Row(Tier.FIVE, 0.38, 0.085, 1.4..1.9, 1.0),
            Row(Tier.SIX, 0.34, 0.08, 1.5..1.9, 1.0),
        )
        for (row in expected) {
            val p = TargetPracticeGenerator.params(row.tier.difficulty)
            assertEquals(row.height, p.targetHalfHeight)
            assertEquals(row.strip, p.stripHalfHeight)
            assertEquals(row.clearance, p.barrierClearance)
            assertEquals(row.amplitude, p.targetAmplitude)
            // Sweeps don't change between tiers.
            assertTrue(p.aimPeriod == 2.6 && p.powerPeriod == 2.2)
            assertEquals(3, p.shots)
        }
    }

    @Test fun topTierTargetMoves() {
        val model = TargetPracticeModel(generate(1.0, 3))
        val start = model.targetY
        repeat(90) { model.step(dt) } // a quarter cycle
        assertTrue(abs(model.targetY - start) > 0.5)
    }

    @Test fun bruteForceGridFindsAHit() {
        // Independent of the analytic solver: sweep the input space with the real model.
        for (seed in 0L until 8L) {
            val puzzle = generate(1.0, seed)
            var hits = 0
            for (angle in strideThrough(5.0, 80.0, 2.5)) {
                for (power in strideThrough(0.0, 1.0, 0.025)) {
                    if (shoot(TargetPracticeModel(puzzle), angle, power)) hits++
                }
            }
            assertTrue(hits > 0, "seed $seed")
        }
    }

    @Test fun hitWinsAfterSettling() {
        val puzzle = generate(0.35, 7)
        val model = TargetPracticeModel(puzzle)
        val angles = TargetPracticeGenerator.clearAngles(puzzle.targetX, puzzle.targetY, puzzle.barrier)
        val angle = angles[angles.size / 2]
        val power = TargetPracticeGenerator.exactPower(angle, puzzle.targetX, puzzle.targetY)!!
        assertTrue(shoot(model, angle, power))
        assertEquals(Phase.SETTLING, model.phase)
        settle(model)
        assertEquals(Outcome.WON, model.outcome)
    }

    @Test fun threeMissesLose() {
        val model = TargetPracticeModel(generate(0.35, 3))
        for (shot in 1..3) {
            assertEquals(Phase.AIMING, model.phase)
            // Lowest, weakest shot lands well short of any target.
            assertFalse(shoot(model, 5.0, 0.0))
            assertEquals(3 - shot, model.shotsRemaining)
            settle(model)
        }
        assertEquals(Outcome.LOST, model.outcome)
        assertEquals(3, model.shots.size)
        assertTrue(model.shots.all { !it.hit && it.trace.last().y <= 0 })
    }

    @Test fun missThenHitWins() {
        val puzzle = generate(Tier.THREE.difficulty, 21)
        val model = TargetPracticeModel(puzzle)
        assertFalse(shoot(model, 5.0, 0.0))
        settle(model)
        val angles = TargetPracticeGenerator.clearAngles(puzzle.targetX, puzzle.targetY, puzzle.barrier)
        val angle = angles[angles.size / 2]
        val power = TargetPracticeGenerator.exactPower(angle, puzzle.targetX, puzzle.targetY)
        assertTrue(shoot(model, angle, power!!))
        settle(model)
        assertEquals(Outcome.WON, model.outcome)
    }

    @Test fun tapLocksAngleThenFires() {
        val puzzle = TargetPracticePuzzle(targetX = 7.0, targetY = 2.5, targetHalfHeight = 0.5, stripHalfHeight = 0.1, aimPeriod = 2.0, powerPeriod = 2.0)
        val model = TargetPracticeModel(puzzle)
        assertEquals(TargetPracticeTuning.MIN_ANGLE, model.displayAngle)
        repeat(60) { model.step(dt) } // quarter period: halfway up the sweep
        val angle = model.displayAngle
        assertTrue(abs(angle - 42.5) < 0.5)
        model.tap()
        assertEquals(Phase.POWERING, model.phase)
        assertEquals(angle, model.lockedAngle)
        repeat(60) { model.step(dt) }
        assertEquals(angle, model.displayAngle)
        assertTrue(abs(model.displayPower - 0.5) < 0.01)
        model.tap()
        assertEquals(Phase.FLYING, model.phase)
        assertEquals(2, model.shotsRemaining)
        assertEquals(angle, model.current?.arc?.angleDegrees)
        model.tap() // ignored in flight
        assertEquals(Phase.FLYING, model.phase)
    }

    @Test fun triangleWave() {
        assertEquals(0.0, TargetPracticeModel.triangle(0.0, 2.0))
        assertEquals(1.0, TargetPracticeModel.triangle(1.0, 2.0))
        assertEquals(0.5, TargetPracticeModel.triangle(0.5, 2.0))
        assertTrue(abs(TargetPracticeModel.triangle(3.5, 2.0) - 0.5) < 1e-9)
    }

    @Test fun segmentRectTest() {
        fun entry(a: Vec2, b: Vec2) = TargetPracticeModel.segment(a, b, 0.0, 0.4, -1.0, 1.0)
        // Through the left face: enters at x = 0, at the height the line has there.
        val hit = entry(Vec2(-1.0, 0.5), Vec2(1.0, 0.1))!!
        assertTrue(abs(hit.x) < 1e-9 && abs(hit.y - 0.3) < 1e-9)
        // Down through the top.
        val top = entry(Vec2(0.2, 2.0), Vec2(0.2, 0.0))!!
        assertTrue(abs(top.y - 1) < 1e-9)
        assertNull(entry(Vec2(-1.0, 1.5), Vec2(1.0, 1.5)), "passes over")
        assertNull(entry(Vec2(-1.0, 0.0), Vec2(-0.1, 0.0)), "stops short")
        assertEquals(Vec2(0.1, 0.0), entry(Vec2(0.1, 0.0), Vec2(0.3, 0.0)))
    }

    /** A still target with no barrier. */
    private fun stillTarget() =
        TargetPracticePuzzle(targetX = 7.0, targetY = 2.5, targetHalfHeight = 0.5, stripHalfHeight = 0.1, aimPeriod = 2.6, powerPeriod = 2.2)

    /** The power whose arc crosses the board's front face at `height`. */
    private fun power(height: Double, angle: Double, puzzle: TargetPracticePuzzle): Double? {
        val face = puzzle.targetX - TargetPracticeTuning.TARGET_HALF_WIDTH - TargetPracticeTuning.HIT_FORGIVENESS
        return TargetPracticeGenerator.exactPower(angle, face, height)
    }

    /** The lowest whole-degree angle from which every height can be reached with power in 0...1. */
    private fun angle(heights: List<Double>, puzzle: TargetPracticePuzzle): Double? =
        strideThrough(20.0, 70.0, 1.0).firstOrNull { angle -> heights.all { power(it, angle, puzzle) != null } }

    @Test fun hittingTheStripIsABullseye() {
        val puzzle = stillTarget()
        val model = TargetPracticeModel(puzzle)
        val angle = assertNotNull(angle(listOf(puzzle.targetY), puzzle))
        val power = assertNotNull(power(puzzle.targetY, angle, puzzle))
        assertTrue(shoot(model, angle, power))
        assertEquals(true, model.shots.lastOrNull()?.bullseye)
        assertTrue(model.bonusEarned)
        settle(model)
        assertEquals(Outcome.WON, model.outcome)
    }

    @Test fun hittingTheBoardOffTheStripWinsWithoutABonus() {
        val puzzle = stillTarget()
        val heights = listOf(puzzle.targetY + 0.35, puzzle.targetY - 0.35, puzzle.targetY + 0.75)
        val angle = assertNotNull(angle(heights, puzzle))
        for (height in heights.take(2)) {
            val model = TargetPracticeModel(puzzle)
            val power = assertNotNull(power(height, angle, puzzle))
            assertTrue(shoot(model, angle, power))
            assertEquals(false, model.shots.lastOrNull()?.bullseye)
            assertFalse(model.bonusEarned)
            settle(model)
            assertEquals(Outcome.WON, model.outcome)
        }
        // Just over the top of the board misses.
        val over = TargetPracticeModel(puzzle)
        val overPower = assertNotNull(power(puzzle.targetY + 0.75, angle, puzzle))
        assertFalse(shoot(over, angle, overPower))
    }

    // Scored

    @Test fun qualityAveragesShotsAndAccuracy() {
        fun q(arrow: Int, offset: Double) = TargetPracticeModel.quality(arrow, 3, offset, 0.5)
        assertEquals(1.0, q(0, 0.0))
        assertTrue(abs(q(1, 0.0) - (1 + 2.0 / 3) / 2) < 1e-12)
        assertTrue(abs(q(2, 0.0) - (1 + 1.0 / 3) / 2) < 1e-12)
        assertEquals(0.75, q(0, 0.25))
        assertEquals(0.75, q(0, -0.25))
        assertEquals(0.5, q(0, 0.5), "the edge of the board is no accuracy")
        assertEquals(0.5, q(0, 0.55), "the hit forgiveness past the edge counts as the edge")
        assertTrue(abs(q(2, 0.5) - 1.0 / 6) < 1e-12)
    }

    @Test fun modelQualityUsesTheHittingArrow() {
        val puzzle = stillTarget()
        val heights = listOf(puzzle.targetY, puzzle.targetY + 0.25)
        val angle = assertNotNull(angle(heights, puzzle))
        // A first-arrow hit dead centre: near full marks.
        val centre = TargetPracticeModel(puzzle)
        assertEquals(0.0, centre.quality)
        assertTrue(shoot(centre, angle, assertNotNull(power(heights[0], angle, puzzle))))
        val offset = assertNotNull(centre.shots.lastOrNull()?.offset)
        assertTrue(abs(offset) < 0.05)
        assertTrue(centre.quality > 0.95)
        // A miss, then a hit halfway up: the second arrow's factor and about half accuracy.
        val second = TargetPracticeModel(puzzle)
        assertFalse(shoot(second, 5.0, 0.0))
        settle(second)
        assertTrue(shoot(second, angle, assertNotNull(power(heights[1], angle, puzzle))))
        val secondOffset = assertNotNull(second.shots.lastOrNull()?.offset)
        assertTrue(abs(secondOffset - 0.25) < 0.05)
        assertTrue(abs(second.quality - TargetPracticeModel.quality(1, 3, secondOffset, 0.5)) < 1e-12)
        assertTrue(second.quality < centre.quality)
        // Three misses: nothing.
        val misses = TargetPracticeModel(puzzle)
        repeat(3) {
            shoot(misses, 5.0, 0.0)
            settle(misses)
        }
        assertTrue(misses.outcome == Outcome.LOST && misses.quality == 0.0)
    }

    @Test fun everyTierHasAReachableBullseye() {
        // Sweep the real model: some aim and power on the meters hits the strip.
        for (difficulty in difficulties) {
            for (seed in 0L until 4L) {
                val puzzle = generate(difficulty, seed)
                var found = false
                search@ for (angle in strideThrough(5.0, 80.0, 1.5)) {
                    for (power in strideThrough(0.0, 1.0, 0.004)) {
                        val model = TargetPracticeModel(puzzle)
                        if (shoot(model, angle, power) && model.bonusEarned) {
                            found = true
                            break@search
                        }
                    }
                }
                assertTrue(found, "seed $seed d $difficulty")
            }
        }
    }

    // Rules without bonuses

    @Test fun noBullseyeWithoutBonuses() {
        for (seed in 0L until 50L) {
            val plain = generate(0.52, seed, bonuses = false)
            val normal = generate(0.52, seed)
            assertTrue(!plain.bullseye && normal.bullseye)
            assertEquals(normal.copy(bullseye = false), plain, "same layout")
        }
        // Hitting the middle of the board wins, with no bonus.
        val puzzle = stillTarget().copy(bullseye = false)
        val model = TargetPracticeModel(puzzle)
        val angle = assertNotNull(angle(listOf(puzzle.targetY), puzzle))
        val power = assertNotNull(power(puzzle.targetY, angle, puzzle))
        assertTrue(shoot(model, angle, power))
        assertEquals(false, model.shots.lastOrNull()?.bullseye)
        assertFalse(model.bonusEarned)
        settle(model)
        assertEquals(Outcome.WON, model.outcome)
    }
}
