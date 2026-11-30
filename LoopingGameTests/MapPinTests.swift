import CoreGraphics
import Testing
@testable import LoopingGame

struct MapPinTests {
    private func puzzle(seed: UInt64, tier: Tier) -> MapPinPuzzle {
        var rng = SeededRNG(seed: seed)
        return MapPinGenerator.make(difficulty: tier.difficulty, rng: &rng)
    }

    private func continent(_ id: String) -> MapPinContinent {
        MapPinContinent.all.first { $0.id == id }!
    }

    /// Drops the pin and plays out the reveal.
    private func play(_ puzzle: MapPinPuzzle, pinAt point: CGPoint) -> MapPinModel {
        var model = MapPinModel(puzzle: puzzle)
        model.place(at: point)
        model.confirm()
        var steps = 0
        while model.outcome == .playing, steps < 120 * 5 {
            model.step(dt: 1.0 / 120)
            steps += 1
        }
        return model
    }

    @Test func atlasHasSixContinentsWithLandAndEveryBand() {
        let all = MapPinContinent.all
        #expect(all.map(\.id) == ["europe", "africa", "asia", "northAmerica", "southAmerica", "oceania"])
        for continent in all {
            #expect(continent.land.count > 5, "\(continent.id)")
            for band in 1...6 {
                #expect(continent.places(inBand: band).count >= 6, "\(continent.id) band \(band)")
            }
            for place in continent.places {
                #expect((0.03...0.97).contains(place.point.x) && (0.03...0.97).contains(place.point.y), "\(place.label)")
                #expect(place.isRegion == (place.band <= 2), "\(place.label)")
                #expect(!place.isRegion || place.hint == nil, "\(place.label)")
            }
        }
    }

    @Test func projectionRoundTrips() {
        for continent in MapPinContinent.all {
            for place in continent.places.prefix(40) {
                let p = continent.point(lat: place.lat, lon: place.lon)
                #expect(abs(p.x - place.point.x) < 0.001 && abs(p.y - place.point.y) < 0.001, "\(place.label)")
                let back = continent.coordinate(at: p)
                #expect(abs(back.lat - place.lat) < 0.01 && abs(back.lon - place.lon) < 0.01, "\(place.label)")
            }
        }
    }

    @Test func distanceIsGreatCircle() {
        // London to Paris is about 344 km.
        let km = MapPinContinent.distanceKm((51.507, -0.128), (48.857, 2.352))
        #expect(abs(km - 344) < 5)
    }

    @Test(arguments: Tier.allCases)
    func everyTierDrawsFromItsBand(tier: Tier) {
        let settings = MapPinGenerator.settings(for: tier)
        var continents = Set<String>()
        for seed in UInt64(0)..<200 {
            let p = puzzle(seed: seed, tier: tier)
            #expect(p.place.band == settings.band)
            #expect(p.toleranceKm == MapPinGenerator.roundedKm(p.continent.widthKm * settings.toleranceShare))
            continents.insert(p.continent.id)
        }
        #expect(continents.count == 6)
    }

    @Test func tiersStartWithCountriesThenCitiesThatTighten() {
        let settings = Tier.allCases.map { MapPinGenerator.settings(for: $0) }
        #expect(settings.map(\.band) == [1, 2, 3, 4, 5, 6])
        // Countries are measured from the border, so they get less room; cities tighten from tier 3.
        let cities = settings.dropFirst(2).map(\.toleranceShare)
        #expect(zip(cities, cities.dropFirst()).allSatisfy { $0 > $1 })
        #expect(settings[0].toleranceShare > settings[1].toleranceShare)
    }

    @Test func generatorIsDeterministicAndVaried() {
        #expect(puzzle(seed: 9, tier: .three) == puzzle(seed: 9, tier: .three))
        #expect(Set((UInt64(0)..<200).map { puzzle(seed: $0, tier: .five).place.label }).count > 60)
    }

    @Test func pinningACityOnTheSpotWinsWithABullseye() {
        let europe = continent("europe")
        let paris = europe.places.first { $0.name == "Paris" }!
        let model = play(MapPinPuzzle(continent: europe, place: paris, toleranceKm: 300), pinAt: paris.point)
        #expect(model.outcome == .won)
        #expect(model.isBullseye)
        #expect(model.distanceKm! < 5)
        #expect(model.quality > 0.95)
    }

