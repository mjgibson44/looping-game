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
        assertEquals(listOf(4, 3, 2, 2, 1, 1), rows.map { it.slack })
        assertEquals(listOf(2, 3, 4, 5, 6, 7), rows.map { it.minTurns })
        assertEquals(listOf(true, true, false, false, false, false), rows.map { it.startHeadings.contains(UP) })
    }

    @Test fun everyGridIsSolvableWithinTheLimit() {
        for (difficulty in difficulties) {
            val settings = PathfinderGenerator.settings(difficulty)
            for (seed in 0L until 400L) {
                val p = puzzle(seed, difficulty)
                assertTrue(p.columns == settings.columns && p.rows == settings.rows)
                assertTrue(p.start.row == p.rows - 1 && p.goal.row == 0)
                assertTrue(settings.startHeadings.contains(p.startHeading))
                assertTrue(!p.isBlocked(p.start) && !p.isBlocked(p.goal))
                val route = assertNotNull(PathfinderGenerator.solve(p), "no route, seed $seed d $difficulty")
                assertEquals(p.shortest, route.size)
                assertEquals(p.shortest + settings.slack, p.moveLimit)
                assertTrue(PathfinderGenerator.turns(route) >= settings.minTurns, "seed $seed")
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
