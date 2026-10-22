package com.mgibson.loopinggame.games.jumper

import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import com.mgibson.loopinggame.core.lerp
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

object JumperGenerator {
    data class Params(
        val speed: Double,
        /** Speed gained per second (units/s²). */
        val acceleration: Double,
        /** Free time (s) between finishing one action and needing the next. */
        val slack: Double,
        /** Additional random spacing (s) between ordinary obstacles. */
        val extraGap: ClosedFloatingPointRange<Double>,
        /** Wall heights (a taller wall leaves a shorter jump window). */
        val wallHeight: ClosedFloatingPointRange<Double>,
        /**
         * Chances of the special obstacles (of what isn't a combo or a run); the rest are walls and
         * high blocks.
         */
        val pitChance: Double,
        val stepChance: Double,
        val ceilingChance: Double,
        /** Chance that the next obstacle is a jump/duck combo (every level has at least one). */
        val comboChance: Double,
        /** Chance that a combo has three beats (jump–duck–jump or duck–jump–duck) instead of two. */
        val tripleChance: Double,
        /** Jump → duck: seconds from landing until the bar arrives (duck by then). */
        val landToBar: ClosedFloatingPointRange<Double>,
        /** Duck → jump: seconds from leaving the bar until the planned jump. */
        val barToJump: ClosedFloatingPointRange<Double>,
        /**
         * Chance that the next obstacle (when it isn't a combo) is a platform run. Every level has at
         * least one.
         */
        val runChance: Double,
        /** Pillars in a run. */
        val pillars: IntRange,
        /** Width of a pillar's top (the runner's hitbox is 0.4 wide). */
        val pillarWidth: Double,
        /** How far (s) a run's inputs may be off the plan (the rest of the level gets `TIMING_TOLERANCE`). */
        val runTolerance: Double,
        /**
         * Seconds on each skinny pillar from landing until the planned jump to the next (less when the
         * pillar passes too quickly).
         */
        val stand: ClosedFloatingPointRange<Double>,
        /**
         * Wider "wait" pillars per run (at least one pillar stays skinny), and how long to wait on one
         * before jumping.
         */
        val waitPillars: IntRange,
        val wait: ClosedFloatingPointRange<Double>,
        /** Height change from one pillar to the next (up or down). */
        val rise: ClosedFloatingPointRange<Double>,
        /** Seconds before the first action is needed. */
        val leadIn: Double = JumperTuning.LEAD_IN,
    )

