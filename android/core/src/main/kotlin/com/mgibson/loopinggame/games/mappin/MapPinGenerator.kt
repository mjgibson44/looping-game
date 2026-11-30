package com.mgibson.loopinggame.games.mappin

import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import com.mgibson.loopinggame.core.roundedAway
import kotlin.math.max

/** One round: a continent's map, the place to find on it, and how close the pin must land. */
class MapPinPuzzle(
    val continent: MapPinContinent,
    val place: MapPinPlace,
    /** The pin wins within this many km of the place (of a region's border; anywhere inside counts). */
    val toleranceKm: Double,
) {
    override fun equals(other: Any?): Boolean =
        other is MapPinPuzzle && other.continent.id == continent.id && other.place == place && other.toleranceKm == toleranceKm

    override fun hashCode(): Int = (continent.id.hashCode() * 31 + place.hashCode()) * 31 + toleranceKm.hashCode()
}

object MapPinGenerator {
    /**
     * Distances are a share of the map's width, so every continent is as hard to pin on screen
     * (Europe's map is 5,000 km wide, Asia's 10,600 km). A region is measured from its border.
     *
     * | Tier | Find                          | Within        |
     * |------|-------------------------------|---------------|
     * | 1    | well-known countries, regions | 8% of the map |
     * | 2    | the other countries, regions  | 7%            |
     * | 3    | the best-known cities         | 6%            |
     * | 4    | big cities                    | 5%            |
     * | 5    | smaller cities                | 4.5%          |
     * | 6    | obscure cities                | 3.5%          |
     */
    data class Settings(
        /** The atlas band places come from (1, 2 regions; 3...6 cities). */
        val band: Int,
        val toleranceShare: Double,
    )

    fun settings(tier: Tier): Settings = Settings(
        band = tier.pick(1, 2, 3, 4, 5, 6),
        toleranceShare = tier.pick(0.08, 0.07, 0.06, 0.05, 0.045, 0.035),
    )

    /** A distance in km rounded to read well: to 10 km, or 50 km from 300 km up. */
    fun roundedKm(km: Double): Double {
        val step = if (km < 300) 10.0 else 50.0
        return max(step, (km / step).roundedAway() * step)
    }

    fun make(difficulty: Double, rng: SeededRNG): MapPinPuzzle {
        val settings = settings(Tier.of(difficulty))
        val continents = MapPinContinent.all
        val continent = continents[rng.nextInt(continents.size)]
        val places = continent.places(settings.band)
        val place = places[rng.nextInt(places.size)]
        return MapPinPuzzle(continent, place, roundedKm(continent.widthKm * settings.toleranceShare))
    }
}
