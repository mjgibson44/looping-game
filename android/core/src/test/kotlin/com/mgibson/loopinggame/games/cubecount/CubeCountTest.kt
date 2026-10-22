package com.mgibson.loopinggame.games.cubecount

import com.mgibson.loopinggame.core.DigitAnswer
import com.mgibson.loopinggame.core.PadSymbol
import com.mgibson.loopinggame.core.PadToken
import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import kotlin.math.min
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertTrue

class CubeCountTest {
    private val difficulties = Tier.entries.map { it.difficulty }

    @Test fun generatorInvariantsHoldOverManySeeds() {
        val styleCounts = mutableMapOf<CubeCountStyle, Int>()
        for (difficulty in difficulties) {
            val params = CubeCountGenerator.parameters(difficulty)
            for (seed in 0L until 150L) {
                val rng = SeededRNG(seed * 7919 + (difficulty * 1000).toLong())
                val puzzle = CubeCountGenerator.generate(difficulty, rng)
                styleCounts[puzzle.style] = (styleCounts[puzzle.style] ?: 0) + 1
                assertEquals(params.size, puzzle.size)
                assertEquals(puzzle.size * puzzle.size, puzzle.heights.size)
                assertTrue(puzzle.count in CubeCountGenerator.absoluteCountRange)
                assertTrue(puzzle.count in params.countRange)
                assertTrue(puzzle.heights.all { it in 0..params.maxHeight })
                assertTrue(puzzle.heights.count { it > 0 } >= 3)
                assertTrue(CubeCountFairness.isFair(puzzle), "seed $seed difficulty $difficulty")
            }
        }
        // Variety: every primary style shows up, and the fallback is rare.
        val total = styleCounts.values.sum()
        println("CubeCount style distribution: $styleCounts")
        for (style in CubeCountStyle.primary) {
            assertTrue((styleCounts[style] ?: 0) > total / 40, "style $style too rare")
        }
        assertTrue((styleCounts[CubeCountStyle.STAIRCASE] ?: 0) < total / 20)
    }

    @Test fun generatorIsDeterministic() {
        assertEquals(CubeCountGenerator.generate(0.35, SeededRNG(99)), CubeCountGenerator.generate(0.35, SeededRNG(99)))
    }

    @Test fun puzzlesVaryAcrossSeeds() {
        val layouts = (0L until 200L).map { CubeCountGenerator.generate(0.35, SeededRNG(it)).heights }.toSet()
        assertTrue(layouts.size > 190)
    }

    @Test fun tierTableMatchesSpec() {
        val tiers = Tier.entries.map { CubeCountGenerator.parameters(it.difficulty) }
        assertEquals(listOf(4, 5, 5, 6, 6, 6), tiers.map { it.size })
        assertEquals(listOf(4, 4, 5, 5, 6, 6), tiers.map { it.maxHeight })
        assertEquals(listOf(12..18, 15..22, 18..26, 22..30, 25..33, 28..36), tiers.map { it.countRange })
        for (params in tiers) {
            assertTrue(params.countRange.first >= CubeCountGenerator.absoluteCountRange.first)
            assertTrue(params.countRange.last <= CubeCountGenerator.absoluteCountRange.last)
        }
        // The top tiers lean on the tall-tower style.
        assertEquals(listOf(0.0, 0.0, 0.0, 0.2, 0.3, 0.4), tiers.map { it.towerBias })
        // Steadily harder: never fewer cubes than the tier below.
        for ((lower, upper) in tiers.zipWithNext()) {
            assertTrue(upper.countRange.first >= lower.countRange.first)
            assertTrue(upper.countRange.last >= lower.countRange.last)
        }
    }

    @Test fun topTierFavoursTowers() {
        val towers = (0L until 150L).count { CubeCountGenerator.generate(1.0, SeededRNG(it)).style == CubeCountStyle.TOWERS }
        assertTrue(towers > 150 / 4)
    }

    @Test fun staircaseFallbackIsAlwaysFair() {
        for (seed in 0L until 100L) {
            val rng = SeededRNG(seed)
            for (difficulty in difficulties) {
                val params = CubeCountGenerator.parameters(difficulty)
                val grid = CubeCountHeightGrid(params.size, params.maxHeight)
                val target = rng.nextInt(params.countRange)
                CubeCountGenerator.buildStaircase(grid, target, rng)
                val puzzle = CubeCountPuzzle(params.size, grid.heights.toList(), CubeCountStyle.STAIRCASE)
                assertEquals(target, puzzle.count)
                assertTrue(CubeCountFairness.isFair(puzzle))
            }
        }
    }

    // Fairness rule

    private fun puzzle(rows: List<List<Int>>) = CubeCountPuzzle(rows.size, rows.flatten(), CubeCountStyle.BLOCKS)

