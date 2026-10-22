package com.mgibson.loopinggame.games.roadcrossing

import com.mgibson.loopinggame.core.MiniGameID
import com.mgibson.loopinggame.core.MiniGameRegistry
import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import kotlin.math.abs
import kotlin.math.max
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class RoadCrossingTest {
    private val difficulties = listOf(0.0, 0.2, 0.36, 0.52, 0.68, 0.84, 1.0) // 0, then one per tier
    private val seedCount = 200
    private val dt = 1.0 / 120

    private fun generate(difficulty: Double, seed: Long, bonuses: Boolean = true) =
        RoadCrossingGenerator.generate(difficulty, SeededRNG(seed), bonuses)

    @Test fun tierTableMatchesSpec() {
        val rows = Tier.entries.map { RoadCrossingGenerator.params(it) }
        assertEquals(listOf(8, 10, 11, 13, 14, 14), rows.map { it.trafficLanes })
        assertEquals(listOf(4, 5, 6, 0, 0, 0), rows.map { it.safeEvery }, "no resting on high tiers")
        assertEquals(listOf(1.54..2.97, 1.65..3.3, 1.87..3.63, 1.98..3.85, 2.2..4.18, 2.31..4.29), rows.map { it.speed })
        assertEquals(listOf(2.0, 2.2, 2.35, 2.5, 2.6, 2.7), rows.map { it.carLength.endInclusive })
        assertEquals(listOf(1.0, 0.9, 0.9, 0.85, 0.85, 0.85), rows.map { it.gapMargin })
        assertEquals(rows[5], RoadCrossingGenerator.params(Tier.SIX.difficulty))
        // Each tier is at least as hard as the one before: faster or equal traffic, no more margin.
        for ((a, b) in rows.zipWithNext()) {
            assertTrue(b.speed.endInclusive >= a.speed.endInclusive && b.gapMargin <= a.gapMargin)
            assertTrue(b.trafficLanes >= a.trafficLanes)
        }
    }

    @Test fun generatorInvariants() {
        for (difficulty in difficulties) {
            val p = RoadCrossingGenerator.params(difficulty)
            var totalAttempts = 0
            for (seed in 0L until seedCount) {
                val puzzle = generate(difficulty, seed)
                totalAttempts += puzzle.attempts
                assertTrue(puzzle.attempts <= RoadCrossingGenerator.MAX_ATTEMPTS, "fallback used, seed $seed")
                assertTrue(puzzle.lanes.first().isSafe && puzzle.lanes.last().isSafe)
                val traffic = puzzle.lanes.filter { !it.isSafe }
                assertEquals(p.trafficLanes, traffic.size)
                assertTrue(traffic.size in 8..16)
                assertTrue(puzzle.lanes.count { it.bonus != null } <= 1)
                val restRows = if (p.safeEvery > 0) (p.trafficLanes - 1) / p.safeEvery else 0
                assertEquals(traffic.size + 2 + restRows, puzzle.lanes.size)
                for (lane in traffic) {
                    assertTrue(lane.period >= RoadCrossingTuning.WIDTH)
                    assertTrue(lane.cars.size + (if (lane.bonus == null) 0 else 1) >= 2)
                    assertTrue(abs(lane.speed) in p.speed)
                    for (car in lane.cars) {
                        assertTrue(car.start >= 0 && car.start < lane.period)
                        assertTrue(car.length in p.carLength)
                    }
                    // Every gap keeps the player's column clear for longer than a hop plus margin.
                    for (gap in lane.gaps) {
                        assertTrue(lane.clearTime(gap) >= RoadCrossingTuning.HOP_TIME + p.gapMargin - 1e-9,
                            "gap $gap speed ${lane.speed} seed $seed")
                    }
                }
            }
            val average = totalAttempts.toDouble() / seedCount
            // Rejection sampling should rarely need many tries.
            assertTrue(average < 6, "d=$difficulty avg attempts $average")
        }
    }

    @Test fun waitingBotWins() {
        for (difficulty in difficulties) {
            for (seed in 0L until seedCount) {
                val time = RoadCrossingBot.solve(generate(difficulty, seed), dt)
                assertNotNull(time, "d=$difficulty seed $seed")
                assertTrue(time < RoadCrossingTuning.BOT_TIME_LIMIT)
            }
        }
    }

    @Test fun slowerBotUsuallyWins() {
        // A bot with a much bigger reaction allowance than the one used for validation, and no side
        // steps, should still get across a fair share of puzzles. Players can also step left and right
        // to find an opening, so they have far more options than this bot.
        for (difficulty in difficulties) {
            var wins = 0
            for (seed in 0L until 200) {
                if (RoadCrossingBot.solve(generate(difficulty, seed), dt, reaction = 0.45, timeLimit = 40.0) != null) wins++
            }
            assertTrue(wins >= 70, "d=$difficulty slower bot wins $wins/200")
        }
    }

    @Test fun crossingTakesLessThanTheReward() {
        val reward = MiniGameRegistry.info(MiniGameID.ROAD_CROSSING).reward
        for (tier in Tier.entries) {
            // The forward-only waiting bot is slower than a player who also steps aside, so its average
            // crossing time is a fair upper bound for a win. It must leave the reward clearly ahead.
            var total = 0.0
            var longest = 0.0
            for (seed in 0L until 200) {
                val time = RoadCrossingBot.solve(generate(tier.difficulty, seed), dt) ?: RoadCrossingTuning.BOT_TIME_LIMIT
                total += time
                longest = max(longest, time)
            }
            val average = total / 200
            assertTrue(average >= 2.5, "tier $tier average $average")
            assertTrue(average <= reward - 3, "tier $tier average $average")
        }
    }

    @Test fun bonusDiamondsAppearSometimes() {
        for (tier in Tier.entries) {
            var rounds = 0
            for (seed in 0L until 200) {
                val puzzle = generate(tier.difficulty, seed)
                val row = puzzle.bonusRow ?: continue
                val bonus = puzzle.lanes[row].bonus ?: continue
                rounds++
                val lane = puzzle.lanes[row]
                assertFalse(lane.isSafe)
                assertTrue(lane.cars.isNotEmpty())
                assertEquals(RoadCrossingTuning.BONUS_WIDTH, bonus.length)
                assertTrue(bonus.start >= 0 && bonus.start < lane.period)
                // The diamond never overlaps a car.
                for (car in lane.cars) {
                    val gapAhead = (car.start - bonus.start - bonus.length + lane.period) % lane.period
                    val gapBehind = (bonus.start - car.start - car.length + lane.period) % lane.period
                    assertTrue(gapAhead > 0 && gapBehind > 0, "seed $seed")
                }
            }
            assertTrue(rounds in 50..150, "tier $tier bonus rounds $rounds/200")
        }
    }

    @Test fun gapsRecurAtPlayerColumn() {
        // In any window of one full traffic period, every lane is clear for a hop plus margin.
        val margin = RoadCrossingGenerator.params(1.0).gapMargin
        for (seed in 0L until 100) {
            val puzzle = generate(1.0, seed)
            for (lane in puzzle.lanes.filter { !it.isSafe }) {
                val loop = lane.period / abs(lane.speed)
                var found = false
                var t = 0.0
                while (t < loop && !found) {
                    found = !lane.isBlocked(from = t, duration = RoadCrossingTuning.HOP_TIME + margin - 0.02)
                    t += 0.01
                }
                assertTrue(found, "seed $seed")
            }
        }
    }

    @Test fun sweptCheckMatchesSampling() {
        val puzzle = generate(0.7, 5)
        for (lane in puzzle.lanes.filter { !it.isSafe }) {
            for (i in 0 until 200) {
                val t = i * 0.05
                if (!lane.isBlocked(from = t, duration = 0.4)) {
                    for (k in 0..40) assertFalse(lane.isBlocked(t + 0.01 * k))
                }
            }
        }
    }

    // Model

    /** Start row, one traffic lane with a single car, goal row. */
    private fun singleCarPuzzle(start: Double, speed: Double = 2.0): RoadCrossingPuzzle {
        val lane = RoadCrossingLane(false, speed, 10.0, listOf(RoadCrossingCar(start, 1.5)))
        return RoadCrossingPuzzle(listOf(RoadCrossingLane.safe, lane, RoadCrossingLane.safe), 1)
    }

    private val playing = RoadCrossingModel.Outcome.PLAYING

    @Test fun hoppingIntoACarLoses() {
        // Car sits right on the player's column at t = 0.
        val model = RoadCrossingModel(singleCarPuzzle(RoadCrossingTuning.PLAYER_X - 0.75))
        model.hop()
        while (model.isMoving && model.outcome == playing && model.time < 30) model.step(dt)
        assertEquals(RoadCrossingModel.Outcome.LOST, model.outcome)
    }

    @Test fun collisionLaneSwitchesHalfwayThroughTheHop() {
        // Car moving right is on the player's column at t = 0 but clears it within the first half of the hop.
        val model = RoadCrossingModel(singleCarPuzzle(3.5, speed = 4.0))
        assertTrue(model.puzzle.lanes[1].isBlocked(0.0))
        model.hop()
        assertEquals(0, model.collisionRow)
        while (model.isMoving && model.time < 30) model.step(dt)
        assertEquals(1, model.collisionRow)
        assertEquals(playing, model.outcome)
    }

    @Test fun standingInTrafficEventuallyLoses() {
        // Car is well to the left and drives right towards the player.
        val model = RoadCrossingModel(singleCarPuzzle(0.0))
        model.step(dt)
        // Hop in while the lane is clear, then just stand there until the car arrives.
        while (model.puzzle.lanes[1].isBlocked(from = model.time, duration = 0.3) && model.time < 30) model.step(dt)
        model.hop()
        assertEquals(1, model.row)
        while (model.outcome == playing && model.time < 20) model.step(dt)
        assertEquals(RoadCrossingModel.Outcome.LOST, model.outcome)
    }

    @Test fun safeRowIsSafeForever() {
        val model = RoadCrossingModel(singleCarPuzzle(0.0))
        repeat(120 * 20) { model.step(dt) }
        assertEquals(playing, model.outcome)
        assertEquals(0, model.row)
    }

    @Test fun tapsDuringAHopAreQueued() {
        val model = RoadCrossingModel(singleCarPuzzle(8.0))
        model.hop()
        model.hop() // queued, not dropped
        assertEquals(1, model.row)
        assertEquals(1, model.queuedMoves.size)
        model.hop() // would go past the goal row: ignored
        assertEquals(1, model.queuedMoves.size)
        while (model.outcome == playing && model.time < 30) model.step(dt)
        assertEquals(model.puzzle.goalRow, model.row)
        assertEquals(RoadCrossingModel.Outcome.WON, model.outcome)
    }

    @Test fun crossingWins() {
        val model = RoadCrossingModel(singleCarPuzzle(8.0))
        model.hop()
        while (model.isMoving && model.time < 30) model.step(dt)
        model.hop()
        assertEquals(model.puzzle.goalRow, model.row)
        assertEquals(playing, model.outcome) // still mid-hop
        while (model.outcome == playing && model.time < 30) model.step(dt)
        assertEquals(RoadCrossingModel.Outcome.WON, model.outcome)
        model.hop() // no further rows
        assertEquals(model.puzzle.goalRow, model.row)
    }

    @Test fun laneWrapsAround() {
        val lane = RoadCrossingLane(false, -3.0, 9.0, listOf(RoadCrossingCar(1.0, 1.0)))
        assertTrue(abs(lane.carX(lane.cars[0], 1.0) - 7) < 1e-9)
        assertTrue(abs(lane.carX(lane.cars[0], 4.0) - 7) < 1e-9) // 1 - 12 + 18
        assertEquals(listOf(8.0), lane.gaps)
    }

    // Moving sideways

    /** Start row, two traffic lanes, goal row. Lane 1 has one car; lane 2 has no cars, only an optional bonus. */
    private fun twoLanePuzzle(car: Double, bonus: RoadCrossingCar? = null): RoadCrossingPuzzle {
        val lane1 = RoadCrossingLane(false, 2.0, 10.0, listOf(RoadCrossingCar(car, 1.5)))
        val lane2 = RoadCrossingLane(false, 1.0, 10.0, emptyList(), bonus)
        return RoadCrossingPuzzle(listOf(RoadCrossingLane.safe, lane1, lane2, RoadCrossingLane.safe), 1)
    }

    private fun settle(model: RoadCrossingModel) {
        while (model.isMoving && model.outcome == playing && model.time < 30) model.step(dt)
    }

    @Test fun sideMovesStayOnTheBoard() {
        val model = RoadCrossingModel(twoLanePuzzle(8.0))
        assertEquals(RoadCrossingTuning.START_COLUMN, model.column)
        repeat(10) {
            model.move(RoadCrossingMove.LEFT)
            settle(model)
        }
        assertEquals(0, model.column)
        assertEquals(0.5, model.playerX)
        repeat(10) {
            model.move(RoadCrossingMove.RIGHT)
            settle(model)
        }
        assertEquals(RoadCrossingTuning.COLUMNS - 1, model.column)
        assertEquals(0, model.row, "side steps never move you forward or back")
        assertEquals(playing, model.outcome)
    }

    @Test fun steppingAsideDodgesACar() {
        // A near-parked car sits on the start column in lane 1; the column beside it is clear.
        val lane1 = RoadCrossingLane(false, 0.01, 30.0, listOf(RoadCrossingCar(RoadCrossingTuning.PLAYER_X - 0.6, 1.2)))
        val puzzle = RoadCrossingPuzzle(listOf(RoadCrossingLane.safe, lane1, RoadCrossingLane.safe), 1)
        val straight = RoadCrossingModel(puzzle)
        straight.hop()
        settle(straight)
        assertEquals(RoadCrossingModel.Outcome.LOST, straight.outcome)

        val dodging = RoadCrossingModel(puzzle)
        dodging.move(RoadCrossingMove.RIGHT)
        dodging.move(RoadCrossingMove.RIGHT)
        dodging.hop()
        dodging.hop()
        while (dodging.outcome == playing && dodging.time < 10) dodging.step(dt)
        assertEquals(RoadCrossingModel.Outcome.WON, dodging.outcome)
    }

    @Test fun sideStepIntoACarLoses() {
        // A near-parked car covers the column right of the player in lane 1, clear of the player's own column.
        val lane1 = RoadCrossingLane(false, 0.01, 30.0, listOf(RoadCrossingCar(4.1, 1.2)))
        val puzzle = RoadCrossingPuzzle(listOf(RoadCrossingLane.safe, lane1, RoadCrossingLane.safe), 1)
        val model = RoadCrossingModel(puzzle)
        model.hop()
        settle(model)
        assertEquals(playing, model.outcome)
        model.move(RoadCrossingMove.RIGHT)
        settle(model)
        assertEquals(RoadCrossingModel.Outcome.LOST, model.outcome)
        assertEquals(RoadCrossingTuning.START_COLUMN + 1, model.column)
    }

    @Test fun queuedMovesPlayOutInOrder() {
        val model = RoadCrossingModel(twoLanePuzzle(8.0))
        model.move(RoadCrossingMove.RIGHT)
        model.move(RoadCrossingMove.RIGHT)
        model.move(RoadCrossingMove.FORWARD)
        model.move(RoadCrossingMove.LEFT)
        assertEquals(listOf(RoadCrossingMove.RIGHT, RoadCrossingMove.FORWARD, RoadCrossingMove.LEFT), model.queuedMoves)
        while ((model.isMoving || model.queuedMoves.isNotEmpty()) && model.time < 10) model.step(dt)
        assertEquals(1, model.row)
        assertEquals(RoadCrossingTuning.START_COLUMN + 1, model.column)
    }

    @Test fun bonusIsCollectedOnceAndDisappears() {
        // The diamond sits on the player's column in lane 2, moving slowly right.
        val width = RoadCrossingTuning.BONUS_WIDTH
        val bonus = RoadCrossingCar(RoadCrossingTuning.PLAYER_X - width / 2, width)
        val model = RoadCrossingModel(twoLanePuzzle(8.0, bonus))
        assertEquals(2, model.puzzle.bonusRow)
        model.hop()
        settle(model)
        assertFalse(model.bonusCollected)
        model.hop()
        assertEquals(2, model.row)
        // Collected once the player counts as being in lane 2 (halfway through the hop).
        while (model.collisionRow < 2 && model.time < 5) model.step(dt)
        assertTrue(model.bonusCollected)
        assertEquals(playing, model.outcome)
        repeat(120) { model.step(dt) }
        assertTrue(model.bonusCollected)
        assertEquals(playing, model.outcome)
    }

    @Test fun bonusMissedWhenNotTouched() {
        // The diamond is on the far side of the lane and moving away.
        val bonus = RoadCrossingCar(6.2, RoadCrossingTuning.BONUS_WIDTH)
        val lane = RoadCrossingLane(false, 0.5, 20.0, emptyList(), bonus)
        val model = RoadCrossingModel(RoadCrossingPuzzle(listOf(RoadCrossingLane.safe, lane, RoadCrossingLane.safe), 1))
        model.hop()
        settle(model)
        model.hop()
        while (model.outcome == playing && model.time < 30) model.step(dt)
        assertEquals(RoadCrossingModel.Outcome.WON, model.outcome)
        assertFalse(model.bonusCollected)
    }

    // Rules without bonuses

    @Test fun noBonusDiamondWithoutBonuses() {
        for (tier in Tier.entries) {
            var sawBonus = false
            for (seed in 0L until 60) {
                val plain = generate(tier.difficulty, seed, bonuses = false)
                val normal = generate(tier.difficulty, seed)
                assertNull(plain.bonusRow)
                assertTrue(plain.lanes.all { it.bonus == null })
                val row = normal.bonusRow
                if (row != null) {
                    sawBonus = true
                    // The same traffic, with the car the diamond replaced still in its lane.
                    assertEquals(normal.lanes.size, plain.lanes.size)
                    assertEquals(normal.lanes[row].cars.size + 1, plain.lanes[row].cars.size)
                } else {
                    assertEquals(normal, plain)
                }
            }
            assertTrue(sawBonus, "the normal rules still offer the diamond")
        }
    }
}
