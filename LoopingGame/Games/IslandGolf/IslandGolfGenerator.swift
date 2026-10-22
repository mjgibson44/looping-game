import Foundation

/// One island-green par 3. Coordinates are in yards: the tee is at the origin and +y runs up the
/// hole (the view flips it so the green is at the top). Aim angles are in degrees, 0 straight up
/// the hole and positive to the right.
struct IslandGolfPuzzle: Equatable {
    struct Point: Equatable {
        var x: Double
        var y: Double

        func distance(to other: Point) -> Double { hypot(x - other.x, y - other.y) }
    }

    /// A bump on the green's outline: the radius is scaled by `1 + amplitude · sin(k·θ + phase)`.
    struct Lobe: Equatable {
        let k: Int
        let amplitude: Double
        let phase: Double
    }

    struct Club: Equatable {
        let name: String
        /// Carry at full power (yards).
        let yards: Double
    }

    let greenCenter: Point
    /// Mean radius of the green (yards).
    let greenRadius: Double
    let lobes: [Lobe]
    let pin: Point
    let club: Club
    /// Speed in mph and the compass heading it blows toward (0 = down the hole, 90 = right).
    let windSpeed: Double
    let windDirection: Double

    /// The clubs on offer, longest first (carry yards from retro-golf's bag).
    static let bag: [Club] = [
        Club(name: "3 Wood", yards: 225),
        Club(name: "5 Wood", yards: 205),
        Club(name: "4 Iron", yards: 190),
        Club(name: "5 Iron", yards: 180),
        Club(name: "6 Iron", yards: 170),
        Club(name: "7 Iron", yards: 160),
        Club(name: "8 Iron", yards: 145),
        Club(name: "9 Iron", yards: 130),
        Club(name: "Wedge", yards: 115),
    ]

    /// The bullseye around the pin: coming to rest inside it earns a bonus. Never smaller than about
    /// twice the cup, so it stays a real target on the small greens of the top tiers.
    var bullseyeRadius: Double { max(Self.cupRadius * 2.2, greenRadius * 0.25) }
    /// A ball that lands or rolls this close to the pin drops in for a hole in one (yards).
    static let cupRadius = 1.5

    func isInBullseye(_ p: Point) -> Bool { p.distance(to: pin) <= bullseyeRadius }

    var pinDistance: Double { hypot(pin.x, pin.y) }
    /// Aim (degrees) that points straight at the pin.
    var pinAim: Double { atan2(pin.x, pin.y) * 180 / Double.pi }

    /// The green's edge distance from its centre in a direction (radians, math convention).
    func greenRadius(at angle: Double) -> Double {
        greenRadius * lobes.reduce(1) { $0 + $1.amplitude * sin(Double($1.k) * angle + $1.phase) }
    }

    func isOnGreen(_ p: Point) -> Bool {
        let dx = p.x - greenCenter.x, dy = p.y - greenCenter.y
        return hypot(dx, dy) <= greenRadius(at: atan2(dy, dx))
    }

    /// How far the green's edge is from the pin, heading out through `p` (a point on the green).
    /// It searches outward from `p`, so the answer is never short of `p`'s own distance.
    func edgeDistance(fromPinThrough p: Point) -> Double {
        let d = p.distance(to: pin)
        guard d > 1e-9 else { return greenRadius }
        let ux = (p.x - pin.x) / d, uy = (p.y - pin.y) / d
        func on(_ t: Double) -> Bool { isOnGreen(Point(x: pin.x + ux * t, y: pin.y + uy * t)) }
        let stride = greenRadius * 0.02
        var inside = d, outside = d + stride
        while on(outside) && outside < d + greenRadius * 4 {
            inside = outside
            outside += stride
        }
        for _ in 0..<30 {
            let mid = (inside + outside) / 2
            if on(mid) { inside = mid } else { outside = mid }
        }
        return inside
    }

    /// Wind as a field vector in mph (x right, y up the hole).
    var windVector: Point {
        let r = windDirection * Double.pi / 180
        return Point(x: sin(r) * windSpeed, y: cos(r) * windSpeed)
    }
}

enum IslandGolfGenerator {
    struct Settings: Equatable {
        /// Tee-to-pin distance (yards).
        let distance: ClosedRange<Double>
        /// Mean green radius (yards).
        let greenRadius: Double
        /// Wind speed range (mph). Zero means calm.
        let wind: ClosedRange<Double>
        /// How far off straight-up the pin can sit (degrees), so the aim always needs a nudge.
        let pinAngle: ClosedRange<Double>
    }

