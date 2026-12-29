package com.mgibson.loopinggame.games.flurry

import com.mgibson.loopinggame.core.MiniGameID
import com.mgibson.loopinggame.core.MiniGameRegistry
import com.mgibson.loopinggame.core.PadToken
import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import com.mgibson.loopinggame.games.flashcount.FlashCountKind
import com.mgibson.loopinggame.games.flurry.FlurryModel.Outcome
import com.mgibson.loopinggame.games.flurry.FlurryModel.Phase
import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotEquals
import kotlin.test.assertTrue

private const val DT = 1.0 / 120

class FlurryTest {
    private fun puzzle(seed: Long, difficulty: Double) = FlurryGenerator.generate(difficulty, SeededRNG(seed))

    @Test fun generatorIsDeterministic() {
        for (tier in Tier.entries) assertEquals(puzzle(7, tier.difficulty), puzzle(7, tier.difficulty))
        assertNotEquals(puzzle(7, 0.5), puzzle(8, 0.5))
    }

    @Test fun tierTableMatchesSpec() {
        val rows = Tier.entries.map { FlurryGenerator.parameters(it.difficulty) }
        assertEquals(listOf(5..7, 6..8, 7..9, 7..10, 8..11, 9..12), rows.map { it.targets })
        assertEquals(listOf(5..7, 7..9, 8..11, 9..12, 11..14, 12..16), rows.map { it.distractors })
        assertEquals(listOf(4, 4, 5, 5, 5, 6), rows.map { it.lanes })
        assertEquals(listOf(false, false, false, true, true, true), rows.map { it.mixedDirections })
        for (row in rows) {
            assertTrue(row.radius.start >= 0.05)
            // Two of the largest shapes fit a lane with their gaps.
            assertTrue(2 * row.radius.endInclusive + FlurryPuzzle.LANE_GAP <= FlurryPuzzle.laneHeight(row.lanes) + 1e-9)
            assertTrue(row.distractorKinds <= FlashCountKind.entries.size - 2)
        }
    }

    @Test fun timedPhasesFitInsideTheReward() {
        // Lead-in, the flurry and the win beat are fixed; only typing the answer is up to the player.
        val reward = MiniGameRegistry.info(MiniGameID.FLURRY).reward
        for (tier in Tier.entries) {
            val params = FlurryGenerator.parameters(tier.difficulty)
            val longest = params.window + params.crossTime.endInclusive
            assertTrue(FlurryModel.LEAD_IN_DURATION + longest + FlurryModel.WIN_REVEAL_DURATION <= reward - 3 + 1e-9, "$tier")
            for (seed in 0L until 100) assertTrue(puzzle(seed, tier.difficulty).duration <= longest + 1e-9)
        }
    }

    @Test fun generatorInvariants() {
        for (tier in Tier.entries) {
            val params = FlurryGenerator.parameters(tier.difficulty)
            val laneHeight = FlurryPuzzle.laneHeight(params.lanes)
            for (seed in 0L until 300) {
                val name = "$tier seed $seed"
                val p = puzzle(seed, tier.difficulty)
                val distractors = p.items.filter { it.kind != p.targetKind }
                assertTrue(p.count in params.targets, name)
                assertTrue(distractors.size in params.distractors, name)
                assertEquals(params.lanes, p.lanes)
                val kinds = distractors.map { it.kind }.toSet()
                assertEquals(params.distractorKinds, kinds.size, name)
                if (!params.allowsLookalikes) assertFalse(FlurryGenerator.lookalike(p.targetKind) in kinds, name)

                for (item in p.items) {
                    assertTrue(item.radius in params.radius)
                    assertTrue(item.spawn >= 0 && item.spawn <= params.window + 1e-9)
                    // Inside its own lane band, with half a gap to spare.
                    val top = item.lane * laneHeight
                    assertTrue(item.y - item.radius >= top + FlurryPuzzle.LANE_GAP / 2 - 1e-9, name)
                    assertTrue(item.y + item.radius <= top + laneHeight - FlurryPuzzle.LANE_GAP / 2 + 1e-9, name)
                    if (item.kind == FlashCountKind.CIRCLE) assertEquals(0.0, item.rotation)
                    assertTrue(abs(item.rotation) <= FlurryGenerator.MAX_ROTATION + 1e-9)
                    if (!params.mixedDirections) assertTrue(item.speed < 0)
                }

                // A lane's shapes share a speed, and never touch: check at every frame.
                for (lane in 0 until p.lanes) {
                    val shapes = p.items.filter { it.lane == lane }
                    assertTrue(shapes.map { it.speed }.toSet().size <= 1)
                    var t = 0.0
                    while (t < p.duration) {
                        val visible = shapes.filter { it.isVisible(t) }.sortedBy { it.x(t) }
                        for ((a, b) in visible.zipWithNext()) {
                            assertTrue(b.x(t) - a.x(t) >= a.radius + b.radius + FlurryPuzzle.MIN_GAP - 1e-6, "$name lane $lane")
                        }
                        t += 0.05
                    }
                }
            }
        }
    }

