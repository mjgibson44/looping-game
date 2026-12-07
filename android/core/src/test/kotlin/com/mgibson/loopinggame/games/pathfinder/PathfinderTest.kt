package com.mgibson.loopinggame.games.pathfinder

import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import com.mgibson.loopinggame.games.pathfinder.PathfinderHeading.DOWN
import com.mgibson.loopinggame.games.pathfinder.PathfinderHeading.LEFT
import com.mgibson.loopinggame.games.pathfinder.PathfinderHeading.RIGHT
import com.mgibson.loopinggame.games.pathfinder.PathfinderHeading.UP
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotEquals
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

private typealias Cell = PathfinderPuzzle.Cell

class PathfinderTest {
    private val difficulties = listOf(0.2, 0.36, 0.52, 0.68, 0.84, 1.0) // one per tier

    private fun puzzle(seed: Long, difficulty: Double): PathfinderPuzzle = PathfinderGenerator.make(difficulty, SeededRNG(seed))

    /** A hand-made open grid: start bottom-middle facing up, goal top-middle. */
    private fun openGrid(
        columns: Int = 3, rows: Int = 4, rocks: List<Cell> = emptyList(), limit: Int = 10, heading: PathfinderHeading = UP,
    ): PathfinderPuzzle {
        val blocked = MutableList(columns * rows) { false }
        for (rock in rocks) blocked[rock.row * columns + rock.column] = true
        return PathfinderPuzzle(columns, rows, blocked, Cell(1, rows - 1), heading, Cell(1, 0), rows - 1, limit)
    }

    // Headings

    @Test fun turnsAreRelativeToTheWayYouFace() {
        assertEquals(LEFT, UP.applying(PathfinderMove.LEFT))
        assertEquals(RIGHT, UP.applying(PathfinderMove.RIGHT))
        assertEquals(RIGHT, DOWN.applying(PathfinderMove.LEFT))
        assertEquals(LEFT, DOWN.applying(PathfinderMove.RIGHT))
        assertEquals(DOWN, LEFT.applying(PathfinderMove.LEFT))
        assertEquals(RIGHT, RIGHT.applying(PathfinderMove.FORWARD))
    }

    // Generator

    @Test fun generatorIsDeterministic() {
        assertEquals(puzzle(3, 1.0), puzzle(3, 1.0))
        assertNotEquals(puzzle(3, 1.0), puzzle(4, 1.0))
    }

    @Test fun tierTableMatchesSpec() {
        val rows = Tier.entries.map { PathfinderGenerator.settings(it) }
        assertEquals(listOf(5, 6, 6, 7, 7, 8), rows.map { it.columns })
        assertEquals(listOf(6, 7, 8, 8, 9, 9), rows.map { it.rows })
        assertEquals(listOf(4, 2, 2, 2, 2, 0), rows.map { it.slack })
        assertTrue(rows.all { it.slack % 2 == 0 }, "every route has the same parity, so odd slack is unusable")
        assertEquals(listOf(2, 3, 4, 4, 5, 5), rows.map { it.minTurns })
        assertEquals(listOf(true, true, false, true, true, true), rows.map { it.startHeadings.contains(UP) })
        val bottom = rows.filter { it.start == PathfinderGenerator.Start.BOTTOM }
        assertTrue(bottom.none { it.startHeadings.contains(DOWN) }, "never start facing the bottom edge")
        assertEquals(
            listOf(PathfinderGenerator.Start.BOTTOM, PathfinderGenerator.Start.BOTTOM, PathfinderGenerator.Start.BOTTOM,
                PathfinderGenerator.Start.MIDDLE, PathfinderGenerator.Start.MIDDLE, PathfinderGenerator.Start.MIDDLE),
            rows.map { it.start },
        )
        assertEquals(
            listOf(PathfinderGenerator.Routes.ANY, PathfinderGenerator.Routes.ANY, PathfinderGenerator.Routes.ANY,
                PathfinderGenerator.Routes.SEVERAL, PathfinderGenerator.Routes.SEVERAL, PathfinderGenerator.Routes.ONLY_ONE),
            rows.map { it.routes },
        )
    }