    // MARK: - Tuning table (one row per difficulty tier)

    /// Per-tier settings. Edit here to tune.
    static func settings(for tier: Tier) -> Settings {
        //               distance     green  wind    pin angle
        tier.pick(
            /* tier 1 */ Settings(distance: 95...125, greenRadius: 14, wind: 0...0, pinAngle: 3...8),
            /* tier 2 */ Settings(distance: 110...145, greenRadius: 12.5, wind: 2...6, pinAngle: 3...9),
            /* tier 3 */ Settings(distance: 125...160, greenRadius: 11, wind: 4...9, pinAngle: 3...10),
            /* tier 4 */ Settings(distance: 140...175, greenRadius: 10, wind: 7...12, pinAngle: 3...10),
            /* tier 5 */ Settings(distance: 150...180, greenRadius: 9.2, wind: 9...14, pinAngle: 3...11),
            /* tier 6 */ Settings(distance: 155...182, greenRadius: 8.5, wind: 10...15, pinAngle: 3...12)
        )
    }

    static func settings(difficulty: Double) -> Settings {
        settings(for: Tier(difficulty: difficulty))
    }

    /// The club for a distance: the shortest one that carries at least 8% further, so the
    /// right swing is a little under full power. Falls back to the longest.
    static func club(forDistance yards: Double) -> IslandGolfPuzzle.Club {
        IslandGolfPuzzle.bag.last { $0.yards >= yards * 1.08 } ?? IslandGolfPuzzle.bag[0]
    }

    /// How far the shot plays once the wind along the line to the pin is counted (a headwind
    /// plays longer), using the same push as the shot physics.
    static func playsLike(distance: Double, aim: Double, windSpeed: Double, windDirection: Double) -> Double {
        let along = windSpeed * cos((windDirection - aim) * Double.pi / 180)
        let push = along * IslandGolfModel.windYardsPerMph * distance / IslandGolfModel.windReferenceYards
        return distance - push
    }

    static func make(difficulty: Double, rng: inout SeededRNG) -> IslandGolfPuzzle {
        make(tier: Tier(difficulty: difficulty), rng: &rng)
    }

    /// Infinite's green number `index` (0 first), drawn from the tier at the time it comes up. Each
    /// green has its own seed derived from the run's, so green 0 is the hole a normal round would get.
    static func infiniteGreen(seed: UInt64, index: Int, tier: Tier) -> IslandGolfPuzzle {
        var rng = SeededRNG(seed: seed &+ UInt64(index) &* 0xD1B5_4A32_D192_ED03)
        return make(tier: tier, rng: &rng)
    }

    static func make(tier: Tier, rng: inout SeededRNG) -> IslandGolfPuzzle {
        let settings = settings(for: tier)
        let distance = Double.lerp(settings.distance.lowerBound, settings.distance.upperBound, rng.unit())
        let side: Double = rng.chance(0.5) ? 1 : -1
        let angle = side * Double.lerp(settings.pinAngle.lowerBound, settings.pinAngle.upperBound, rng.unit())
        let radians = angle * Double.pi / 180
        let pin = IslandGolfPuzzle.Point(x: sin(radians) * distance, y: cos(radians) * distance)

        // The pin sits off-centre on the green, with the bullseye around it. It's at the back or a
        // side, never the front, so a ball landing short of it to roll up still lands on the green,
        // and close enough to the middle that the bullseye stays on the green.
        let r = settings.greenRadius
        let offsetAngle = Double.lerp(-15, 195, rng.unit()) * Double.pi / 180
        let offset = r * Double.lerp(0.28, 0.38, rng.unit())
        let center = IslandGolfPuzzle.Point(x: pin.x - cos(offsetAngle) * offset, y: pin.y - sin(offsetAngle) * offset)

        let lobes = [2, 3].map { k in
            IslandGolfPuzzle.Lobe(k: k, amplitude: Double.lerp(0.04, 0.1, rng.unit()), phase: rng.unit() * 2 * Double.pi)
        }

        let windSpeed = Double.lerp(settings.wind.lowerBound, settings.wind.upperBound, rng.unit()).rounded()
        // The 8 compass points, like retro-golf, so the arrow is easy to read.
        let windDirection = Double(Int.random(in: 0...7, using: &rng)) * 45
        let effective = playsLike(distance: distance, aim: angle, windSpeed: windSpeed, windDirection: windDirection)

        return IslandGolfPuzzle(
            greenCenter: center, greenRadius: r, lobes: lobes, pin: pin, club: club(forDistance: effective),
            windSpeed: windSpeed, windDirection: windDirection
        )
    }
}
