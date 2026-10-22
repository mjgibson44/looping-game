package com.mgibson.loopinggame.games.deer

import kotlin.math.max
import kotlin.math.min

/**
 * The road, seen from the driver's seat, in metres: `x` across the road (0 is its middle, where the car
 * drives), `z` ahead of the driver's eye.
 */
object DeerTuning {
    const val ROAD_HALF_WIDTH = 3.0
    /** The front of the car, ahead of the driver's eye. */
    const val HOOD_Z = 2.0
    /**
     * How far ahead of the car the deer appears. The car's speed is set so it covers this in the reaction
     * window.
     */
    const val DEER_GAP = 8.0
    /**
     * The view's half-width at 1 metre ahead: a point `z` ahead is in view up to `VIEW_HALF_WIDTH * z`
     * either side of the driver. The view draws with this.
     */
    const val VIEW_HALF_WIDTH = 2.0 / 3
    /**
     * How far the deer's middle starts outside the view, in metres: its head and antlers (which reach
     * about a metre ahead of its middle) are in view from the moment it appears.
     */
    const val START_OUT_OF_VIEW = 0.6
    /** A braking car stops with this share of the gap to the deer still to go. */
    const val STOP_SHARE = 0.7
    /** Braking too soon stops the car over this many metres. */
    const val EARLY_STOP_DISTANCE = 6.0
    /** Past this far off the road on its far side, the deer is gone and the car is safe. */
    const val CLEAR_MARGIN = 1.5
    /** Seconds the stopped car waits once the deer is gone before the win counts. */
    const val WIN_PAUSE = 0.25
}

/**
 * A drive down a country road. A deer jumps out ahead; brake before it reaches the car to win. Braking
 * before the deer appears loses, so you can't just brake straight away.
 */
class DeerModel(val puzzle: DeerPuzzle) {
    enum class Outcome { PLAYING, WON, LOST }

    var time = 0.0
        private set
    var speed: Double = DeerTuning.DEER_GAP / puzzle.window
        private set
    /** Metres the car has driven. */
    var distance = 0.0
        private set
    var brakedAt: Double? = null
        private set
    var hit = false
        private set
    var outcome = Outcome.PLAYING
        private set
    private var deceleration = 0.0
    private var stoppedClearAt: Double? = null

    fun copy(): DeerModel = DeerModel(puzzle).also {
        it.time = time
        it.speed = speed
        it.distance = distance
        it.brakedAt = brakedAt
        it.hit = hit
        it.outcome = outcome
        it.deceleration = deceleration
        it.stoppedClearAt = stoppedClearAt
    }

    /** The speed the car drives at until it brakes. */
    val cruiseSpeed: Double get() = DeerTuning.DEER_GAP / puzzle.window

    val deerVisible: Boolean get() = time >= puzzle.deerAt
    val tooSoon: Boolean get() = brakedAt?.let { it < puzzle.deerAt } ?: false
    /** Seconds from the deer appearing to the brake, once braked in time. */
    val reaction: Double?
        get() {
            val at = brakedAt ?: return null
            if (at < puzzle.deerAt) return null
            return at - puzzle.deerAt
        }

    /** Where the deer is on the road (the car drives at a steady speed until the deer is out). */
    private val deerWorldZ: Double get() = cruiseSpeed * puzzle.deerAt + DeerTuning.HOOD_Z + DeerTuning.DEER_GAP
    /** The deer's distance ahead of the driver's eye. */
    val deerZ: Double get() = deerWorldZ - distance
    /**
     * The deer runs in from the edge of the view, nose first, and on across the road: it covers the
     * distance to the car in the reaction window.
     */
    val deerX: Double
        get() {
            val start = (if (puzzle.fromLeft) -1 else 1) * START_OFFSET
            return start - start / puzzle.window * max(0.0, time - puzzle.deerAt)
        }

    /** Seconds the deer has been running, for its gallop. */
    val deerTime: Double get() = max(0.0, time - puzzle.deerAt)
    val deerFacesRight: Boolean get() = puzzle.fromLeft
    /** The deer has crossed and left the road on its far side. */
    val deerCleared: Boolean
        get() {
            val edge = DeerTuning.ROAD_HALF_WIDTH + DeerTuning.CLEAR_MARGIN
            return if (puzzle.fromLeft) deerX > edge else deerX < -edge
        }

    /** Points duel: 1 for braking within half the window, falling to 0 at the last moment. */
    val quality: Double
        get() {
            val reaction = reaction ?: return 0.0
            return min(1.0, max(0.0, (puzzle.window - reaction) / (puzzle.window * 0.5)))
        }

    fun brake() {
        if (outcome != Outcome.PLAYING || brakedAt != null) return
        brakedAt = time
        if (time < puzzle.deerAt) {
            deceleration = speed * speed / (2 * DeerTuning.EARLY_STOP_DISTANCE)
            outcome = Outcome.LOST
        } else {
            // Stop short of the deer, however late the brake came.
            val gap = max(0.01, deerZ - DeerTuning.HOOD_Z)
            deceleration = speed * speed / (2 * gap * DeerTuning.STOP_SHARE)
        }
    }

    fun step(dt: Double) {
        if (outcome != Outcome.PLAYING) return
        time += dt
        if (brakedAt != null) speed = max(0.0, speed - deceleration * dt)
        distance += speed * dt
        if (brakedAt == null) {
            if (time >= puzzle.deerAt + puzzle.window) {
                distance = deerWorldZ - DeerTuning.HOOD_Z
                hit = true
                outcome = Outcome.LOST
            }
            return
        }
        // Braked in time: never closer than a hair from the deer, however the steps fall.
        distance = min(distance, deerWorldZ - DeerTuning.HOOD_Z - 0.05)
        if (speed == 0.0 && deerCleared) {
            val clearAt = stoppedClearAt ?: time
            stoppedClearAt = clearAt
            if (time - clearAt >= DeerTuning.WIN_PAUSE) outcome = Outcome.WON
        }
    }

    companion object {
        /** How far to the side of the car the deer starts: its middle just out of view. */
        val START_OFFSET: Double =
            DeerTuning.VIEW_HALF_WIDTH * (DeerTuning.HOOD_Z + DeerTuning.DEER_GAP) + DeerTuning.START_OUT_OF_VIEW
    }
}
