package com.mgibson.loopinggame.games.ski

import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min

/**
 * Slalom simulation. The skier moves downhill at the puzzle's speed and slides sideways toward the
 * slider's target at up to `SkiTuning.MAX_LATERAL_SPEED`. Deterministic for a given sequence of
 * `step(dt)` and target changes.
 */
class SkiModel(val puzzle: SkiPuzzle) {
    enum class Outcome { PLAYING, WON, LOST }

    var time = 0.0
        private set
    /** The skier's course y. */
    var distance = 0.0
        private set
    /** The skier's x. */
    var x = SkiTuning.WIDTH / 2
        private set
    /** Where the slider points; the skier slides toward it. */
    var targetX = SkiTuning.WIDTH / 2
        private set
    /** Sideways speed of the last step (units/s, positive is right). */
    var lateralVelocity = 0.0
        private set
    /** Smoothed `lateralVelocity`, for drawing the skis' angle and the spray. */
    var lean = 0.0
        private set
    /** Gates passed so far. */
    var passedGates = 0
        private set
    /** Index into `puzzle.gates` of the next gate. Equals `passedGates`. */
    var nextGate = 0
        private set
    /** Index into `puzzle.gates` of the gate missed. */
    var missedGate: Int? = null
        private set
    var hitObstacle: Int? = null
        private set
    var outcome = Outcome.PLAYING
        private set
    /** Indices of the diamonds picked up so far, in pick-up order. A picked-up diamond is gone. */
    var collectedDiamonds: List<Int> = emptyList()
        private set
    /** Points duel: how well each gate was taken (`SkiGate.accuracy`), in course order. */
    var gateAccuracies: List<Double> = emptyList()
        private set
    /** Recent positions for the ski tracks, oldest first. Only the stretch still on screen is kept. */
    var trail: List<SkiPoint> = listOf(SkiPoint(SkiTuning.WIDTH / 2, 0.0))
        private set

    fun copy(): SkiModel = SkiModel(puzzle).also {
        it.time = time
        it.distance = distance
        it.x = x
        it.targetX = targetX
        it.lateralVelocity = lateralVelocity
        it.lean = lean
        it.passedGates = passedGates
        it.nextGate = nextGate
        it.missedGate = missedGate
        it.hitObstacle = hitObstacle
        it.outcome = outcome
        it.collectedDiamonds = collectedDiamonds
        it.gateAccuracies = gateAccuracies
        it.trail = trail
    }

    val progress: Double get() = min(1.0, max(0.0, distance / puzzle.finishY))

    /**
     * Points duel quality (`MiniGameContext.score`): on a win the average gate accuracy; otherwise the
     * share of gates passed.
     */
    val quality: Double
        get() {
            if (outcome != Outcome.WON) return passedGates.toDouble() / max(1, puzzle.gates.size)
            if (gateAccuracies.isEmpty()) return 1.0
            return gateAccuracies.sum() / gateAccuracies.size
        }

    /** The target as a 0...1 slider position. */
    val targetFraction: Double get() = (targetX - SkiTuning.MIN_X) / (SkiTuning.MAX_X - SkiTuning.MIN_X)

    /** Slider input: 0 is the far left of the steerable range, 1 the far right. */
    fun steer(fraction: Double) {
        setTarget(SkiTuning.MIN_X + (SkiTuning.MAX_X - SkiTuning.MIN_X) * fraction)
    }

    fun setTarget(value: Double) {
        if (outcome != Outcome.PLAYING) return
        targetX = min(max(value, SkiTuning.MIN_X), SkiTuning.MAX_X)
    }

    fun step(dt: Double) {
        if (outcome != Outcome.PLAYING || dt <= 0) return
        time += dt
        val oldDistance = distance
        val oldX = x
        distance += puzzle.speed * dt
        val maxMove = SkiTuning.MAX_LATERAL_SPEED * dt
        val move = min(max(targetX - x, -maxMove), maxMove)
        x += move
        lateralVelocity = move / dt
        lean += (lateralVelocity - lean) * min(1.0, dt / SkiTuning.LEAN_SMOOTHING)

        // Gates crossed during this step, judged where the skier crossed the gate line.
        while (nextGate < puzzle.gates.size && puzzle.gates[nextGate].y <= distance) {
            val gate = puzzle.gates[nextGate]
            val fraction = (gate.y - oldDistance) / (distance - oldDistance)
            val crossingX = oldX + (x - oldX) * fraction
            if (!gate.admits(crossingX)) {
                missedGate = nextGate
                outcome = Outcome.LOST
                return
            }
            gateAccuracies = gateAccuracies + gate.accuracy(crossingX)
            nextGate += 1
            passedGates += 1
        }

        val hit = puzzle.obstacles.indexOfFirst { hypot(it.x - x, it.y - distance) < it.radius + SkiTuning.SKIER_HIT_RADIUS }
        if (hit >= 0) {
            hitObstacle = hit
            outcome = Outcome.LOST
            return
        }
        for ((index, diamond) in puzzle.diamonds.withIndex()) {
            if (index !in collectedDiamonds &&
                hypot(diamond.x - x, diamond.y - distance) < SkiTuning.DIAMOND_RADIUS + SkiTuning.SKIER_HIT_RADIUS
            ) collectedDiamonds = collectedDiamonds + index
        }

        recordTrail()

        if (distance >= puzzle.finishY) outcome = Outcome.WON
    }

    private fun recordTrail() {
        val last = trail.lastOrNull()
        if (last != null && distance - last.y >= SkiTuning.TRAIL_SPACING) trail = trail + SkiPoint(x, distance)
        val cutoff = distance - SkiTuning.SKIER_FROM_BOTTOM - 0.5
        val first = trail.firstOrNull()
        if (first != null && first.y < cutoff) trail = trail.filter { it.y >= cutoff }
    }
}