    /**
     * Per-tier tuning. Edit these to tune the game.
     *
     * ┌──────┬───────┬───────┬───────┬───────────┬───────────┬─────┬──────┬─────────┐
     * │ Tier │ Speed │ Accel │ Slack │ Extra gap │ Wall      │ Pit │ Step │ Ceiling │
     * ├──────┼───────┼───────┼───────┼───────────┼───────────┼─────┼──────┼─────────┤
     * │  1   │  7.0  │  0.2  │ 0.16  │ 0–0.15    │ 0.55–0.75 │ .15 │ .15  │  .10    │
     * │  2   │  7.6  │  0.3  │ 0.13  │ 0–0.12    │ 0.55–0.85 │ .15 │ .15  │  .15    │
     * │  3   │  8.2  │  0.4  │ 0.10  │ 0–0.08    │ 0.6–0.95  │ .15 │ .2   │  .15    │
     * │  4   │  8.8  │  0.5  │ 0.08  │ 0–0.06    │ 0.6–1.0   │ .15 │ .2   │  .2     │
     * │  5   │  9.4  │  0.6  │ 0.07  │ 0–0.05    │ 0.65–1.05 │ .15 │ .2   │  .2     │
     * │  6   │ 10.0  │  0.7  │ 0.06  │ 0–0.04    │ 0.7–1.1   │ .15 │ .2   │  .25    │
     * └──────┴───────┴───────┴───────┴───────────┴───────────┴─────┴──────┴─────────┘
     *
     * Jump/duck combos (a wall then an overhead bar, or a bar then a wall):
     * ┌──────┬─────────┬──────────┬─────────────┬─────────────┐
     * │ Tier │ Combo % │ Triple % │ Land → bar  │ Bar → jump  │
     * ├──────┼─────────┼──────────┼─────────────┼─────────────┤
     * │  1   │  0.30   │   0      │ 0.26–0.32   │ 0.15–0.20   │
     * │  2   │  0.35   │   0.15   │ 0.22–0.28   │ 0.13–0.17   │
     * │  3   │  0.40   │   0.25   │ 0.19–0.24   │ 0.12–0.15   │
     * │  4   │  0.45   │   0.35   │ 0.16–0.21   │ 0.10–0.13   │
     * │  5   │  0.50   │   0.45   │ 0.14–0.18   │ 0.09–0.12   │
     * │  6   │  0.55   │   0.55   │ 0.12–0.16   │ 0.08–0.11   │
     * └──────┴─────────┴──────────┴─────────────┴─────────────┘
     * "Land → bar" is how long after landing from the wall you have to be ducking; "Bar → jump" is when
     * the jump is planned after leaving the bar (the wall forgives a little more).
     *
     * Platform runs (pillars over pits, jumped back to back):
     * ┌──────┬───────┬─────────┬───────────┬───────────┬───────────────────────┬─────────────────────┐
     * │ Tier │ Run % │ Pillars │ Rise/drop │ Tolerance │ Skinny: width, stand  │ Wait: count, wait   │
     * ├──────┼───────┼─────────┼───────────┼───────────┼───────────────────────┼─────────────────────┤
     * │  1   │ 0.15  │  2      │ 0.15–0.35 │ ±0.050    │ 0.9,  0.02–0.06       │ 1,    0.28–0.35     │
     * │  2   │ 0.20  │  2–3    │ 0.2–0.4   │ ±0.045    │ 0.8,  0.01–0.05       │ 1,    0.25–0.32     │
     * │  3   │ 0.25  │  3      │ 0.2–0.5   │ ±0.040    │ 0.75, 0.01–0.04       │ 1,    0.22–0.30     │
     * │  4   │ 0.30  │  3–4    │ 0.25–0.55 │ ±0.035    │ 0.7,  0–0.03          │ 1–2,  0.20–0.27     │
     * │  5   │ 0.35  │  3–4    │ 0.25–0.6  │ ±0.030    │ 0.6,  0–0.02          │ 1–2,  0.17–0.24     │
     * │  6   │ 0.40  │  4      │ 0.3–0.65  │ ±0.025    │ 0.55, 0–0.01          │ 1–2,  0.15–0.22     │
     * └──────┴───────┴─────────┴───────────┴───────────┴───────────────────────┴─────────────────────┘
     * A skinny pillar's top is barely wider than the runner, so you're on it for under a tenth of a
     * second at the top tier: jump at the right moment to land on the next one, and jump again as you
     * land (a tap just before landing counts). A wait pillar is wider: land, wait a beat, then jump;
     * jumping straight away lands short of the next pillar, and waiting too long walks off the edge.
     * Only the run's jumps get the tighter tolerance; the rest of the level keeps ±`TIMING_TOLERANCE`.
     * Every level has at least one combo and one run, and ends by `MAX_DURATION`.
     * Tiers 1 and 2 give longer before the first obstacle (1.6 s and 1.3 s, against 0.85 s), to get
     * oriented.
     */
    fun params(tier: Tier): Params = tier.pick(
        Params(speed = 7.0, acceleration = 0.2, slack = 0.16, extraGap = 0.0..0.15, wallHeight = 0.55..0.75,
            pitChance = 0.15, stepChance = 0.15, ceilingChance = 0.10,
            comboChance = 0.30, tripleChance = 0.0, landToBar = 0.26..0.32, barToJump = 0.15..0.20,
            runChance = 0.15, pillars = 2..2, pillarWidth = 0.9, runTolerance = 0.05, stand = 0.02..0.06,
            waitPillars = 1..1, wait = 0.28..0.35, rise = 0.15..0.35, leadIn = 1.6),
        Params(speed = 7.6, acceleration = 0.3, slack = 0.13, extraGap = 0.0..0.12, wallHeight = 0.55..0.85,
            pitChance = 0.15, stepChance = 0.15, ceilingChance = 0.15,
            comboChance = 0.35, tripleChance = 0.15, landToBar = 0.22..0.28, barToJump = 0.13..0.17,
            runChance = 0.20, pillars = 2..3, pillarWidth = 0.8, runTolerance = 0.045, stand = 0.01..0.05,
            waitPillars = 1..1, wait = 0.25..0.32, rise = 0.2..0.4, leadIn = 1.3),
        Params(speed = 8.2, acceleration = 0.4, slack = 0.10, extraGap = 0.0..0.08, wallHeight = 0.6..0.95,
            pitChance = 0.15, stepChance = 0.2, ceilingChance = 0.15,
            comboChance = 0.40, tripleChance = 0.25, landToBar = 0.19..0.24, barToJump = 0.12..0.15,
            runChance = 0.25, pillars = 3..3, pillarWidth = 0.75, runTolerance = 0.04, stand = 0.01..0.04,
            waitPillars = 1..1, wait = 0.22..0.30, rise = 0.2..0.5),
        Params(speed = 8.8, acceleration = 0.5, slack = 0.08, extraGap = 0.0..0.06, wallHeight = 0.6..1.0,
            pitChance = 0.15, stepChance = 0.2, ceilingChance = 0.2,
            comboChance = 0.45, tripleChance = 0.35, landToBar = 0.16..0.21, barToJump = 0.10..0.13,
            runChance = 0.30, pillars = 3..4, pillarWidth = 0.7, runTolerance = 0.035, stand = 0.0..0.03,
            waitPillars = 1..2, wait = 0.20..0.27, rise = 0.25..0.55),
        Params(speed = 9.4, acceleration = 0.6, slack = 0.07, extraGap = 0.0..0.05, wallHeight = 0.65..1.05,
            pitChance = 0.15, stepChance = 0.2, ceilingChance = 0.2,
            comboChance = 0.50, tripleChance = 0.45, landToBar = 0.14..0.18, barToJump = 0.09..0.12,
            runChance = 0.35, pillars = 3..4, pillarWidth = 0.6, runTolerance = 0.03, stand = 0.0..0.02,
            waitPillars = 1..2, wait = 0.17..0.24, rise = 0.25..0.6),
        Params(speed = 10.0, acceleration = 0.7, slack = 0.06, extraGap = 0.0..0.04, wallHeight = 0.7..1.1,
            pitChance = 0.15, stepChance = 0.2, ceilingChance = 0.25,
            comboChance = 0.55, tripleChance = 0.55, landToBar = 0.12..0.16, barToJump = 0.08..0.11,
            runChance = 0.40, pillars = 4..4, pillarWidth = 0.55, runTolerance = 0.025, stand = 0.0..0.01,
            waitPillars = 1..2, wait = 0.15..0.22, rise = 0.3..0.65),
    )

