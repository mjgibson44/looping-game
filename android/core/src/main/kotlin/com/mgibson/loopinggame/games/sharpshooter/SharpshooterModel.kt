package com.mgibson.loopinggame.games.sharpshooter

import com.mgibson.loopinggame.core.Vec2
import kotlin.math.hypot
import kotlin.math.max
import kotlin.math.min

/**
 * Deterministic simulation for Sharpshooter. A stick moves the crosshair (it moves faster the further
 * the stick is pushed, slowly near the middle for fine aim) and Fire shoots where it points. Hit every
 * target before the clock runs out, without running out of shots.
 */
class SharpshooterModel(val puzzle: SharpshooterPuzzle) {
    enum class Outcome { PLAYING, WON, LOST }

    data class LiveTarget(val id: Int, val position: Vec2, val velocity: Vec2)

    enum class MarkKind { HIT, MISS, BONUS }

    /** A shot's ring (a hit) or dot (a miss), fading out where it landed. */
    data class Mark(val position: Vec2, val kind: MarkKind, val size: Double, val age: Double = 0.0)

    var crosshair = SharpshooterPuzzle.CROSSHAIR_START
        private set
    /** The stick, each axis -1...1, y down. */
    var stick = Vec2(0.0, 0.0)
        private set
    var time = 0.0
        private set
    /** Seconds on the round's clock (it waits for the grace period). */
    var clock = 0.0
        private set
    var started = false
        private set
    var targets: List<LiveTarget> = emptyList()
        private set
    var spawned = 0
        private set
    var hits = 0
        private set
    var shots = 0
        private set
    var marks: List<Mark> = emptyList()
        private set
    var outcome = Outcome.PLAYING
        private set
    /** Seconds since the bonus target appeared, while it is up. */
    var bonusAge: Double? = null
        private set
    var bonusPosition: Vec2? = null
        private set
    /** The bonus target was hit. The view awards the bonus once when this turns true. */
    var bonusEarned = false
        private set

    init {
        repeat(min(puzzle.visible, puzzle.count)) { spawnNext() }
    }

    val remaining: Double get() = max(0.0, puzzle.timeLimit - clock)
    val shotsLeft: Int get() = puzzle.shots - shots

    /** Points duel: on a win, the share of shots that hit something; otherwise the share of targets hit. */
    val quality: Double
        get() {
            if (outcome != Outcome.WON) return hits.toDouble() / puzzle.count
            val landed = hits + (if (bonusEarned) 1 else 0)
            return if (shots == 0) 0.0 else landed.toDouble() / shots
        }

    /** Sets the stick. Moving it starts the clock. */
    fun setStick(x: Double, y: Double) {
        val length = hypot(x, y)
        stick = if (length > 1) Vec2(x / length, y / length) else Vec2(x, y)
        if (length > 0.15) started = true
    }

    fun fire() {
        if (outcome != Outcome.PLAYING || shotsLeft <= 0) return
        started = true
        shots += 1
        val hit = targets
            .filter { it.position.distance(crosshair) <= puzzle.radius }
            .minByOrNull { it.position.distance(crosshair) }
        val bonusAt = bonusPosition
        if (hit != null) {
            targets = targets.filter { it.id != hit.id }
            hits += 1
            marks = marks + Mark(hit.position, MarkKind.HIT, puzzle.radius)
            if (hits == puzzle.count) {
                outcome = Outcome.WON
                return
            }
            spawnNext()
            val bonus = puzzle.bonus
            if (bonus != null && hits == bonus.afterHits && bonusAge == null && !bonusEarned) {
                bonusPosition = place(bonus.spots, SharpshooterPuzzle.BONUS_RADIUS)
                bonusAge = 0.0
            }
        } else if (bonusAt != null && bonusAt.distance(crosshair) <= SharpshooterPuzzle.BONUS_RADIUS) {
            bonusEarned = true
            bonusPosition = null
            bonusAge = null
            marks = marks + Mark(bonusAt, MarkKind.BONUS, SharpshooterPuzzle.BONUS_RADIUS)
        } else {
            marks = marks + Mark(crosshair, MarkKind.MISS, puzzle.radius * 0.25)
        }
        if (shotsLeft < puzzle.count - hits) outcome = Outcome.LOST
    }

    fun step(dt: Double) {
        ageMarks(dt)
        if (outcome != Outcome.PLAYING) return
        time += dt
        if (!started && time >= puzzle.grace) started = true
        if (started) clock += dt

        // Squared response: fine aim near the middle of the stick, full speed at the rim.
        val push = hypot(stick.x, stick.y)
        val speed = SharpshooterPuzzle.AIM_SPEED * push
        val edge = SharpshooterPuzzle.CROSSHAIR_MARGIN
        crosshair = Vec2(
            (crosshair.x + stick.x * speed * dt).coerceIn(edge, 1 - edge),
            (crosshair.y + stick.y * speed * dt).coerceIn(edge, 1 - edge),
        )

        val lo = puzzle.radius
        val hi = 1 - puzzle.radius
        targets = targets.map { target ->
            var x = target.position.x + target.velocity.x * dt
            var y = target.position.y + target.velocity.y * dt
            var vx = target.velocity.x
            var vy = target.velocity.y
            if (x < lo) { x = 2 * lo - x; vx = -vx }
            if (x > hi) { x = 2 * hi - x; vx = -vx }
            if (y < lo) { y = 2 * lo - y; vy = -vy }
            if (y > hi) { y = 2 * hi - y; vy = -vy }
            target.copy(position = Vec2(x, y), velocity = Vec2(vx, vy))
        }

        bonusAge?.let { age ->
            val next = age + dt
            if (next > SharpshooterPuzzle.BONUS_DURATION) {
                bonusAge = null
                bonusPosition = null
            } else {
                bonusAge = next
            }
        }

        if (clock >= puzzle.timeLimit) outcome = Outcome.LOST
    }

    private fun ageMarks(dt: Double) {
        if (marks.isEmpty()) return
        marks = marks.map { it.copy(age = it.age + dt) }.filter { it.age < MARK_DURATION }
    }

    private fun spawnNext() {
        if (spawned >= puzzle.count) return
        val target = puzzle.targets[spawned]
        targets = targets + LiveTarget(spawned, place(target.spots, puzzle.radius), target.velocity)
        spawned += 1
    }

    /**
     * The first spot clear of the crosshair and the targets up (and the bonus target), or failing that
     * the one furthest from them.
     */
    private fun place(spots: List<Vec2>, radius: Double): Vec2 {
        fun clearance(p: Vec2): Double {
            var worst = p.distance(crosshair) / SharpshooterPuzzle.MIN_FROM_CROSSHAIR
            for (t in targets) {
                worst = min(worst, p.distance(t.position) / (radius + puzzle.radius + SharpshooterPuzzle.GAP))
            }
            bonusPosition?.let {
                worst = min(worst, p.distance(it) / (radius + SharpshooterPuzzle.BONUS_RADIUS + SharpshooterPuzzle.GAP))
            }
            return worst
        }
        return spots.firstOrNull { clearance(it) >= 1 } ?: spots.maxBy { clearance(it) }
    }

    companion object {
        const val MARK_DURATION = 0.4
    }
}