    @Test fun highTiersRunBothWays() {
        for (seed in 0L until 50) {
            assertEquals(2, puzzle(seed, Tier.FOUR.difficulty).items.map { it.speed > 0 }.toSet().size)
        }
    }

    @Test fun everyShapeCanBeTheTarget() {
        assertEquals(FlashCountKind.entries.toSet(), (0L until 200).map { puzzle(it, 0.2).targetKind }.toSet())
    }

    @Test fun shapesCrossTheWholeField() {
        val item = FlurryItem(FlashCountKind.STAR, 0, 0.1, 0.05, 0.0, spawn = 1.0, speed = -0.5)
        assertFalse(item.isVisible(1.0))
        assertEquals(1.05, item.x(1.0))
        assertTrue(item.isVisible(1.1))
        assertEquals(1 + 1.1 / 0.5, item.exitTime, 1e-9)
        assertEquals(-0.05, item.x(item.exitTime), 1e-9)
        assertEquals(-0.05, item.copy(spawn = 0.0, speed = 0.5).x(0.0))
    }

    private fun makeModel(targets: Int, distractors: Int = 0) = FlurryModel(
        FlurryPuzzle(
            List(targets + distractors) {
                FlurryItem(if (it < targets) FlashCountKind.STAR else FlashCountKind.CIRCLE, 0, 0.1, 0.05, 0.0, it * 0.3, -0.5)
            },
            FlashCountKind.STAR, 1,
        ),
    )

    private fun runPhase(model: FlurryModel): Double {
        val start = model.phase
        var elapsed = 0.0
        while (model.phase == start && elapsed < 80) {
            model.step(DT)
            elapsed += DT
        }
        return elapsed
    }

    @Test fun phasesRunLeadInThenFlurryThenInput() {
        val model = makeModel(6, 2)
        assertEquals(Phase.LEAD_IN to 0, model.phase to model.countdownBeat)
        assertEquals(FlurryModel.LEAD_IN_DURATION, runPhase(model), DT * 1.5)
        assertEquals(Phase.FLURRY, model.phase)
        // Typing does nothing until the shapes have gone.
        model.press(PadToken.Digit(6))
        assertTrue(model.entry.isEmpty())
        assertEquals(model.puzzle.duration, runPhase(model), DT * 1.5)
        assertTrue(model.phase == Phase.INPUT && model.acceptsInput && !model.isTimed)
        model.step(30.0)
        assertEquals(Phase.INPUT, model.phase)
    }

    @Test fun rightCountWinsAndWrongDigitLoses() {
        val win = makeModel(12, 3)
        repeat(2) { runPhase(win) }
        win.press(PadToken.Digit(1))
        assertEquals(Outcome.PLAYING, win.outcome)
        win.press(PadToken.Digit(2))
        assertEquals(Outcome.WON to Phase.REVEAL, win.outcome to win.phase)
        runPhase(win)
        assertTrue(win.isComplete)

        val lose = makeModel(5, 3)
        repeat(2) { runPhase(lose) }
        lose.press(PadToken.Digit(8))
        assertEquals(Outcome.LOST, lose.outcome)
        assertEquals(FlurryModel.LOSS_REVEAL_DURATION, runPhase(lose), DT * 1.5)
        assertTrue(lose.isComplete)
    }

    @Test fun countdownTicksOncePerBeat() {
        val model = makeModel(4)
        val beats = mutableListOf<Int>()
        while (model.phase == Phase.LEAD_IN) {
            model.step(DT)
            if (model.countdownBeat > 0 && model.countdownBeat != beats.lastOrNull()) beats.add(model.countdownBeat)
        }
        assertEquals((1..FlurryModel.COUNTDOWN_BEATS).toList(), beats)
    }
}
