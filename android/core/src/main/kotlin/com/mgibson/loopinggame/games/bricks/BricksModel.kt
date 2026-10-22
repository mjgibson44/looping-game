package com.mgibson.loopinggame.games.bricks

import com.mgibson.loopinggame.core.lerp
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin

data class BricksBall(val x: Double, val y: Double, val vx: Double, val vy: Double)

/**
 * Breakout simulation. The paddle slides toward the slider's target at up to
 * `BricksTuning.PADDLE_MAX_SPEED`; the ball moves at the puzzle's constant speed and is moved in short
 * sub-steps so it never tunnels. Deterministic for a given sequence of `step(dt)` and targets.
 */
class BricksModel(val puzzle: BricksPuzzle) {
    enum class Outcome { PLAYING, WON, LOST }

    /** Starts with the ball already in flight (for tests). */
    constructor(puzzle: BricksPuzzle, ball: BricksBall, paddleX: Double = BricksTuning.WIDTH / 2) : this(puzzle) {
        bx = ball.x
        by = ball.y
        bvx = ball.vx
        bvy = ball.vy
        this.paddleX = paddleX
        targetX = paddleX
        launched = true
    }

    var time: Double = 0.0
        private set
    /** Paddle centre x. */
    var paddleX: Double = BricksTuning.WIDTH / 2
        private set
    var targetX: Double = BricksTuning.WIDTH / 2
        private set
    private var bx = BricksTuning.WIDTH / 2
    private var by = BricksTuning.PADDLE_Y - BricksTuning.BALL_RADIUS
    private var bvx = 0.0
    private var bvy = 0.0
    val ball: BricksBall get() = BricksBall(bx, by, bvx, bvy)
    /** False while the ball is still riding the paddle before launch. */
    var launched = false
        private set
    var alive: List<Boolean> = List(puzzle.bricks.size) { true }
        private set
    var bricksLeft: Int = puzzle.bricks.size
        private set
    /** Set once the bonus brick is broken (the view awards it). */
    var bonusEarned = false
        private set
    /** Bricks broken so far (the view plays a sound on each). */
    var brokenCount = 0
        private set
    var paddleHits = 0
        private set
    /** The ball crossed the paddle's line beside the paddle. It falls out and the round is lost. */
    var missed = false
        private set
    var outcome: Outcome = Outcome.PLAYING
        private set

    /** Points duel quality, won or lost: the share of the bricks broken (clearing them all is 1). */
    val quality: Double
        get() = if (puzzle.bricks.isEmpty()) 1.0 else (puzzle.bricks.size - bricksLeft).toDouble() / puzzle.bricks.size

    val remaining: Double get() = max(0.0, puzzle.duration - time)
    val progress: Double get() = min(1.0, max(0.0, time / puzzle.duration))

    private val paddleMin: Double get() = puzzle.paddleWidth / 2
    private val paddleMax: Double get() = BricksTuning.WIDTH - puzzle.paddleWidth / 2

    /** The target as a 0...1 slider position. */
    val targetFraction: Double get() = (targetX - paddleMin) / (paddleMax - paddleMin)

    /** Slider input: 0 puts the paddle against the left wall, 1 against the right. */
    fun steer(fraction: Double) {
        setTarget(lerp(paddleMin, paddleMax, fraction))
    }

    fun setTarget(x: Double) {
        if (outcome != Outcome.PLAYING) return
        targetX = min(max(x, paddleMin), paddleMax)
    }

    fun step(dt: Double) {
        if (outcome != Outcome.PLAYING || dt <= 0) return
        val t = BricksTuning
        time += dt
        val maxMove = t.PADDLE_MAX_SPEED * dt
        paddleX += min(max(targetX - paddleX, -maxMove), maxMove)

        if (!launched) {
            bx = paddleX
            by = t.PADDLE_Y - t.BALL_RADIUS
            if (time >= t.LAUNCH_DELAY) {
                launched = true
                bvx = puzzle.ballSpeed * sin(puzzle.launchAngle)
                bvy = -puzzle.ballSpeed * cos(puzzle.launchAngle)
            }
        } else {
            moveBall(dt)
            if (outcome != Outcome.PLAYING) return
        }

        if (time >= puzzle.duration && !missed) outcome = Outcome.WON
    }

