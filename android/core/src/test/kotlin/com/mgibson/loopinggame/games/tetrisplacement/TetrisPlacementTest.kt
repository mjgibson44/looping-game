package com.mgibson.loopinggame.games.tetrisplacement

import com.mgibson.loopinggame.core.MiniGameID
import com.mgibson.loopinggame.core.MiniGameRegistry
import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlin.test.fail

class TetrisPlacementTest {
    private fun puzzle(difficulty: Double, seed: Long): TetrisPuzzle = TetrisPlacementGenerator.make(difficulty, SeededRNG(seed))

    /** Sweeps the current piece to `column`, drops it and runs the fall until it locks. */
    private fun play(model: TetrisPlacementModel, column: Int) {
        val index = model.pieceIndex
        var n = 0
        while (n < 100 && model.x != column) {
            model.step(model.puzzle.stepInterval)
            n++
        }
        model.step(TetrisPlacementModel.DROP_GRACE_WINDOW) // past the touch-latency grace window
        assertEquals(column, model.x)
        assertTrue(model.drop())
        n = 0
        while (n < 1000 && model.pieceIndex == index && model.outcome == TetrisPlacementModel.Outcome.PLAYING) {
            model.step(1.0 / 120.0)
            n++
        }
    }

    @Test fun generatorInvariantsAcrossSeeds() {
        for (seed in 0 until 600) {
            val difficulty = (seed % 11) / 10.0
            val p = puzzle(difficulty, seed.toLong())
            val tuning = TetrisPlacementGenerator.tuning(Tier.of(difficulty))
            assertTrue(p.isCarved, "seed $seed fell back")
            assertEquals(tuning.carvedPieces, p.pieces.size)
            assertEquals(p.pieces.size, p.solution.size)
            assertEquals(p.pieces.size, p.startsFromLeft.size)
            assertTrue(p.board.width == TetrisPuzzle.WIDTH && p.board.height == TetrisPuzzle.HEIGHT)
            assertTrue(p.board.topRow < TetrisPuzzle.DANGER_ROW)
            assertTrue(p.board.topRow >= 4, "board should look half-built")
            for (y in 0 until p.board.height) assertFalse(p.board.isRowFull(y))
            for ((shape, x) in p.pieces.zip(p.solution)) assertTrue(x >= 0 && x + shape.width <= TetrisPuzzle.WIDTH)
            val lines = TetrisRules.linesCleared(p.board, p.pieces, p.solution, TetrisPuzzle.DANGER_ROW)
            assertTrue((lines ?: -1) >= p.requiredLines)
            assertEquals(tuning.requiredLines, p.requiredLines)
            assertEquals(tuning.previewCount, p.previewCount)
            assertEquals(tuning.stepInterval, p.stepInterval)
        }
    }

    @Test fun tierTable() {
        data class Row(val tier: Tier, val carved: Int, val sweep: Double, val lines: Int, val preview: Int)
        val expected = listOf(
            Row(Tier.ONE, 5, 0.26, 2, 4), Row(Tier.TWO, 6, 0.24, 2, 4), Row(Tier.THREE, 6, 0.22, 3, 4),
            Row(Tier.FOUR, 7, 0.20, 3, 3), Row(Tier.FIVE, 7, 0.18, 3, 2), Row(Tier.SIX, 8, 0.16, 4, 2),
        )
        assertEquals(Tier.entries.toList(), expected.map { it.tier })
        for (row in expected) {
            val p = puzzle(row.tier.difficulty, 5)
            assertEquals(row.carved, p.pieces.size)
            assertEquals(row.sweep, p.stepInterval)
            assertEquals(row.lines, p.requiredLines)
            assertEquals(row.preview, p.previewCount)
            assertEquals(row.preview, TetrisPlacementModel(p).upcoming.size)
        }
    }

    @Test fun tiersGetHarder() {
        val rows = Tier.entries.map { TetrisPlacementGenerator.tuning(it) }
        for ((easier, harder) in rows.zipWithNext()) {
            assertTrue(harder.stepInterval < easier.stepInterval)
            assertTrue(harder.carvedPieces >= easier.carvedPieces)
            assertTrue(harder.requiredLines >= easier.requiredLines)
            assertTrue(harder.previewCount <= easier.previewCount)
        }
    }

    // Solver

    private data class State(val tiles: List<TetrisTile?>, val index: Int, val lines: Int)

