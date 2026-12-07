package com.mgibson.loopinggame.games.pathfinder

import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier

/**
 * One grid. Cells are (column, row) with row 0 at the top. The player starts on the bottom row (near
 * the middle from tier 4) and steers with moves relative to the way they face: turn left and step, step forward, or turn right and
 * step.
 */
data class PathfinderPuzzle(
    val columns: Int,
    val rows: Int,
    /** Rocks, indexed `row * columns + column`. */
    val blocked: List<Boolean>,
    val start: Cell,
    val startHeading: PathfinderHeading,
    val goal: Cell,
    /** Fewest moves that reach the goal. */
    val shortest: Int,
    /** Moves allowed before the round is lost. */
    val moveLimit: Int,
) {
    data class Cell(val column: Int, val row: Int) {
        fun moved(heading: PathfinderHeading): Cell = Cell(column + heading.dColumn, row + heading.dRow)
    }

    fun contains(cell: Cell): Boolean = cell.column in 0 until columns && cell.row in 0 until rows

    fun isBlocked(cell: Cell): Boolean = !contains(cell) || blocked[cell.row * columns + cell.column]
}

enum class PathfinderHeading(val dColumn: Int, val dRow: Int) {
    UP(0, -1), RIGHT(1, 0), DOWN(0, 1), LEFT(-1, 0);

    val turnedLeft: PathfinderHeading get() = entries[(ordinal + 3) % 4]
    val turnedRight: PathfinderHeading get() = entries[(ordinal + 1) % 4]

    fun applying(move: PathfinderMove): PathfinderHeading = when (move) {
        PathfinderMove.LEFT -> turnedLeft
        PathfinderMove.FORWARD -> this
        PathfinderMove.RIGHT -> turnedRight
    }
}

enum class PathfinderMove { LEFT, FORWARD, RIGHT }

object PathfinderGenerator {
    /** Where the player starts. */
    enum class Start {
        /** On the bottom row, with the flag on the top row. */
        BOTTOM,
        /**
         * Near the middle of the board, facing any way, with the flag on the edge: there are routes off
         * in several directions and the player has to pick one quickly.
         */
        MIDDLE,
    }

    /** How many ways to the flag fit in the move limit. */
    enum class Routes {
        /** No rule beyond a route existing. */
        ANY,
        /** At least two of the three first moves still reach the flag within the limit. */
        SEVERAL,
        /**
         * Exactly one route fits the limit (no slack and a single shortest route), and another first
         * move also leads to the flag but needs a few moves too many, so it looks just as good.
         */
        ONLY_ONE,
    }

    data class Settings(
        val columns: Int,
        val rows: Int,
        /** Share of cells that are rocks. */
        val rockDensity: Double,
        /**
         * Spare moves on top of the shortest route. Keep it even: every route to the flag has the same
         * odd-or-even length (each move steps one cell, like a bishop's colour on a chessboard), so an odd
         * slack hides a move that can never be used.
         */
        val slack: Int,
        /** The shortest route found turns at least this many times. */
        val minTurns: Int,
        /**
         * Which way the player can start facing from the bottom row. Sideways swaps how left and right
         * feel from the first move. Never down: on the bottom row that faces the edge, and getting back
         * up means doubling back, which reads as a trap. A middle start faces any way.
         */
        val startHeadings: List<PathfinderHeading>,
        val start: Start = Start.BOTTOM,
        val routes: Routes = Routes.ANY,
    )

    const val MAX_ATTEMPTS = 1500

    /** A middle start's flag is at least this many cells away (across plus down). */
    const val MIN_GOAL_DISTANCE = 5

    /** In `Routes.ONLY_ONE`, the decoy route is at most this many moves over the limit. */
    const val DECOY_EXTRA = 4

    // Tuning table (one row per difficulty tier)

