import Foundation

/// One round of Spaceship Defense: when and where each asteroid appears, plus the gun tuning.
///
/// Geometry is in abstract units: the ship sits at the origin and the play area is a disc of
/// radius `playRadius` (1). Directions are expressed as an **aim** in 0..<1, a fraction of a turn:
/// 0 points up, 0.25 right, 0.5 down, 0.75 left (clockwise on screen).
struct SpaceshipDefensePuzzle: Equatable {
    struct Spawn: Equatable {
        /// Seconds from the start of the round.
        let time: Double
        /// Direction the asteroid comes from, as an aim in 0..<1.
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

    /// A small bonus rock that floats across a top corner of the field for a moment. Shooting it
    /// earns `bonusSeconds`; it never comes near the ship, so letting it go costs nothing.
    struct BonusRock: Equatable {
        /// It enters as asteroid number `appearsWith` (0-based) spawns.
        let appearsWith: Int
        /// Direction of the corner, as an aim in 0..<1 (near 0.125 top right or 0.875 top left).
        let aim: Double
        /// +1 drifts clockwise across the corner, −1 anticlockwise.
        let direction: Double
        /// Cosmetic: radius multipliers for a lumpy outline.
        let shape: [Double]
    }

    /// Infinite appends to this as it goes (see `SpaceshipDefenseGenerator.nextEndlessSpawn`).
    var spawns: [Spawn]
    var bonus: BonusRock? = nil
    /// Seconds between automatic shots.
    let fireInterval: Double
    /// Bullet speed (units per second).
    let bulletSpeed: Double
    /// Bullets disappear once they are this far from the centre.
    let bulletRange: Double

    static let playRadius = 1.0
    static let shipRadius = 0.07
    static let bulletRadius = 0.025
    /// Assumed human turning speed used to guarantee survivable spawns: 540° per second.
    static let assumedTurnRate = 1.5
    /// Extra slack added on top of the strict turn + fire + bullet-flight time between arrivals.
    static let reactionMargin = 0.1
    /// Minimum circular separation (as a fraction of a full turn) between consecutive asteroids.
    static let minSeparation = 0.08

    static let bonusRadius = 0.04
    /// The bonus rock crosses the field along a chord this far from the centre.
    static let bonusDistance = 0.8
    /// Seconds from entering the rim to leaving it.
    static let bonusDuration = 2.2
    static let bonusSeconds: TimeInterval = 2

    /// Half the length of the bonus rock's chord, from just outside the rim to just outside it again.
    static var bonusHalfChord: Double {
        ((playRadius + bonusRadius) * (playRadius + bonusRadius) - bonusDistance * bonusDistance).squareRoot()
    }

