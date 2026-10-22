package com.mgibson.loopinggame.games.jumper

import kotlin.math.max
import kotlin.math.min

/** Side-scrolling jumper simulation. Deterministic for a given sequence of [step] calls and inputs. */
class JumperModel(val puzzle: JumperPuzzle) {
    enum class Outcome { PLAYING, WON, LOST }

    /** The player's path through the air from take-off (or from stepping off an edge). */
    data class Flight(
        val start: Double,
        val height: Double,
        /** Upward speed at `start`. */
        val velocity: Double,
        /** A fast fall drops at a fixed speed instead of under gravity. */
        val isFastFall: Boolean,
    ) {
        fun height(t: Double): Double {
            val dt = t - start
            return if (isFastFall) height - JumperTuning.FAST_FALL_SPEED * dt
            else height + velocity * dt - JumperTuning.GRAVITY * dt * dt / 2
        }

        fun isRising(t: Double): Boolean = !isFastFall && velocity - JumperTuning.GRAVITY * (t - start) > 0
    }

    var time: Double = 0.0
        private set
    /** Height of the player's feet above the ground. */
    var playerBottom: Double = 0.0
        private set
    var flight: Flight? = null
        private set
    /**
     * A tap on Duck ducks until this time (`DUCK_DURATION` after the tap).
     * Holding the button doesn't extend it, and a new duck can't start until it ends.
     */
    var duckEndTime: Double? = null
        private set
    /**
     * When Jump was last tapped in the air. Within `JUMP_BUFFER` of landing, the player
     * jumps again as soon as it lands.
     */
    var bufferedJump: Double? = null
        private set
    var outcome: Outcome = Outcome.PLAYING
        private set
    var hitObstacleIndex: Int? = null
        private set
    /** Obstacles before this index are behind the player for good (the world only scrolls forward). */
    private var firstNear = 0

    /** A value copy (Swift's struct copy), so a check can branch from a snapshot. */
    fun copy(): JumperModel = JumperModel(puzzle).also {
        it.time = time
        it.playerBottom = playerBottom
        it.flight = flight
        it.duckEndTime = duckEndTime
        it.bufferedJump = bufferedJump
        it.outcome = outcome
        it.hitObstacleIndex = hitObstacleIndex
        it.firstNear = firstNear
    }

    val scroll: Double get() = puzzle.scroll(time)
    val progress: Double get() = min(1.0, max(0.0, time / puzzle.finishTime))
    val isAirborne: Boolean get() = flight != null
    val isDucking: Boolean get() = !isAirborne && isDuckActive

    val playerVisualHeight: Double get() = if (isDucking) JumperTuning.DUCK_HEIGHT else JumperTuning.STAND_HEIGHT
    val playerHitHeight: Double get() = if (isDucking) JumperTuning.DUCK_HIT_HEIGHT else JumperTuning.STAND_HIT_HEIGHT

    /**
     * Jumps from where the player stands. In the air, the tap is remembered for a moment and the
     * player jumps on landing (so a tap just before touching down isn't lost).
     */
    fun jump() {
        if (outcome != Outcome.PLAYING) return
        if (isAirborne) {
            bufferedJump = time
            return
        }
        takeOff()
    }

    private fun takeOff() {
        flight = Flight(time, playerBottom, JumperTuning.JUMP_SPEED, false)
        duckEndTime = null // jumping cancels a duck
        bufferedJump = null
    }

    /** The duck timer is running (the player may still be fast-falling into it). */
    private val isDuckActive: Boolean get() = duckEndTime?.let { time < it } ?: false

    /** One fixed-length duck per tap. Ignored while a duck is already running. */
    fun duck() {
        if (outcome != Outcome.PLAYING || isDuckActive) return
        if (isAirborne) {
            // Duck responds instantly even mid-jump: drop straight down.
            flight = Flight(time, playerBottom, 0.0, true)
        }
        bufferedJump = null
        duckEndTime = time + JumperTuning.DUCK_DURATION
    }

    /** Button-style input: a press ducks, a release does nothing (ducks can't be held). */
    fun setDuck(pressed: Boolean) {
        if (pressed) duck()
    }

