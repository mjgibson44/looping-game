package com.mgibson.loopinggame.games.roadcrossing

import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import com.mgibson.loopinggame.core.lerp
import kotlin.math.abs
import kotlin.math.min

/**
 * World units: one lane is 1 unit tall and the road is [WIDTH] units wide, split into one column per
 * unit. The player hops forward and sideways between cell centres and starts in the middle column, at
 * x = [PLAYER_X]. Row 0 is the bottom (start) row.
 */
object RoadCrossingTuning {
    const val WIDTH = 7.0
    const val COLUMNS = 7
    const val START_COLUMN = 3
    const val PLAYER_X = 3.5
    const val PLAYER_WIDTH = 0.75
    const val PLAYER_HIT_HALF_WIDTH = 0.3
    /** Cars are this much shorter than drawn at each end. */
    const val CAR_INSET = 0.1
    /** Seconds a hop takes. For the whole hop the player counts as being in the target row. */
    const val HOP_TIME = 0.16
    /**
     * Reaction allowance used by the validation bot: it only hops when the next lane is clear for the
     * hop plus this long.
     */
    const val BOT_REACTION = 0.3
    /** Puzzles the bot can't finish within this many seconds are rejected. */
    const val BOT_TIME_LIMIT = 25.0
    /** Width of the bonus diamond, and seconds it adds when the player touches it. */
    const val BONUS_WIDTH = 0.6
    const val BONUS_SECONDS = 2.0

    /** Centre x of a column. */
    fun x(ofColumn: Int): Double = ofColumn + 0.5
}

data class RoadCrossingCar(
    /** Left edge at time 0, in 0 until period. */
    val start: Double,
    val length: Double,
)

data class RoadCrossingLane(
    /** Safe rows have no traffic. */
    val isSafe: Boolean,
    /** Signed speed in units/s (positive moves right). */
    val speed: Double,
    /** Traffic repeats every `period` units (≥ the road width) and wraps around. */
    val period: Double,
    val cars: List<RoadCrossingCar>,
    /** A bonus diamond riding along with the traffic in place of a car (at most one lane has one). */
    val bonus: RoadCrossingCar? = null,
) {
    /** Left edge of `car` at time `t`, wrapped into 0 until period. */
    fun carX(car: RoadCrossingCar, t: Double): Double {
        val x = (car.start + speed * t) % period
        return if (x < 0) x + period else x
    }

    /** Whether any car hitbox overlaps a player standing at `x` at time `t`. */
    fun isBlocked(t: Double, x: Double = RoadCrossingTuning.PLAYER_X): Boolean = isBlocked(t, 0.0, x)

    /** Whether any car hitbox touches a player standing at `x` at any moment in `t..t+duration`. */
    fun isBlocked(from: Double, duration: Double, x: Double = RoadCrossingTuning.PLAYER_X): Boolean {
        if (isSafe) return false
        val left = x - RoadCrossingTuning.PLAYER_HIT_HALF_WIDTH
        val right = x + RoadCrossingTuning.PLAYER_HIT_HALF_WIDTH
        val sweep = abs(speed) * duration
        for (car in cars) {
            val cx = carX(car, from)
            var lo = cx + RoadCrossingTuning.CAR_INSET
            var hi = cx + car.length - RoadCrossingTuning.CAR_INSET
            if (speed > 0) hi += sweep else lo -= sweep
            for (k in -1..1) {
                val shift = k * period
                if (lo + shift < right && hi + shift > left) return true
            }
        }
        return false
    }

    /** Whether the bonus diamond touches a player standing at `x` at time `t`. */
    fun touchesBonus(t: Double, x: Double): Boolean {
        val bonus = bonus ?: return false
        val left = carX(bonus, t)
        val half = RoadCrossingTuning.PLAYER_HIT_HALF_WIDTH
        return (-1..1).any { k ->
            val shift = k * period
            left + shift < x + half && left + bonus.length + shift > x - half
        }
    }

    /** Gaps between consecutive cars (including the wrap-around gap), in units. */
    val gaps: List<Double>
        get() {
            if (cars.isEmpty()) return emptyList()
            val sorted = cars.sortedBy { it.start }
            return sorted.indices.map { i ->
                val next = if (i + 1 < sorted.size) sorted[i + 1].start else sorted[0].start + period
                next - (sorted[i].start + sorted[i].length)
            }
        }

    /** Seconds a gap keeps the player's column clear as it passes. */
    fun clearTime(ofGap: Double): Double =
        (ofGap + 2 * RoadCrossingTuning.CAR_INSET - 2 * RoadCrossingTuning.PLAYER_HIT_HALF_WIDTH) / abs(speed)

    companion object {
        val safe = RoadCrossingLane(isSafe = true, speed = 0.0, period = RoadCrossingTuning.WIDTH, cars = emptyList())
    }
}

