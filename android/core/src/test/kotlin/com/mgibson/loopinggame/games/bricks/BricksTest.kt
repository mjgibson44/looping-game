package com.mgibson.loopinggame.games.bricks

import com.mgibson.loopinggame.core.MiniGameID
import com.mgibson.loopinggame.core.MiniGameRegistry
import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import kotlin.math.abs
import kotlin.math.atan2
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class BricksTest {
    private val tiers = Tier.entries
    private val seedCount = 150L
    private val dt = 1.0 / 120

    private fun puzzle(seed: Long, tier: Tier): BricksPuzzle = BricksGenerator.generate(tier.difficulty, SeededRNG(seed))

    /**
     * Steps while `condition` holds, for at most `seconds` worth of steps (so a finished model, whose
     * clock stops, can't hang a test).
     */
    private fun advance(model: BricksModel, seconds: Double, condition: (BricksModel) -> Boolean) {
        repeat((seconds / dt).toInt()) {
            if (!condition(model)) return
            model.step(dt)
        }
    }

    /** Runs a round, setting the paddle target from the model before every step. */
    private fun run(puzzle: BricksPuzzle, target: (BricksModel) -> Double?): BricksModel {
        val model = BricksModel(puzzle)
        repeat((30 / dt).toInt()) {
            if (model.outcome != BricksModel.Outcome.PLAYING) return model
            target(model)?.let { model.setTarget(it) }
            model.step(dt)
        }
        return model
    }

    /** A hand-built board: no bricks unless given, and a long round. */
    private fun board(bricks: List<BricksRect> = emptyList(), bonus: Int? = null, speed: Double = 8.0, paddle: Double = 2.0) =
        BricksPuzzle(30.0, speed, paddle, bricks, bonus, 0.0)

    private fun speed(ball: BricksBall): Double = hypot(ball.vx, ball.vy)

    // Generator

    @Test fun tierTableMatchesSpec() {
        val rows = Tier.entries.map { BricksGenerator.params(it) }
        assertEquals(listOf(6.5, 7.0, 7.5, 7.5, 8.0, 8.0), rows.map { it.duration })
        assertEquals(listOf(12.0, 13.0, 13.8, 14.6, 15.3, 16.0), rows.map { it.ballSpeed })
        assertEquals(listOf(2.1, 1.9, 1.75, 1.62, 1.52, 1.45), rows.map { it.paddleWidth })
        assertEquals(listOf(4, 4, 5, 5, 6, 6), rows.map { it.rows })
        assertEquals(rows[0], BricksGenerator.params(0.0))
        assertEquals(rows[5], BricksGenerator.params(1.0))
        // Steadily harder: faster ball, narrower paddle, never a shorter round.
        for ((a, b) in rows.zipWithNext()) {
            assertTrue(b.ballSpeed > a.ballSpeed)
            assertTrue(b.paddleWidth < a.paddleWidth)
            assertTrue(b.duration >= a.duration)
            assertTrue(b.rows >= a.rows)
        }
    }

    /**
     * The round is game-paced: it never lasts longer than its survival time, which must stay at least
     * 3 s under the reward at every tier.
     */
    @Test fun roundLengthFitsReward() {
        val reward = MiniGameRegistry.info(MiniGameID.BRICKS).reward
        for (tier in tiers) {
            val duration = BricksGenerator.params(tier).duration
            assertTrue(duration <= reward - 3)
            for (seed in 0L until 50L) {
                val model = run(puzzle(seed, tier)) { it.ball.x }
                assertTrue(model.time <= reward - 3 + dt)
            }
        }
    }

    @Test fun generatorIsDeterministic() {
        assertEquals(puzzle(42, Tier.THREE), puzzle(42, Tier.THREE))
        val launches = (0L until 20L).map { puzzle(it, Tier.THREE).launchAngle }.toSet()
        assertTrue(launches.size > 10)
    }

    @Test fun generatorInvariants() {
        val t = BricksTuning
        for (tier in tiers) {
            val p = BricksGenerator.params(tier)
            for (seed in 0L until seedCount) {
                val board = puzzle(seed, tier)
                assertTrue(board.duration == p.duration && board.ballSpeed == p.ballSpeed && board.paddleWidth == p.paddleWidth)
                assertEquals(p.rows * t.COLUMNS, board.bricks.size)
                for ((index, brick) in board.bricks.withIndex()) {
                    assertTrue(brick.minX >= 0 && brick.maxX <= t.WIDTH && brick.minY > 2 * t.BALL_RADIUS)
                    assertTrue(brick.maxY < t.PADDLE_Y - 4, "bricks leave room above the paddle")
                    for (other in board.bricks.drop(index + 1)) {
                        val apart = other.minX >= brick.maxX || other.maxX <= brick.minX ||
                            other.minY >= brick.maxY || other.maxY <= brick.minY
                        assertTrue(apart)
                    }
                }
                // One bonus brick, in the front row and off the centre line.
                val bonus = assertNotNull(board.bonusIndex)
                assertTrue(bonus >= 0 && bonus < board.bricks.size)
                assertEquals(p.rows - 1, bonus / t.COLUMNS)
                assertTrue(bonus % t.COLUMNS in t.bonusColumns)
                // Launch never flat: within the launch cone, either side.
                assertTrue(abs(board.launchAngle) in t.launchAngle)
            }
        }
    }

    // Physics

    @Test fun ballRidesThePaddleThenLaunches() {
        val model = BricksModel(board())
        model.setTarget(3.0)
        advance(model, BricksTuning.LAUNCH_DELAY - 0.05) { true }
        assertFalse(model.launched)
        assertEquals(model.paddleX, model.ball.x)
        advance(model, 1.0) { !it.launched }
        assertTrue(model.launched)
        assertTrue(model.ball.vy < 0)
        assertTrue(abs(speed(model.ball) - 8) < 1e-9)
    }

    @Test fun ballReflectsOffTheWalls() {
        val r = BricksTuning.BALL_RADIUS
        // Each step moves the ball 0.05 across, so starting 0.02 from a wall it bounces this step.
        val left = BricksModel(board(), BricksBall(r + 0.02, 5.0, -6.0, -2.0))
        left.step(dt)
        assertTrue(left.ball.vx == 6.0 && left.ball.vy == -2.0)
        assertTrue(left.ball.x >= r)

        val right = BricksModel(board(), BricksBall(BricksTuning.WIDTH - r - 0.02, 5.0, 6.0, 2.0))
        right.step(dt)
        assertTrue(right.ball.vx == -6.0 && right.ball.vy == 2.0)
        assertTrue(right.ball.x <= BricksTuning.WIDTH - r)

        val top = BricksModel(board(), BricksBall(5.0, r + 0.02, 2.0, -6.0))
        top.step(dt)
        assertTrue(top.ball.vx == 2.0 && top.ball.vy == 6.0)
        assertTrue(top.ball.y >= r)
    }

    @Test fun ballBreaksABrickAndBouncesBackDown() {
        val brick = BricksRect(4.0, 3.0, 6.0, 3.5)
        val model = BricksModel(board(listOf(brick, BricksRect(1.0, 1.0, 2.0, 1.5))), BricksBall(5.0, 4.0, 1.0, -8.0))
        advance(model, 1.0) { it.alive[0] }
        assertFalse(model.alive[0])
        assertEquals(1, model.bricksLeft)
        assertTrue(model.ball.vy > 0 && model.ball.vx == 1.0)
        assertTrue(model.ball.y > 3.5, "bounced off the brick's underside")
        assertEquals(BricksModel.Outcome.PLAYING, model.outcome)
    }

    @Test fun ballBouncesOffABricksSide() {
        val brick = BricksRect(6.0, 4.0, 7.0, 6.0)
        val model = BricksModel(board(listOf(brick, BricksRect(1.0, 1.0, 2.0, 1.5))), BricksBall(5.0, 5.0, 8.0, -0.5))
        advance(model, 1.0) { it.alive[0] }
        assertFalse(model.alive[0])
        assertTrue(model.ball.vx == -8.0 && model.ball.vy == -0.5)
        assertTrue(model.ball.x < 6)
    }

    @Test fun fastBallNeverTunnelsThroughABrick() {
        // A thin brick and a ball far faster than any tier, stepped at 120 Hz.
        val brick = BricksRect(0.0, 3.0, BricksTuning.WIDTH, 3.1)
        val model = BricksModel(
            board(listOf(brick, BricksRect(0.0, 0.5, 0.3, 0.6)), speed = 40.0),
            BricksBall(5.0, 6.0, 0.0, -40.0),
        )
        advance(model, 1.0) { it.alive[0] }
        assertFalse(model.alive[0])
        assertTrue(model.ball.vy > 0 && model.ball.y > 3.1)
    }

    @Test fun paddleAngleDependsOnWhereTheBallLands() {
        val t = BricksTuning
        fun bounce(offset: Double): BricksBall {
            val model = BricksModel(board(paddle = 2.0), BricksBall(5 + offset, t.PADDLE_Y - 1, 0.0, 8.0), paddleX = 5.0)
            advance(model, 1.0) { it.paddleHits == 0 }
            assertEquals(1, model.paddleHits)
            return model.ball
        }
        val centre = bounce(0.0)
        assertTrue(abs(centre.vx) < 1e-9 && abs(centre.vy + 8) < 1e-9)
        val right = bounce(0.5)
        assertTrue(right.vx > 0 && right.vy < 0)
        assertTrue(abs(atan2(right.vx, -right.vy) - t.MAX_BOUNCE_ANGLE / 2) < 1e-6)
        val left = bounce(-0.5)
        assertTrue(abs(left.vx + right.vx) < 1e-9)
        // The ends are clamped: never flatter than the max angle, and speed is kept.
        val edge = bounce(1.08)
        assertTrue(abs(atan2(edge.vx, -edge.vy) - t.MAX_BOUNCE_ANGLE) < 1e-6)
        assertTrue(abs(speed(edge) - 8) < 1e-9)
    }

    @Test fun missingThePaddleLoses() {
        val model = BricksModel(board(paddle = 2.0), BricksBall(9.0, 8.0, 0.0, 8.0), paddleX = 2.0)
        advance(model, 5.0) { it.outcome == BricksModel.Outcome.PLAYING }
        assertEquals(BricksModel.Outcome.LOST, model.outcome)
        assertTrue(model.missed)
        assertEquals(0, model.paddleHits)
    }

    @Test fun paddleSlidesAtAFiniteSpeed() {
        val model = BricksModel(board(paddle = 2.0))
        model.steer(1.0)
        model.step(0.1)
        assertTrue(abs(model.paddleX - (5 + BricksTuning.PADDLE_MAX_SPEED * 0.1)) < 1e-9)
        model.step(1.0)
        assertEquals(BricksTuning.WIDTH - 1, model.paddleX)
        assertEquals(1.0, model.targetFraction)
    }

    // Rounds

    @Test fun trackingPaddleSurvivesEveryRound() {
        for (tier in tiers) {
            for (seed in 0L until seedCount) {
                val board = puzzle(seed, tier)
                val centred = run(board) { it.ball.x }
                assertEquals(BricksModel.Outcome.WON, centred.outcome, "tier $tier seed $seed")
                assertTrue(centred.time >= board.duration - 1e-9 || centred.bricksLeft == 0)
                // Aiming off-centre (to angle the ball back across) survives too.
                val aiming = run(board) { it.ball.x - 0.3 * board.paddleWidth * (if (it.ball.vx > 0) 1 else -1) }
                assertEquals(BricksModel.Outcome.WON, aiming.outcome, "aiming, tier $tier seed $seed")
            }
        }
    }

    @Test fun paddleParkedInACornerLoses() {
        for (tier in tiers) {
            var losses = 0
            for (seed in 0L until seedCount) {
                val model = run(puzzle(seed, tier)) { if (it.launched) 0.0 else null }
                if (model.outcome == BricksModel.Outcome.LOST) losses += 1
            }
            assertTrue(losses >= 0.8 * seedCount, "tier $tier: parked paddle loses $losses/$seedCount")
        }
    }

    /** Aiming at the bonus brick gets it most rounds; just keeping the ball alive gets it less often. */
    @Test fun bonusBrickIsReachable() {
        val t = BricksTuning
        for (tier in tiers) {
            var aimed = 0
            var passive = 0
            for (seed in 0L until seedCount) {
                val board = puzzle(seed, tier)
                val target = board.bricks[board.bonusIndex!!]
                val aiming = run(board) { model ->
                    if (model.ball.vy <= 0 || model.bonusEarned) return@run model.ball.x
                    // Land the ball on the part of the paddle that sends it at the bonus brick.
                    val angle = atan2(target.midX - model.ball.x, t.PADDLE_Y - target.maxY)
                    val offset = min(max(angle / t.MAX_BOUNCE_ANGLE, -0.9), 0.9)
                    model.ball.x - offset * board.paddleWidth / 2
                }
                if (aiming.bonusEarned) aimed += 1
                if (run(board) { it.ball.x }.bonusEarned) passive += 1
            }
            assertTrue(aimed >= 0.6 * seedCount, "tier $tier: bonus aimed $aimed/$seedCount")
            assertTrue(passive < aimed, "tier $tier: passive $passive, aimed $aimed")
        }
    }

    @Test fun bonusBrickPaysOnce() {
        val bonus = BricksRect(4.5, 2.0, 5.5, 2.5)
        val plain = BricksRect(0.3, 2.0, 1.3, 2.5)
        val model = BricksModel(board(listOf(plain, bonus), bonus = 1))
        var awards = 0
        var wasEarned = false
        repeat((6 / dt).toInt()) {
            if (model.outcome != BricksModel.Outcome.PLAYING) return@repeat
            model.setTarget(model.ball.x)
            model.step(dt)
            if (model.bonusEarned && !wasEarned) awards += 1
            wasEarned = model.bonusEarned
        }
        assertEquals(1, awards)
        assertFalse(model.alive[1])
        assertTrue(model.alive[0], "the plain brick is off the straight-up line")
    }

    @Test fun plainBrickNoBonus() {
        val brick = BricksRect(4.5, 2.0, 5.5, 2.5)
        val model = BricksModel(board(listOf(brick, BricksRect(0.3, 1.0, 1.0, 1.4)), bonus = null))
        advance(model, 3.0) { it.alive[0] }
        assertFalse(model.alive[0])
        assertFalse(model.bonusEarned)
    }

    @Test fun clearingEveryBrickWinsEarly() {
        val model = BricksModel(board(listOf(BricksRect(4.5, 2.0, 5.5, 2.5))))
        advance(model, 30.0) { it.outcome == BricksModel.Outcome.PLAYING }
        assertEquals(BricksModel.Outcome.WON, model.outcome)
        assertEquals(0, model.bricksLeft)
        assertTrue(model.time < 3)
    }

    // Rules without bonuses

    @Test fun noBonusBrickWithoutBonuses() {
        for (tier in tiers) {
            for (seed in 0L until seedCount) {
                val plain = BricksGenerator.generate(tier.difficulty, SeededRNG(seed), bonuses = false)
                val normal = puzzle(seed, tier)
                assertNull(plain.bonusIndex)
                // Otherwise the same board: the bonus brick is just a plain brick.
                assertTrue(plain.bricks == normal.bricks && plain.launchAngle == normal.launchAngle)
            }
        }
    }

    // Points duel

    @Test fun qualityIsTheShareOfBricksBroken() {
        // One brick on the straight-up line, one off it.
        val centre = BricksRect(4.5, 2.0, 5.5, 2.5)
        val corner = BricksRect(0.3, 2.0, 1.3, 2.5)
        val model = BricksModel(board(listOf(corner, centre)))
        assertEquals(0.0, model.quality)
        repeat((4 / dt).toInt()) {
            model.setTarget(model.ball.x)
            model.step(dt)
        }
        assertTrue(model.outcome == BricksModel.Outcome.PLAYING && model.brokenCount == 1)
        assertEquals(0.5, model.quality)
        // Then the paddle leaves the ball: a loss scores the same share.
        model.setTarget(0.0)
        advance(model, 10.0) { it.outcome == BricksModel.Outcome.PLAYING }
        assertEquals(BricksModel.Outcome.LOST, model.outcome)
        assertEquals(0.5, model.quality)
    }

    @Test fun clearingTheBoardIsPerfect() {
        val model = BricksModel(board(listOf(BricksRect(4.5, 2.0, 5.5, 2.5))))
        advance(model, 30.0) { it.outcome == BricksModel.Outcome.PLAYING }
        assertEquals(BricksModel.Outcome.WON, model.outcome)
        assertEquals(1.0, model.quality)
    }

    @Test fun trackingPaddleQualityMatchesBricksBroken() {
        for (tier in tiers) {
            for (seed in 0L until 30L) {
                val board = puzzle(seed, tier)
                val model = run(board) { it.ball.x }
                assertEquals(BricksModel.Outcome.WON, model.outcome)
                assertEquals(model.brokenCount.toDouble() / board.bricks.size, model.quality)
                assertTrue(model.quality in 0.0..1.0)
            }
        }
    }
}