    private fun face(x: Int, y: Int, z: Int, face: CubeIso.Face) = CubeIso.FaceRef(x, y, z, face)

    @Test fun lonelyColumnIsFullyVisible() {
        val p = puzzle(listOf(listOf(0, 0, 0), listOf(0, 3, 0), listOf(0, 0, 0)))
        val vis = CubeCountVisibility(p)
        assertTrue(vis.fraction(1, 1, 2, CubeIso.Face.TOP) > 0.95)
        for (z in 0 until 3) {
            assertTrue(vis.fraction(1, 1, z, CubeIso.Face.LEFT) > 0.95)
            assertTrue(vis.fraction(1, 1, z, CubeIso.Face.RIGHT) > 0.95)
        }
        // Its foot meets the floor in plain view on both sides.
        assertTrue(vis.junction(face(1, 1, 0, CubeIso.Face.RIGHT), CubeCountVisibility.floor(2, 1)) > 0.7)
        assertTrue(vis.junction(face(1, 1, 0, CubeIso.Face.LEFT), CubeCountVisibility.floor(1, 2)) > 0.7)
    }

    @Test fun aCubeCouldHideBehindALoneTower() {
        // (0,0) is empty, but a cube there would sit exactly behind the tower's second cube: unfair.
        val middle = puzzle(listOf(listOf(0, 0, 0), listOf(0, 3, 0), listOf(0, 0, 0)))
        assertTrue(CubeCountVisibility(middle).ghostVisibility(0, 0) < 0.05)
        assertFalse(CubeCountFairness.isFair(middle))
        // In the back corner nothing can hide behind it.
        val corner = puzzle(listOf(listOf(3, 0, 0), listOf(0, 0, 0), listOf(0, 0, 0)))
        assertTrue(CubeCountVisibility(corner).ghostVisibility(1, 1) > 0.9)
        assertTrue(CubeCountFairness.isFair(corner))
    }

    @Test fun towerWithAHiddenFootIsUnfair() {
        // A tall back-centre tower whose foot is hidden behind the stacks in front. Its top and every
        // side face show, but not where it meets the floor.
        val blocked = puzzle(listOf(
            listOf(0, 0, 6, 0, 0),
            listOf(0, 0, 0, 1, 0),
            listOf(0, 0, 1, 0, 0),
            listOf(0, 0, 0, 0, 0),
            listOf(0, 0, 0, 0, 0),
        ))
        val vis = CubeCountVisibility(blocked)
        assertTrue(vis.fraction(2, 0, 5, CubeIso.Face.TOP) > 0.95)
        assertTrue(vis.junction(face(2, 0, 0, CubeIso.Face.RIGHT), CubeCountVisibility.floor(3, 0)) < 0.35)
        assertFalse(CubeCountFairness.isFair(blocked))

        // Moving the near stack out of the way shows the foot again.
        val clear = puzzle(listOf(
            listOf(0, 0, 6, 0, 0),
            listOf(0, 0, 0, 0, 0),
            listOf(0, 0, 1, 0, 0),
            listOf(0, 0, 0, 0, 0),
            listOf(0, 0, 0, 0, 0),
        ))
        assertTrue(CubeCountFairness.isFair(clear))
        val empty = List(5) { 0 }
        assertTrue(CubeCountFairness.isFair(puzzle(listOf(listOf(6, 0, 0, 0, 0), empty, empty, empty, empty))))
        assertFalse(CubeCountFairness.isFair(puzzle(listOf(listOf(6, 0, 0, 0, 0), listOf(0, 1, 1, 0, 0), listOf(0, 1, 0, 0, 0), empty, empty))))
    }

    @Test fun repairMakesAnUnfairLayoutFairWithTheSameCount() {
        // The tower can hide a cube at (0,0); repair moves it into the back corner.
        val blocked = puzzle(listOf(listOf(0, 0, 0), listOf(0, 3, 1), listOf(0, 2, 0)))
        val fixed = assertNotNull(CubeCountGenerator.repaired(blocked))
        assertTrue(CubeCountFairness.isFair(fixed))
        assertEquals(blocked.count, fixed.count)
        assertEquals(blocked.heights.sorted(), fixed.heights.sorted())
    }

    @Test fun columnHiddenBehindTallerFrontColumnIsUnfair() {
        // (0,0) height 1 sits directly behind (1,1) height 4 along the view direction.
        val p = puzzle(listOf(listOf(1, 0, 0), listOf(0, 4, 0), listOf(0, 0, 0)))
        val vis = CubeCountVisibility(p)
        assertTrue(vis.fraction(0, 0, 0, CubeIso.Face.TOP) < 0.1)
        assertFalse(CubeCountFairness.isFair(p))
    }

