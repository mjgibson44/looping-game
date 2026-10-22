package com.mgibson.loopinggame.games.ski

import com.mgibson.loopinggame.core.MiniGameID
import com.mgibson.loopinggame.core.MiniGameRegistry
import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import kotlin.math.abs
import kotlin.math.hypot
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class SkiTest {
    private val difficulties = listOf(0.0, 0.2, 0.36, 0.52, 0.68, 0.84, 1.0) // 0, then one per tier
    private val seedCount = 200L
    private val dt = 1.0 / 120
    private val reward = MiniGameRegistry.info(MiniGameID.SKI).reward

    private fun puzzle(seed: Long, difficulty: Double): SkiPuzzle = SkiGenerator.generate(difficulty, SeededRNG(seed))

    /**
     * Steers the target along a line (by default the racing line: start → each gate centre or detour →
     * finish). With `delay`, it aims where the line was that many seconds ago, like a player reacting late.
     */
    private fun runBot(puzzle: SkiPuzzle, line: List<SkiPoint>? = null, delay: Double = 0.0): SkiModel {
        val points = line ?: puzzle.waypoints
        val model = SkiModel(puzzle)
        while (model.outcome == SkiModel.Outcome.PLAYING && model.time < 60) {
            model.setTarget(SkiPuzzle.xAt(model.distance + puzzle.speed * (dt - delay), points))
            model.step(dt)
        }
        return model
    }

    private fun runIdle(puzzle: SkiPuzzle): SkiModel {
        val model = SkiModel(puzzle)
        while (model.outcome == SkiModel.Outcome.PLAYING && model.time < 60) model.step(dt)
        return model
    }

    private fun runToEnd(model: SkiModel) {
        while (model.outcome == SkiModel.Outcome.PLAYING && model.time < 10) model.step(dt)
    }

    // Generator

    @Test fun tierTableMatchesSpec() {
        val rows = Tier.entries.map { SkiGenerator.params(it) }
        assertEquals(listOf(4.9, 5.4, 6.0, 6.4, 6.8, 7.2), rows.map { it.speed })
        assertEquals(listOf(5, 5, 6, 6, 6, 6), rows.map { it.gateCount })
        assertEquals(listOf(1.25, 1.15, 1.1, 1.05, 1.0, 0.95), rows.map { it.opening })
        assertEquals(listOf(18, 24, 31, 35, 40, 44), rows.map { it.obstacleCount })
        assertEquals(listOf(2.1, 1.9, 1.5, 1.5, 1.5, 1.5), rows.map { it.leadIn })
        assertEquals(listOf(1.8, 1.6, 1.2, 1.2, 1.2, 1.2), rows.map { it.startClearTime })
        assertEquals(listOf(0.5, 0.65, 0.75, 0.85, 0.92, 1.0), rows.map { it.lineRockChance })
        assertEquals(listOf(0.45, 0.5, 0.55, 0.6, 0.65, 0.7), rows.map { it.lineRockAt })
        assertEquals(listOf(0.2, 0.35, 0.5, 0.65, 0.8, 0.95), rows.map { it.guardChance })
        assertEquals(rows[5], SkiGenerator.params(Tier.SIX.difficulty))
        assertEquals(rows[0], SkiGenerator.params(0.0))
        for (p in rows) {
            // Going straight down never passes a gate.
            assertTrue(p.offset.start > p.opening / 2 - SkiTuning.PASS_INSET)
            // Alternating gates are always reachable: the widest swing fits the shortest gap.
            assertTrue(p.offset.start + p.offset.endInclusive <= SkiTuning.REACH_FRACTION * SkiTuning.MAX_LATERAL_SPEED * p.gapTime.start)
            // The longest course still finishes within the reward minus 3 seconds.
            val longest = p.leadIn + (p.gateCount - 1) * p.gapTime.endInclusive + SkiTuning.FINISH_TAIL
            assertTrue(longest <= reward - 3 + 1e-9, "longest $longest")
        }
        for ((a, b) in rows.zipWithNext()) {
            assertTrue(b.speed > a.speed && b.opening < a.opening && b.obstacleCount > a.obstacleCount)
            assertTrue(b.corridorMargin <= a.corridorMargin)
        }
    }

    @Test fun generatorIsDeterministic() {
        assertEquals(puzzle(42, 0.2), puzzle(42, 0.2))
        assertNotEquals(puzzle(42, 0.2), puzzle(43, 0.2))
    }

    @Test fun generatorInvariants() {
        val lateralLimit = SkiTuning.REACH_FRACTION * SkiTuning.MAX_LATERAL_SPEED
        for (difficulty in difficulties) {
            val p = SkiGenerator.params(difficulty)
            for (seed in 0L until seedCount) {
                val course = puzzle(seed, difficulty)
                assertEquals(p.speed, course.speed)
                assertEquals(p.gateCount, course.gates.size)
                assertTrue(abs(course.gates[0].y - p.speed * p.leadIn) < 1e-9)
                assertTrue(abs(course.finishY - (course.gates.last().y + p.speed * SkiTuning.FINISH_TAIL)) < 1e-9)
                assertTrue(course.duration >= 4 && course.duration <= reward - 3 + 1e-9, "duration ${course.duration} seed $seed")
                for ((a, b) in course.gates.zipWithNext()) {
                    val gap = (b.y - a.y) / p.speed
                    assertTrue(gap >= p.gapTime.start - 1e-9 && gap <= p.gapTime.endInclusive + 1e-9)
                }
                for (gate in course.gates) {
                    assertEquals(p.opening, gate.opening)
                    assertTrue(gate.leftPole >= SkiTuning.MIN_X && gate.rightPole <= SkiTuning.MAX_X, "seed $seed")
                    assertFalse(gate.admits(SkiTuning.WIDTH / 2), "a straight run passes a gate, seed $seed")
                }
                // Reachability: the racing line never needs more than REACH_FRACTION of the max lateral speed.
                assertEquals(p.gateCount + course.detours.size + 2, course.waypoints.size)
                for (index in 1 until course.waypoints.size) {
                    val needed = course.lateralSpeed(index)
                    assertTrue(needed <= lateralLimit + 1e-9, "segment $index needs $needed, seed $seed")
                }
                // Every detour swings round a boulder sitting right on the straight line between its gates.
                for (detour in course.detours) {
                    val after = course.gates.indexOfFirst { it.y > detour.y }
                    assertTrue(after > 0, "detour outside the gates, seed $seed")
                    val a = course.gates[after - 1]
                    val b = course.gates[after]
                    val onLine = course.obstacles.any { rock ->
                        rock.kind == SkiObstacleKind.ROCK && abs(rock.y - detour.y) < 1e-9 &&
                            SkiPuzzle.segmentDistance(rock.x, rock.y, SkiPoint(a.x, a.y), SkiPoint(b.x, b.y)) < 1e-6
                    }
                    assertTrue(onLine, "seed $seed")
                }
                // Obstacles: nearly all placed, all clear of the corridor, the gates, the finish and each other.
                assertTrue(course.obstacles.size >= p.obstacleCount * 3 / 4, "only ${course.obstacles.size}, seed $seed")
                assertTrue(course.obstacles.size <= p.obstacleCount + course.detours.size)
                for ((index, obstacle) in course.obstacles.withIndex()) {
                    val clearance = course.distanceToPath(obstacle.x, obstacle.y) - obstacle.radius - SkiTuning.SKIER_HIT_RADIUS
                    assertTrue(clearance >= p.corridorMargin - 1e-9, "obstacle $index clearance $clearance, seed $seed")
                    if (course.diamonds.isNotEmpty()) {
                        val bonusClearance = SkiPuzzle.distance(obstacle.x, obstacle.y, course.bonusWaypoints) -
                            obstacle.radius - SkiTuning.SKIER_HIT_RADIUS
                        assertTrue(bonusClearance >= SkiTuning.DIAMOND_MARGIN - 1e-9, "seed $seed")
                    }
                    assertTrue(obstacle.y >= SkiTuning.startClear(p) && obstacle.y <= course.finishY)
                    assertTrue(if (obstacle.kind == SkiObstacleKind.TREE) obstacle.shape.isEmpty() else obstacle.shape.size == 7)
                    val range = if (obstacle.kind == SkiObstacleKind.TREE) SkiGenerator.treeRadius
                    else SkiGenerator.rockRadius.start..SkiGenerator.boulderRadius.endInclusive
                    assertTrue(obstacle.radius in range)
                    for (gate in course.gates) {
                        val d = SkiPuzzle.segmentDistance(obstacle.x, obstacle.y, SkiPoint(gate.leftPole, gate.y), SkiPoint(gate.rightPole, gate.y))
                        assertTrue(d >= obstacle.radius + SkiTuning.GATE_CLEARANCE - 1e-9)
                    }
                    for (other in course.obstacles.drop(index + 1)) {
                        assertTrue(hypot(other.x - obstacle.x, other.y - obstacle.y) >= other.radius + obstacle.radius + SkiTuning.OBSTACLE_SPACING - 1e-9)
                    }
                }
                // Diamonds: off the racing line, within the slider's reach, just before a gate and outside its poles.
                assertTrue(course.diamonds.size <= p.diamonds)
                for (diamond in course.diamonds) {
                    assertTrue(course.distanceToPath(diamond.x, diamond.y) >= 0.5 - 1e-9)
                    assertTrue(diamond.x >= SkiTuning.MIN_X && diamond.x <= SkiTuning.MAX_X)
                    val gate = course.gates.first { it.y > diamond.y }
                    assertTrue(gate.y - diamond.y < 2.5)
                    assertTrue(abs(diamond.x - gate.x) > gate.opening / 2)
                }
                // Edge trees are out of reach.
                assertTrue(course.decor.isNotEmpty())
                for (tree in course.decor) {
                    assertTrue(
                        tree.x + tree.radius <= SkiTuning.MIN_X - SkiTuning.SKIER_HIT_RADIUS ||
                            tree.x - tree.radius >= SkiTuning.MAX_X + SkiTuning.SKIER_HIT_RADIUS,
                    )
                }
            }
        }
    }

    @Test fun boulderBlocksTheStraightLine() {
        // A skier going straight from gate to gate hits the boulder; the racing line goes round it.
        var checked = 0
        for (seed in 0L until 100L) {
            val course = puzzle(seed, 1.0)
            if (course.detours.isEmpty()) continue
            val straight = listOf(SkiPoint(SkiTuning.WIDTH / 2, 0.0)) + course.gates.map { SkiPoint(it.x, it.y) } +
                listOf(SkiPoint(course.gates.last().x, course.finishY))
            val model = runBot(course, straight)
            assertTrue(model.outcome == SkiModel.Outcome.LOST && model.hitObstacle != null, "seed $seed")
            checked += 1
        }
        assertTrue(checked >= 75)
    }

    @Test fun moreBouldersOnTheLineAtHigherTiers() {
        var previous = 0.0
        for (tier in Tier.entries) {
            var detours = 0
            for (seed in 0L until 200L) detours += puzzle(seed, tier.difficulty).detours.size
            val perCourse = detours / 200.0
            assertTrue(perCourse >= previous - 0.1, "tier ${tier.rawValue} $perCourse")
            assertTrue(perCourse >= 0.8, "tier ${tier.rawValue} $perCourse")
            previous = perCourse
        }
    }

    @Test fun racingLineBotWins() {
        for (difficulty in difficulties) {
            for (seed in 0L until seedCount) {
                val course = puzzle(seed, difficulty)
                val model = runBot(course)
                assertEquals(SkiModel.Outcome.WON, model.outcome, "seed $seed missed ${model.missedGate} hit ${model.hitObstacle}")
                assertEquals(course.gates.size, model.passedGates)
                assertTrue(abs(model.time - course.duration) < 0.02)
                // A win always pays more than it cost.
                assertTrue(model.time <= reward - 3 + 0.02)
            }
        }
    }

    @Test fun diamondHunterWinsAndCollectsEverything() {
        for (difficulty in difficulties) {
            var withDiamonds = 0
            for (seed in 0L until seedCount) {
                val course = puzzle(seed, difficulty)
                if (course.diamonds.isEmpty()) continue
                withDiamonds += 1
                val model = runBot(course, course.bonusWaypoints)
                assertEquals(SkiModel.Outcome.WON, model.outcome, "seed $seed missed ${model.missedGate} hit ${model.hitObstacle}")
                assertEquals(course.diamonds.size, model.collectedDiamonds.size, "seed $seed")
            }
            assertTrue(withDiamonds >= seedCount / 6, "d=$difficulty $withDiamonds")
        }
    }

    @Test fun diamondsAreRisky() {
        // Going for a diamond 0.15 s late usually costs the gate (or a rock); taking the racing line never
        // picks one up.
        for (difficulty in difficulties) {
            var lateLosses = 0
            var attempts = 0
            for (seed in 0L until 200L) {
                val course = puzzle(seed, difficulty)
                if (course.diamonds.isEmpty()) continue
                assertTrue(runBot(course).collectedDiamonds.isEmpty(), "seed $seed")
                attempts += 1
                if (runBot(course, course.bonusWaypoints, 0.15).outcome == SkiModel.Outcome.LOST) lateLosses += 1
            }
            assertTrue(lateLosses * 2 >= attempts, "d=$difficulty $lateLosses/$attempts")
        }
    }

    @Test fun lateBotUsuallyWins() {
        // Reacting 0.1 s late is not a hard guarantee, but the margins should cover it nearly always.
        for (difficulty in difficulties) {
            val wins = (0L until 200L).count { runBot(puzzle(it, difficulty), delay = 0.1).outcome == SkiModel.Outcome.WON }
            assertTrue(wins >= 170, "d=$difficulty late bot wins $wins/200")
        }
    }

    @Test fun roundLengthIsReasonable() {
        for (tier in Tier.entries) {
            val average = (0L until 200L).sumOf { puzzle(it, tier.difficulty).duration } / 200
            assertTrue(average in 4.5..7.0, "tier ${tier.rawValue} average $average")
        }
    }

    @Test fun idleSkierLoses() {
        for (difficulty in difficulties) {
            for (seed in 0L until 200L) {
                val model = runIdle(puzzle(seed, difficulty))
                assertEquals(SkiModel.Outcome.LOST, model.outcome, "seed $seed")
                assertTrue(model.missedGate != null || model.hitObstacle != null)
                assertEquals(0, model.passedGates)
            }
        }
    }

    @Test fun diamondIsCollectedOnce() {
        val course = SkiPuzzle(
            3.0, listOf(SkiGate(3.0, 6.0, 1.4)), emptyList(),
            diamonds = listOf(SkiPoint(3.0, 3.0), SkiPoint(5.0, 4.0)), finishY = 9.0,
        )
        val model = SkiModel(course)
        runToEnd(model)
        assertEquals(SkiModel.Outcome.WON, model.outcome)
        assertEquals(listOf(0), model.collectedDiamonds)
    }

    // Model

    /** One gate straight ahead of the start (so an idle skier passes it), optional obstacles, and a finish. */
    private fun course(gateX: Double = 3.0, obstacles: List<SkiObstacle> = emptyList()) =
        SkiPuzzle(3.0, listOf(SkiGate(gateX, 6.0, 1.4)), obstacles, finishY = 9.0)

    @Test fun straightRunThroughACentredGateWins() {
        val model = SkiModel(course())
        runToEnd(model)
        assertEquals(SkiModel.Outcome.WON, model.outcome)
        assertEquals(1, model.passedGates)
        assertTrue(abs(model.time - 3) < 0.02)
    }

    @Test fun hittingAnObstacleLoses() {
        val rock = SkiObstacle(SkiObstacleKind.ROCK, 3.0, 3.0, 0.25, listOf(1.0, 1.0, 1.0))
        val model = SkiModel(course(obstacles = listOf(rock)))
        runToEnd(model)
        assertEquals(SkiModel.Outcome.LOST, model.outcome)
        assertEquals(0, model.hitObstacle)
        assertNull(model.missedGate)
        // Contact when the skier's edge reaches the rock's edge.
        val contact = (3 - 0.25 - SkiTuning.SKIER_HIT_RADIUS) / 3
        assertTrue(abs(model.time - contact) < 0.02)
    }

    @Test fun steeringAroundAnObstacleAvoidsIt() {
        val tree = SkiObstacle(SkiObstacleKind.TREE, 3.0, 3.0, 0.35, emptyList())
        val model = SkiModel(course(obstacles = listOf(tree)))
        model.setTarget(4.2)
        while (model.distance < 4 && model.outcome == SkiModel.Outcome.PLAYING) model.step(dt)
        assertEquals(SkiModel.Outcome.PLAYING, model.outcome)
        model.setTarget(3.0)
        runToEnd(model)
        assertEquals(SkiModel.Outcome.WON, model.outcome)
    }

    @Test fun missingAGateLoses() {
        val model = SkiModel(course(gateX = 1.5))
        runToEnd(model)
        assertEquals(SkiModel.Outcome.LOST, model.outcome)
        assertEquals(0, model.missedGate)
        assertNull(model.hitObstacle)
        assertTrue(abs(model.distance - 6) < 0.05)
    }

    @Test fun passingAnOffsetGateCounts() {
        val model = SkiModel(course(gateX = 1.5))
        model.setTarget(1.5)
        while (model.passedGates == 0 && model.outcome == SkiModel.Outcome.PLAYING) model.step(dt)
        assertEquals(1, model.passedGates)
        assertEquals(SkiModel.Outcome.PLAYING, model.outcome)
        runToEnd(model)
        assertEquals(SkiModel.Outcome.WON, model.outcome)
    }

    @Test fun gateEdgeIsJudgedAtTheCrossing() {
        val gate = SkiGate(3.0, 6.0, 1.4)
        assertTrue(gate.admits(3 + 0.7 - SkiTuning.PASS_INSET - 0.001))
        assertFalse(gate.admits(3 + 0.7 - SkiTuning.PASS_INSET + 0.001))
        assertFalse(gate.admits(3 - 0.7))
    }

    @Test fun lateralSpeedIsCapped() {
        val model = SkiModel(course())
        model.setTarget(SkiTuning.MAX_X)
        var previous = model.x
        repeat(30) {
            model.step(dt)
            assertTrue(model.x - previous <= SkiTuning.MAX_LATERAL_SPEED * dt + 1e-12)
            assertTrue(abs(model.lateralVelocity) <= SkiTuning.MAX_LATERAL_SPEED + 1e-9)
            previous = model.x
        }
        // A quarter second at full speed, not a teleport.
        assertTrue(abs(model.x - (3 + SkiTuning.MAX_LATERAL_SPEED * 0.25)) < 1e-9)
        while (model.distance < 5.5 && model.outcome == SkiModel.Outcome.PLAYING) model.step(dt)
        assertTrue(abs(model.x - SkiTuning.MAX_X) < 1e-9) // arrives and stops at the target
        assertTrue(abs(model.lateralVelocity) < 1e-9)
    }

    @Test fun targetIsClampedAndFrozenAfterOutcome() {
        val model = SkiModel(course(gateX = 1.5))
        model.steer(2.0)
        assertEquals(SkiTuning.MAX_X, model.targetX)
        model.steer(-1.0)
        assertEquals(SkiTuning.MIN_X, model.targetX)
        model.steer(0.5)
        assertTrue(abs(model.targetX - SkiTuning.WIDTH / 2) < 1e-9)
        assertTrue(abs(model.targetFraction - 0.5) < 1e-9)
        runToEnd(model)
        assertEquals(SkiModel.Outcome.LOST, model.outcome)
        val frozen = Triple(model.x, model.distance, model.time)
        model.steer(1.0)
        model.step(dt)
        assertTrue(abs(model.targetX - SkiTuning.WIDTH / 2) < 1e-9)
        assertEquals(frozen, Triple(model.x, model.distance, model.time))
    }

    @Test fun racingLineInterpolates() {
        val course = SkiPuzzle(3.0, listOf(SkiGate(2.0, 4.0, 1.0), SkiGate(4.0, 8.0, 1.0)), emptyList(), finishY = 10.0)
        assertEquals(listOf(3.0, 2.0, 4.0, 4.0), course.waypoints.map { it.x })
        assertEquals(3.0, course.pathX(-1.0))
        assertTrue(abs(course.pathX(2.0) - 2.5) < 1e-9)
        assertTrue(abs(course.pathX(6.0) - 3) < 1e-9)
        assertEquals(4.0, course.pathX(9.0))
        assertEquals(4.0, course.pathX(20.0))
        assertTrue(abs(course.distanceToPath(4.0, 9.0) - 0) < 1e-9)
        assertTrue(abs(course.distanceToPath(5.0, 9.0) - 1) < 1e-9)
        assertTrue(abs(course.lateralSpeed(2) - 1.5) < 1e-9) // 2 units in 4/3 s
    }

    @Test fun trailStaysShort() {
        val model = SkiModel(course())
        repeat(120 * 3) { model.step(dt) }
        val oldest = model.trail.first().y
        assertTrue(oldest >= model.distance - SkiTuning.SKIER_FROM_BOTTOM - 0.5 - 1e-9)
        assertTrue(model.trail.size < ((SkiTuning.SKIER_FROM_BOTTOM + 0.6) / SkiTuning.TRAIL_SPACING).toInt() + 2)
    }

    // Rules: no bonuses

    @Test fun withoutBonusesThereAreNoDiamonds() {
        for (difficulty in difficulties) {
            for (seed in 0L until 100L) {
                val course = SkiGenerator.generate(difficulty, SeededRNG(seed), bonuses = false)
                assertTrue(course.diamonds.isEmpty(), "seed $seed")
                assertEquals(SkiModel.Outcome.WON, runBot(course).outcome, "seed $seed")
            }
            // With bonuses on (the default) the course is the same as before the rules existed.
            assertEquals(SkiGenerator.generate(difficulty, SeededRNG(7)), SkiGenerator.generate(difficulty, SeededRNG(7), bonuses = true))
        }
    }

    // Points quality

    @Test fun gateAccuracyIsOneAtTheCentreAndZeroAtTheEdgeOfWhatPasses() {
        val gate = SkiGate(3.0, 6.0, 1.4)
        val limit = 0.7 - SkiTuning.PASS_INSET
        assertEquals(1.0, gate.accuracy(3.0))
        assertTrue(abs(gate.accuracy(3 + limit / 2) - 0.5) < 1e-9)
        assertTrue(abs(gate.accuracy(3 - limit / 4) - 0.75) < 1e-9)
        assertEquals(0.0, gate.accuracy(3 + limit))
        assertEquals(0.0, gate.accuracy(3 - 0.7))
    }

    @Test fun straightThroughTheCentreIsPerfect() {
        val model = SkiModel(course())
        runToEnd(model)
        assertEquals(SkiModel.Outcome.WON, model.outcome)
        assertEquals(listOf(1.0), model.gateAccuracies)
        assertEquals(1.0, model.quality)
    }

    @Test fun offCentreCrossingScoresLess() {
        // The skier holds x = 3; the gate's centre is 0.3 to the right.
        val model = SkiModel(course(gateX = 3.3))
        runToEnd(model)
        assertEquals(SkiModel.Outcome.WON, model.outcome)
        val expected = 1 - 0.3 / (0.7 - SkiTuning.PASS_INSET)
        assertTrue(abs(model.quality - expected) < 1e-9)
    }

    @Test fun racingLineWinsAverageTheirGates() {
        for (difficulty in difficulties) {
            for (seed in 0L until 50L) {
                val model = runBot(puzzle(seed, difficulty))
                assertEquals(SkiModel.Outcome.WON, model.outcome)
                assertEquals(model.puzzle.gates.size, model.gateAccuracies.size)
                val mean = model.gateAccuracies.sum() / model.gateAccuracies.size
                assertTrue(abs(model.quality - mean) < 1e-9)
                // The racing line runs through every gate's centre.
                assertTrue(model.quality > 0.9, "seed $seed quality ${model.quality}")
            }
        }
    }

    @Test fun lossReportsTheShareOfGatesPassed() {
        val gates = listOf(SkiGate(3.0, 4.0, 1.4), SkiGate(1.2, 7.0, 1.4))
        val model = SkiModel(SkiPuzzle(3.0, gates, emptyList(), finishY = 9.0))
        runToEnd(model)
        assertEquals(SkiModel.Outcome.LOST, model.outcome)
        assertEquals(1, model.missedGate)
        assertEquals(0.5, model.quality)

        val missed = SkiModel(course(gateX = 1.5))
        runToEnd(missed)
        assertEquals(SkiModel.Outcome.LOST, missed.outcome)
        assertEquals(0.0, missed.quality)
        assertNotNull(missed.missedGate)
    }
}
