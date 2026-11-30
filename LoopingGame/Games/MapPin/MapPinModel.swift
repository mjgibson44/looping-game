import CoreGraphics
import Foundation

/// Find a place on a continent's map: drag the pin onto it and confirm. Win when the pin is within
/// the puzzle's distance of the place (for a country or region, of its border).
struct MapPinModel {
    enum Phase: Equatable {
        /// Placing the pin; it can be moved until it's confirmed.
        case placing
        /// Confirmed: the answer is on show for `revealDuration` before the outcome counts.
        case revealing
    }

    enum Outcome: Equatable { case playing, won, lost }

    /// Seconds the answer is shown before the game ends.
    static let revealDuration = 1.4
    /// A city pinned within this share of the distance is a bullseye, worth a bonus.
    static let bullseyeShare = 0.25

    let puzzle: MapPinPuzzle
    /// The pin, in map units (0...1 across and down). Nil until the map is first touched.
    private(set) var pin: CGPoint?
    private(set) var phase = Phase.placing
    /// Km from the pin to the place, once confirmed.
    private(set) var distanceKm: Double?
    /// The point of the place nearest the pin (a city's spot, or the closest point of a region's border).
    private(set) var nearest: CGPoint?
    private(set) var outcome = Outcome.playing
    private var revealTime = 0.0

    init(puzzle: MapPinPuzzle) {
        self.puzzle = puzzle
    }

    var isHit: Bool { distanceKm.map { $0 <= puzzle.toleranceKm } ?? false }
    var isBullseye: Bool {
        guard !puzzle.place.isRegion, let distanceKm else { return false }
        return distanceKm <= puzzle.toleranceKm * Self.bullseyeShare
    }

    /// Points duel: 1 on the spot (or inside the region), falling to 0 at the edge of the distance.
    var quality: Double {
        guard isHit, let distanceKm else { return 0 }
        return min(1, max(0, 1 - distanceKm / puzzle.toleranceKm))
    }

    mutating func place(at point: CGPoint) {
        guard phase == .placing else { return }
        pin = CGPoint(x: min(1, max(0, point.x)), y: min(1, max(0, point.y)))
    }

    mutating func confirm() {
        guard phase == .placing, let pin else { return }
        let result = puzzle.continent.distance(from: pin, to: puzzle.place)
        distanceKm = result.km
        nearest = result.nearest
        phase = .revealing
    }

    mutating func step(dt: Double) {
        guard outcome == .playing, phase == .revealing else { return }
        revealTime += dt
        if revealTime >= Self.revealDuration { outcome = isHit ? .won : .lost }
    }
}