    /** Per-tier settings. Edit here to tune. */
    fun settings(tier: Tier): Settings {
        val up = listOf(PathfinderHeading.UP)
        val sideways = listOf(PathfinderHeading.LEFT, PathfinderHeading.RIGHT)
        val any = PathfinderHeading.entries.toList()
        //                    grid  rocks  slack  turns  start facing
        return tier.pick(
            /* tier 1 */ Settings(5, 6, 0.18, 4, 2, up),
            /* tier 2 */ Settings(6, 7, 0.22, 2, 3, up),
            /* tier 3 */ Settings(6, 8, 0.25, 2, 4, sideways),
            /* tier 4 */ Settings(7, 8, 0.28, 2, 4, any, Start.MIDDLE, Routes.SEVERAL),
            /* tier 5 */ Settings(7, 9, 0.3, 2, 5, any, Start.MIDDLE, Routes.SEVERAL),
            /* tier 6 */ Settings(8, 9, 0.32, 0, 5, any, Start.MIDDLE, Routes.ONLY_ONE),
        )
    }

    fun settings(difficulty: Double): Settings = settings(Tier.of(difficulty))

    fun make(difficulty: Double, rng: SeededRNG): PathfinderPuzzle {
        val settings = settings(difficulty)
        val columns = settings.columns
        val rows = settings.rows
        repeat(MAX_ATTEMPTS) {
            val (start, goal) = when (settings.start) {
                Start.BOTTOM -> PathfinderPuzzle.Cell(rng.nextInt(columns), rows - 1) to PathfinderPuzzle.Cell(rng.nextInt(columns), 0)
                Start.MIDDLE -> {
                    val start = PathfinderPuzzle.Cell(rng.nextInt((columns - 1) / 2..columns / 2), rng.nextInt((rows - 1) / 2..rows / 2))
                    start to rng.pick(edgeCells(columns, rows).filter { distance(it, start) >= MIN_GOAL_DISTANCE })
                }
            }
            val heading = if (settings.startHeadings.isEmpty()) PathfinderHeading.UP else rng.pick(settings.startHeadings)
            val blocked = MutableList(columns * rows) { rng.chance(settings.rockDensity) }
            blocked[start.row * columns + start.column] = false
            blocked[goal.row * columns + goal.column] = false
            val candidate = PathfinderPuzzle(columns, rows, blocked, start, heading, goal, 0, 0)
            // Keep only grids the solver can finish, with enough turns. From the bottom row the shortest
            // route must never head back down: a route that doubles back makes the start look like a dead end.
            val route = solve(candidate) ?: return@repeat
            if (turns(route) < settings.minTurns) return@repeat
            if (settings.start == Start.BOTTOM && headsDown(route, heading)) return@repeat
            val puzzle = candidate.copy(shortest = route.size, moveLimit = route.size + settings.slack)
            if (!hasRoutes(puzzle, settings.routes)) return@repeat
            return puzzle
        }
        // Practically unreachable (tests check many seeds): an open grid, straight up.
        val start = PathfinderPuzzle.Cell(columns / 2, rows - 1)
        return PathfinderPuzzle(
            columns, rows, List(columns * rows) { false }, start, PathfinderHeading.UP,
            PathfinderPuzzle.Cell(columns / 2, 0), rows - 1, rows - 1 + settings.slack,
        )
    }

    /** Whether the puzzle's routes match the rule. */
    fun hasRoutes(puzzle: PathfinderPuzzle, routes: Routes): Boolean = when (routes) {
        Routes.ANY -> true
        Routes.SEVERAL -> firstMoveRouteLengths(puzzle).count { it != null && it <= puzzle.moveLimit } >= 2
        Routes.ONLY_ONE -> {
            val lengths = firstMoveRouteLengths(puzzle).filterNotNull()
            puzzle.moveLimit == puzzle.shortest && shortestRouteCount(puzzle) == 1 &&
                lengths.count { it <= puzzle.moveLimit } == 1 &&
                lengths.any { it > puzzle.moveLimit && it <= puzzle.moveLimit + DECOY_EXTRA }
        }
    }

    /**
     * For each first move (left, forward, right), the fewest moves to the flag that start with it, or
     * null when it crashes or can't reach the flag.
     */
    fun firstMoveRouteLengths(puzzle: PathfinderPuzzle): List<Int?> = PathfinderMove.entries.map { move ->
        val heading = puzzle.startHeading.applying(move)
        val cell = puzzle.start.moved(heading)
        if (puzzle.isBlocked(cell)) null else solve(puzzle, cell, heading)?.let { it.size + 1 }
    }

