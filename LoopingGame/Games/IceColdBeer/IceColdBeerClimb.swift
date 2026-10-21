import Foundation

/// One horizontal band of Infinite's endless board, `IceColdBeerClimb.bandHeight` tall. World y runs
/// upward from 0 at the bottom of the climb, with no top.
struct IceColdBeerBand: Equatable {
    typealias Point = IceColdBeerPuzzle.Point

    let index: Int
    /// World heights of the band's bottom and top edges.
    let y0: Double
    let y1: Double
    /// The tier the band's holes were laid out at.
    let tier: Tier
    /// Free-space margin kept around each of the band's holes' capture circles along the corridor.
    let clearance: Double
    let holes: [Point]
    /// The guaranteed way up: waypoints from where the corridor enters the band (at `y0`, where the
    /// band below's corridor left it) to where it leaves (at `y1`). No hole, in this band or the ones
    /// beside it, comes within its capture radius plus `clearance` of the straight lines between them.
    let corridor: [Point]

    /// How close the ball's centre may come to one of this band's holes in the path check.
    var keepOut: Double { IceColdBeerPuzzle.captureRadius + clearance }
}

/// Lays out Infinite's endless board band by band as the camera climbs, each band from the round's
/// seed and the band's index (never the system RNG), so both players of a duel get the same board.
///
/// A corridor random-walks up the board, two waypoints a band, each band's carrying on from the one
/// below. Holes are thrown in around it at the tier's spacing and keep the tier's clearance from it,
/// so every band is passable and joins the band below. A band's corridor is laid out a band ahead of
/// its holes, so the holes just below a join keep clear of the corridor above it too.
///
/// Bands get denser with height, through the same per-tier table as the normal board. The tier is the
/// Infinite ramp's at the moment a player climbing at a steady `pace` reaches the band: tier 3 at the
/// start up to tier 6 from `pace * 30` units up (score 36). It goes by height rather than by the clock
/// so the board is the same whoever plays it; the fire still follows the clock.
struct IceColdBeerClimb: Equatable {
    typealias Point = IceColdBeerPuzzle.Point

    static let bandHeight = 0.5
    static let waypointsPerBand = 2
    /// The steady climb (units/s) that sets which tier a height is laid out at. A little faster than the
    /// fire, which a player has to outclimb.
    static let pace = 0.12
    /// Corridor waypoints stay this far in from the rails...
    static let corridorX = 0.14...0.86
    /// ...and step this far sideways from one to the next, so the way up wanders and needs tilting.
    static let corridorStep = 0.05...0.35
    /// Holes keep this much extra room from the corridor, so the path check's grid (one cell apart)
    /// always finds a way along it.
    static let corridorMargin = IceColdBeerGenerator.cell
    /// The height of the normal board's hole area, whose hole count per tier sets a band's density.
    static let boardHoleSpan = (IceColdBeerPuzzle.height - 0.06) - IceColdBeerPuzzle.holeFloor

    let seed: UInt64
    /// Where the ball starts along the bar.
    let startX: Double
    /// The bands laid out and not yet dropped, bottom to top.
    private(set) var bands: [IceColdBeerBand] = []
    /// Bands laid out so far.
    private(set) var count = 0
    /// The top band laid out (kept for the next band's spacing even once dropped).
    private var lastBand: IceColdBeerBand?
    /// The corridor through the next band to lay out.
    private var nextCorridor: [Point]

    init(seed: UInt64) {
        self.seed = seed
        var rng = SeededRNG(seed: Self.mix(seed, index: 0, salt: 0x57A2_7000))
        startX = Double.lerp(0.25, 0.75, rng.unit())
        nextCorridor = Self.corridor(seed: seed, index: 0, from: Point(x: startX, y: 0))
    }

    /// The top of the board laid out so far.
    var topY: Double { Double(count) * Self.bandHeight }

    /// Every hole in the bands held now.
    var holes: [Point] { bands.flatMap(\.holes) }

    /// The tier the band starting at height `y` is laid out at.
    static func tier(atHeight y: Double) -> Tier {
        InfiniteRamp.tier(at: max(0, y) / pace)
    }

    /// Lays out bands until the board reaches `y`.
    mutating func layOut(through y: Double) {
        while topY < y { layOutNext() }
    }

    /// Drops the bands wholly below `y`.
    mutating func drop(below y: Double) {
        bands.removeAll { $0.y1 < y }
    }

    private mutating func layOutNext() {
        let above = Self.corridor(seed: seed, index: count + 1, from: nextCorridor.last!)
        let band = Self.band(seed: seed, index: count, corridor: nextCorridor, below: lastBand, above: above)
        bands.append(band)
        lastBand = band
        nextCorridor = above
        count += 1
    }

    // MARK: - Generation

    /// A well-mixed seed for band `index`'s corridor or holes (`salt` keeps the two streams apart).
    static func mix(_ seed: UInt64, index: Int, salt: UInt64) -> UInt64 {
        var rng = SeededRNG(seed: seed ^ salt ^ (UInt64(index + 1) &* 0xD1B5_4A32_D192_ED03))
        return rng.next()
    }

