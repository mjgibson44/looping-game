import Foundation

/// One round: a continent's map, the place to find on it, and how close the pin must land.
struct MapPinPuzzle: Equatable {
    let continent: MapPinContinent
    let place: MapPinPlace
    /// The pin wins within this many km of the place (of a region's border; anywhere inside counts).
    let toleranceKm: Double

    static func == (a: MapPinPuzzle, b: MapPinPuzzle) -> Bool {
        a.continent.id == b.continent.id && a.place == b.place && a.toleranceKm == b.toleranceKm
    }
}

enum MapPinGenerator {
    // MARK: - Tier table (tune here)
    //
    // Distances are a share of the map's width, so every continent is as hard to pin on screen
    // (Europe's map is 5,000 km wide, Asia's 10,600 km). A region is measured from its border.
    //
    // | Tier | Find                          | Within        |
    // |------|-------------------------------|---------------|
    // | 1    | well-known countries, regions | 5% of the map |
    // | 2    | the other countries, regions  | 4%            |
    // | 3    | the best-known cities         | 8%            |
    // | 4    | big cities                    | 6.5%          |
    // | 5    | smaller cities                | 5%            |
    // | 6    | obscure cities                | 3.5%          |
    struct Settings: Equatable {
        /// The atlas band places come from (1, 2 regions; 3...6 cities).
        let band: Int
        let toleranceShare: Double
    }

    static func settings(for tier: Tier) -> Settings {
        Settings(
            band: tier.pick(1, 2, 3, 4, 5, 6),
            toleranceShare: tier.pick(0.05, 0.04, 0.08, 0.065, 0.05, 0.035)
        )
    }

    /// A distance in km rounded to read well: to 10 km, or 50 km from 300 km up.
    static func roundedKm(_ km: Double) -> Double {
        let step: Double = km < 300 ? 10 : 50
        return max(step, (km / step).rounded() * step)
    }

    static func make(difficulty: Double, rng: inout SeededRNG) -> MapPinPuzzle {
        let settings = settings(for: Tier(difficulty: difficulty))
        let continents = MapPinContinent.all
        let continent = continents[Int.random(in: 0..<continents.count, using: &rng)]
        let places = continent.places(inBand: settings.band)
        let place = places[Int.random(in: 0..<places.count, using: &rng)]
        return MapPinPuzzle(
            continent: continent,
            place: place,
            toleranceKm: roundedKm(continent.widthKm * settings.toleranceShare)
        )
    }
}