    fun params(difficulty: Double): Params = params(Tier.of(difficulty))

    /** Every level is over by this many seconds (the reward minus 3). */
    const val MAX_DURATION = 7.0
    /** Every planned input can be this many seconds early or late and still win. */
    const val TIMING_TOLERANCE = 0.06
    const val MAX_ATTEMPTS = 30
    /** Upper bound on simulation steps in `advance` (a minute of play). */
    const val MAX_STEPS = 7200
    /** How long after a combo's or run's last input the fairness check keeps playing. */
    const val GROUP_TAIL = 0.7
    /**
     * Spare time (s) kept at the start and end of the time on a pillar beyond the run tolerance. The
     * late end needs more: an input lands on the next 1/120 s step, and so does touching down.
     */
    const val PILLAR_MARGIN_EARLY = 0.004
    const val PILLAR_MARGIN_LATE = 0.02

    private const val DEFAULT_DT = 1.0 / 120

    /** Time from take-off until a jump comes back down through `rise` above where it started. */
    fun descendTime(rise: Double): Double {
        val v = JumperTuning.JUMP_SPEED
        val g = JumperTuning.GRAVITY
        return (v + sqrt(v * v - 2 * g * rise)) / g
    }

    /** Time from take-off until a jump first rises through `rise` above where it started (0 for a drop). */
    fun ascendTime(rise: Double): Double {
        if (rise <= 0) return 0.0
        val v = JumperTuning.JUMP_SPEED
        val g = JumperTuning.GRAVITY
        return (v - sqrt(v * v - 2 * g * rise)) / g
    }

    /** Time to drop `depth` after stepping off an edge. */
    fun fallTime(depth: Double): Double = sqrt(2 * max(0.0, depth) / JumperTuning.GRAVITY)

    fun generate(difficulty: Double, rng: SeededRNG): JumperPuzzle = generate(params(difficulty), rng)

    fun generate(p: Params, rng: SeededRNG): JumperPuzzle {
        val needsRun = true
        repeat(MAX_ATTEMPTS) {
            val puzzle = layout(p, needsRun, rng)
            if (isComplete(puzzle, needsRun) && isRobust(puzzle)) return puzzle
        }
        // Practically unreachable: retry with roomier spacing, tier 1 combos and runs, and no other
        // special obstacles.
        val roomy = params(Tier.ONE)
        val simpler = p.copy(
            pitChance = 0.0,
            stepChance = 0.0,
            ceilingChance = 0.0,
            comboChance = 0.0,
            tripleChance = 0.0,
            runChance = 0.0,
            landToBar = roomy.landToBar,
            barToJump = roomy.barToJump,
            pillars = roomy.pillars,
            stand = roomy.stand,
            waitPillars = roomy.waitPillars,
            wait = roomy.wait,
            rise = roomy.rise,
            pillarWidth = roomy.pillarWidth,
            runTolerance = roomy.runTolerance,
            slack = max(p.slack, roomy.slack),
        )
        repeat(MAX_ATTEMPTS) {
            val puzzle = layout(simpler, needsRun, rng)
            if (isComplete(puzzle, needsRun) && isRobust(puzzle)) return puzzle
        }
        return fallback(p)
    }