    fun step(dt: Double) {
        if (outcome != Outcome.PLAYING) return
        val t = JumperTuning
        time += dt
        val obstacles = puzzle.obstacles
        val behind = spanLeft - 1
        while (firstNear < obstacles.size && obstacles[firstNear].x + obstacles[firstNear].width < behind) {
            firstNear += 1
        }
        val previous = playerBottom
        val flight = flight
        if (flight != null) {
            playerBottom = flight.height(time)
            val floor = if (!flight.isRising(time)) support(previous) else null
            if (floor != null && playerBottom <= floor) {
                playerBottom = floor
                this.flight = null
                val pressed = bufferedJump
                if (pressed != null && time - pressed <= t.JUMP_BUFFER + 1e-9) takeOff()
                bufferedJump = null
            }
        } else {
            val floor = support(previous)
            if (floor != null && floor >= playerBottom - 1e-9) {
                playerBottom = floor // still on the floor (or up a small lip)
            } else {
                // Walked off an edge: start falling.
                this.flight = Flight(time, playerBottom, 0.0, false)
            }
        }
        val index = collidingObstacle()
        if (index != null) {
            hitObstacleIndex = index
            outcome = Outcome.LOST
            return
        }
        if (playerBottom < -t.FALL_DEPTH) {
            hitObstacleIndex = obstacles.indexOfFirst { it.kind == JumperObstacleKind.PIT && overlaps(it, 0.0) }.takeIf { it >= 0 }
            outcome = Outcome.LOST
            return
        }
        if (time >= puzzle.finishTime) {
            outcome = Outcome.WON
        }
    }

    /** The player's hitbox, left and right, in world x. */
    private val spanLeft: Double get() = JumperTuning.PLAYER_X + scroll - JumperTuning.PLAYER_HIT_HALF_WIDTH
    private val spanRight: Double get() = JumperTuning.PLAYER_X + scroll + JumperTuning.PLAYER_HIT_HALF_WIDTH

    private fun overlaps(obstacle: JumperObstacle, inset: Double): Boolean =
        obstacle.x + inset < spanRight && obstacle.x + obstacle.width - inset > spanLeft

    /** Whether the player's whole hitbox is over the open part of a pit. */
    private fun isOverPit(pit: JumperObstacle): Boolean {
        val inset = JumperTuning.PIT_INSET
        return spanLeft > pit.x + inset && spanRight < pit.x + pit.width - inset
    }

    /**
     * The highest floor under the player that a player whose feet were at `height` can stand on
     * (tops up to `SNAP_TOLERANCE` above it), or null over a pit.
     */
    private fun support(height: Double): Double? {
        val reach = height + JumperTuning.SNAP_TOLERANCE
        val obstacles = puzzle.obstacles
        val right = spanRight
        var overPit = false
        var platform: Double? = null
        var index = firstNear
        while (index < obstacles.size && obstacles[index].x < right) {
            val obstacle = obstacles[index]
            if (obstacle.kind == JumperObstacleKind.PIT && isOverPit(obstacle)) {
                overPit = true
            } else if (obstacle.kind == JumperObstacleKind.PLATFORM && obstacle.height <= reach && overlaps(obstacle, 0.0)) {
                platform = max(platform ?: obstacle.height, obstacle.height)
            }
            index += 1
        }
        val ground: Double? = if (0 <= reach && !overPit) 0.0 else null
        if (platform == null) return ground
        return max(platform, ground ?: platform)
    }

    /** Index of an obstacle whose hitbox overlaps the player's, if any. */
    fun collidingObstacle(): Int? {
        val t = JumperTuning
        val right = spanRight
        val bottom = playerBottom
        val top = bottom + playerHitHeight
        val obstacles = puzzle.obstacles
        var index = firstNear
        while (index < obstacles.size) {
            val obstacle = obstacles[index]
            if (obstacle.x + t.HIT_INSET > right) break // obstacles are sorted by x
            when (obstacle.kind) {
                JumperObstacleKind.WALL ->
                    if (overlaps(obstacle, t.HIT_INSET) && bottom < obstacle.height - t.WALL_FORGIVENESS) return index
                JumperObstacleKind.PLATFORM ->
                    if (overlaps(obstacle, t.HIT_INSET) && bottom < obstacle.height - t.SNAP_TOLERANCE) return index
                JumperObstacleKind.HIGH, JumperObstacleKind.CEILING ->
                    if (overlaps(obstacle, t.HIT_INSET) && top > obstacle.height + t.HANGING_FORGIVENESS) return index
                JumperObstacleKind.PIT ->
                    // Down in the pit and reaching its far side.
                    if (bottom < -t.SNAP_TOLERANCE && overlaps(obstacle, 0.0) && !isOverPit(obstacle)) return index
            }
            index += 1
        }
        return null
    }
}