    /**
     * Depth-first search over every column for each piece of the queue, in order (pieces come pre-rotated,
     * so the column is the only choice). Returns columns that clear `requiredLines` without overflowing, or
     * null. Independent of the generator's carving.
     */
    private fun solve(p: TetrisPuzzle): List<Int>? {
        val dead = mutableSetOf<State>()
        val danger = TetrisPuzzle.DANGER_ROW
        // A cap on positions visited, so a pathological board fails the test instead of hanging it.
        var budget = 200_000

        fun search(board: TetrisBoard, index: Int, lines: Int): List<Int>? {
            if (lines >= p.requiredLines) return emptyList()
            if (index >= p.pieces.size || budget <= 0) return null
            budget -= 1
            // The remaining lines need their empty cells filled by four cells per remaining piece.
            val gaps = (0 until danger).map { y -> (0 until board.width).count { board[it, y] == null } }.sorted()
            if (gaps.take(p.requiredLines - lines).sum() > 4 * (p.pieces.size - index)) return null
            val state = State(board.tiles, index, lines)
            if (state in dead) return null

            val shape = p.pieces[index]
            // Line clears first, then the lowest landing: the likeliest to fill a gap.
            data class Option(val x: Int, val board: TetrisBoard, val landed: Int, val cleared: Int)
            val options = mutableListOf<Option>()
            for (x in 0..(board.width - shape.width)) {
                val next = board.copy()
                val result = TetrisRules.drop(shape, x, next) ?: continue
                if (TetrisRules.overflows(next, danger)) continue
                options += Option(x, next, result.landedY, result.cleared.size)
            }
            options.sortWith(compareByDescending<Option> { it.cleared }.thenBy { it.landed })
            for (option in options) {
                val rest = search(option.board, index + 1, lines + option.cleared)
                if (rest != null) return listOf(option.x) + rest
            }
            dead += state
            return null
        }
        return search(p.board, 0, 0)
    }

    /**
     * Every generated puzzle at every tier is solvable with its own queue, checked by brute force rather
     * than trusting the carving, and the solver's answer wins when played through the model.
     */
    @Test fun everyPuzzleIsSolvable() {
        for (tier in Tier.entries) {
            for (seed in 0L until 150L) {
                val p = puzzle(tier.difficulty, seed + 50_000)
                assertTrue(p.isCarved, "tier ${tier.rawValue} seed $seed fell back")
                val columns = solve(p) ?: fail("tier ${tier.rawValue} seed $seed has no solution")
                val model = TetrisPlacementModel(p)
                for (column in columns) if (model.outcome == TetrisPlacementModel.Outcome.PLAYING) play(model, column)
                assertEquals(TetrisPlacementModel.Outcome.WON, model.outcome, "tier ${tier.rawValue} seed $seed")
            }
        }
    }

    @Test fun solverRejectsAnImpossibleQueue() {
        // Two rows each missing a cell at opposite ends, and a single horizontal I to fill them.
        val board = TetrisBoard(TetrisPuzzle.WIDTH, TetrisPuzzle.HEIGHT)
        for (x in 1 until TetrisPuzzle.WIDTH) board[x, 1] = TetrisTile.GARBAGE
        for (x in 0 until TetrisPuzzle.WIDTH - 1) board[x, 0] = TetrisTile.GARBAGE
        val p = TetrisPuzzle(board, listOf(TetrisShape.all[0]), listOf(0), listOf(true), 0.2, isCarved = true, requiredLines = 1)
        assertNull(solve(p))
        assertEquals(emptyList(), solve(p.copy(requiredLines = 0)))
    }

