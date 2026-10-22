package com.mgibson.loopinggame.games.pathfinder

import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier

/**
 * One grid. Cells are (column, row) with row 0 at the top. The player starts on the bottom row and
 * steers with moves relative to the way they face: turn left and step, step forward, or turn right and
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
    data class Settings(
        val columns: Int,
        val rows: Int,
        /** Share of cells that are rocks. */
        val rockDensity: Double,
        /** Spare moves on top of the shortest route. */
        val slack: Int,
        /** The shortest route found turns at least this many times. */
        val minTurns: Int,
        /**
         * Which way the player can start facing. Anything but up swaps how left and right feel from the
         * first move.
         */
        val startHeadings: List<PathfinderHeading>,
    )

    const val MAX_ATTEMPTS = 600

    // Tuning table (one row per difficulty tier)

    /** Per-tier settings. Edit here to tune. */
    fun settings(tier: Tier): Settings {
        val up = listOf(PathfinderHeading.UP)
        val turned = listOf(PathfinderHeading.LEFT, PathfinderHeading.RIGHT, PathfinderHeading.DOWN)
        //                    grid  rocks  slack  turns  start facing
        return tier.pick(
            /* tier 1 */ Settings(5, 6, 0.18, 4, 2, up),
            /* tier 2 */ Settings(6, 7, 0.22, 3, 3, up),
            /* tier 3 */ Settings(6, 8, 0.25, 2, 4, turned),
            /* tier 4 */ Settings(7, 8, 0.28, 2, 5, turned),
            /* tier 5 */ Settings(7, 9, 0.3, 1, 6, turned),
            /* tier 6 */ Settings(8, 9, 0.32, 1, 7, turned),
        )
    }

    fun settings(difficulty: Double): Settings = settings(Tier.of(difficulty))

    fun make(difficulty: Double, rng: SeededRNG): PathfinderPuzzle {
        val settings = settings(difficulty)
        val columns = settings.columns
        val rows = settings.rows
        repeat(MAX_ATTEMPTS) {
            val start = PathfinderPuzzle.Cell(rng.nextInt(columns), rows - 1)
            val goal = PathfinderPuzzle.Cell(rng.nextInt(columns), 0)
            val heading = if (settings.startHeadings.isEmpty()) PathfinderHeading.UP else rng.pick(settings.startHeadings)
            val blocked = MutableList(columns * rows) { rng.chance(settings.rockDensity) }
            blocked[start.row * columns + start.column] = false
            blocked[goal.row * columns + goal.column] = false
            val candidate = PathfinderPuzzle(columns, rows, blocked, start, heading, goal, 0, 0)
            val route = solve(candidate) ?: return@repeat
            if (turns(route) < settings.minTurns) return@repeat
            return candidate.copy(shortest = route.size, moveLimit = route.size + settings.slack)
        }
        // Practically unreachable (tests check many seeds): an open grid, straight up.
        val start = PathfinderPuzzle.Cell(columns / 2, rows - 1)
        return PathfinderPuzzle(
            columns, rows, List(columns * rows) { false }, start, PathfinderHeading.UP,
            PathfinderPuzzle.Cell(columns / 2, 0), rows - 1, rows - 1 + settings.slack,
        )
    }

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

    fun turns(moves: List<PathfinderMove>): Int = moves.count { it != PathfinderMove.FORWARD }
}