    /** Every level has a combo and a platform run. */
    private fun isComplete(puzzle: JumperPuzzle, needsRun: Boolean): Boolean =
        puzzle.combos.isNotEmpty() && (!needsRun || puzzle.runs.isNotEmpty())

    /**
     * Whether the plan wins on time, when every input is early, late, or alternately early and late,
     * and when the inputs of each combo and each run are early, on time or late in every combination.
     */
    fun isRobust(puzzle: JumperPuzzle): Boolean {
        val tolerances = puzzle.tolerances
        val patterns: List<(Int) -> Double> = listOf(
            { 0.0 }, { -1.0 }, { 1.0 },
            { if (it % 2 == 0) -1.0 else 1.0 }, { if (it % 2 == 0) 1.0 else -1.0 },
        )
        for (sign in patterns) {
            val inputs = puzzle.plan.mapIndexed { index, input -> input.shifted(sign(index) * tolerances[index]) }
            if (run(puzzle, inputs).outcome != JumperModel.Outcome.WON) return false
        }
        return puzzle.combos.all { groupHolds(puzzle, it.inputs, TIMING_TOLERANCE) } &&
            puzzle.runs.all { groupHolds(puzzle, it.inputs, it.tolerance) }
    }

    /**
     * Every combination of early (−`tolerance`), on time and late for the combo's inputs (the rest of
     * the plan on time) gets through the combo.
     */
    fun combosHold(puzzle: JumperPuzzle, combo: JumperCombo, tolerance: Double, dt: Double = DEFAULT_DT): Boolean =
        groupHolds(puzzle, combo.inputs, tolerance, dt)

    /**
     * Every combination of early, on time and late (by the run's tolerance) for the run's jumps gets
     * across the run.
     */
    fun runHolds(puzzle: JumperPuzzle, run: JumperRun, dt: Double = DEFAULT_DT): Boolean =
        groupHolds(puzzle, run.inputs, run.tolerance, dt)

    /**
     * Plays the plan on time up to a group of consecutive plan inputs, then tries every combination
     * of early (−`tolerance`), on time and late for them, playing on for `GROUP_TAIL` after the last.
     * It branches from a snapshot before each input, so shared prefixes are simulated once.
     */
    fun groupHolds(puzzle: JumperPuzzle, group: List<Int>, tolerance: Double, dt: Double = DEFAULT_DT): Boolean {
        val first = group.firstOrNull() ?: return true
        val last = group.last()
        val d = tolerance
        val plan = puzzle.plan
        val start = JumperModel(puzzle)
        val applied = advance(start, plan, until = plan[first].time - d - 2 * dt, dt = dt)
        if (start.outcome != JumperModel.Outcome.PLAYING || applied != first) return false
        val end = plan[last].time + d + GROUP_TAIL

        fun explore(model: JumperModel, k: Int): Boolean {
            for (offset in listOf(-d, 0.0, d)) {
                val branch = model.copy()
                val input = plan[group[k]].shifted(offset)
                advance(branch, emptyList(), until = input.time, dt = dt)
                if (branch.outcome == JumperModel.Outcome.LOST) return false
                if (input.isDuck) branch.duck() else branch.jump()
                if (k + 1 < group.size) {
                    advance(branch, emptyList(), until = plan[group[k + 1]].time - d - 2 * dt, dt = dt)
                    if (branch.outcome == JumperModel.Outcome.LOST || !explore(branch, k + 1)) return false
                } else {
                    advance(branch, plan, from = last + 1, until = end, dt = dt)
                    if (branch.outcome == JumperModel.Outcome.LOST) return false
                }
            }
            return true
        }
        return explore(start, 0)
    }

    /** Plays a list of inputs (sorted by time) through the model. */
    fun run(puzzle: JumperPuzzle, inputs: List<JumperInput>, dt: Double = DEFAULT_DT): JumperModel {
        val model = JumperModel(puzzle)
        advance(model, inputs, dt = dt)
        return model
    }

    /**
     * Steps the model, applying each input (sorted by time, from index `from`) once the model's time
     * reaches it, until the round ends, `until` is reached or `MAX_STEPS` have run.
     * Returns the index of the first input not yet applied.
     */
    fun advance(
        model: JumperModel,
        inputs: List<JumperInput>,
        from: Int = 0,
        until: Double = Double.POSITIVE_INFINITY,
        dt: Double,
    ): Int {
        var next = from
        for (i in 0 until MAX_STEPS) {
            if (model.outcome != JumperModel.Outcome.PLAYING || model.time >= until) break
            while (next < inputs.size && model.time >= inputs[next].time) {
                if (inputs[next].isDuck) model.duck() else model.jump()
                next += 1
            }
            model.step(dt)
        }
        return next
    }

    private sealed class Feature {
        object Wall : Feature()
        object High : Feature()
        object Pit : Feature()
        object Step : Feature()
        object Ceiling : Feature()
        data class Combo(val pattern: JumperCombo.Pattern) : Feature()
        data class Run(val pillars: Int) : Feature()
    }