    @Test fun backColumnPeekingOverEqualWallIsFair() {
        // (0,0) height 3 rises one cube above a wall of 2s; that top cube's sides are in plain view.
        val p = puzzle(listOf(listOf(3, 2, 0), listOf(2, 2, 0), listOf(0, 0, 0)))
        val vis = CubeCountVisibility(p)
        assertTrue(vis.fraction(0, 0, 2, CubeIso.Face.TOP) > 0.95)
        assertTrue(vis.fraction(0, 0, 2, CubeIso.Face.LEFT) > 0.95)
        assertTrue(CubeCountFairness.isFair(p))
    }

    @Test fun topVisibleButSidesHiddenIsUnfair() {
        // (0,0) height 4 shows its top, but the diagonal 3-tower hides the lower side faces it would
        // need to be measured against its 1-high neighbours, so its height is ambiguous.
        val q = puzzle(listOf(listOf(4, 1, 0), listOf(1, 3, 0), listOf(0, 0, 0)))
        val vis = CubeCountVisibility(q)
        assertTrue(vis.fraction(0, 0, 3, CubeIso.Face.TOP) > 0.95)
        assertTrue(vis.fraction(0, 0, 1, CubeIso.Face.RIGHT) < 0.1)
        assertFalse(CubeCountFairness.isFair(q))
    }

    @Test fun monotoneStaircaseIsFair() {
        assertTrue(CubeCountFairness.isFair(puzzle(listOf(listOf(4, 3, 2, 1), listOf(3, 3, 2, 1), listOf(2, 2, 1, 0), listOf(1, 1, 0, 0)))))
    }

    @Test fun exposedFacesAreInPainterOrder() {
        val p = puzzle(listOf(listOf(2, 1), listOf(1, 3)))
        val faces = CubeIso.exposedFaces(p)
        val depths = faces.map { it.x + it.y + it.z }
        assertEquals(depths.sorted(), depths)
        // Hidden internal faces are not drawn: (0,0) level 0 right face touches (1,0).
        assertFalse(faces.contains(face(0, 0, 0, CubeIso.Face.RIGHT)))
        assertTrue(faces.contains(face(0, 0, 1, CubeIso.Face.RIGHT)))
    }

    // Model

    private fun model(count: Int): CubeCountModel {
        val heights = MutableList(16) { 0 }
        var remaining = count
        var i = 0
        while (remaining > 0) {
            val add = min(4, remaining)
            heights[i] = add
            remaining -= add
            i++
        }
        return CubeCountModel(CubeCountPuzzle(4, heights, CubeCountStyle.BLOCKS))
    }

    @Test fun typingTheRightDigitsWins() {
        val m = model(23)
        m.press(PadToken.Digit(2))
        assertEquals(CubeCountModel.Outcome.PLAYING, m.outcome) // a right first digit waits for the next
        m.press(PadToken.Digit(3))
        assertEquals(CubeCountModel.Outcome.WON, m.outcome)
    }

    @Test fun aWrongFirstDigitLosesStraightAway() {
        val m = model(23)
        m.press(PadToken.Digit(3))
        assertEquals(CubeCountModel.Outcome.LOST, m.outcome)
        m.press(PadToken.Digit(2))
        assertEquals(listOf<PadToken>(PadToken.Digit(3)), m.entry) // locked after the result
    }

    @Test fun aWrongSecondDigitLoses() {
        val m = model(23)
        m.press(PadToken.Digit(2))
        m.press(PadToken.Digit(4))
        assertEquals(CubeCountModel.Outcome.LOST, m.outcome)
    }

    @Test fun singleDigitCountsWinOnOneKey() {
        val m = model(9)
        m.press(PadToken.Symbol(PadSymbol.CIRCLE))
        assertTrue(m.entry.isEmpty())
        m.press(PadToken.Digit(9))
        assertEquals(CubeCountModel.Outcome.WON, m.outcome)
    }

    @Test fun digitAnswerVerdicts() {
        assertEquals(DigitAnswer.Verdict.PARTIAL, DigitAnswer.check(listOf(PadToken.Digit(1)), 12))
        assertEquals(DigitAnswer.Verdict.CORRECT, DigitAnswer.check(listOf(PadToken.Digit(1), PadToken.Digit(2)), 12))
        assertEquals(DigitAnswer.Verdict.WRONG, DigitAnswer.check(listOf(PadToken.Digit(2)), 12))
        assertEquals(DigitAnswer.Verdict.WRONG, DigitAnswer.check(listOf(PadToken.Digit(0)), 12))
        assertEquals(DigitAnswer.Verdict.CORRECT, DigitAnswer.check(listOf(PadToken.Digit(1)), 1))
        assertEquals(DigitAnswer.Verdict.WRONG, DigitAnswer.check(listOf(PadToken.Digit(1), PadToken.Digit(0)), 1))
        assertEquals(DigitAnswer.Verdict.PARTIAL, DigitAnswer.check(emptyList(), 7))
    }
}