data class RoadCrossingPuzzle(
    /** Bottom to top. The first and last rows are safe. */
    val lanes: List<RoadCrossingLane>,
    /** Validation passes used (1 = first layout worked; > MAX_ATTEMPTS = fallback). */
    val attempts: Int,
) {
    val rowCount: Int get() = lanes.size
    val goalRow: Int get() = lanes.size - 1
    /** The lane carrying the bonus diamond, if this round has one. */
    val bonusRow: Int? get() = lanes.indexOfFirst { it.bonus != null }.takeIf { it >= 0 }
}

object RoadCrossingGenerator {
    data class Params(
        val trafficLanes: Int,
        /** A safe row to rest on after every this many traffic lanes (0 for none). */
        val safeEvery: Int,
        val speed: ClosedFloatingPointRange<Double>,
        val carLength: ClosedFloatingPointRange<Double>,
        /** Guaranteed clear time beyond the hop at the player's column for every gap. */
        val gapMargin: Double,
        /** Random extra gap length in units. */
        val extraGap: ClosedFloatingPointRange<Double>,
        /** Chance the round has a bonus diamond riding in one lane. */
        val bonusChance: Double,
    )

    /**
     * Per-tier settings. Edit here to tune.
     * - lanes: traffic lanes (the start and goal rows, and the safe rows between, come on top); long
     *   roads scroll, with the view following the player
     * - safe: a safe row after every this many traffic lanes (0: none, so no resting on high tiers)
     * - speed: car speed range in units/s (each lane picks one speed)
     * - car: car length range in units
     * - margin: guaranteed clear time beyond the hop at the player's column for every gap (s)
     * - extra: random extra gap length on top of the minimum (units)
     * - bonus: chance the round has a bonus diamond in one lane
     */
    fun params(tier: Tier): Params = tier.pick(
        //     lanes safe speed          car          margin extra      bonus
        Params(8, 4, 1.54..2.97, 1.0..2.0, 1.0, 0.0..2.3, 0.5),
        Params(10, 5, 1.65..3.3, 1.0..2.2, 0.9, 0.0..2.15, 0.5),
        Params(11, 6, 1.87..3.63, 1.0..2.35, 0.9, 0.0..1.95, 0.5),
        Params(13, 0, 1.98..3.85, 1.0..2.5, 0.85, 0.0..2.4, 0.5),
        Params(14, 0, 2.2..4.18, 1.0..2.6, 0.85, 0.0..2.2, 0.5),
        Params(14, 0, 2.31..4.29, 1.0..2.7, 0.85, 0.0..2.5, 0.5),
    )

    fun params(difficulty: Double): Params = params(Tier.of(difficulty))

    const val MAX_ATTEMPTS = 200