    private fun moveBall(dt: Double) {
        val t = BricksTuning
        val r = t.BALL_RADIUS
        val substeps = max(1, ceil(puzzle.ballSpeed * dt / t.MAX_SUBSTEP).toInt())
        val h = dt / substeps
        repeat(substeps) {
            val oldX = bx
            val oldY = by
            bx += bvx * h
            by += bvy * h

            // Side and top walls: mirror the overshoot back in.
            if (bx < r) {
                bx = 2 * r - bx
                bvx = abs(bvx)
            } else if (bx > t.WIDTH - r) {
                bx = 2 * (t.WIDTH - r) - bx
                bvx = -abs(bvx)
            }
            if (by < r) {
                by = 2 * r - by
                bvy = abs(bvy)
            }

            if (hitBrick() && bricksLeft == 0) {
                outcome = Outcome.WON
                return
            }

            // Paddle: judged where the ball's bottom crosses the paddle's top edge.
            val oldBottom = oldY + r
            val bottom = by + r
            if (!missed && bvy > 0 && oldBottom <= t.PADDLE_Y && bottom >= t.PADDLE_Y) {
                val f = (t.PADDLE_Y - oldBottom) / (bottom - oldBottom)
                val crossX = oldX + (bx - oldX) * f
                val reach = puzzle.paddleWidth / 2 + r * t.PADDLE_EDGE_GRACE
                if (abs(crossX - paddleX) <= reach) {
                    // Classic Breakout: where it lands on the paddle sets the angle.
                    val offset = min(max((crossX - paddleX) / (puzzle.paddleWidth / 2), -1.0), 1.0)
                    val angle = offset * t.MAX_BOUNCE_ANGLE
                    bvx = puzzle.ballSpeed * sin(angle)
                    bvy = -puzzle.ballSpeed * cos(angle)
                    bx = crossX
                    by = t.PADDLE_Y - r
                    paddleHits += 1
                } else {
                    missed = true
                }
            }

            if (by - r > t.HEIGHT) {
                outcome = Outcome.LOST
                return
            }
        }
    }

    /**
     * Breaks the brick the ball is pressing deepest into (if it's moving into it) and bounces off it.
     * Returns whether a brick broke.
     */
    private fun hitBrick(): Boolean {
        val r = BricksTuning.BALL_RADIUS
        var bestIndex = -1
        var bestDepth = 0.0
        var bestNx = 0.0
        var bestNy = 0.0
        for ((index, brick) in puzzle.bricks.withIndex()) {
            if (!alive[index]) continue
            val cx = min(max(bx, brick.minX), brick.maxX)
            val cy = min(max(by, brick.minY), brick.maxY)
            val dx = bx - cx
            val dy = by - cy
            val d2 = dx * dx + dy * dy
            if (d2 >= r * r) continue
            // Outward normal of the face the ball is touching.
            var nx = 0.0
            var ny = 0.0
            if (d2 == 0.0) {
                // Centre inside the brick (can't happen with short sub-steps): bounce back the way it came.
                if (abs(bvx) > abs(bvy)) {
                    nx = if (bvx > 0) -1.0 else 1.0
                } else {
                    ny = if (bvy > 0) -1.0 else 1.0
                }
            } else if (abs(dx) > abs(dy)) {
                nx = if (dx > 0) 1.0 else -1.0
            } else if (abs(dy) > abs(dx)) {
                ny = if (dy > 0) 1.0 else -1.0
            } else {
                nx = if (dx > 0) 1.0 else -1.0
                ny = if (dy > 0) 1.0 else -1.0
            }
            // Only a ball moving into the face hits it, so it can't bounce twice off one contact.
            if (bvx * nx + bvy * ny >= 0) continue
            if (bestIndex < 0 || d2 < bestDepth) {
                bestIndex = index
                bestDepth = d2
                bestNx = nx
                bestNy = ny
            }
        }
        if (bestIndex < 0) return false
        if (bestNx != 0.0) bvx = abs(bvx) * bestNx
        if (bestNy != 0.0) bvy = abs(bvy) * bestNy
        alive = alive.toMutableList().also { it[bestIndex] = false }
        bricksLeft -= 1
        brokenCount += 1
        if (bestIndex == puzzle.bonusIndex) bonusEarned = true
        return true
    }
}