    /**
     * Lays obstacles out in time: each one is placed from when its first action is due, and the next
     * one starts once the player is free again (landed, or past and done ducking) plus some slack.
     */
    fun layout(p: Params, needsRun: Boolean, rng: SeededRNG): JumperPuzzle {
        val t = JumperTuning
        val tolerance = TIMING_TOLERANCE
        val motion = JumperMotion(p.speed, p.acceleration)
        val half = t.JUMP_DURATION / 2
        /** World x of an obstacle whose centre passes the player's centre at time `time`. */
        fun centred(time: Double, width: Double) = t.PLAYER_X + motion.scroll(time) - width / 2
        /** World x of an obstacle whose (inset) front reaches the player's front at time `time`. */
        fun arriving(time: Double) = t.PLAYER_X + t.PLAYER_HIT_HALF_WIDTH - t.HIT_INSET + motion.scroll(time)
        /** When the player's hitbox has passed an obstacle that `arrives` at `time` and is `width` wide. */
        fun leaving(time: Double, width: Double) =
            motion.timeAtScroll(motion.scroll(time) + width - 2 * t.HIT_INSET + 2 * t.PLAYER_HIT_HALF_WIDTH)
        /** World x of the player's hitbox edges at `time`. */
        fun leftEdge(time: Double) = t.PLAYER_X - t.PLAYER_HIT_HALF_WIDTH + motion.scroll(time)
        fun rightEdge(time: Double) = t.PLAYER_X + t.PLAYER_HIT_HALF_WIDTH + motion.scroll(time)
        fun pick(range: ClosedFloatingPointRange<Double>) = lerp(range.start, range.endInclusive, rng.unit())

        val obstacles = mutableListOf<JumperObstacle>()
        val plan = mutableListOf<JumperInput>()
        val combos = mutableListOf<JumperCombo>()
        val runs = mutableListOf<JumperRun>()
        /** When the player can next jump, and next duck. */
        var freeJump = p.leadIn
        var freeDuck = p.leadIn
        /** Whether the last feature ended under a bar: standing up (or jumping) too soon hits it. */
        var endedUnderBar = false
        // One of the first few obstacles is always a combo, and from tier 2 another is a run.
        // The run comes first or second: pillars go by too fast late in a fast level.
        val forcedRun = if (needsRun) (rng.unit() * 2).toInt() else -1
        val comboSlots = (0..2).filter { it != forcedRun }
        val forcedCombo = comboSlots[min(comboSlots.size - 1, (rng.unit() * comboSlots.size).toInt())]

        /** Obstacles placed so far, and how many didn't fit before the end (then only short ones are tried). */
        var index = 0
        var misses = 0
        for (attempt in 0 until 60) {
            val feature: Feature = if (misses > 0) {
                if (rng.chance(0.4)) Feature.Wall else if (rng.chance(0.5)) Feature.High else Feature.Pit
            } else if (index == forcedRun) {
                Feature.Run(lerp(p.pillars.first, p.pillars.last, rng.unit()))
            } else if (index == forcedCombo || rng.chance(p.comboChance)) {
                val triple = rng.chance(p.tripleChance)
                val jumpFirst = rng.chance(0.5)
                Feature.Combo(
                    if (triple) (if (jumpFirst) JumperCombo.Pattern.JUMP_DUCK_JUMP else JumperCombo.Pattern.DUCK_JUMP_DUCK)
                    else (if (jumpFirst) JumperCombo.Pattern.JUMP_DUCK else JumperCombo.Pattern.DUCK_JUMP),
                )
            } else if (rng.chance(p.runChance)) {
                Feature.Run(lerp(p.pillars.first, p.pillars.last, rng.unit()))
            } else {
                val roll = rng.unit()
                when {
                    roll < p.pitChance -> Feature.Pit
                    roll < p.pitChance + p.stepChance -> Feature.Step
                    roll < p.pitChance + p.stepChance + p.ceilingChance -> Feature.Ceiling
                    else -> if (rng.chance(0.55)) Feature.Wall else Feature.High
                }
            }
            var gap = if (index == 0) 0.0 else p.slack + pick(p.extraGap)
            // Out from under a bar, a jump (which stands you up) needs a moment even when early.
            if (endedUnderBar) gap = max(gap, tolerance + 0.03)
            var start = if (index == 0) p.leadIn else freeJump + gap

            var added = mutableListOf<JumperObstacle>()
            var inputs = mutableListOf<JumperInput>()
            var combo: JumperCombo? = null
            var runGroup: JumperRun? = null
            var nextJump = 0.0
            var nextDuck = 0.0
            var underBar = false
            when (feature) {
                Feature.Wall -> {
                    val width = lerp(0.5, 0.7, rng.unit())
                    val height = pick(p.wallHeight)
                    added = mutableListOf(JumperObstacle(JumperObstacleKind.WALL, centred(start + half, width), width, height))
                    inputs = mutableListOf(JumperInput.jump(start))
                    nextJump = start + t.JUMP_DURATION
                    nextDuck = nextJump
                }
                Feature.High -> {
                    // A duck can't start until the previous one has run out.
                    if (index > 0) start = max(start, freeDuck + 2 * tolerance + 0.03)
                    val width = lerp(0.8, 1.5, rng.unit())
                    val contact = (width - 2 * t.HIT_INSET + 2 * t.PLAYER_HIT_HALF_WIDTH) / motion.speed(start)
                    // Tap in the middle of the window that keeps the player down for the whole contact.
                    val contactStart = start + (t.DUCK_DURATION - contact) / 2
                    added = mutableListOf(JumperObstacle(JumperObstacleKind.HIGH, arriving(contactStart), width))
                    inputs = mutableListOf(JumperInput.duck(start))
                    nextJump = contactStart + contact
                    nextDuck = start + t.DUCK_DURATION
                    underBar = true
                }
                Feature.Pit -> {
                    val width = motion.speed(start) * lerp(0.26, 0.36, rng.unit())
                    added = mutableListOf(JumperObstacle(JumperObstacleKind.PIT, centred(start + half, width), width))
                    inputs = mutableListOf(JumperInput.jump(start))
                    nextJump = start + t.JUMP_DURATION
                    nextDuck = nextJump
                }
                Feature.Step -> {
                    // Jump onto the platform, stand a moment, then jump the tall wall at its far end.
                    val front = arriving(start + 0.24)
                    val landed = start + descendTime(t.PLATFORM_HEIGHT)
                    val secondJump = landed + p.slack + lerp(0.0, 0.12, rng.unit())
                    val wallWidth = lerp(0.45, 0.6, rng.unit())
                    val wallX = centred(secondJump + half, wallWidth)
                    added = mutableListOf(
                        JumperObstacle(JumperObstacleKind.PLATFORM, front, wallX - front),
                        JumperObstacle(JumperObstacleKind.WALL, wallX, wallWidth, t.TALL_WALL_HEIGHT),
                    )
                    inputs = mutableListOf(JumperInput.jump(start), JumperInput.jump(secondJump))
                    nextJump = secondJump + descendTime(-t.PLATFORM_HEIGHT)
                    nextDuck = nextJump
                }
                Feature.Ceiling -> {
                    // Run under the ceiling, then jump the wall right after it.
                    val width = motion.speed(start) * lerp(0.3, 0.45, rng.unit())
                    val ceiling = JumperObstacle(JumperObstacleKind.CEILING, arriving(start), width)
                    val clear = start + (width - 2 * t.HIT_INSET + 2 * t.PLAYER_HIT_HALF_WIDTH) / motion.speed(start)
                    val jump = clear + 0.1 + lerp(0.0, 0.06, rng.unit())
                    val wallWidth = lerp(0.5, 0.65, rng.unit())
                    val height = pick(p.wallHeight)
                    added = mutableListOf(
                        ceiling,
                        JumperObstacle(JumperObstacleKind.WALL, centred(jump + half, wallWidth), wallWidth, height),
                    )
                    inputs = mutableListOf(JumperInput.jump(jump))
                    nextJump = jump + t.JUMP_DURATION
                    nextDuck = nextJump
                }
                is Feature.Combo -> {
                    val pattern = feature.pattern
                    val beats = pattern.beats
                    if (beats[0] == JumperCombo.Beat.DUCK && index > 0) start = max(start, freeDuck + 2 * tolerance + 0.03)
                    var landing = 0.0
                    var wallEnd = 0.0
                    var barEnd = 0.0
                    val gaps = mutableListOf<Double>()
                    val obstacleIndices = mutableListOf<Int>()
                    val inputIndices = mutableListOf<Int>()
                    for ((beat, action) in beats.withIndex()) {
                        obstacleIndices.add(obstacles.size + added.size)
                        inputIndices.add(plan.size + inputs.size)
                        when (action) {
                            JumperCombo.Beat.JUMP -> {
                                // First beat: jump at `start`. After a bar: jump `barToJump` after leaving it.
                                var jump = start
                                if (beat > 0) {
                                    val g = pick(p.barToJump)
                                    gaps.add(g)
                                    jump = barEnd + g
                                }
                                val width = lerp(0.5, 0.65, rng.unit())
                                val wall = JumperObstacle(JumperObstacleKind.WALL, centred(jump + half, width), width, pick(p.wallHeight))
                                added.add(wall)
                                inputs.add(JumperInput.jump(jump))
                                landing = jump + t.JUMP_DURATION
                                wallEnd = motion.timeAtScroll(wall.x + width - t.HIT_INSET - (t.PLAYER_X - t.PLAYER_HIT_HALF_WIDTH))
                                nextJump = landing
                                nextDuck = landing
                                underBar = false
                            }
                            JumperCombo.Beat.DUCK -> {
                                val width = lerp(0.8, 1.3, rng.unit())
                                val duck: Double
                                val contactStart: Double
                                if (beat == 0) {
                                    // As a lone high block: the contact sits in the middle of the duck.
                                    duck = start
                                    val contact = leaving(start, width) - start
                                    contactStart = start + (t.DUCK_DURATION - contact) / 2
                                } else {
                                    // After a wall: the bar arrives `landToBar` after landing. Tap in the middle of
                                    // the window that is past the wall (a duck in the air drops you straight down)
                                    // and keeps you down until the bar has passed.
                                    val g = pick(p.landToBar)
                                    gaps.add(g)
                                    contactStart = landing + g
                                    val earliest = max(leaving(contactStart, width) - t.DUCK_DURATION, wallEnd + 0.03)
                                    duck = (earliest + contactStart) / 2
                                }
                                added.add(JumperObstacle(JumperObstacleKind.HIGH, arriving(contactStart), width))
                                inputs.add(JumperInput.duck(duck))
                                barEnd = leaving(contactStart, width)
                                nextJump = barEnd
                                nextDuck = duck + t.DUCK_DURATION
                                underBar = true
                            }
                        }
                    }
                    combo = JumperCombo(pattern, obstacleIndices, inputIndices, gaps)
                }
                is Feature.Run -> {
                    // Ground → pillar → … → pillar → ground, over a pit before, between and after the pillars.
                    // Each pillar is placed from when the jump onto it lands, so a jump up to `tol` early or late
                    // still lands on it, and the jump off it (`stand` after landing, up to `tol` late) still
                    // takes off before the player runs off its far edge. Most pillars are skinny (jump again as
                    // you land); a few are wider pads where the jump off comes a beat after landing, and
                    // jumping straight away lands short of the next one.
                    val count = feature.pillars
                    val tol = p.runTolerance
                    val heights = mutableListOf<Double>()
                    var height = pick(t.firstPillarHeights)
                    for (i in 0 until count) {
                        if (i > 0) {
                            val change = pick(p.rise)
                            var up = rng.chance(0.5)
                            if (height + change > t.pillarHeights.endInclusive) up = false
                            if (height - change < t.pillarHeights.start) up = true
                            height = min(t.pillarHeights.endInclusive, max(t.pillarHeights.start, if (up) height + change else height - change))
                        }
                        heights.add(height)
                    }
                    // Which pillars make you wait: at least one, and at least one skinny pillar too.
                    val waitCount = min(count - 1, lerp(p.waitPillars.first, p.waitPillars.last, rng.unit()))
                    val waits = MutableList(count) { false }
                    val waitSlots = (0 until count).toMutableList()
                    repeat(waitCount) {
                        val slot = waitSlots.removeAt(min(waitSlots.size - 1, (rng.unit() * waitSlots.size).toInt()))
                        waits[slot] = true
                    }
                    val pillarIndices = mutableListOf<Int>()
                    val pitIndices = mutableListOf<Int>()
                    val inputIndices = mutableListOf<Int>()
                    val stands = mutableListOf<Double>()
                    val late = mutableListOf<Double>()
                    val early = mutableListOf<Double>()
                    var jump = start
                    var from = 0.0
                    // The ground ends a little after the latest jump off it.
                    var pitStart = leftEdge(jump + tol + 0.08) - t.PIT_INSET
                    /** When the player's left edge passes the far edge of the pillar it stands on. */
                    var leave = 0.0
                    var fits = true
                    /** How early the jump off the previous pillar (or ground) can come before it lands short. */
                    fun earlyLimit(short: Double): Double {
                        val stand = stands.lastOrNull() ?: return short
                        // A tap before landing jumps on landing (`stand` early); a tap long before is lost.
                        return if (stand > short + 0.03) short else stand + t.JUMP_BUFFER
                    }
                    for ((pillarHeight, isWait) in heights.zip(waits)) {
                        val land = jump + descendTime(pillarHeight - from)
                        val stand: Double
                        val arrive: Double
                        val pillarLeave: Double
                        if (isWait) {
                            // Wide enough to land within `tol` and jump `stand` later within `tol`.
                            stand = pick(p.wait)
                            val extra = lerp(0.0, 0.04, rng.unit())
                            arrive = land - tol - PILLAR_MARGIN_EARLY - extra / 2
                            pillarLeave = land + stand + tol + PILLAR_MARGIN_LATE + extra / 2
                        } else {
                            val onTop = (p.pillarWidth + 2 * t.PLAYER_HIT_HALF_WIDTH) / motion.speed(land)
                            val room = onTop - 2 * tol - PILLAR_MARGIN_EARLY - PILLAR_MARGIN_LATE
                            if (room < 0) {
                                fits = false
                                break
                            }
                            stand = min(pick(p.stand), room)
                            arrive = land - tol - (room - stand) / 2 - PILLAR_MARGIN_EARLY
                            pillarLeave = motion.timeAtScroll(motion.scroll(arrive) + p.pillarWidth + 2 * t.PLAYER_HIT_HALF_WIDTH)
                        }
                        val front = rightEdge(arrive)
                        val back = leftEdge(pillarLeave)
                        pitIndices.add(obstacles.size + added.size)
                        added.add(JumperObstacle(JumperObstacleKind.PIT, pitStart, front - pitStart))
                        pillarIndices.add(obstacles.size + added.size)
                        added.add(JumperObstacle(JumperObstacleKind.PLATFORM, front, back - front, pillarHeight))
                        inputIndices.add(plan.size + inputs.size)
                        inputs.add(JumperInput.jump(jump))
                        // Late: you land past the pillar (from the ground) or step off the one you're on.
                        late.add(if (from == 0.0) pillarLeave - land else leave - jump)
                        // Early: you land short of it (you can still land if you reach it no more than
                        // `SNAP_TOLERANCE` below its top).
                        val fallSpeed = sqrt(t.JUMP_SPEED * t.JUMP_SPEED - 2 * t.GRAVITY * (pillarHeight - from))
                        early.add(earlyLimit(land - arrive + t.SNAP_TOLERANCE / fallSpeed))
                        stands.add(stand)
                        leave = pillarLeave
                        pitStart = back
                        from = pillarHeight
                        jump = land + stand
                    }
                    if (!fits) {
                        added = mutableListOf()
                        inputs = mutableListOf()
                        nextJump = Double.POSITIVE_INFINITY
                    } else {
                        // Back to the ground: the far side of the last pit is reached before an early jump comes
                        // down past the ground, and late enough that stepping off the last pillar falls in. After
                        // a wait, jumping straight away lands in the pit.
                        val down = descendTime(-from - t.SNAP_TOLERANCE)
                        var lo = (leave - jump) + fallTime(from + t.SNAP_TOLERANCE) + 0.03
                        if (waits.last()) lo = max(lo, down - (stands.lastOrNull() ?: 0.0) + 0.05)
                        val hi = max(lo, down - tol - 0.03)
                        val reach = jump + lerp(lo, hi, lerp(0.2, 0.8, rng.unit()))
                        val groundStart = rightEdge(reach) + t.PIT_INSET
                        pitIndices.add(obstacles.size + added.size)
                        added.add(JumperObstacle(JumperObstacleKind.PIT, pitStart, groundStart - pitStart))
                        inputIndices.add(plan.size + inputs.size)
                        inputs.add(JumperInput.jump(jump))
                        late.add(leave - jump)
                        early.add(earlyLimit(jump + down - reach))
                        nextJump = jump + descendTime(-from)
                        nextDuck = nextJump
                        runGroup = JumperRun(pillarIndices, pitIndices, inputIndices, stands, waits, tol, late, early)
                    }
                }
            }
            // When it wouldn't be cleared in time, try a couple of short obstacles instead, then stop.
            if (nextJump + t.FINISH_MARGIN > MAX_DURATION) {
                misses += 1
                if (misses > 3) break
                continue
            }
            index += 1
            obstacles += added
            plan += inputs
            combo?.let { combos.add(it) }
            runGroup?.let { runs.add(it) }
            freeJump = nextJump
            freeDuck = nextDuck
            endedUnderBar = underBar
        }
        val finish = freeJump + t.FINISH_MARGIN
        return JumperPuzzle(motion, obstacles, finish, plan, combos, runs)
    }

    /** Plain, evenly spaced walls. Practically unreachable. */
    private fun fallback(p: Params): JumperPuzzle {
        val t = JumperTuning
        val motion = JumperMotion(p.speed)
        val obstacles = mutableListOf<JumperObstacle>()
        val plan = mutableListOf<JumperInput>()
        var jump = t.LEAD_IN
        while (jump + t.JUMP_DURATION + t.FINISH_MARGIN <= MAX_DURATION) {
            obstacles.add(JumperObstacle(JumperObstacleKind.WALL, t.PLAYER_X + motion.scroll(jump + t.JUMP_DURATION / 2) - 0.3, 0.6))
            plan.add(JumperInput.jump(jump))
            jump += t.JUMP_DURATION + 0.4
        }
        return JumperPuzzle(motion, obstacles, jump - 0.4 + t.FINISH_MARGIN, plan)
    }
}
