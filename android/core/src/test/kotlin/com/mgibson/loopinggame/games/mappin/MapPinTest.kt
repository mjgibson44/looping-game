package com.mgibson.loopinggame.games.mappin

import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import com.mgibson.loopinggame.core.Vec2
import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class MapPinTest {
    private fun puzzle(seed: Long, tier: Tier) = MapPinGenerator.make(tier.difficulty, SeededRNG(seed))

    private fun continent(id: String) = MapPinContinent.all.first { it.id == id }

    private fun MapPinContinent.place(name: String) = places.first { it.name == name }

    /** Drops the pin and plays out the reveal. */
    private fun play(puzzle: MapPinPuzzle, pinAt: Vec2): MapPinModel {
        val model = MapPinModel(puzzle)
        model.place(pinAt)
        model.confirm()
        var steps = 0
        while (model.outcome == MapPinModel.Outcome.PLAYING && steps < 120 * 5) {
            model.step(1.0 / 120)
            steps++
        }
        return model
    }

    @Test fun atlasHasSixContinentsWithLandAndEveryBand() {
        val all = MapPinContinent.all
        assertEquals(listOf("europe", "africa", "asia", "northAmerica", "southAmerica", "oceania"), all.map { it.id })
        for (continent in all) {
            assertTrue(continent.land.size > 5, continent.id)
            for (band in 1..6) assertTrue(continent.places(band).size >= 6, "${continent.id} band $band")
            for (place in continent.places) {
                assertTrue(place.point.x in 0.03..0.97 && place.point.y in 0.03..0.97, place.label)
                assertEquals(place.band <= 2, place.isRegion, place.label)
                assertTrue(!place.isRegion || place.hint == null, place.label)
            }
        }
    }

    @Test fun projectionRoundTrips() {
        for (continent in MapPinContinent.all) {
            for (place in continent.places.take(40)) {
                val p = continent.point(place.lat, place.lon)
                assertTrue(abs(p.x - place.point.x) < 0.001 && abs(p.y - place.point.y) < 0.001, place.label)
                val back = continent.coordinate(p)
                assertTrue(abs(back.lat - place.lat) < 0.01 && abs(back.lon - place.lon) < 0.01, place.label)
            }
        }
    }

    @Test fun distanceIsGreatCircle() {
        // London to Paris is about 344 km.
        val km = MapPinContinent.distanceKm(LatLon(51.507, -0.128), LatLon(48.857, 2.352))
        assertTrue(abs(km - 344) < 5)
    }

    @Test fun everyTierDrawsFromItsBand() {
        for (tier in Tier.entries) {
            val settings = MapPinGenerator.settings(tier)
            val continents = mutableSetOf<String>()
            for (seed in 0L until 200L) {
                val p = puzzle(seed, tier)
                assertEquals(settings.band, p.place.band)
                assertEquals(MapPinGenerator.roundedKm(p.continent.widthKm * settings.toleranceShare), p.toleranceKm)
                continents += p.continent.id
            }
            assertEquals(6, continents.size)
        }
    }

    @Test fun tiersStartWithCountriesThenCitiesThatTighten() {
        val settings = Tier.entries.map(MapPinGenerator::settings)
        assertEquals(listOf(1, 2, 3, 4, 5, 6), settings.map { it.band })
        val cities = settings.drop(2).map { it.toleranceShare }
        assertTrue(cities.zipWithNext().all { (a, b) -> a > b })
        assertTrue(settings[0].toleranceShare > settings[1].toleranceShare)
    }

    @Test fun generatorIsDeterministicAndVaried() {
        assertEquals(puzzle(9, Tier.THREE), puzzle(9, Tier.THREE))
        assertTrue((0L until 200L).map { puzzle(it, Tier.FIVE).place.label }.toSet().size > 60)
    }

    @Test fun pinningACityOnTheSpotWinsWithABullseye() {
        val europe = continent("europe")
        val paris = europe.place("Paris")
        val model = play(MapPinPuzzle(europe, paris, 300.0), paris.point)
        assertEquals(MapPinModel.Outcome.WON, model.outcome)
        assertTrue(model.isBullseye)
        assertTrue(model.distanceKm!! < 5)
        assertTrue(model.quality > 0.95)
    }

    @Test fun pinningACityTooFarLoses() {
        val europe = continent("europe")
        val model = play(MapPinPuzzle(europe, europe.place("Paris"), 300.0), europe.place("Madrid").point)
        assertEquals(MapPinModel.Outcome.LOST, model.outcome)
        assertTrue(abs(model.distanceKm!! - 1050) < 30, "${model.distanceKm}")
        assertEquals(0.0, model.quality)
    }

    @Test fun nearACityButNotOnItWinsWithoutABullseye() {
        val europe = continent("europe")
        val model = play(MapPinPuzzle(europe, europe.place("Paris"), 400.0), europe.place("London").point)
        assertEquals(MapPinModel.Outcome.WON, model.outcome)
        assertFalse(model.isBullseye)
        assertTrue(model.quality > 0 && model.quality < 0.25, "${model.quality}")
    }

    @Test fun anywhereInsideACountryWins() {
        val africa = continent("africa")
        val model = play(MapPinPuzzle(africa, africa.place("Kenya"), 100.0), africa.place("Nairobi").point)
        assertEquals(MapPinModel.Outcome.WON, model.outcome)
        assertEquals(0.0, model.distanceKm)
        assertEquals(1.0, model.quality)
        assertFalse(model.isBullseye)
    }

    @Test fun aCountryIsMeasuredFromItsBorder() {
        val europe = continent("europe")
        val france = europe.place("France")
        // Brussels is about 50 km from the French border, Amsterdam about 230 km.
        val near = play(MapPinPuzzle(europe, france, 150.0), europe.place("Brussels").point)
        assertEquals(MapPinModel.Outcome.WON, near.outcome)
        assertTrue(near.distanceKm!! > 10 && near.distanceKm!! < 120, "${near.distanceKm}")
        val far = play(MapPinPuzzle(europe, france, 150.0), europe.place("Amsterdam").point)
        assertEquals(MapPinModel.Outcome.LOST, far.outcome)
        assertTrue(far.distanceKm!! > 150 && far.distanceKm!! < 350, "${far.distanceKm}")
    }

    @Test fun thePinMovesUntilItIsDropped() {
        val europe = continent("europe")
        val paris = europe.place("Paris")
        val model = MapPinModel(MapPinPuzzle(europe, paris, 300.0))
        model.confirm()
        assertEquals(MapPinModel.Phase.PLACING, model.phase)
        model.step(10.0)
        assertEquals(MapPinModel.Outcome.PLAYING, model.outcome)
        model.place(Vec2(0.1, 0.1))
        model.place(Vec2(1.4, -0.2))
        assertEquals(Vec2(1.0, 0.0), model.pin)
        model.place(paris.point)
        model.confirm()
        model.place(Vec2(0.1, 0.1))
        assertEquals(paris.point, model.pin)
        assertEquals(MapPinModel.Phase.REVEALING, model.phase)
    }

    @Test fun roundedKm() {
        assertEquals(250.0, MapPinGenerator.roundedKm(247.0))
        assertEquals(10.0, MapPinGenerator.roundedKm(3.0))
        assertEquals(400.0, MapPinGenerator.roundedKm(424.0))
        assertEquals(550.0, MapPinGenerator.roundedKm(530.0))
    }

    /** The pin ring is the distance all the way round. */
    @Test fun circleIsTheToleranceAway() {
        val asia = continent("asia")
        val center = Vec2(0.3, 0.4)
        val c = asia.coordinate(center)
        for (p in asia.circle(center, 800.0, 12)) {
            assertTrue(abs(MapPinContinent.distanceKm(c, asia.coordinate(p)) - 800) < 2)
        }
    }
}