    @Test func pinningACityTooFarLoses() {
        let europe = continent("europe")
        let paris = europe.places.first { $0.name == "Paris" }!
        let madrid = europe.places.first { $0.name == "Madrid" }!
        let model = play(MapPinPuzzle(continent: europe, place: paris, toleranceKm: 300), pinAt: madrid.point)
        #expect(model.outcome == .lost)
        #expect(abs(model.distanceKm! - 1050) < 30)
        #expect(model.quality == 0)
    }

    @Test func nearACityButNotOnItWinsWithoutABullseye() {
        let europe = continent("europe")
        let paris = europe.places.first { $0.name == "Paris" }!
        let london = europe.places.first { $0.name == "London" }!
        let model = play(MapPinPuzzle(continent: europe, place: paris, toleranceKm: 400), pinAt: london.point)
        #expect(model.outcome == .won)
        #expect(!model.isBullseye)
        #expect(model.quality > 0 && model.quality < 0.25)
    }

    @Test func anywhereInsideACountryWins() {
        let africa = continent("africa")
        let kenya = africa.places.first { $0.name == "Kenya" }!
        let nairobi = africa.places.first { $0.name == "Nairobi" }!
        let model = play(MapPinPuzzle(continent: africa, place: kenya, toleranceKm: 100), pinAt: nairobi.point)
        #expect(model.outcome == .won)
        #expect(model.distanceKm == 0)
        #expect(model.quality == 1)
        #expect(!model.isBullseye)
    }

    @Test func aCountryIsMeasuredFromItsBorder() {
        let europe = continent("europe")
        let france = europe.places.first { $0.name == "France" }!
        // Brussels is about 50 km from the French border, Amsterdam about 230 km.
        let brussels = europe.places.first { $0.name == "Brussels" }!
        let amsterdam = europe.places.first { $0.name == "Amsterdam" }!
        let near = play(MapPinPuzzle(continent: europe, place: france, toleranceKm: 150), pinAt: brussels.point)
        #expect(near.outcome == .won)
        #expect(near.distanceKm! > 10 && near.distanceKm! < 120)
        let far = play(MapPinPuzzle(continent: europe, place: france, toleranceKm: 150), pinAt: amsterdam.point)
        #expect(far.outcome == .lost)
        #expect(far.distanceKm! > 150 && far.distanceKm! < 350)
    }

    @Test func thePinMovesUntilItIsDropped() {
        let europe = continent("europe")
        let paris = europe.places.first { $0.name == "Paris" }!
        var model = MapPinModel(puzzle: MapPinPuzzle(continent: europe, place: paris, toleranceKm: 300))
        model.confirm()
        #expect(model.phase == .placing)
        model.step(dt: 10)
        #expect(model.outcome == .playing)
        model.place(at: CGPoint(x: 0.1, y: 0.1))
        model.place(at: CGPoint(x: 1.4, y: -0.2))
        #expect(model.pin == CGPoint(x: 1, y: 0))
        model.place(at: paris.point)
        model.confirm()
        model.place(at: CGPoint(x: 0.1, y: 0.1))
        #expect(model.pin == paris.point)
        #expect(model.phase == .revealing)
    }

    @Test func roundedKm() {
        #expect(MapPinGenerator.roundedKm(247) == 250)
        #expect(MapPinGenerator.roundedKm(3) == 10)
        #expect(MapPinGenerator.roundedKm(424) == 400)
        #expect(MapPinGenerator.roundedKm(530) == 550)
    }

    /// The pin ring is the distance all the way round.
    @Test func circleIsTheToleranceAway() {
        let asia = continent("asia")
        let center = CGPoint(x: 0.3, y: 0.4)
        let c = asia.coordinate(at: center)
        for p in asia.circle(around: center, radiusKm: 800, segments: 12) {
            #expect(abs(MapPinContinent.distanceKm(c, asia.coordinate(at: p)) - 800) < 2)
        }
    }
}