    /**
     * Game time of a win played perfectly: the canonical columns, dropped the moment the piece reaches
     * them. Nine seeds in ten leave 3s of the reward for the player's reactions, and even the slowest
     * (every piece aimed at the far wall) fits inside it.
     */
    @Test fun scriptedWinFitsInTheReward() {
        val reward = MiniGameRegistry.info(MiniGameID.TETRIS_PLACEMENT).reward
        for (tier in Tier.entries) {
            val dt = 1.0 / 120.0
            val times = mutableListOf<Double>()
            for (seed in 0L until 150L) {
                val model = TetrisPlacementModel(puzzle(tier.difficulty, seed))
                var time = 0.0
                var index = 0
                // Frames the piece has shown in its column: tap a few frames in, past the touch-latency grace.
                var framesThere = 0
                while (model.outcome == TetrisPlacementModel.Outcome.PLAYING && time < 30) {
                    if (model.phase == TetrisPlacementModel.Phase.Aiming && index < model.puzzle.solution.size &&
                        model.x == model.puzzle.solution[index]
                    ) {
                        framesThere += 1
                        if (framesThere >= 3) {
                            model.drop()
                            index += 1
                            framesThere = 0
                        }
                    } else {
                        framesThere = 0
                    }
                    model.step(dt)
                    time += dt
                }
                assertEquals(TetrisPlacementModel.Outcome.WON, model.outcome, "tier ${tier.rawValue} seed $seed")
                times += time
            }
            times.sort()
            assertTrue(times[times.size * 9 / 10] <= reward - 3, "tier ${tier.rawValue} p90 ${times[times.size * 9 / 10]}")
            assertTrue(times.last() <= reward - 1, "tier ${tier.rawValue} max ${times.last()}")
        }
    }

    @Test fun generatorIsDeterministic() {
        assertEquals(puzzle(0.5, 9), puzzle(0.5, 9))
    }

    @Test fun canonicalSolutionWinsThroughTheModel() {
        for (seed in 0 until 600) {
            val difficulty = Tier.entries[seed % Tier.entries.size].difficulty
            val model = TetrisPlacementModel(puzzle(difficulty, seed + 10_000L))
            for (column in model.puzzle.solution) if (model.outcome == TetrisPlacementModel.Outcome.PLAYING) play(model, column)
            assertEquals(TetrisPlacementModel.Outcome.WON, model.outcome, "seed $seed difficulty $difficulty")
        }
    }

    @Test fun lineClearsHappenInSomePuzzles() {
        var clearing = 0
        for (seed in 0L until 200L) {
            val p = puzzle(0.35, seed)
            val board = p.board.copy()
            for ((shape, x) in p.pieces.zip(p.solution)) {
                val result = TetrisRules.drop(shape, x, board)
                if (result != null && result.cleared.isNotEmpty()) {
                    clearing += 1
                    break
                }
            }
        }
        assertTrue(clearing > 50)
    }

    @Test fun dropRightAfterAStepUsesThePreviousColumn() {
        val model = TetrisPlacementModel(puzzle(0.35, 3))
        val interval = model.puzzle.stepInterval
        model.step(interval * 2.5)
        val seen = model.x
        model.step(interval * 0.5 + 0.01)
        assertNotEquals(seen, model.x)
        assertTrue(model.drop())
        assertEquals(seen, model.x)
    }

    /** A piece that has been visibly in its new column for a few frames drops there, not back a column. */
    @Test fun dropAFewFramesAfterAStepUsesTheNewColumn() {
        val model = TetrisPlacementModel(puzzle(0.35, 3))
        val interval = model.puzzle.stepInterval
        model.step(interval * 2.5)
        model.step(interval * 0.5 + 0.05)
        val shown = model.x
        assertTrue(model.drop())
        assertEquals(shown, model.x)
    }

    @Test fun piecesKeepComingUntilLinesAreClearedOrTheStackOverflows() {
        // One carved piece on an empty board; dropping everything at the spawn edge never clears a line.
        val board = TetrisBoard(TetrisPuzzle.WIDTH, TetrisPuzzle.HEIGHT)
        val p = TetrisPuzzle(
            board, listOf(TetrisShape.all[0]), listOf(0), listOf(true), 0.2, isCarved = true, requiredLines = 2, extraPieceSeed = 7,
        )
        val model = TetrisPlacementModel(p)
        while (model.outcome == TetrisPlacementModel.Outcome.PLAYING) {
            if (model.phase == TetrisPlacementModel.Phase.Aiming) model.drop()
            model.step(1.0 / 120.0)
            if (model.outcome == TetrisPlacementModel.Outcome.PLAYING) assertEquals(model.puzzle.previewCount, model.upcoming.size)
        }
        assertTrue(model.pieceIndex > 1) // kept dealing past the single carved piece
        assertEquals(TetrisPlacementModel.Outcome.LOST, model.outcome)
        assertTrue(model.linesCleared < 2)
    }

