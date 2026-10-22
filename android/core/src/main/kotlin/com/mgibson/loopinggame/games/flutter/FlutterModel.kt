package com.mgibson.loopinggame.games.flutter

import kotlin.math.abs
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min

/**
 * Side-scrolling flapper. Gravity pulls the bird down; each flap sets its upward speed. Deterministic
 * for a given sequence of `step(dt)` and flaps.
 */
class FlutterModel(val puzzle: FlutterPuzzle) {
    enum class Outcome { PLAYING, WON, LOST }

    var time: Double = 0.0
        private set
    /** Height of the bird's centre above the floor. */
    var y: Double = FlutterTuning.START_Y
        private set
    /** Upward speed (negative when falling). The round opens with one free flap, or a hover. */
    var vy: Double = if (puzzle.hover > 0) 0.0 else FlutterTuning.FLAP_VELOCITY
        private set
    var flapCount = 0
        private set
    /** Gates cleared so far (also the index of the next gate). */
    var passedGates = 0
        private set
    var hitGate: Int? = null
        private set
    /** The bird hit the floor or the ceiling. */
    var hitBounds = false
        private set
    var bonusEarned = false
        private set
    var outcome: Outcome = Outcome.PLAYING
        private set
    /**
     * Points duel: how close to its gap's centre the bird crossed each gate's centre line so far
     * ([accuracy]), one entry per gate crossed, in order.
     */
    var gateAccuracies: List<Double> = emptyList()
        private set

    /** The bird is still holding its starting height: no flap yet and the hover hasn't run out. */
    val isHovering: Boolean get() = flapCount == 0 && time < puzzle.hover

    val scroll: Double get() = puzzle.speed * time
    /** The bird's world x. */
    val birdWorldX: Double get() = FlutterTuning.BIRD_X + scroll

    fun flap() {
        if (outcome != Outcome.PLAYING) return
        vy = FlutterTuning.FLAP_VELOCITY
        flapCount += 1
    }

    fun step(dt: Double) {
        if (outcome != Outcome.PLAYING || dt <= 0) return
        val tune = FlutterTuning
        val hovering = isHovering
        time += dt
        if (!hovering) {
            vy = max(vy - tune.GRAVITY * dt, -tune.MAX_FALL_SPEED)
            y += vy * dt
        }

        val r = tune.HIT_RADIUS
        if (y - r <= 0 || y + r >= tune.VIEW_HEIGHT) {
            hitBounds = true
            outcome = Outcome.LOST
            return
        }

        val bx = birdWorldX
        for (index in passedGates until puzzle.gates.size) {
            val gate = puzzle.gates[index]
            if (gate.minX > bx + r) break
            if (hitsPipes(gate)) {
                hitGate = index
                outcome = Outcome.LOST
                return
            }
        }

        while (gateAccuracies.size < puzzle.gates.size && puzzle.gates[gateAccuracies.size].x <= bx) {
            val gate = puzzle.gates[gateAccuracies.size]
            gateAccuracies = gateAccuracies + accuracy(y - gate.gapCenter(time), gate.gapHeight)
        }

        val bonus = puzzle.bonusPosition(time)
        if (!bonusEarned && bonus != null && hypot(bonus.x - bx, bonus.y - y) < r + tune.BONUS_RADIUS) {
            bonusEarned = true
        }

        while (passedGates < puzzle.gates.size && puzzle.gates[passedGates].maxX < bx - r) {
            passedGates += 1
        }
        if (passedGates == puzzle.gates.size) {
            outcome = Outcome.WON
        }
    }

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

    /** Whether the bird's circle overlaps the gate's lower or upper pipe. */
    private fun hitsPipes(gate: FlutterGate): Boolean {
        val r = FlutterTuning.HIT_RADIUS
        val bx = birdWorldX
        val cx = min(max(bx, gate.minX), gate.maxX)
        val dx = bx - cx
        val bottom = gate.gapBottom(time)
        val top = gate.gapTop(time)
        // Nearest point on the bottom pipe (y ≤ bottom) and on the top pipe (y ≥ top).
        val below = if (y < bottom) 0.0 else y - bottom
        val above = if (y > top) 0.0 else top - y
        return dx * dx + below * below < r * r || dx * dx + above * above < r * r
    }

    companion object {
        /**
         * How well a gate was flown, from the bird's height above (or below) the gap's centre as it
         * crossed the gate's centre line: 1 dead centre, 0 at the furthest it could be without touching a
         * pipe (half the gap less the bird's radius).
         */
        fun accuracy(offset: Double, gapHeight: Double): Double {
            val limit = gapHeight / 2 - FlutterTuning.HIT_RADIUS
            if (limit <= 0) return 1.0
            return min(1.0, max(0.0, 1 - abs(offset) / limit))
        }
    }
}