    /** How many different shortest routes reach the flag, counting no higher than 2. */
    fun shortestRouteCount(puzzle: PathfinderPuzzle): Int {
        data class State(val cell: PathfinderPuzzle.Cell, val heading: PathfinderHeading)

        val first = State(puzzle.start, puzzle.startHeading)
        val distance = hashMapOf(first to 0)
        val count = hashMapOf(first to 1)
        val queue = mutableListOf(first)
        var head = 0
        var goalDistance = Int.MAX_VALUE
        var routes = 0
        while (head < queue.size) {
            val state = queue[head]
            head++
            val d = distance.getValue(state)
            if (d > goalDistance) break
            if (state.cell == puzzle.goal) {
                goalDistance = d
                routes = minOf(2, routes + count.getValue(state))
                continue
            }
            for (move in PathfinderMove.entries) {
                val nextHeading = state.heading.applying(move)
                val nextCell = state.cell.moved(nextHeading)
                if (puzzle.isBlocked(nextCell)) continue
                val next = State(nextCell, nextHeading)
                val known = distance[next]
                if (known == null) {
                    distance[next] = d + 1
                    count[next] = count.getValue(state)
                    queue += next
                } else if (known == d + 1) {
                    count[next] = minOf(2, count.getValue(next) + count.getValue(state))
                }
            }
        }
        return routes
    }

    private fun edgeCells(columns: Int, rows: Int): List<PathfinderPuzzle.Cell> =
        (0 until rows).flatMap { row -> (0 until columns).map { PathfinderPuzzle.Cell(it, row) } }
            .filter { it.row == 0 || it.row == rows - 1 || it.column == 0 || it.column == columns - 1 }

    private fun distance(a: PathfinderPuzzle.Cell, b: PathfinderPuzzle.Cell): Int =
        kotlin.math.abs(a.column - b.column) + kotlin.math.abs(a.row - b.row)

    /** A shortest move list from the start to the goal, or null when it can't be reached. */
    fun solve(puzzle: PathfinderPuzzle): List<PathfinderMove>? = solve(puzzle, puzzle.start, puzzle.startHeading)

    /**
     * A shortest move list from `cell`, facing `heading`, to the goal, or null when it can't be reached.
     * Breadth-first over (cell, heading), since the same cell can be entered facing different ways.
     */
    fun solve(puzzle: PathfinderPuzzle, cell: PathfinderPuzzle.Cell, heading: PathfinderHeading): List<PathfinderMove>? {
        data class State(val cell: PathfinderPuzzle.Cell, val heading: PathfinderHeading)

        val first = State(cell, heading)
        val parent = HashMap<State, Pair<State, PathfinderMove>>()
        val seen = hashSetOf(first)
        val queue = mutableListOf(first)
        var head = 0
        while (head < queue.size) {
            val state = queue[head]
            head++
            if (state.cell == puzzle.goal) {
                val moves = mutableListOf<PathfinderMove>()
                var current = state
                while (true) {
                    val step = parent[current] ?: break
                    moves += step.second
                    current = step.first
                }
                return moves.reversed()
            }
            for (move in PathfinderMove.entries) {
                val nextHeading = state.heading.applying(move)
                val nextCell = state.cell.moved(nextHeading)
                if (puzzle.isBlocked(nextCell)) continue
                val next = State(nextCell, nextHeading)
                if (!seen.add(next)) continue
                parent[next] = Pair(state, move)
                queue += next
            }
        }
        return null
    }

    /** Whether following `moves` from `heading` ever steps down the board, away from the flag's row. */
    fun headsDown(moves: List<PathfinderMove>, from: PathfinderHeading): Boolean {
        var heading = from
        for (move in moves) {
            heading = heading.applying(move)
            if (heading == PathfinderHeading.DOWN) return true
        }
        return false
    }

    fun turns(moves: List<PathfinderMove>): Int = moves.count { it != PathfinderMove.FORWARD }
}