    @Test fun clearingTheRequiredLinesWinsImmediately() {
        for (seed in 0L until 100L) {
            val model = TetrisPlacementModel(puzzle(0.35, seed))
            for (column in model.puzzle.solution) if (model.outcome == TetrisPlacementModel.Outcome.PLAYING) play(model, column)
            assertEquals(TetrisPlacementModel.Outcome.WON, model.outcome)
            assertTrue(model.linesCleared >= 2)
        }
    }

    @Test fun extraPiecesAreDeterministic() {
        val a = TetrisPlacementModel(puzzle(0.35, 3))
        val b = TetrisPlacementModel(puzzle(0.35, 3))
        var n = 0
        while (n < 3000 && a.outcome == TetrisPlacementModel.Outcome.PLAYING) {
            if (a.phase == TetrisPlacementModel.Phase.Aiming) {
                a.drop()
                b.drop()
            }
            a.step(1.0 / 120.0)
            b.step(1.0 / 120.0)
            n++
        }
        assertEquals(a.pieces, b.pieces)
    }

    @Test fun pieceSweepsAndBounces() {
        val model = TetrisPlacementModel(puzzle(0.35, 3))
        val width = model.current!!.width
        val seen = mutableSetOf<Int>()
        repeat(40) {
            model.step(model.puzzle.stepInterval)
            seen += model.x
        }
        assertEquals((0..(TetrisPuzzle.WIDTH - width)).toSet(), seen)
    }

    @Test fun pieceWaitsAtTheWallAndADropAsItArrivesStaysThere() {
        val model = TetrisPlacementModel(puzzle(0.35, 3))
        val interval = model.puzzle.stepInterval
        val maxX = TetrisPuzzle.WIDTH - model.current!!.width
        val wall = if (model.direction > 0) maxX else 0
        var steps = 0
        while (model.x != wall && steps < 50) {
            model.step(interval)
            steps++
        }
        assertEquals(wall, model.x)
        // Sits at the wall for an extra step before bouncing.
        model.step(interval)
        assertEquals(wall, model.x)
        model.step(interval)
        assertNotEquals(wall, model.x)

        // A tap right as the piece reaches the wall drops it at the wall.
        val fresh = TetrisPlacementModel(puzzle(0.35, 3))
        steps = 0
        while (fresh.x != wall && steps < 50) {
            fresh.step(interval)
            steps++
        }
        fresh.step(0.01)
        assertTrue(fresh.drop())
        assertEquals(wall, fresh.x)
    }

    @Test fun dropIsIgnoredWhileFalling() {
        val model = TetrisPlacementModel(puzzle(0.35, 4))
        assertTrue(model.drop())
        assertFalse(model.drop())
    }

    @Test fun overflowingLoses() {
        // A tall stack with a single deep well; a vertical I dropped beside it pokes over the line.
        val board = TetrisBoard(TetrisPuzzle.WIDTH, TetrisPuzzle.HEIGHT)
        for (y in 0 until 10) for (x in 0 until TetrisPuzzle.WIDTH) if (x != 4) board[x, y] = TetrisTile.GARBAGE
        val vertical = TetrisShape.all[1]
        val p = TetrisPuzzle(board, listOf(vertical, vertical), listOf(4, 4), listOf(true, true), 0.2, isCarved = true, requiredLines = 6)
        val losing = TetrisPlacementModel(p)
        play(losing, 0) // lands on rows 10...13
        assertEquals(TetrisPlacementModel.Outcome.LOST, losing.outcome)

        val winning = TetrisPlacementModel(p)
        play(winning, 4) // fills the well's bottom rows 0...3, clearing them
        assertEquals(4, winning.linesCleared)
        assertEquals(TetrisPlacementModel.Outcome.PLAYING, winning.outcome)
        play(winning, 4)
        assertEquals(TetrisPlacementModel.Outcome.WON, winning.outcome)
    }

    @Test fun lineClearShiftsRowsDown() {
        val board = TetrisBoard(4, 6)
        for (x in 0 until 3) board[x, 0] = TetrisTile.GARBAGE
        board[1, 1] = TetrisTile.GARBAGE
        val cleared = TetrisRules.drop(TetrisShape.all[1], 3, board)
        assertEquals(0, cleared?.landedY)
        assertEquals(listOf(0), cleared?.cleared)
        assertEquals(TetrisTile.GARBAGE, board[1, 0])
        assertTrue(board[3, 0] == TetrisTile.I && board[3, 2] == TetrisTile.I && board[3, 3] == null)
    }