    @Test fun everyGridIsSolvableWithinTheLimit() {
        for (difficulty in difficulties) {
            val settings = PathfinderGenerator.settings(difficulty)
            for (seed in 0L until 300L) {
                val p = puzzle(seed, difficulty)
                assertTrue(p.columns == settings.columns && p.rows == settings.rows)
                when (settings.start) {
                    PathfinderGenerator.Start.BOTTOM -> assertTrue(p.start.row == p.rows - 1 && p.goal.row == 0)
                    PathfinderGenerator.Start.MIDDLE -> {
                        assertTrue(p.start.column in (p.columns - 1) / 2..p.columns / 2 && p.start.row in (p.rows - 1) / 2..p.rows / 2)
                        assertTrue(p.goal.row == 0 || p.goal.row == p.rows - 1 || p.goal.column == 0 || p.goal.column == p.columns - 1)
                        val distance = kotlin.math.abs(p.goal.column - p.start.column) + kotlin.math.abs(p.goal.row - p.start.row)
                        assertTrue(distance >= PathfinderGenerator.MIN_GOAL_DISTANCE)
                    }
                }
                assertTrue(settings.startHeadings.contains(p.startHeading))
                assertTrue(!p.isBlocked(p.start) && !p.isBlocked(p.goal))
                val route = assertNotNull(PathfinderGenerator.solve(p), "no route, seed $seed d $difficulty")
                assertEquals(p.shortest, route.size)
                assertEquals(p.shortest + settings.slack, p.moveLimit)
                assertTrue(PathfinderGenerator.turns(route) >= settings.minTurns, "seed $seed")
                if (settings.start == PathfinderGenerator.Start.BOTTOM) {
                    assertFalse(PathfinderGenerator.headsDown(route, p.startHeading), "seed $seed d $difficulty")
                }
                assertTrue(PathfinderGenerator.hasRoutes(p, settings.routes), "seed $seed d $difficulty")
                // There's always a first move that doesn't crash.
                assertTrue(PathfinderMove.entries.any { !p.isBlocked(p.start.moved(p.startHeading.applying(it))) })
                // Replaying the route wins on its last move.
                val model = PathfinderModel(p)
                for (move in route) {
                    assertEquals(PathfinderModel.Outcome.PLAYING, model.outcome)
                    model.move(move)
                }
                assertEquals(PathfinderModel.Outcome.WON, model.outcome, "seed $seed d $difficulty")
                assertEquals(settings.slack, model.movesLeft)
                assertTrue(model.madePar && model.canMakePar, "the shortest route makes par")
            }
        }
    }

    @Test fun middleTiersOfferSeveralWaysAndTheTopTierJustOne() {
        for (seed in 0L until 200L) {
            val several = puzzle(seed, 0.68)
            val working = PathfinderGenerator.firstMoveRouteLengths(several).count { it != null && it <= several.moveLimit }
            assertTrue(working >= 2, "tier 4 seed $seed: at least two first moves still make it")

            val one = puzzle(seed, 1.0)
            val lengths = PathfinderGenerator.firstMoveRouteLengths(one)
            assertEquals(1, lengths.count { it != null && it <= one.moveLimit }, "tier 6 seed $seed: one first move")
            assertEquals(1, PathfinderGenerator.shortestRouteCount(one), "tier 6 seed $seed: one route")
            assertTrue(lengths.any { it != null && it > one.moveLimit && it <= one.moveLimit + PathfinderGenerator.DECOY_EXTRA },
                "tier 6 seed $seed: a decoy that's nearly short enough")
        }
    }

    @Test fun shortestRouteCountTellsOneRouteFromSeveral() {
        assertEquals(1, PathfinderGenerator.shortestRouteCount(openGrid()), "straight up is the only 3-move route")
        // To the top-left corner from bottom-middle, several 4-move routes turn left at different rows.
        val corner = openGrid().copy(goal = Cell(0, 0), shortest = 4)
        assertEquals(2, PathfinderGenerator.shortestRouteCount(corner), "counts stop at 2")
        assertEquals(listOf(4, 4, 6), PathfinderGenerator.firstMoveRouteLengths(corner), "left, forward, right")
        val blocked = openGrid(rocks = listOf(Cell(0, 2), Cell(0, 1)))
        assertEquals(listOf(null, 3, 5), PathfinderGenerator.firstMoveRouteLengths(blocked))
    }

    @Test fun headsDownSpotsADoubleBack() {
        assertFalse(PathfinderGenerator.headsDown(listOf(PathfinderMove.FORWARD, PathfinderMove.LEFT, PathfinderMove.RIGHT, PathfinderMove.RIGHT, PathfinderMove.LEFT), UP))
        assertTrue(PathfinderGenerator.headsDown(listOf(PathfinderMove.LEFT, PathfinderMove.LEFT), UP), "two lefts from up face down")
        assertTrue(PathfinderGenerator.headsDown(listOf(PathfinderMove.LEFT), LEFT), "a left turn from left faces down")
        assertFalse(PathfinderGenerator.headsDown(listOf(PathfinderMove.RIGHT, PathfinderMove.RIGHT), LEFT), "a hairpin at the top is fine")
    }

    // Model

