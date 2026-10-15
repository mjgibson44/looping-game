import Foundation

/// One round of Spaceship Defense: when and where each asteroid appears, plus the gun tuning.
///
/// Geometry is in abstract units: the ship sits at the origin and the play area is a disc of
/// radius `playRadius` (1). Directions are expressed as an **aim** in 0...1, which is exactly the
/// slider value: 0 points up, 0.25 right, 0.5 down, 0.75 left, 1 up again (clockwise on screen).
struct SpaceshipDefensePuzzle: Equatable {
    struct Spawn: Equatable {
        /// Seconds from the start of the round.
        let time: Double
        /// Direction the asteroid comes from, as a slider value in 0..<1.
        let aim: Double
        /// Inward drift speed (units per second).
        let speed: Double
        /// Collision radius.
        let radius: Double
        /// Cosmetic: radius multipliers for a lumpy outline (not used for collisions).
        let shape: [Double]
        /// Cosmetic: rotation speed in radians per second.
        let spin: Double
    }

    let spawns: [Spawn]
    /// Seconds between automatic shots.
    let fireInterval: Double
    /// Bullet speed (units per second).
    let bulletSpeed: Double
    /// Bullets disappear once they are this far from the centre.
    let bulletRange: Double

    static let playRadius = 1.0
    static let shipRadius = 0.07
    static let bulletRadius = 0.025
    /// Assumed human slider speed used to guarantee survivable spawns: 1 slider width (360°) per second.
    static let assumedTurnRate = 1.0
    /// Extra slack added on top of the strict turn + fire + bullet-flight time between arrivals.
    static let reactionMargin = 0.15
    /// Minimum circular separation (as a fraction of a full turn) between consecutive asteroids.
    static let minSeparation = 0.08

    var count: Int { spawns.count }

    /// Distance an asteroid drifts from its spawn point until it touches the ship.
    static func travelDistance(radius: Double) -> Double {
        (playRadius + radius) - (shipRadius + radius)
    }

    /// Time at which the given spawn would hit the ship if left alone.
    func arrivalTime(of spawn: Spawn) -> Double {
        spawn.time + Self.travelDistance(radius: spawn.radius) / spawn.speed
    }

    /// The minimum gap between two consecutive arrivals so that a player turning at
    /// `assumedTurnRate` can always line up and destroy the second after dealing with the first.
    /// Uses the straight (non-wrapping) slider distance because the control is a linear slider.
    func requiredGap(from a: Double, to b: Double) -> Double {
        abs(b - a) / Self.assumedTurnRate + fireInterval + bulletRange / bulletSpeed + Self.reactionMargin
    }

    /// Screen-space heading in radians for an aim value (y axis pointing down, so this rotates clockwise).
    static func heading(forAim aim: Double) -> Double {
        -Double.pi / 2 + aim * 2 * Double.pi
    }

    /// Shortest separation between two aims on the circle, in turns (0...0.5).
    static func circularDistance(_ a: Double, _ b: Double) -> Double {
        let d = abs(a - b).truncatingRemainder(dividingBy: 1)
        return min(d, 1 - d)
    }
}

enum SpaceshipDefenseGenerator {
    /// Delay before the first asteroid appears.
    static let leadIn = 0.2
    static let fireInterval = 0.28
    static let bulletSpeed = 2.2
    static let bulletRange = 0.95

    struct Settings: Equatable {
        /// Asteroids in the round.
        let count: Int
        /// Inward drift speed (units per second).
        let speed: Double
        /// Typical spacing between spawns before the survivability constraint (`requiredGap`) is applied.
        let baseGap: Double
        /// Asteroid collision radius.
        let radius: Double
    }

    // MARK: - Tuning table (one row per difficulty tier)

    /// Per-tier settings. Edit here to tune.
    static func settings(for tier: Tier) -> Settings {
        //               asteroids  speed  base gap  radius
        tier.pick(
            /* tier 1 */ Settings(count: 8, speed: 0.33, baseGap: 0.75, radius: 0.088),
            /* tier 2 */ Settings(count: 9, speed: 0.36, baseGap: 0.65, radius: 0.085),
            /* tier 3 */ Settings(count: 10, speed: 0.39, baseGap: 0.55, radius: 0.080),
            /* tier 4 */ Settings(count: 12, speed: 0.42, baseGap: 0.45, radius: 0.072)
        )
    }

    static func settings(difficulty: Double) -> Settings {
        settings(for: Tier(difficulty: difficulty))
    }

    static func make(difficulty: Double, rng: inout SeededRNG) -> SpaceshipDefensePuzzle {
        let settings = settings(difficulty: difficulty)
        let n = settings.count
        let speed = settings.speed
        let radius = settings.radius
        let baseGap = settings.baseGap

        // Build with an empty spawn list first so `requiredGap` can use the gun tuning.
        let tuning = SpaceshipDefensePuzzle(
            spawns: [], fireInterval: fireInterval, bulletSpeed: bulletSpeed, bulletRange: bulletRange
        )

        var spawns: [SpaceshipDefensePuzzle.Spawn] = []
        var time = leadIn
        var previousAim = 0.0  // the ship starts pointing up
        for index in 0..<n {
            var aim = rng.unit()
            var attempts = 0
            while index > 0,
                  SpaceshipDefensePuzzle.circularDistance(aim, previousAim) < SpaceshipDefensePuzzle.minSeparation,
                  attempts < 100 {
                aim = rng.unit()
                attempts += 1
            }
            if index > 0 {
                let jittered = baseGap * (0.8 + 0.4 * rng.unit())
                time += max(jittered, tuning.requiredGap(from: previousAim, to: aim))
            }
            let shape = (0..<9).map { _ in 0.82 + 0.26 * rng.unit() }
            let spin = (rng.chance(0.5) ? 1.0 : -1.0) * (0.4 + 0.8 * rng.unit())
            spawns.append(.init(time: time, aim: aim, speed: speed, radius: radius, shape: shape, spin: spin))
            previousAim = aim
        }

        return SpaceshipDefensePuzzle(
            spawns: spawns, fireInterval: fireInterval, bulletSpeed: bulletSpeed, bulletRange: bulletRange
        )
    }
}