    /// Where the bonus rock is `age` seconds after it appears.
    func bonusPosition(age: Double) -> (x: Double, y: Double)? {
        guard let bonus, age >= 0, age <= Self.bonusDuration else { return nil }
        let heading = Self.heading(forAim: bonus.aim)
        let along = (age / Self.bonusDuration * 2 - 1) * Self.bonusHalfChord * bonus.direction
        return (
            cos(heading) * Self.bonusDistance - sin(heading) * along,
            sin(heading) * Self.bonusDistance + cos(heading) * along
        )
    }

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
    /// The ship turns either way, so this uses the shorter way round.
    func requiredGap(from a: Double, to b: Double) -> Double {
        Self.circularDistance(a, b) / Self.assumedTurnRate + fireInterval + bulletRange / bulletSpeed + Self.reactionMargin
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
    static let fireInterval = 0.22
    static let bulletSpeed = 3.0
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

    /// Per-tier settings. Edit here to tune. A round lasts about 0.75s per asteroid for a quick
    /// defender, so the counts stay low enough to finish inside the reward less 3s.
    static func settings(for tier: Tier) -> Settings {
        //               asteroids  speed  base gap  radius
        tier.pick(
            /* tier 1 */ Settings(count: 7, speed: 0.45, baseGap: 0.5, radius: 0.078),
            /* tier 2 */ Settings(count: 8, speed: 0.52, baseGap: 0.45, radius: 0.072),
            /* tier 3 */ Settings(count: 9, speed: 0.6, baseGap: 0.4, radius: 0.066),
            /* tier 4 */ Settings(count: 10, speed: 0.68, baseGap: 0.35, radius: 0.06),
            /* tier 5 */ Settings(count: 10, speed: 0.75, baseGap: 0.32, radius: 0.056),
            /* tier 6 */ Settings(count: 10, speed: 0.82, baseGap: 0.3, radius: 0.052)
        )
    }

    static func settings(difficulty: Double) -> Settings {
        settings(for: Tier(difficulty: difficulty))
    }

    /// With `bonuses` off (no time bank to pay into) there is no bonus rock; the asteroids are the same.
    static func make(difficulty: Double, rng: inout SeededRNG, bonuses: Bool = true) -> SpaceshipDefensePuzzle {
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

        // One bonus rock per round, early enough that there's time to go for it.
        let bonus = SpaceshipDefensePuzzle.BonusRock(
            appearsWith: Int.random(in: 1...max(1, n / 2), using: &rng),
            aim: (rng.chance(0.5) ? 0.125 : 0.875) + Double.lerp(-0.03, 0.03, rng.unit()),
            direction: rng.chance(0.5) ? 1 : -1,
            shape: (0..<7).map { _ in 0.8 + 0.3 * rng.unit() }
        )

        return SpaceshipDefensePuzzle(
            spawns: spawns, bonus: bonuses ? bonus : nil, fireInterval: fireInterval, bulletSpeed: bulletSpeed, bulletRange: bulletRange
        )
    }

    // MARK: - Infinite

    /// Infinite's extra slack on top of `requiredGap`, per tier, so the stream stays survivable for a
    /// long time even at tier 6 (the endless pace is set by these, as the base gaps are shorter).
    static func endlessMargin(for tier: Tier) -> Double {
        tier.pick(0.8, 0.7, 0.6, 0.45, 0.35, 0.25)
    }

    // Past tier 6 (`InfiniteRamp.overdrive`, +1 every 10 s from 30 s) the stream keeps getting harder:
    // per step the asteroids get a bit faster, smaller and closer together, each up to a ceiling.
    /// Speed added per overdrive step, as a share of tier 6's speed.
    static let overdriveSpeedStep = 0.03
    /// The fastest an asteroid gets. Slow enough that one appearing anywhere can still be reached
    /// from any heading and shot before it lands (`requiredGap(from: 0, to: 0.5)`), which the
    /// cleared-field skip-ahead relies on. Reached at about 79 s.
    static let maxEndlessSpeed = 0.94
    /// Radius taken off per overdrive step, down to `minEndlessRadius` (reached at 90 s).
    static let overdriveRadiusStep = 0.001
    static let minEndlessRadius = 0.046
    /// Margin taken off per overdrive step. It bottoms out at 0 (at 130 s), where arrivals are spaced
    /// by `requiredGap` alone, the same guarantee a normal round has: the hardest still survivable.
    static let overdriveMarginStep = 0.025

    /// Infinite's asteroid settings and extra arrival margin `elapsed` seconds into the round: the
    /// `InfiniteRamp` tier's up to tier 6, then harder with every overdrive step until the ceilings,
    /// which all hold from 130 s on.
    static func endlessSettings(at elapsed: TimeInterval) -> (settings: Settings, margin: Double) {
        let tier = InfiniteRamp.tier(at: elapsed)
        let base = settings(for: tier)
        let margin = endlessMargin(for: tier)
        let over = InfiniteRamp.overdrive(at: elapsed)
        guard over > 0 else { return (base, margin) }
        let settings = Settings(
            count: base.count,
            speed: min(base.speed * (1 + overdriveSpeedStep * over), maxEndlessSpeed),
            baseGap: base.baseGap,
            radius: max(base.radius - overdriveRadiusStep * over, minEndlessRadius)
        )
        return (settings, max(0, margin - overdriveMarginStep * over))
    }

    /// An empty endless round: no bonus rock, and spawns come from `nextEndlessSpawn`.
    static func endlessPuzzle() -> SpaceshipDefensePuzzle {
        SpaceshipDefensePuzzle(spawns: [], fireInterval: fireInterval, bulletSpeed: bulletSpeed, bulletRange: bulletRange)
    }

    /// The asteroid after `previous` in Infinite, with the speed, size and spacing of
    /// `endlessSettings(at: elapsed)`. Its arrival comes at least `requiredGap` plus that margin after
    /// the previous one's, so a stream of them (even across a change of speed) can always be shot
    /// down in order.
    static func nextEndlessSpawn(after previous: SpaceshipDefensePuzzle.Spawn?, elapsed: TimeInterval,
                                 rng: inout SeededRNG) -> SpaceshipDefensePuzzle.Spawn {
        let (settings, margin) = endlessSettings(at: elapsed)
        let tuning = endlessPuzzle()
        let previousAim = previous?.aim ?? 0  // the ship starts pointing up
        var aim = rng.unit()
        var attempts = 0
        while previous != nil,
              SpaceshipDefensePuzzle.circularDistance(aim, previousAim) < SpaceshipDefensePuzzle.minSeparation,
              attempts < 100 {
            aim = rng.unit()
            attempts += 1
        }
        var time = leadIn
        if let previous {
            let jittered = settings.baseGap * (0.8 + 0.4 * rng.unit())
            let travel = SpaceshipDefensePuzzle.travelDistance(radius: settings.radius) / settings.speed
            let arrival = tuning.arrivalTime(of: previous) + tuning.requiredGap(from: previousAim, to: aim) + margin
            time = max(previous.time + jittered, arrival - travel)
        }
        let shape = (0..<9).map { _ in 0.82 + 0.26 * rng.unit() }
        let spin = (rng.chance(0.5) ? 1.0 : -1.0) * (0.4 + 0.8 * rng.unit())
        return .init(time: time, aim: aim, speed: settings.speed, radius: settings.radius, shape: shape, spin: spin)
    }
}