    @Test fun steppingIntoARockLoses() {
        val model = PathfinderModel(openGrid(rocks = listOf(Cell(1, 2))))
        model.move(PathfinderMove.FORWARD)
        assertEquals(PathfinderModel.Outcome.LOST, model.outcome)
        assertEquals(PathfinderModel.Loss.CRASHED, model.loss)
        assertEquals(Cell(1, 2), model.crashCell)
        assertEquals(Cell(1, 3), model.cell)
    }

    @Test fun steppingOffTheGridLoses() {
        val model = PathfinderModel(openGrid(heading = DOWN))
        model.move(PathfinderMove.FORWARD)
        assertEquals(PathfinderModel.Loss.CRASHED, model.loss)
        val sideways = PathfinderModel(openGrid())
        sideways.move(PathfinderMove.LEFT)
        assertEquals(PathfinderModel.Outcome.PLAYING, sideways.outcome)
        assertEquals(Cell(0, 3), sideways.cell)
        sideways.move(PathfinderMove.LEFT)
        assertEquals(PathfinderModel.Loss.CRASHED, sideways.loss, "facing left, a left turn points down off the grid")
    }

    @Test fun runningOutOfMovesLoses() {
        val model = PathfinderModel(openGrid(limit = 4))
        model.move(PathfinderMove.LEFT)
        model.move(PathfinderMove.RIGHT)
        model.move(PathfinderMove.RIGHT)
        assertEquals(PathfinderModel.Outcome.PLAYING, model.outcome)
        assertEquals(1, model.movesLeft)
        model.move(PathfinderMove.LEFT)
        assertEquals(PathfinderModel.Outcome.LOST, model.outcome)
        assertEquals(PathfinderModel.Loss.OUT_OF_MOVES, model.loss)
    }

    @Test fun parNeedsTheFewestMoves() {
        // Straight up is par (3). A detour still wins, but loses the bonus as soon as it starts.
        val straight = PathfinderModel(openGrid())
        repeat(3) { straight.move(PathfinderMove.FORWARD) }
        assertTrue(straight.outcome == PathfinderModel.Outcome.WON && straight.madePar)

        val detour = PathfinderModel(openGrid())
        detour.move(PathfinderMove.FORWARD)
        assertTrue(detour.canMakePar)
        detour.move(PathfinderMove.LEFT)
        assertFalse(detour.canMakePar)
        detour.move(PathfinderMove.RIGHT)
        detour.move(PathfinderMove.RIGHT)
        detour.move(PathfinderMove.LEFT)
        assertEquals(PathfinderModel.Outcome.WON, detour.outcome)
        assertFalse(detour.madePar)
    }

    @Test fun parIsReportedOnlyOnAWin() {
        val model = PathfinderModel(openGrid(rocks = listOf(Cell(1, 2))))
        model.move(PathfinderMove.FORWARD)
        assertEquals(PathfinderModel.Outcome.LOST, model.outcome)
        assertTrue(!model.madePar && !model.canMakePar)
    }

    @Test fun reachingTheGoalWinsAndFreezes() {
        val model = PathfinderModel(openGrid())
        repeat(3) { model.move(PathfinderMove.FORWARD) }
        assertEquals(PathfinderModel.Outcome.WON, model.outcome)
        assertEquals(4, model.trail.size)
        model.move(PathfinderMove.FORWARD)
        assertEquals(3, model.moves)
    }

    // Points quality

    @Test fun movesQualityFallsFromParToTheLimit() {
        assertEquals(1.0, PathfinderModel.movesQuality(5, 5, 9))
        assertEquals(0.5, PathfinderModel.movesQuality(7, 5, 9))
        assertEquals(0.0, PathfinderModel.movesQuality(9, 5, 9))
        assertEquals(1.0, PathfinderModel.movesQuality(4, 4, 4)) // no slack
    }

    @Test fun qualityIsReportedForWinsOnly() {
        val straight = PathfinderModel(openGrid(limit = 7))
        repeat(3) { straight.move(PathfinderMove.FORWARD) }
        assertEquals(1.0, straight.quality)

        // Par 3, limit 7: a 5-move detour is halfway.
        val detour = PathfinderModel(openGrid(limit = 7))
        for (move in listOf(PathfinderMove.FORWARD, PathfinderMove.LEFT, PathfinderMove.RIGHT, PathfinderMove.RIGHT, PathfinderMove.LEFT)) {
            detour.move(move)
        }
        assertEquals(PathfinderModel.Outcome.WON, detour.outcome)
        assertEquals(0.5, detour.quality)

        val crashed = PathfinderModel(openGrid(rocks = listOf(Cell(1, 2))))
        crashed.move(PathfinderMove.FORWARD)
        assertEquals(PathfinderModel.Outcome.LOST, crashed.outcome)
        assertEquals(0.0, crashed.quality)
    }
}
