package com.mgibson.loopinggame.games.mappin

import com.mgibson.loopinggame.core.Vec2
import kotlin.math.max
import kotlin.math.min

/**
 * Find a place on a continent's map: drag the pin onto it and confirm. Win when the pin is within
 * the puzzle's distance of the place (for a country or region, of its border).
 */
class MapPinModel(val puzzle: MapPinPuzzle) {
    enum class Phase {
        /** Placing the pin; it can be moved until it's confirmed. */
        PLACING,
        /** Confirmed: the answer is on show for [REVEAL_DURATION] before the outcome counts. */
        REVEALING,
    }

    enum class Outcome { PLAYING, WON, LOST }

    /** The pin, in map units (0...1 across and down). Null until the map is first touched. */
    var pin: Vec2? = null
        private set
    var phase = Phase.PLACING
        private set
    /** Km from the pin to the place, once confirmed. */
    var distanceKm: Double? = null
        private set
    /** The point of the place nearest the pin (a city's spot, or the closest point of a region's border). */
    var nearest: Vec2? = null
        private set
    var outcome = Outcome.PLAYING
        private set
    private var revealTime = 0.0

    val isHit: Boolean get() = distanceKm?.let { it <= puzzle.toleranceKm } ?: false
    val isBullseye: Boolean
        get() {
            val d = distanceKm ?: return false
            return !puzzle.place.isRegion && d <= puzzle.toleranceKm * BULLSEYE_SHARE
        }

    /** Points duel: 1 on the spot (or inside the region), falling to 0 at the edge of the distance. */
    val quality: Double
        get() {
            val d = distanceKm
            if (!isHit || d == null) return 0.0
            return min(1.0, max(0.0, 1 - d / puzzle.toleranceKm))
        }

    fun place(at: Vec2) {
        if (phase != Phase.PLACING) return
        pin = Vec2(min(1.0, max(0.0, at.x)), min(1.0, max(0.0, at.y)))
    }

    fun confirm() {
        val pin = pin
        if (phase != Phase.PLACING || pin == null) return
        val (km, point) = puzzle.continent.distance(pin, puzzle.place)
        distanceKm = km
        nearest = point
        phase = Phase.REVEALING
    }

    fun step(dt: Double) {
        if (outcome != Outcome.PLAYING || phase != Phase.REVEALING) return
        revealTime += dt
        if (revealTime >= REVEAL_DURATION) outcome = if (isHit) Outcome.WON else Outcome.LOST
    }

    companion object {
        /** Seconds the answer is shown before the game ends. */
        const val REVEAL_DURATION = 1.4
        /** A city pinned within this share of the distance is a bullseye, worth a bonus. */
        const val BULLSEYE_SHARE = 0.25
    }
}
