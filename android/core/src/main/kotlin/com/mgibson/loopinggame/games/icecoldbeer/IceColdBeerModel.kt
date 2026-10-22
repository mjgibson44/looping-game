package com.mgibson.loopinggame.games.icecoldbeer

import com.mgibson.loopinggame.core.MiniGameRules
import com.mgibson.loopinggame.core.Tier
import com.mgibson.loopinggame.core.Vec2
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

/**
 * Deterministic simulation for Ice Cold Beer. The two sticks are **rate** controls: deflection sets how
 * fast that end of the bar moves. The ball is constrained to the bar and rolls toward the low end with
 * a = 5/7 · g · sinθ, minus a little rolling resistance.
 *
 * Hardcore adds fire that rises from the bottom of the board and burns the ball if it catches it.
 */
class IceColdBeerModel(
    val puzzle: IceColdBeerPuzzle,
    /** Whether fire rises from the bottom (hardcore). */
    val hasFire: Boolean,
    /** The round's tier, which sets the fire's pace. */
    val tier: Tier,
) {
    enum class Outcome { PLAYING, WON, LOST }

    sealed class Loss {
        data class Hole(val index: Int) : Loss()
        data object OffLeft : Loss()
        data object OffRight : Loss()
        data object Burned : Loss()
    }

    /** The board `puzzle`, with hardcore's fire if `rules` ask for it. */
    constructor(puzzle: IceColdBeerPuzzle, rules: MiniGameRules = MiniGameRules.standard, tier: Tier = Tier.ONE) :
        this(puzzle, rules.hardcore, tier)

    /** Heights of the bar's left and right ends. */
    var leftY = IceColdBeerPuzzle.BAR_MIN
        private set
    var rightY = IceColdBeerPuzzle.BAR_MIN
        private set
    /** Ball centre x and horizontal velocity. Its height follows the bar. */
    var ballX: Double = puzzle.startX
        private set
    var ballVX: Double = 0.0
        private set
    /** Play time so far. */
    var time: Double = 0.0
        private set
    var outcome: Outcome = Outcome.PLAYING
        private set
    var loss: Loss? = null
        private set
    /** The hole the ball fell into, if it did. */
    var sunkHole: Vec2? = null
        private set
    /** Whether the ball has dropped into the bonus hole (worth `BONUS_SECONDS`, once). */
    var bonusCollected = false
        private set
    /** Height of the fire's flame tips. The ball burns once its bottom is at or below it. */
    var fireY = IceColdBeerGenerator.FIRE_START
        private set

    fun copy(): IceColdBeerModel = IceColdBeerModel(puzzle, hasFire, tier).also {
        it.leftY = leftY
        it.rightY = rightY
        it.ballX = ballX
        it.ballVX = ballVX
        it.time = time
        it.outcome = outcome
        it.loss = loss
        it.sunkHole = sunkHole
        it.bonusCollected = bonusCollected
        it.fireY = fireY
    }

    val ballY: Double get() = barHeight(ballX)
    val ball: Vec2 get() = Vec2(ballX, ballY)
    /** Bar angle in radians; positive when the right end is higher. */
    val tilt: Double get() = atan2(rightY - leftY, IceColdBeerPuzzle.WIDTH)

    fun barHeight(x: Double): Double = leftY + (rightY - leftY) * x / IceColdBeerPuzzle.WIDTH

    /** Advance by `dt` with the sticks at `left` / `right` (each −1...1, up is positive). */
    fun step(dt: Double, left: Double, right: Double) {
        if (outcome != Outcome.PLAYING) return
        time += dt

        // Move each end at its own rate, keeping both on the rails and the tilt within limits.
        val speed = IceColdBeerPuzzle.END_SPEED
        val tiltLimit = IceColdBeerPuzzle.MAX_TILT
        val lo = IceColdBeerPuzzle.BAR_MIN
        val hi = IceColdBeerPuzzle.BAR_MAX
        val newLeft = leftY + response(left) * speed * dt
        leftY = min(max(newLeft, max(lo, rightY - tiltLimit)), min(hi, rightY + tiltLimit))
        val newRight = rightY + response(right) * speed * dt
        rightY = min(max(newRight, max(lo, leftY - tiltLimit)), min(hi, leftY + tiltLimit))

        // Roll along the bar (semi-implicit Euler on the horizontal component).
        val theta = tilt
        val along = -puzzle.gravity * IceColdBeerPuzzle.ROLLING_FACTOR * sin(theta)
        val ax = along * cos(theta) - IceColdBeerPuzzle.FRICTION * ballVX
        ballVX += ax * dt
        ballX += ballVX * dt

        // The fire rises at a steady rate once its delay is up.
        if (hasFire && time > IceColdBeerGenerator.FIRE_DELAY) {
            val rising = min(dt, time - IceColdBeerGenerator.FIRE_DELAY)
            val rate = IceColdBeerGenerator.fireRate(tier)
            fireY = min(fireY + rate * rising, IceColdBeerPuzzle.HEIGHT + 0.1)
        }

        resolve()
    }

    private fun resolve() {
        if (ballX < 0) {
            outcome = Outcome.LOST
            loss = Loss.OffLeft
            return
        }
        if (ballX > IceColdBeerPuzzle.WIDTH) {
            outcome = Outcome.LOST
            loss = Loss.OffRight
            return
        }
        val ball = this.ball
        val capture = IceColdBeerPuzzle.CAPTURE_RADIUS
        if (ball.distance(puzzle.target) < capture) {
            outcome = Outcome.WON
            return
        }
        val holes = puzzle.holes
        val index = holes.indexOfFirst { ball.distance(it) < capture }
        if (index >= 0) {
            outcome = Outcome.LOST
            loss = Loss.Hole(index)
            sunkHole = holes[index]
            return
        }
        // The bonus hole pays out once and closes; the ball stays on the bar and play goes on.
        val bonus = puzzle.bonus
        if (!bonusCollected && bonus != null && ball.distance(bonus) < capture) {
            bonusCollected = true
        }
        if (hasFire && fireY >= ballY - IceColdBeerPuzzle.BALL_RADIUS) {
            outcome = Outcome.LOST
            loss = Loss.Burned
        }
    }

    companion object {
        /** Stick deflection to end speed fraction. Squared (sign-preserving) for fine control near centre. */
        fun response(stick: Double): Double {
            val s = min(max(stick, -1.0), 1.0)
            return s * abs(s)
        }
    }
}
