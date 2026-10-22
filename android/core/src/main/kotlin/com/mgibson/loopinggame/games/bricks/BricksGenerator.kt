package com.mgibson.loopinggame.games.bricks

import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import com.mgibson.loopinggame.core.lerp
import kotlin.math.PI

/**
 * World units: the board is `WIDTH × HEIGHT`, with y growing downward from the top wall (y = 0). The
 * paddle's top edge sits at [PADDLE_Y]; a ball that drops past the bottom (y = [HEIGHT]) is lost.
 */
object BricksTuning {
    const val WIDTH = 10.0
    const val HEIGHT = 11.5

    const val BALL_RADIUS = 0.2
    /**
     * The ball never travels further than this in one collision sub-step (well under its radius, so it
     * can't tunnel through a brick or the paddle).
     */
    const val MAX_SUBSTEP = 0.08

    /** Top edge of the paddle. */
    const val PADDLE_Y = 10.5
    const val PADDLE_HEIGHT = 0.32
    /** The paddle slides toward the slider's target no faster than this (units/s). */
    const val PADDLE_MAX_SPEED = 24.0
    /** A ball whose centre is this far past the paddle's end (in ball radii) still counts as a hit. */
    const val PADDLE_EDGE_GRACE = 0.6
    /** Ball angle from vertical when it leaves the paddle's very end. The centre sends it straight up. */
    const val MAX_BOUNCE_ANGLE = 60.0 * PI / 180

    /** The ball rides the paddle this long before it launches. */
    const val LAUNCH_DELAY = 0.4
    /** Launch angle from vertical (either side). */
    val launchAngle = (10.0 * PI / 180)..(28.0 * PI / 180)

    const val COLUMNS = 8
    const val SIDE_MARGIN = 0.3
    /** Top edge of the first brick row (leaves a lane above the bricks for the ball). */
    const val BRICK_TOP = 1.1
    const val BRICK_HEIGHT = 0.55
    const val BRICK_GAP = 0.12

    const val BONUS_SECONDS = 3
    /** Columns the bonus brick can sit in: every column but the middle two. */
    val bonusColumns = listOf(0, 1, 2, 5, 6, 7)

    val brickWidth: Double get() = (WIDTH - 2 * SIDE_MARGIN - (COLUMNS - 1) * BRICK_GAP) / COLUMNS
}

/** Axis-aligned rectangle in board units (y down). */
data class BricksRect(val minX: Double, val minY: Double, val maxX: Double, val maxY: Double) {
    val midX: Double get() = (minX + maxX) / 2
    val midY: Double get() = (minY + maxY) / 2
    val width: Double get() = maxX - minX
    val height: Double get() = maxY - minY
}

data class BricksPuzzle(
    /** Seconds the ball must stay alive (counted from the start, including the launch delay). */
    val duration: Double,
    val ballSpeed: Double,
    val paddleWidth: Double,
    val bricks: List<BricksRect>,
    /** Index into `bricks` of the special brick worth `BricksTuning.BONUS_SECONDS`. */
    val bonusIndex: Int?,
    /** Launch direction: angle from straight up, positive to the right. */
    val launchAngle: Double,
)

object BricksGenerator {
    data class Params(val duration: Double, val ballSpeed: Double, val paddleWidth: Double, val rows: Int)

    /**
     * Per-tier tuning. Edit these to tune the game.
     *
     * | Tier | Survive | Ball speed | Paddle | Rows |
     * |------|---------|------------|--------|------|
     * |  1   |  6.5 s  |   12.0     |  2.1   |  4   |
     * |  2   |  7.0 s  |   13.0     |  1.9   |  4   |
     * |  3   |  7.5 s  |   13.8     |  1.75  |  5   |
     * |  4   |  7.5 s  |   14.6     |  1.62  |  5   |
     * |  5   |  8.0 s  |   15.3     |  1.52  |  6   |
     * |  6   |  8.0 s  |   16.0     |  1.45  |  6   |
     *
     * The board is 10 units wide, so the paddle goes from 21% to 14.5% of it. A round never lasts longer
     * than `duration`, which must stay at most the reward minus 3 s.
     */
    fun params(tier: Tier): Params = tier.pick(
        Params(6.5, 12.0, 2.1, 4),
        Params(7.0, 13.0, 1.9, 4),
        Params(7.5, 13.8, 1.75, 5),
        Params(7.5, 14.6, 1.62, 5),
        Params(8.0, 15.3, 1.52, 6),
        Params(8.0, 16.0, 1.45, 6),
    )

    fun params(difficulty: Double): Params = params(Tier.of(difficulty))

    /** The rectangle of the brick at a grid position. */
    fun brickRect(row: Int, column: Int): BricksRect {
        val t = BricksTuning
        val x = t.SIDE_MARGIN + column * (t.brickWidth + t.BRICK_GAP)
        val y = t.BRICK_TOP + row * (t.BRICK_HEIGHT + t.BRICK_GAP)
        return BricksRect(x, y, x + t.brickWidth, y + t.BRICK_HEIGHT)
    }

    /** With `bonuses` off (no time bank to pay into) the bonus brick is a plain brick; the layout is the same. */
    fun generate(difficulty: Double, rng: SeededRNG, bonuses: Boolean = true): BricksPuzzle {
        val p = params(difficulty)
        val t = BricksTuning
        val bricks = mutableListOf<BricksRect>()
        for (row in 0 until p.rows) {
            for (column in 0 until t.COLUMNS) bricks.add(brickRect(row, column))
        }
        // The bonus brick sits in the front row, so the ball can always reach it, but off to one side of
        // the centre the ball launches up: getting it means angling the ball off the paddle's end.
        val bonusRow = p.rows - 1
        val sideColumns = t.bonusColumns
        val bonusColumn = sideColumns[(rng.unit() * sideColumns.size).toInt()]
        val angle = lerp(t.launchAngle.start, t.launchAngle.endInclusive, rng.unit())
        val side = if (rng.chance(0.5)) 1.0 else -1.0
        return BricksPuzzle(
            duration = p.duration,
            ballSpeed = p.ballSpeed,
            paddleWidth = p.paddleWidth,
            bricks = bricks,
            bonusIndex = if (bonuses) bonusRow * t.COLUMNS + bonusColumn else null,
            launchAngle = angle * side,
        )
    }
}
