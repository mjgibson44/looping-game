package com.mgibson.loopinggame.games.jumper

import com.mgibson.loopinggame.core.MiniGameID
import com.mgibson.loopinggame.core.MiniGameRegistry
import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import com.mgibson.loopinggame.core.lerp
import com.mgibson.loopinggame.games.jumper.JumperObstacleKind.CEILING
import com.mgibson.loopinggame.games.jumper.JumperObstacleKind.HIGH
import com.mgibson.loopinggame.games.jumper.JumperObstacleKind.PIT
import com.mgibson.loopinggame.games.jumper.JumperObstacleKind.PLATFORM
import com.mgibson.loopinggame.games.jumper.JumperObstacleKind.WALL
import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class JumperTest {
    companion object {
        val difficulties = listOf(0.2, 0.36, 0.52, 0.68, 0.84, 1.0) // one per tier
        const val SEED_COUNT = 200
        const val DT = 1.0 / 120
        val reward = MiniGameRegistry.info(MiniGameID.JUMPER).reward

        /** Levels for seeds 0 until SEED_COUNT at every tier, generated once and shared by the tests. */
        val levels: List<List<JumperPuzzle>> by lazy {
            Tier.entries.map { tier ->
                (0 until SEED_COUNT).map { seed -> JumperGenerator.generate(tier.difficulty, SeededRNG(seed.toLong())) }
            }
        }
    }

    private val won = JumperModel.Outcome.WON
    private val lost = JumperModel.Outcome.LOST

    private fun generate(difficulty: Double, seed: Int): JumperPuzzle {
        if (seed < SEED_COUNT) return levels[Tier.of(difficulty).rawValue - 1][seed]
        return JumperGenerator.generate(difficulty, SeededRNG(seed.toLong()))
    }

    /**
     * Scripted player that plays the level's plan. `jitter` adds a random timing error (±seconds) to every
     * input, kept within the run tolerance for a run's jumps.
     */
    private fun runBot(puzzle: JumperPuzzle, jitter: Double = 0.0, rng: SeededRNG): JumperModel {
        val tolerances = puzzle.tolerances
        val inputs = puzzle.plan.mapIndexed { index, input ->
            val error = min(jitter, tolerances[index])
            input.shifted(if (jitter == 0.0) 0.0 else lerp(-error, error, rng.unit()))
        }
        return JumperGenerator.run(puzzle, inputs.sortedBy { it.time }, DT)
    }

    /** Steps the model while `condition` holds and the round is on, for at most `maxSteps` steps. */
    private fun step(model: JumperModel, maxSteps: Int = 3600, condition: (JumperModel) -> Boolean) {
        repeat(maxSteps) {
            if (model.outcome != JumperModel.Outcome.PLAYING || !condition(model)) return
            model.step(DT)
        }
    }

    /** The plan with one input moved to `time`. */
    private fun plan(puzzle: JumperPuzzle, moving: Int, to: Double): List<JumperInput> {
        val inputs = puzzle.plan.toMutableList()
        inputs[moving] = inputs[moving].shifted(to - inputs[moving].time)
        return inputs.sortedBy { it.time }
    }

    /** Plays the whole level with the given plan inputs shifted by -d, 0 or +d in every combination. */
    private fun everyCombinationWins(puzzle: JumperPuzzle, group: List<Int>, d: Double): Pair<Boolean, Int> {
        var combinations = 1
        repeat(group.size) { combinations *= 3 }
        for (code in 0 until combinations) {
            val inputs = puzzle.plan.toMutableList()
            var rest = code
            for (index in group) {
                inputs[index] = inputs[index].shifted((rest % 3 - 1) * d)
                rest /= 3
            }
            val model = JumperGenerator.run(puzzle, inputs.sortedBy { it.time }, DT)
            if (model.outcome != won) return false to code
        }
        return true to -1
    }

    // Generator

    @Test fun generatorInvariants() {
        val tune = JumperTuning
        val maxTime = reward - 3
        for (difficulty in difficulties) {
            val tier = Tier.of(difficulty)
            val p = JumperGenerator.params(difficulty)
            var totalTime = 0.0
            var longest = 0.0
            for (seed in 0 until SEED_COUNT) {
                val puzzle = generate(difficulty, seed)
                totalTime += puzzle.finishTime
                longest = max(longest, puzzle.finishTime)
                assertEquals(JumperMotion(p.speed, p.acceleration), puzzle.motion)
                assertTrue(puzzle.obstacles.size >= 5, "only ${puzzle.obstacles.size}, seed $seed")
                assertTrue(puzzle.finishTime >= 5 && puzzle.finishTime <= maxTime, "finish ${puzzle.finishTime} seed $seed")
                assertTrue(puzzle.plan.zipWithNext().all { (a, b) -> a.time < b.time })
                // Every level has a combo and a platform run.
                assertTrue(puzzle.combos.isNotEmpty(), "no combo, seed $seed")
                assertTrue(puzzle.runs.isNotEmpty(), "no run, seed $seed")
                // Time to react before the first obstacle arrives.
                assertTrue(puzzle.contactInterval(puzzle.obstacles[0]).start >= 0.8)
                for ((a, b) in puzzle.obstacles.zipWithNext()) {
                    assertTrue(b.x >= a.x + a.width - 1e-9, "obstacles overlap, seed $seed")
                }
                for ((index, obstacle) in puzzle.obstacles.withIndex()) {
                    if (obstacle.kind != WALL) continue
                    if (obstacle.height == tune.TALL_WALL_HEIGHT) {
                        // A tall wall always stands right behind a platform.
                        val platform = puzzle.obstacles[index - 1]
                        assertTrue(platform.kind == PLATFORM && abs(platform.x + platform.width - obstacle.x) < 1e-9)
                    } else {
                        // A fixed jump has a fair timing window for every ordinary wall.
                        assertTrue(obstacle.height in p.wallHeight)
                        val clear = sqrt(1 - (obstacle.height - tune.WALL_FORGIVENESS) / tune.JUMP_PEAK)
                        val contact = puzzle.contactInterval(obstacle)
                        val window = clear * tune.JUMP_DURATION - (contact.endInclusive - contact.start)
                        assertTrue(window >= 0.15, "jump window $window seed $seed")
                    }
                }
            }
            println("Jumper tier ${tier.rawValue} level time average ${totalTime / SEED_COUNT}, max $longest")
        }
    }

    @Test fun tallWallNeedsAPlatform() {
        val tune = JumperTuning
        // From the ground the jump can't clear it; from a platform it can, with room to spare.
        assertTrue(tune.TALL_WALL_HEIGHT - tune.WALL_FORGIVENESS > tune.JUMP_PEAK)
        assertTrue(tune.PLATFORM_HEIGHT + tune.JUMP_PEAK > tune.TALL_WALL_HEIGHT - tune.WALL_FORGIVENESS + 0.4)
        // A jump from a platform or the highest pillar still fits on screen.
        val screenTop = tune.VIEW_HEIGHT - tune.GROUND_DEPTH
        assertTrue(tune.PLATFORM_HEIGHT + tune.JUMP_PEAK + tune.STAND_HEIGHT < screenTop)
        assertTrue(tune.pillarHeights.endInclusive + tune.JUMP_PEAK + tune.STAND_HEIGHT < screenTop)
        // Even the tallest ordinary wall can be jumped from the ground.
        val top = JumperGenerator.params(Tier.SIX).wallHeight.endInclusive
        assertTrue(top - tune.WALL_FORGIVENESS < tune.JUMP_PEAK - 0.3)
    }

    @Test fun perfectPlayerWins() {
        for (difficulty in difficulties) {
            for (seed in 0 until SEED_COUNT) {
                val puzzle = generate(difficulty, seed)
                val model = runBot(puzzle, rng = SeededRNG(seed.toLong()))
                assertEquals(won, model.outcome, "seed $seed hit obstacle ${model.hitObstacleIndex ?: -1}")
                assertTrue(model.time <= reward - 3 + DT)
            }
        }
    }

    @Test fun sloppyPlayerStillWins() {
        // Timing errors of ±50 ms on every input (within the run tolerance in a run) must be survivable.
        for (difficulty in difficulties) {
            for (seed in 0 until SEED_COUNT) {
                val puzzle = generate(difficulty, seed)
                for (round in 0 until 3) {
                    val jitterRNG = SeededRNG(seed * 7L + round + 99)
                    val model = runBot(puzzle, 0.05, jitterRNG)
                    assertEquals(won, model.outcome, "seed $seed round $round hit obstacle ${model.hitObstacleIndex ?: -1}")
                }
            }
        }
    }

    @Test fun everyLevelIsRobust() {
        // The generator's own check: every input ±60 ms early, late or alternating, and every
        // combination within each combo and each run.
        for (difficulty in difficulties) {
            for (seed in 0 until 50) {
                assertTrue(JumperGenerator.isRobust(generate(difficulty, seed)), "seed $seed")
            }
        }
    }

    @Test fun tierTable() {
        val rows = Tier.entries.map { JumperGenerator.params(it) }
        assertEquals(listOf(7.0, 7.6, 8.2, 8.8, 9.4, 10.0), rows.map { it.speed })
        assertEquals(listOf(0.2, 0.3, 0.4, 0.5, 0.6, 0.7), rows.map { it.acceleration })
        assertEquals(listOf(0.16, 0.13, 0.10, 0.08, 0.07, 0.06), rows.map { it.slack })
        assertEquals(listOf(0.0..0.15, 0.0..0.12, 0.0..0.08, 0.0..0.06, 0.0..0.05, 0.0..0.04), rows.map { it.extraGap })
        assertEquals(listOf(1.6, 1.3, 0.85, 0.85, 0.85, 0.85), rows.map { it.leadIn })
        assertEquals(listOf(0.55..0.75, 0.55..0.85, 0.6..0.95, 0.6..1.0, 0.65..1.05, 0.7..1.1), rows.map { it.wallHeight })
        assertEquals(listOf(0.10, 0.15, 0.15, 0.20, 0.20, 0.25), rows.map { it.ceilingChance })
        assertEquals(listOf(0.30, 0.35, 0.40, 0.45, 0.50, 0.55), rows.map { it.comboChance })
        assertEquals(listOf(0.0, 0.15, 0.25, 0.35, 0.45, 0.55), rows.map { it.tripleChance })
        assertEquals(listOf(0.26..0.32, 0.22..0.28, 0.19..0.24, 0.16..0.21, 0.14..0.18, 0.12..0.16), rows.map { it.landToBar })
        assertEquals(listOf(0.15..0.20, 0.13..0.17, 0.12..0.15, 0.10..0.13, 0.09..0.12, 0.08..0.11), rows.map { it.barToJump })
        // Pits and steps at every tier.
        assertTrue(rows.all { it.pitChance > 0 && it.stepChance > 0 })
        // Platform runs: from 2 roomy pillars at tier 1 to up to 4 tight ones at tier 6.
        assertEquals(listOf(0.15, 0.20, 0.25, 0.30, 0.35, 0.40), rows.map { it.runChance })
        assertEquals(listOf(2..2, 2..3, 3..3, 3..4, 3..4, 4..4), rows.map { it.pillars })
        assertEquals(listOf(1..1, 1..1, 1..1, 1..2, 1..2, 1..2), rows.map { it.waitPillars })
        assertEquals(listOf(0.28..0.35, 0.25..0.32, 0.22..0.30, 0.20..0.27, 0.17..0.24, 0.15..0.22), rows.map { it.wait })
        assertEquals(listOf(0.9, 0.8, 0.75, 0.7, 0.6, 0.55), rows.map { it.pillarWidth })
        assertEquals(listOf(0.05, 0.045, 0.04, 0.035, 0.03, 0.025), rows.map { it.runTolerance })
        assertEquals(listOf(0.02..0.06, 0.01..0.05, 0.01..0.04, 0.0..0.03, 0.0..0.02, 0.0..0.01), rows.map { it.stand })
        // Skinny: a pillar's top is about the runner's width (0.4) or a little more.
        assertTrue(rows.all { it.pillarWidth < 1 && it.pillarWidth > 2 * JumperTuning.PLAYER_HIT_HALF_WIDTH })
        assertTrue(rows.all { it.runTolerance < JumperGenerator.TIMING_TOLERANCE })
        assertEquals(rows[5], JumperGenerator.params(Tier.SIX.difficulty))
        for ((a, b) in rows.zipWithNext()) {
            assertTrue(b.speed > a.speed && b.acceleration > a.acceleration)
            assertTrue(b.slack < a.slack)
            assertTrue(b.comboChance > a.comboChance && b.tripleChance > a.tripleChance)
            assertTrue(b.runChance > a.runChance && b.pillars.last >= a.pillars.last)
            assertTrue(b.stand.endInclusive < a.stand.endInclusive)
            // Waits get shorter and there can be more of them.
            assertTrue(b.wait.start < a.wait.start && b.wait.endInclusive < a.wait.endInclusive)
            assertTrue(b.waitPillars.last >= a.waitPillars.last)
            assertTrue(b.pillarWidth < a.pillarWidth && b.runTolerance < a.runTolerance)
            assertTrue(b.rise.endInclusive > a.rise.endInclusive)
        }
        // Tier 1 plays at least as fast as the old tier 6.
        assertTrue(rows[0].speed >= 7.0 && rows[0].slack <= 0.16)
    }

    @Test fun tiersGetHarder() {
        // Higher tiers end faster, and more of the inputs are in combos and runs.
        var previousShare = -1.0
        var previousSpeed = 0.0
        for (tier in Tier.entries) {
            var grouped = 0
            var total = 0
            var endSpeed = 0.0
            for (seed in 0 until SEED_COUNT) {
                val puzzle = generate(tier.difficulty, seed)
                grouped += puzzle.combos.sumOf { it.inputs.size } + puzzle.runs.sumOf { it.inputs.size }
                total += puzzle.plan.size
                endSpeed += puzzle.motion.speed(puzzle.finishTime) / SEED_COUNT
            }
            val share = grouped.toDouble() / total
            println("Jumper tier ${tier.rawValue}: $share of inputs in combos and runs, end speed $endSpeed")
            assertTrue(share > previousShare, "tier ${tier.rawValue} share $share")
            assertTrue(endSpeed > previousSpeed)
            previousShare = share
            previousSpeed = endSpeed
        }
    }

    @Test fun specialObstaclesAppear() {
        // Every tier has all of them: walls, bars, ceilings, pits, and platforms (steps and pillars).
        for (tier in Tier.entries) {
            val kinds = mutableSetOf<JumperObstacleKind>()
            var steps = 0
            for (seed in 0 until SEED_COUNT) {
                val puzzle = generate(tier.difficulty, seed)
                kinds.addAll(puzzle.obstacles.map { it.kind })
                steps += puzzle.obstacles.count { it.height == JumperTuning.TALL_WALL_HEIGHT }
            }
            assertEquals(setOf(WALL, HIGH, PIT, PLATFORM, CEILING), kinds, "tier ${tier.rawValue}")
            assertTrue(steps > 10, "tier ${tier.rawValue} has $steps steps")
        }
    }

    // Jump/duck combos

    @Test fun combosAppearAtEveryTier() {
        for (tier in Tier.entries) {
            val p = JumperGenerator.params(tier)
            var count = 0
            var triples = 0
            for (seed in 0 until SEED_COUNT) {
                val puzzle = generate(tier.difficulty, seed)
                assertTrue(puzzle.combos.isNotEmpty(), "tier ${tier.rawValue} seed $seed has no combo")
                count += puzzle.combos.size
                for (combo in puzzle.combos) {
                    val beats = combo.pattern.beats
                    if (beats.size == 3) triples += 1
                    assertTrue(combo.obstacles.size == beats.size && combo.inputs.size == beats.size)
                    assertEquals(beats.size - 1, combo.gaps.size)
                    for ((beat, action) in beats.withIndex()) {
                        val obstacle = puzzle.obstacles[combo.obstacles[beat]]
                        val input = puzzle.plan[combo.inputs[beat]]
                        assertEquals(if (action == JumperCombo.Beat.JUMP) WALL else HIGH, obstacle.kind)
                        assertEquals(action == JumperCombo.Beat.DUCK, input.isDuck)
                    }
                    // The obstacles and inputs of a combo come one after another.
                    assertTrue(combo.obstacles.zipWithNext().all { (a, b) -> b == a + 1 })
                    assertTrue(combo.inputs.zipWithNext().all { (a, b) -> b == a + 1 })
                    for ((beat, gap) in combo.gaps.withIndex()) {
                        val range = if (beats[beat] == JumperCombo.Beat.JUMP) p.landToBar else p.barToJump
                        assertTrue(gap in range)
                    }
                }
            }
            val average = count.toDouble() / SEED_COUNT
            println("Jumper tier ${tier.rawValue}: $average combos per level, $triples triples")
            // The first tiers have a longer lead-in, so a little less room for obstacles.
            assertTrue(average >= (if (tier <= Tier.TWO) 1.4 else 1.5), "tier ${tier.rawValue}")
            assertTrue(if (tier >= Tier.TWO) triples > 10 else triples == 0)
        }
    }

    @Test fun combosAreTight() {
        // The gaps match the layout: the bar arrives `gap` after landing, and the planned jump comes
        // `gap` after leaving the bar.
        val tune = JumperTuning
        for (tier in Tier.entries) {
            for (seed in 0 until 100) {
                val puzzle = generate(tier.difficulty, seed)
                for (combo in puzzle.combos) {
                    val beats = combo.pattern.beats
                    for ((beat, gap) in combo.gaps.withIndex()) {
                        val first = puzzle.plan[combo.inputs[beat]]
                        val second = puzzle.plan[combo.inputs[beat + 1]]
                        val bar = puzzle.contactInterval(
                            puzzle.obstacles[combo.obstacles[if (beats[beat] == JumperCombo.Beat.DUCK) beat else beat + 1]],
                        )
                        if (beats[beat] == JumperCombo.Beat.JUMP) {
                            assertTrue(abs(bar.start - (first.time + tune.JUMP_DURATION) - gap) < 1e-6)
                            // The duck is due no later than the bar.
                            assertTrue(second.time <= bar.start - JumperGenerator.TIMING_TOLERANCE)
                        } else {
                            assertTrue(abs(second.time - bar.endInclusive - gap) < 1e-6)
                        }
                    }
                }
            }
        }
        // At the top tier there's little time to think: duck within 0.16 s of landing, jump within
        // 0.11 s (plus the wall's slack) of leaving the bar.
        val top = JumperGenerator.params(Tier.SIX)
        assertTrue(top.landToBar.endInclusive <= 0.16 && top.barToJump.endInclusive <= 0.11)
    }

    @Test fun comboFairness() {
        // Every early/on-time/late combination of a combo's inputs (±60 ms) still wins the whole level.
        val d = JumperGenerator.TIMING_TOLERANCE
        for (difficulty in difficulties) {
            for (seed in 0 until 40) {
                val puzzle = generate(difficulty, seed)
                for ((comboIndex, combo) in puzzle.combos.withIndex()) {
                    assertTrue(JumperGenerator.combosHold(puzzle, combo, d))
                    val (ok, code) = everyCombinationWins(puzzle, combo.inputs, d)
                    assertTrue(ok, "seed $seed combo $comboIndex ${combo.pattern} offsets $code")
                }
            }
        }
    }

    @Test fun jumpOnlyPlayerLoses() {
        // Every level has a combo, so a player who never ducks runs into a bar.
        for (difficulty in difficulties) {
            for (seed in 0 until 100) {
                val puzzle = generate(difficulty, seed)
                val model = JumperGenerator.run(puzzle, puzzle.plan.filter { !it.isDuck }, DT)
                assertEquals(lost, model.outcome)
                assertEquals(HIGH, model.hitObstacleIndex?.let { puzzle.obstacles[it].kind }, "seed $seed")
            }
        }
    }

    @Test fun duckingLateAfterTheWallHitsTheBar() {
        for (difficulty in difficulties) {
            val tier = Tier.of(difficulty)
            for (seed in 0 until 100) {
                val puzzle = generate(difficulty, seed)
                for (combo in puzzle.combos) {
                    val beats = combo.pattern.beats
                    for (beat in 0 until beats.size - 1) {
                        if (beats[beat] != JumperCombo.Beat.JUMP) continue
                        val barIndex = combo.obstacles[beat + 1]
                        val duckIndex = combo.inputs[beat + 1]
                        val bar = puzzle.contactInterval(puzzle.obstacles[barIndex])
                        // Ducking just after the bar arrives is too late.
                        val late = JumperGenerator.run(puzzle, plan(puzzle, duckIndex, bar.start + 0.02), DT)
                        assertTrue(late.outcome == lost && late.hitObstacleIndex == barIndex, "seed $seed")
                        // From tier 3, waiting to land and then reacting (0.25 s) is too slow too.
                        if (tier >= Tier.THREE) {
                            val landing = puzzle.plan[combo.inputs[beat]].time + JumperTuning.JUMP_DURATION
                            val slow = JumperGenerator.run(puzzle, plan(puzzle, duckIndex, landing + 0.25), DT)
                            assertTrue(slow.outcome == lost && slow.hitObstacleIndex == barIndex, "seed $seed")
                        }
                    }
                }
            }
        }
    }

    @Test fun jumpingOutOfTheDuckNeedsGoodTiming() {
        for (difficulty in difficulties) {
            val tier = Tier.of(difficulty)
            for (seed in 0 until 100) {
                val puzzle = generate(difficulty, seed)
                for (combo in puzzle.combos) {
                    val beats = combo.pattern.beats
                    for (beat in 0 until beats.size - 1) {
                        if (beats[beat] != JumperCombo.Beat.DUCK) continue
                        val barIndex = combo.obstacles[beat]
                        val wallIndex = combo.obstacles[beat + 1]
                        val jumpIndex = combo.inputs[beat + 1]
                        val bar = puzzle.contactInterval(puzzle.obstacles[barIndex])
                        // Jumping while still under the bar hits it.
                        val early = JumperGenerator.run(puzzle, plan(puzzle, jumpIndex, bar.endInclusive - 0.04), DT)
                        assertTrue(early.outcome == lost && early.hitObstacleIndex == barIndex, "seed $seed")
                        // Hesitating after leaving the bar hits the wall.
                        val pause = if (tier >= Tier.FOUR) 0.35 else 0.45
                        val late = JumperGenerator.run(puzzle, plan(puzzle, jumpIndex, bar.endInclusive + pause), DT)
                        assertTrue(late.outcome == lost && late.hitObstacleIndex == wallIndex, "seed $seed")
                    }
                }
            }
        }
    }

    @Test fun jumpThenDuckByHand() {
        // A wall centred at t = 1.0, then a bar whose contact starts 0.15 s after landing (t = 0.75 + 0.5).
        val tune = JumperTuning
        val speed = 5.0
        val barWidth = 0.9
        val barX = tune.PLAYER_X + tune.PLAYER_HIT_HALF_WIDTH - tune.HIT_INSET + speed * 1.4
        val level = JumperPuzzle(
            JumperMotion(speed),
            listOf(JumperObstacle(WALL, tune.PLAYER_X + speed * 1.0 - 0.3, 0.6), JumperObstacle(HIGH, barX, barWidth)),
            2.5,
        )
        // Ducking just before landing (a quick drop) or right on landing wins.
        assertEquals(won, run(level, listOf(0.75), 1.2).outcome)
        assertEquals(won, run(level, listOf(0.75), 1.3).outcome)
        // Not ducking, ducking late, or ducking while still over the wall loses.
        assertEquals(1, run(level, listOf(0.75)).hitObstacleIndex)
        assertEquals(1, run(level, listOf(0.75), 1.45).hitObstacleIndex)
        assertEquals(0, run(level, listOf(0.75), 0.95).hitObstacleIndex)
    }

    @Test fun duckThenJumpByHand() {
        // A bar whose contact runs from t = 1.0 to 1.24, then a wall centred at t = 1.6.
        val tune = JumperTuning
        val speed = 5.0
        val barX = tune.PLAYER_X + tune.PLAYER_HIT_HALF_WIDTH - tune.HIT_INSET + speed * 1.0
        val level = JumperPuzzle(
            JumperMotion(speed),
            listOf(JumperObstacle(HIGH, barX, 1.0), JumperObstacle(WALL, tune.PLAYER_X + speed * 1.6 - 0.3, 0.6)),
            2.5,
        )
        // Jumping straight out of the duck clears the wall (the jump cancels the duck).
        assertEquals(won, run(level, listOf(1.35), 0.85).outcome)
        // Too soon is still under the bar; too late hits the wall.
        assertEquals(0, run(level, listOf(1.15), 0.85).hitObstacleIndex)
        assertEquals(1, run(level, listOf(1.6), 0.85).hitObstacleIndex)
    }

    // Platform runs

    @Test fun runsAppearFromTierOne() {
        // Every level has a run (a second one fits now and then); higher tiers' runs have more pillars.
        // Late in a fast level skinny pillars go by too fast to land on, so there's rarely room for two.
        var previousPillarsPerRun = 0.0
        var firstPillarsPerLevel = 0.0
        var anyUp = false
        var anyDown = false
        for (tier in Tier.entries) {
            val p = JumperGenerator.params(tier)
            var runs = 0
            var runInputs = 0
            var inputs = 0
            var pillars = 0
            for (seed in 0 until SEED_COUNT) {
                val puzzle = generate(tier.difficulty, seed)
                runs += puzzle.runs.size
                inputs += puzzle.plan.size
                for (run in puzzle.runs) {
                    runInputs += run.inputs.size
                    pillars += run.pillars.size
                    assertTrue(run.pillars.size in p.pillars)
                    assertTrue(run.pits.size == run.pillars.size + 1 && run.inputs.size == run.pillars.size + 1)
                    // Skinny pillars and wider wait pillars, mixed: every run has both.
                    assertTrue(run.stands.size == run.pillars.size && run.waits.size == run.pillars.size)
                    assertTrue(run.waits.contains(true) && run.waits.contains(false), "seed $seed")
                    assertTrue(run.waits.count { it } in p.waitPillars)
                    assertEquals(p.runTolerance, run.tolerance)
                    for ((i, pillar) in run.pillars.withIndex()) {
                        val stand = run.stands[i]
                        val width = puzzle.obstacles[pillar].width
                        if (run.waits[i]) {
                            assertTrue(stand in p.wait)
                            // Clearly wider than a skinny pillar.
                            assertTrue(width > p.pillarWidth + 0.6, "wait pillar $width seed $seed")
                        } else {
                            // The stand is cut short when a pillar goes by too fast for it.
                            assertTrue(stand >= 0 && stand <= p.stand.endInclusive)
                            assertTrue(abs(width - p.pillarWidth) < 1e-9)
                        }
                    }
                    assertTrue(run.inputs.zipWithNext().all { (a, b) -> b == a + 1 })
                    assertTrue(run.inputs.all { !puzzle.plan[it].isDuck })
                    // Pit, pillar, pit, …, pillar, pit, edge to edge.
                    val members = mutableListOf<Int>()
                    for ((i, pillar) in run.pillars.withIndex()) members += listOf(run.pits[i], pillar)
                    members.add(run.pits.last())
                    assertTrue(members.zipWithNext().all { (a, b) -> b == a + 1 }, "seed $seed")
                    for ((a, b) in members.zipWithNext()) {
                        val left = puzzle.obstacles[a]
                        val right = puzzle.obstacles[b]
                        assertTrue(abs(left.x + left.width - right.x) < 1e-9)
                    }
                    for (pit in run.pits) {
                        assertEquals(PIT, puzzle.obstacles[pit].kind)
                        assertTrue(puzzle.obstacles[pit].width >= 0.9, "narrow pit, seed $seed")
                    }
                    val heights = run.pillars.map { puzzle.obstacles[it].height }
                    for ((index, height) in run.pillars.zip(heights)) {
                        assertEquals(PLATFORM, puzzle.obstacles[index].kind)
                        assertTrue(height in JumperTuning.pillarHeights)
                    }
                    for ((a, b) in heights.zipWithNext()) {
                        assertTrue(
                            abs(b - a) >= p.rise.start - 1e-9 ||
                                b == JumperTuning.pillarHeights.start || b == JumperTuning.pillarHeights.endInclusive,
                        )
                        if (b > a) anyUp = true
                        if (b < a) anyDown = true
                    }
                }
            }
            val share = runInputs.toDouble() / inputs
            println(
                "Jumper tier ${tier.rawValue}: ${runs.toDouble() / SEED_COUNT} runs per level, " +
                    "${pillars.toDouble() / max(1, runs)} pillars per run, $share of inputs in runs",
            )
            assertTrue(runs >= SEED_COUNT)
            val pillarsPerLevel = pillars.toDouble() / SEED_COUNT
            val pillarsPerRun = pillars.toDouble() / runs
            assertTrue(pillarsPerRun > previousPillarsPerRun - 0.05, "tier ${tier.rawValue}")
            if (tier == Tier.ONE) firstPillarsPerLevel = pillarsPerLevel
            if (tier == Tier.SIX) assertTrue(pillarsPerLevel > 1.4 * firstPillarsPerLevel)
            previousPillarsPerRun = pillarsPerRun
        }
        assertTrue(anyUp && anyDown)
    }

    @Test fun runFairness() {
        // Every early/on-time/late combination of a run's jumps (by the run tolerance) gets across, in the
        // generator's branching check and when the whole level is played.
        for (difficulty in difficulties) {
            for (seed in 0 until SEED_COUNT) {
                val puzzle = generate(difficulty, seed)
                for (run in puzzle.runs) {
                    assertTrue(JumperGenerator.runHolds(puzzle, run), "seed $seed")
                }
            }
            for (seed in 0 until 6) {
                val puzzle = generate(difficulty, seed)
                for ((index, run) in puzzle.runs.withIndex()) {
                    val (ok, code) = everyCombinationWins(puzzle, run.inputs, run.tolerance)
                    assertTrue(ok, "seed $seed run $index offsets $code")
                }
            }
        }
    }

    @Test fun missingARunJumpFallsIn() {
        // Skipping any jump of a run drops the player into a pit (or into the side of the next pillar,
        // on the way down).
        for (difficulty in difficulties) {
            for (seed in 0 until 100) {
                val puzzle = generate(difficulty, seed)
                for (run in puzzle.runs) {
                    for ((step, input) in run.inputs.withIndex()) {
                        val inputs = puzzle.plan.toMutableList()
                        inputs.removeAt(input)
                        val model = JumperGenerator.run(puzzle, inputs, DT)
                        assertEquals(lost, model.outcome, "seed $seed step $step")
                        val from = if (step == 0) 0.0 else puzzle.obstacles[run.pillars[step - 1]].height
                        assertTrue(model.playerBottom < from - 0.05, "seed $seed step $step didn't fall")
                        val allowed = listOf(run.pits[step]) + (if (step < run.pillars.size) listOf(run.pillars[step]) else emptyList())
                        assertTrue(
                            model.hitObstacleIndex?.let { it in allowed } == true,
                            "seed $seed step $step hit ${model.hitObstacleIndex ?: -1}",
                        )
                    }
                }
            }
        }
    }

    @Test fun runJumpsAreTight() {
        // A run's jumps work within the tolerance, but just outside the pillar's window they don't: you
        // land short of a skinny pillar or past it, run off it before jumping, or tap so early that the
        // tap is lost.
        for (difficulty in difficulties) {
            var lateRoom = 0.0
            var count = 0.0
            for (seed in 0 until 100) {
                val puzzle = generate(difficulty, seed)
                for (run in puzzle.runs) {
                    for ((step, input) in run.inputs.withIndex()) {
                        assertTrue(run.late[step] >= run.tolerance && run.early[step] >= run.tolerance)
                        // Late, there's only a few hundredths of a second past the tolerance (a bit more
                        // landing on a wait pillar from the ground: you may land anywhere before the wait).
                        val roomy = if (step == 0) (if (run.waits[0]) run.stands[0] + 0.1 else 0.12) else 0.06
                        assertTrue(run.late[step] - run.tolerance < roomy, "seed $seed step $step")
                        lateRoom += run.late[step] - run.tolerance
                        count += 1
                        val time = puzzle.plan[input].time
                        val late = JumperGenerator.run(puzzle, plan(puzzle, input, time + run.late[step] + 0.02), DT)
                        assertEquals(lost, late.outcome, "seed $seed step $step late")
                        // (Skipped when the player would still be in the air from the obstacle before: a tap
                        // just before landing jumps on landing.)
                        val earlyTime = time - run.early[step] - 0.02
                        if (step > 0 || input == 0 || earlyTime > puzzle.plan[input - 1].time + 0.7) {
                            val early = JumperGenerator.run(puzzle, plan(puzzle, input, earlyTime), DT)
                            assertEquals(lost, early.outcome, "seed $seed step $step early")
                        }
                    }
                }
            }
            println("Jumper tier ${Tier.of(difficulty).rawValue}: run jumps can be at most ${lateRoom / max(1.0, count)} s later than the tolerance on average")
        }
    }

    @Test fun spammingJumpLosesOnWaitPillars() {
        // A player who jumps again the moment they land (tapping Jump all the time) gets through skinny
        // pillars but jumps off a wait pillar too soon and lands short.
        for (difficulty in difficulties) {
            var played = 0
            for (seed in 0 until 100) {
                val puzzle = generate(difficulty, seed)
                val run = puzzle.runs.firstOrNull() ?: continue
                val model = JumperModel(puzzle)
                val entry = puzzle.plan[run.inputs[0]].time
                JumperGenerator.advance(model, puzzle.plan, until = entry + 0.05, dt = DT)
                assertTrue(model.outcome == JumperModel.Outcome.PLAYING && model.isAirborne)
                val end = puzzle.plan[run.inputs.last()].time + 0.8
                for (i in 0 until 2400) {
                    if (model.outcome != JumperModel.Outcome.PLAYING || model.time >= end) break
                    model.jump()
                    model.step(DT)
                }
                played += 1
                val members = (run.pillars + run.pits).toSet()
                assertEquals(lost, model.outcome, "seed $seed")
                assertTrue(model.hitObstacleIndex?.let { it in members } == true, "seed $seed")
            }
            assertEquals(100, played)
        }
    }

    /**
     * Ground until t = 0.68, a pit, a pillar 0.6 high from t = 1.0 to 1.8, a pit, and ground again
     * from t = 2.1.
     */
    private val pillar: JumperPuzzle
        get() {
            val tune = JumperTuning
            val speed = 5.0
            val front = tune.PLAYER_X + tune.PLAYER_HIT_HALF_WIDTH - tune.HIT_INSET + speed * 1.0
            val back = tune.PLAYER_X - tune.PLAYER_HIT_HALF_WIDTH + speed * 1.8
            val pitStart = front - 2.0
            val groundStart = tune.PLAYER_X + tune.PLAYER_HIT_HALF_WIDTH + tune.PIT_INSET + speed * 2.1
            return JumperPuzzle(
                JumperMotion(speed),
                listOf(
                    JumperObstacle(PIT, pitStart, front - pitStart),
                    JumperObstacle(PLATFORM, front, back - front, 0.6),
                    JumperObstacle(PIT, back, groundStart - back),
                ),
                3.5,
            )
        }

    @Test fun pillarOverPitsByHand() {
        // Jump onto the pillar, then off it to the ground beyond.
        assertEquals(won, run(pillar, listOf(0.6, 1.65)).outcome)
        // No jump: into the first pit. Only the first jump: off the pillar's edge into the second.
        val idle = run(pillar)
        assertTrue(idle.outcome == lost && idle.hitObstacleIndex == 0)
        val one = run(pillar, listOf(0.6))
        assertTrue(one.outcome == lost && one.hitObstacleIndex == 2 && one.playerBottom < 0)
        // Jumping off too late (after stepping off the edge) is ignored.
        assertEquals(lost, run(pillar, listOf(0.6, 1.85)).outcome)
    }

    @Test fun jumpTappedJustBeforeLandingJumpsOnLanding() {
        val model = JumperModel(pillar)
        model.jump()
        step(model) { it.time < JumperTuning.JUMP_DURATION - 0.08 }
        model.jump() // in the air, 80 ms before landing
        assertTrue(model.isAirborne)
        step(model) { it.time < JumperTuning.JUMP_DURATION + 0.05 }
        assertTrue(model.isAirborne && model.playerBottom > 0.3) // took off again on landing
        // Tapped too early, the tap is dropped.
        val early = JumperModel(pillar)
        early.jump()
        step(early) { it.time < JumperTuning.JUMP_DURATION - 0.2 }
        early.jump()
        step(early) { it.time < JumperTuning.JUMP_DURATION + 0.05 }
        assertTrue(!early.isAirborne && early.playerBottom == 0.0)
    }

    @Test fun idlePlayerLoses() {
        for (difficulty in difficulties) {
            for (seed in 0 until 50) {
                val puzzle = generate(difficulty, seed)
                val model = JumperModel(puzzle)
                step(model) { true }
                assertEquals(lost, model.outcome)
                // The first obstacle, or the one after it (a pit's far side or the wall after a ceiling).
                assertTrue(model.hitObstacleIndex == 0 || model.hitObstacleIndex == 1, "seed $seed")
                if (puzzle.obstacles[0].kind != PIT && puzzle.obstacles[0].kind != CEILING) {
                    assertEquals(0, model.hitObstacleIndex, "seed $seed")
                }
            }
        }
    }

    @Test fun speedBuildsUp() {
        val motion = JumperMotion(6.0, 0.5)
        assertEquals(8.0, motion.speed(4.0))
        assertTrue(abs(motion.scroll(4.0) - 28) < 1e-9)
        assertTrue(abs(motion.timeAtScroll(28.0) - 4) < 1e-9)
        assertTrue(abs(JumperMotion(5.0).timeAtScroll(10.0) - 2) < 1e-9)
    }

    // Model

    private data class Item(val kind: JumperObstacleKind, val centre: Double, val width: Double, val height: Double? = null)

    /** Obstacles at speed 5 with no speed-up; `centre` is when each one's middle passes the player. */
    private fun puzzle(items: List<Item>, finish: Double = 2.5): JumperPuzzle {
        val speed = 5.0
        val obstacles = items.map { item ->
            val x = JumperTuning.PLAYER_X + speed * item.centre - item.width / 2
            if (item.height != null) JumperObstacle(item.kind, x, item.width, item.height) else JumperObstacle(item.kind, x, item.width)
        }
        return JumperPuzzle(JumperMotion(speed), obstacles, finish)
    }

    /** One obstacle whose contact is centred at t = 1.0. */
    private fun puzzle(kind: JumperObstacleKind, height: Double? = null): JumperPuzzle {
        val width = when (kind) {
            WALL -> 0.6
            PIT -> 1.6
            CEILING -> 2.5
            else -> 1.0
        }
        return puzzle(listOf(Item(kind, 1.0, width, height)), 2.0)
    }

    private fun run(puzzle: JumperPuzzle, jumpAt: List<Double> = emptyList(), duckAt: Double? = null): JumperModel {
        val inputs = jumpAt.map { JumperInput.jump(it) }.toMutableList()
        if (duckAt != null) inputs.add(JumperInput.duck(duckAt))
        return JumperGenerator.run(puzzle, inputs.sortedBy { it.time }, DT)
    }

    @Test fun wallNeedsAJump() {
        assertEquals(lost, run(puzzle(WALL)).outcome)
        assertEquals(lost, run(puzzle(WALL), duckAt = 0.75).outcome)
        assertEquals(won, run(puzzle(WALL), listOf(1.0 - JumperTuning.JUMP_DURATION / 2)).outcome)
        // Far too early or too late.
        assertEquals(lost, run(puzzle(WALL), listOf(0.2)).outcome)
        assertEquals(lost, run(puzzle(WALL), listOf(0.95)).outcome)
    }

    @Test fun tallerWallsShrinkTheWindow() {
        // A jump 120 ms early clears a low wall but not the tallest wall of the top tier.
        val early = 1.0 - JumperTuning.JUMP_DURATION / 2 - 0.12
        val tallest = JumperGenerator.params(Tier.SIX).wallHeight.endInclusive
        assertEquals(won, run(puzzle(WALL, 0.55), listOf(early)).outcome)
        assertEquals(lost, run(puzzle(WALL, tallest), listOf(early)).outcome)
        // On time, it clears.
        assertEquals(won, run(puzzle(WALL, tallest), listOf(1.0 - JumperTuning.JUMP_DURATION / 2)).outcome)
    }

    @Test fun tallWallCantBeJumpedFromTheGround() {
        val wall = puzzle(WALL, JumperTuning.TALL_WALL_HEIGHT)
        var offset = -0.15
        while (offset <= 0.15 + 1e-9) {
            assertEquals(lost, run(wall, listOf(0.75 + offset)).outcome)
            offset += 0.01
        }
    }

    /** A platform from t = 1.0 to the tall wall, which is centred at t = 1.9. */
    private val step: JumperPuzzle
        get() {
            val tune = JumperTuning
            val speed = 5.0
            val front = tune.PLAYER_X + tune.PLAYER_HIT_HALF_WIDTH - tune.HIT_INSET + speed * 1.0
            val wallWidth = 0.5
            val wallX = tune.PLAYER_X + speed * 1.9 - wallWidth / 2
            return JumperPuzzle(
                JumperMotion(speed),
                listOf(
                    JumperObstacle(PLATFORM, front, wallX - front),
                    JumperObstacle(WALL, wallX, wallWidth, tune.TALL_WALL_HEIGHT),
                ),
                3.0,
            )
        }

    @Test fun stepNeedsTwoJumps() {
        // Running into the platform loses; landing on it and then jumping the wall wins.
        assertEquals(lost, run(step).outcome)
        assertEquals(0, run(step).hitObstacleIndex)
        val onePlatformJump = run(step, listOf(0.76))
        assertEquals(lost, onePlatformJump.outcome)
        assertEquals(1, onePlatformJump.hitObstacleIndex)
        assertEquals(JumperTuning.PLATFORM_HEIGHT, onePlatformJump.playerBottom) // stood on it until the wall
        assertEquals(won, run(step, listOf(0.76, 1.65)).outcome)
        // Jumping early enough to land before the platform hits its side.
        assertEquals(lost, run(step, listOf(0.3, 1.65)).outcome)
    }

    @Test fun standingOnAPlatform() {
        val model = JumperModel(step)
        step(model) { it.time < 0.76 }
        model.jump()
        step(model) { it.isAirborne }
        assertEquals(JumperTuning.PLATFORM_HEIGHT, model.playerBottom)
        assertEquals(JumperModel.Outcome.PLAYING, model.outcome)
        // Duck works up there too.
        model.duck()
        assertTrue(model.isDucking)
        model.step(DT)
        assertEquals(JumperTuning.PLATFORM_HEIGHT, model.playerBottom)
    }

    @Test fun walkingOffAPlatformFallsToTheGround() {
        val tune = JumperTuning
        val front = tune.PLAYER_X + tune.PLAYER_HIT_HALF_WIDTH - tune.HIT_INSET + 5
        val platform = JumperObstacle(PLATFORM, front, 2.0)
        val model = JumperModel(JumperPuzzle(JumperMotion(5.0), listOf(platform), 3.0))
        step(model) { it.time < 0.76 }
        model.jump()
        step(model) { it.isAirborne }
        assertEquals(tune.PLATFORM_HEIGHT, model.playerBottom)
        step(model) { it.playerBottom > 0 || it.isAirborne }
        assertEquals(JumperModel.Outcome.PLAYING, model.outcome)
        step(model) { true }
        assertEquals(won, model.outcome)
    }

    @Test fun pitNeedsAJump() {
        val idle = run(puzzle(PIT))
        assertEquals(lost, idle.outcome)
        assertEquals(0, idle.hitObstacleIndex)
        assertTrue(idle.playerBottom < 0)
        assertEquals(won, run(puzzle(PIT), listOf(0.75)).outcome)
        // Jumping far too early lands in it.
        assertEquals(lost, run(puzzle(PIT), listOf(0.4)).outcome)
    }

    @Test fun dontJumpUnderACeiling() {
        // Running under it is fine; jumping into it is not.
        assertEquals(won, run(puzzle(CEILING)).outcome)
        assertEquals(lost, run(puzzle(CEILING), listOf(1.0)).outcome)
        assertEquals(won, run(puzzle(CEILING), duckAt = 0.9).outcome)
    }

    @Test fun wallRightAfterACeiling() {
        // The ceiling's contact ends at about t = 1.3; the wall is centred at t = 1.75.
        val level = puzzle(listOf(Item(CEILING, 1.0, 2.5), Item(WALL, 1.75, 0.6)))
        assertEquals(won, run(level, listOf(1.5)).outcome)
        assertEquals(lost, run(level, listOf(1.2)).outcome) // still under the ceiling
        assertEquals(lost, run(level).outcome)
    }

    @Test fun highObstacleNeedsADuck() {
        assertEquals(lost, run(puzzle(HIGH)).outcome)
        // A duck lasts `DUCK_DURATION`, so tap shortly before the obstacle arrives.
        assertEquals(won, run(puzzle(HIGH), duckAt = 0.75).outcome)
        assertEquals(lost, run(puzzle(HIGH), listOf(1.0 - JumperTuning.JUMP_DURATION / 2)).outcome)
    }

    @Test fun tappingDuckDucksForTheMinimumDuration() {
        val model = JumperModel(puzzle(HIGH))
        // Quick tap shortly before the high obstacle arrives (contact centred at t = 1.0).
        step(model) { it.time < 0.75 }
        model.setDuck(true)
        model.setDuck(false)
        assertTrue(model.isDucking)
        step(model) { true }
        assertEquals(won, model.outcome)

        val standing = JumperModel(puzzle(WALL))
        standing.setDuck(true)
        standing.setDuck(false)
        repeat(((JumperTuning.DUCK_DURATION + 0.05) / DT).toInt()) { standing.step(DT) }
        assertFalse(standing.isDucking)
    }

    @Test fun jumpIsFixedAndDuckOnlyOnGround() {
        val model = JumperModel(puzzle(HIGH))
        model.jump()
        model.step(0.1)
        val flight = model.flight
        model.jump() // doesn't change the jump in progress
        assertEquals(flight, model.flight)
        model.setDuck(true)
        assertFalse(model.isDucking)
        assertTrue(model.playerBottom > 0)
        repeat(30) { model.step(DT) } // fast-fall lands well within the duck
        assertFalse(model.isAirborne) // the duck dropped the remembered jump
        assertTrue(model.isDucking)
        assertEquals(JumperTuning.DUCK_HIT_HEIGHT, model.playerHitHeight)
    }

    @Test fun duckCannotBeHeldOrRetriggeredWhileDucking() {
        val model = JumperModel(puzzle(HIGH))
        model.duck()
        val end = model.duckEndTime
        model.step(0.2)
        model.duck() // ignored: still ducking
        assertEquals(end, model.duckEndTime)
        repeat((JumperTuning.DUCK_DURATION / DT).toInt()) { model.step(DT) }
        assertFalse(model.isDucking) // holding the button wouldn't have kept it down
    }

    @Test fun duckMidJumpFastFallsThenDucks() {
        val model = JumperModel(puzzle(WALL))
        model.jump()
        repeat(12) { model.step(DT) } // 0.1 s up
        val height = model.playerBottom
        assertTrue(height > 0.5)
        model.setDuck(true)
        assertTrue(model.isAirborne)
        model.step(DT)
        assertTrue(model.playerBottom < height) // dropping straight away
        val fallSteps = ((height / JumperTuning.FAST_FALL_SPEED) / DT).toInt() + 2
        repeat(fallSteps) { model.step(DT) }
        assertFalse(model.isAirborne)
        assertTrue(model.isDucking)
    }

    @Test fun jumpPeaksAtConfiguredHeight() {
        val model = JumperModel(puzzle(WALL))
        model.jump()
        var peak = 0.0
        step(model) {
            peak = max(peak, it.playerBottom)
            it.isAirborne
        }
        assertTrue(abs(peak - JumperTuning.JUMP_PEAK) < 0.01)
        assertTrue(abs(model.time - JumperTuning.JUMP_DURATION) < 0.02)
        assertEquals(0.0, model.playerBottom)
    }
}