    /// Band `index`'s corridor: `entry` (on the band's bottom edge) and a waypoint every half band,
    /// each a random step sideways from the last, turning back where it would leave `corridorX`.
    static func corridor(seed: UInt64, index: Int, from entry: Point) -> [Point] {
        var rng = SeededRNG(seed: mix(seed, index: index, salt: 0xC0_441D_0200))
        let y0 = Double(index) * bandHeight
        var points = [entry]
        var x = entry.x
        for j in 1...waypointsPerBand {
            let step = Double.lerp(corridorStep.lowerBound, corridorStep.upperBound, rng.unit())
            var direction: Double = rng.chance(0.5) ? 1 : -1
            if !corridorX.contains(x + direction * step) { direction = -direction }
            x = min(max(x + direction * step, corridorX.lowerBound), corridorX.upperBound)
            points.append(Point(x: x, y: y0 + bandHeight * Double(j) / Double(waypointsPerBand)))
        }
        return points
    }

    /// Band `index`'s holes around `corridor`, keeping clear of the corridors of the bands `below` and
    /// `above` it too, and spaced from the holes below.
    static func band(
        seed: UInt64, index: Int, corridor: [Point], below: IceColdBeerBand?, above: [Point]
    ) -> IceColdBeerBand {
        let y0 = Double(index) * bandHeight
        let y1 = y0 + bandHeight
        let tier = tier(atHeight: y0)
        let settings = IceColdBeerGenerator.settings(for: tier)
        let count = Int((Double(settings.holeCount) * bandHeight / boardHoleSpan).rounded())
        let keepOut = IceColdBeerPuzzle.captureRadius + settings.clearance + corridorMargin
        let route = (below?.corridor ?? []) + corridor + above
        let xRange = 0.06...(IceColdBeerPuzzle.width - 0.06)
        // The first band leaves the start area clear, like the normal board.
        let floor = index == 0 ? IceColdBeerPuzzle.holeFloor : y0
        var rng = SeededRNG(seed: mix(seed, index: index, salt: 0x401E_5000))

        var placed = below?.holes ?? []
        var holes: [Point] = []
        func accept(_ p: Point) -> Bool {
            guard xRange.contains(p.x), p.y >= floor, p.y < y1 else { return false }
            guard placed.allSatisfy({ $0.distance(to: p) >= settings.minSpacing }) else { return false }
            for i in route.indices.dropFirst() where distance(p, toSegment: route[i - 1], route[i]) < keepOut {
                return false
            }
            placed.append(p)
            holes.append(p)
            return true
        }

        // Blockers on the straight line from where the corridor enters the band to where it leaves,
        // so cutting the corner rarely works.
        let entry = corridor.first!, exit = corridor.last!
        for k in 0..<settings.blockers {
            let f = (Double(k) + 0.5) / Double(settings.blockers)
            for _ in 0..<20 {
                let p = Point(
                    x: Double.lerp(entry.x, exit.x, f) + (rng.unit() - 0.5) * 0.08,
                    y: Double.lerp(entry.y, exit.y, f) + (rng.unit() - 0.5) * 0.08
                )
                if accept(p) { break }
            }
        }
        var attempts = 0
        while holes.count < count, attempts < 1500 {
            attempts += 1
            _ = accept(Point(
                x: Double.lerp(xRange.lowerBound, xRange.upperBound, rng.unit()),
                y: Double.lerp(floor, y1, rng.unit())
            ))
        }
        return IceColdBeerBand(
            index: index, y0: y0, y1: y1, tier: tier, clearance: settings.clearance, holes: holes, corridor: corridor
        )
    }

    static func distance(_ p: Point, toSegment a: Point, _ b: Point) -> Double {
        let dx = b.x - a.x, dy = b.y - a.y
        let length2 = dx * dx + dy * dy
        let t = length2 > 0 ? min(max(((p.x - a.x) * dx + (p.y - a.y) * dy) / length2, 0), 1) : 0
        return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
    }

    // MARK: - Path check

    /// The grid search of `IceColdBeerGenerator.gridPath` over consecutive `bands` stitched together,
    /// from `origin` to `goal`, keeping the ball's centre each hole's band's `keepOut` from it.
    static func path(through bands: [IceColdBeerBand], from origin: Point, to goal: Point) -> [Point]? {
        guard let first = bands.first, let last = bands.last else { return nil }
        let byIndex = Dictionary(uniqueKeysWithValues: bands.map { ($0.index, $0) })
        let margin = IceColdBeerGenerator.sideMargin
        return IceColdBeerGenerator.gridPath(
            x: margin...(IceColdBeerPuzzle.width - margin),
            y: max(first.y0, IceColdBeerPuzzle.barMin)...last.y1,
            from: origin, to: goal
        ) { p in
            let index = Int(p.y / bandHeight)
            for i in (index - 1)...(index + 1) {
                guard let band = byIndex[i] else { continue }
                if band.holes.contains(where: { $0.distance(to: p) < band.keepOut }) { return false }
            }
            return true
        }
    }
}