    /** With `bonuses` off (no time bank to pay into) no car is swapped for a bonus diamond. */
    fun generate(difficulty: Double, rng: SeededRNG, bonuses: Boolean = true): RoadCrossingPuzzle {
        val p = params(difficulty)
        val lanes = makeLanes(p, rng).toMutableList()
        for (attempt in 1..MAX_ATTEMPTS) {
            val candidate = RoadCrossingPuzzle(lanes.toList(), attempt)
            val result = RoadCrossingBot.run(candidate, 1.0 / 120)
            if (result.won) return if (bonuses) addingBonus(candidate, p.bonusChance, rng) else candidate
            // Repair: re-roll the traffic lanes around where the bot got stuck or hit.
            var rows = (result.row..min(result.row + 2, lanes.size - 1)).filter { !lanes[it].isSafe }
            // Out of time on (or hopping into) a safe row: the slow part was behind, so re-roll the two
            // traffic lanes below instead (otherwise nothing would change and the loop would repeat).
            if (rows.isEmpty()) {
                rows = (0 until result.row).reversed().filter { !lanes[it].isSafe }.take(2)
            }
            for (row in rows) {
                val speed = lerp(p.speed.start, p.speed.endInclusive, rng.unit())
                lanes[row] = makeLane(speed * (if (lanes[row].speed < 0) -1 else 1), p, rng)
            }
        }
        // Fallback: sparse, slow traffic (single short car per lane). Practically unreachable.
        val fallback = listOf(RoadCrossingLane.safe) +
            (0 until p.trafficLanes).map { i ->
                RoadCrossingLane(false, if (i % 2 == 0) 1.5 else -1.5, 12.0, listOf(RoadCrossingCar(i * 1.7, 1.0)))
            } +
            listOf(RoadCrossingLane.safe)
        return RoadCrossingPuzzle(fallback, MAX_ATTEMPTS + 1)
    }

    /**
     * Sometimes swaps one car for a bonus diamond (in a lane with at least two cars). The diamond only
     * takes traffic away, but the puzzle is checked again so the guarantee still holds.
     */
    private fun addingBonus(puzzle: RoadCrossingPuzzle, chance: Double, rng: SeededRNG): RoadCrossingPuzzle {
        if (!rng.chance(chance)) return puzzle
        val candidates = puzzle.lanes.indices.filter { puzzle.lanes[it].cars.size >= 2 }
        if (candidates.isEmpty()) return puzzle
        val row = candidates[(rng.unit() * candidates.size).toInt()]
        val lane = puzzle.lanes[row]
        val index = (rng.unit() * lane.cars.size).toInt()
        val car = lane.cars[index]
        val width = RoadCrossingTuning.BONUS_WIDTH
        var start = (car.start + (car.length - width) / 2) % lane.period
        if (start < 0) start += lane.period
        val cars = lane.cars.toMutableList().also { it.removeAt(index) }
        val lanes = puzzle.lanes.toMutableList()
        lanes[row] = RoadCrossingLane(false, lane.speed, lane.period, cars, RoadCrossingCar(start, width))
        val withBonus = RoadCrossingPuzzle(lanes, puzzle.attempts)
        return if (RoadCrossingBot.solve(withBonus, 1.0 / 120) != null) withBonus else puzzle
    }

    private fun makeLanes(p: Params, rng: SeededRNG): List<RoadCrossingLane> {
        val lanes = mutableListOf(RoadCrossingLane.safe)
        var previousDirection = if (rng.chance(0.5)) 1.0 else -1.0
        for (i in 0 until p.trafficLanes) {
            if (p.safeEvery > 0 && i > 0 && i % p.safeEvery == 0) lanes.add(RoadCrossingLane.safe)
            // Mostly alternate directions, sometimes repeat.
            val direction = if (rng.chance(0.7)) -previousDirection else previousDirection
            previousDirection = direction
            val speed = lerp(p.speed.start, p.speed.endInclusive, rng.unit())
            lanes.add(makeLane(speed * direction, p, rng))
        }
        lanes.add(RoadCrossingLane.safe)
        return lanes
    }

    /** Minimum gap (units) so the player's column stays clear for `HOP_TIME + gapMargin`. */
    fun minimumGap(speed: Double, gapMargin: Double): Double =
        abs(speed) * (RoadCrossingTuning.HOP_TIME + gapMargin) +
            2 * RoadCrossingTuning.PLAYER_HIT_HALF_WIDTH - 2 * RoadCrossingTuning.CAR_INSET