    @Test fun allShapesAreTetrominoes() {
        assertEquals(19, TetrisShape.all.size)
        assertEquals(19, TetrisShape.all.toSet().size)
        for (shape in TetrisShape.all) {
            assertEquals(4, shape.cells.size)
            assertTrue(shape.cells.minOf { it.x } == 0 && shape.cells.minOf { it.y } == 0)
            assertTrue(shape.height <= TetrisPuzzle.HEIGHT - TetrisPuzzle.DANGER_ROW)
        }
    }

    // Points quality

    @Test fun winQualityComparesPiecesWithTheSolution() {
        assertEquals(1.0, TetrisPlacementModel.winQuality(5, 5))
        assertEquals(1.0, TetrisPlacementModel.winQuality(4, 5)) // beating it is capped
        assertEquals(0.5, TetrisPlacementModel.winQuality(10, 5))
    }

    @Test fun lossQualityIsTheShareOfLinesCleared() {
        assertEquals(0.0, TetrisPlacementModel.lossQuality(0, 3))
        assertEquals(0.25, TetrisPlacementModel.lossQuality(1, 4))
        assertEquals(0.0, TetrisPlacementModel.lossQuality(0, 0))
    }

    @Test fun playingTheCarvedSolutionScoresFullMarks() {
        for (seed in 0L until 120L) {
            val difficulty = Tier.entries[(seed % Tier.entries.size).toInt()].difficulty
            val model = TetrisPlacementModel(puzzle(difficulty, seed + 500))
            for (column in model.puzzle.solution) if (model.outcome == TetrisPlacementModel.Outcome.PLAYING) play(model, column)
            assertEquals(TetrisPlacementModel.Outcome.WON, model.outcome)
            assertEquals(model.puzzle.solutionLength, model.piecesUsed)
            assertEquals(1.0, model.quality, "seed $seed")
        }
    }

    @Test fun extraPiecesLowerTheWinQuality() {
        // A 4-row stack with a one-wide well: one I down the well clears the 4 lines needed, so the
        // solution is one piece. Wasting the first I at the side halves the quality.
        val board = TetrisBoard(TetrisPuzzle.WIDTH, TetrisPuzzle.HEIGHT)
        for (y in 0 until 4) for (x in 0 until TetrisPuzzle.WIDTH) if (x != 4) board[x, y] = TetrisTile.GARBAGE
        val vertical = TetrisShape.all[1]
        val p = TetrisPuzzle(board, listOf(vertical, vertical), listOf(4, 4), listOf(true, true), 0.2, isCarved = true, requiredLines = 4)
        assertEquals(1, p.solutionLength)
        val model = TetrisPlacementModel(p)
        play(model, 0)
        assertEquals(TetrisPlacementModel.Outcome.PLAYING, model.outcome)
        play(model, 4)
        assertEquals(TetrisPlacementModel.Outcome.WON, model.outcome)
        assertEquals(2, model.piecesUsed)
        assertEquals(0.5, model.quality)
    }

    @Test fun aLossScoresTheLinesCleared() {
        // An 11-row stack with a 4-wide gap: a flat I fills the bottom row (1 line of 4), then a standing I
        // at the side pokes over the danger line.
        val board = TetrisBoard(TetrisPuzzle.WIDTH, TetrisPuzzle.HEIGHT)
        for (y in 0 until 11) for (x in 0 until TetrisPuzzle.WIDTH) if (x !in 3..6) board[x, y] = TetrisTile.GARBAGE
        val flat = TetrisShape.all[0]
        val standing = TetrisShape.all[1]
        val p = TetrisPuzzle(board, listOf(flat, standing), listOf(3, 3), listOf(true, true), 0.2, isCarved = true, requiredLines = 4)
        val model = TetrisPlacementModel(p)
        play(model, 3)
        assertEquals(1, model.linesCleared)
        play(model, 0)
        assertEquals(TetrisPlacementModel.Outcome.LOST, model.outcome)
        assertEquals(0.25, model.quality)
    }

    @Test fun modelDoesNotChangeThePuzzleBoard() {
        val p = puzzle(0.35, 3)
        val before = p.board.copy()
        val model = TetrisPlacementModel(p)
        for (column in p.solution) if (model.outcome == TetrisPlacementModel.Outcome.PLAYING) play(model, column)
        assertEquals(before, p.board)
    }
}