    private fun makeLane(speed: Double, p: Params, rng: SeededRNG): RoadCrossingLane {
        val minGap = minimumGap(speed, p.gapMargin)
        val cars = mutableListOf<RoadCrossingCar>()
        var cursor = 0.0
        // Lay out car + gap pairs until the loop is at least a screen wide (and has 2+ cars).
        while (cursor < RoadCrossingTuning.WIDTH + 1 || cars.size < 2) {
            val length = lerp(p.carLength.start, p.carLength.endInclusive, rng.unit())
            val gap = minGap + lerp(p.extraGap.start, p.extraGap.endInclusive, rng.unit())
            cars.add(RoadCrossingCar(cursor, length))
            cursor += length + gap
        }
        val period = cursor
        val offset = rng.unit() * period
        val shifted = cars.map { RoadCrossingCar((it.start + offset) % period, it.length) }
        return RoadCrossingLane(false, speed, period, shifted)
    }
}

/**
 * "Waits for a gap" player that only ever hops forward: hops when the next row stays clear for the hop
 * plus a reaction allowance and (like a person) glances one lane further so it doesn't hop into a lane
 * it can't leave. Used to validate puzzles and in tests.
 */
object RoadCrossingBot {
    data class Result(
        val won: Boolean,
        val time: Double,
        /** Row the bot ended on (where it was hit, or stuck when time ran out). */
        val row: Int,
    )

    fun run(
        puzzle: RoadCrossingPuzzle,
        dt: Double,
        reaction: Double = RoadCrossingTuning.BOT_REACTION,
        timeLimit: Double = RoadCrossingTuning.BOT_TIME_LIMIT,
    ): Result {
        val model = RoadCrossingModel(puzzle)
        while (model.outcome == RoadCrossingModel.Outcome.PLAYING && model.time < timeLimit) {
            if (shouldHop(model, reaction)) model.move(RoadCrossingMove.FORWARD)
            model.step(dt)
        }
        return Result(model.outcome == RoadCrossingModel.Outcome.WON, model.time, model.row)
    }

    /** Returns the completion time, or null if the bot was hit or ran out of time. */
    fun solve(
        puzzle: RoadCrossingPuzzle,
        dt: Double,
        reaction: Double = RoadCrossingTuning.BOT_REACTION,
        timeLimit: Double = RoadCrossingTuning.BOT_TIME_LIMIT,
    ): Double? {
        val result = run(puzzle, dt, reaction, timeLimit)
        return if (result.won) result.time else null
    }

    /** How far ahead (s) the bot looks for an opening in the lane after next. */
    const val LOOKAHEAD = 2.5

    fun shouldHop(model: RoadCrossingModel, reaction: Double): Boolean {
        if (model.isMoving || model.row >= model.puzzle.goalRow) return false
        val lanes = model.puzzle.lanes
        val t = model.time
        val x = model.playerX
        val need = RoadCrossingTuning.HOP_TIME + reaction
        val target = model.row + 1
        if (lanes[target].isBlocked(t, need, x)) return false
        // About to be hit where we stand: go now.
        if (lanes[model.row].isBlocked(t, need, x)) return true
        // Target is a safe row (or the goal): always fine.
        if (lanes[target].isSafe || target == model.puzzle.goalRow || lanes[target + 1].isSafe) return true
        // Look one lane further, like a person would: only commit if the lane after next opens up while
        // the target lane is still clear.
        var next = t + RoadCrossingTuning.HOP_TIME + 0.1
        while (next < t + LOOKAHEAD) {
            if (lanes[target].isBlocked(t, next - t, x)) return false
            if (!lanes[target + 1].isBlocked(next, need, x)) return true
            next += 0.05
        }
        return true // the target lane stays clear for a long time
    }
}
