import Foundation

/// One at-bat. Field coordinates are top-down and abstract: x 0...1 left to right, y 0...1 from
/// the pitcher (top) to the plate (bottom).
struct BaseballPuzzle: Equatable {
    struct Pitch: Equatable {
        enum Kind: Equatable { case fastball, changeup, curve }

        let kind: Kind
        /// Seconds of windup before the ball leaves the pitcher's hand. Varies so the release
        /// can't be timed from the start of the pitch.
        let windup: Double
        /// Seconds from release until the ball reaches the contact point.
        let travel: Double
        /// Sideways drift at the contact point (curveballs). Cosmetic: the swing covers the plate.
        let drift: Double

        /// Pitch-clock time at which the ball reaches the contact point.
        var arrival: Double { windup + travel }
    }

    /// Enough pitches for the longest possible at-bat (every hit but the last plus every strike).
    let pitches: [Pitch]
    /// Hits needed to win.
    let hitsNeeded: Int
    /// Strikes that end the at-bat.
    let strikesAllowed: Int
    /// The bat's contact moment must be within this many seconds of the ball's arrival.
    let window: Double

    static let releasePoint = (x: 0.5, y: 0.16)
    /// Where the bat meets the ball, just in front of the plate.
    static let contactY = 0.8
    static let plateY = 0.86
    /// The pitch is over once the ball reaches the catcher.
    static let catcherY = 0.98
}

enum BaseballGenerator {
    struct Settings: Equatable {
        let hitsNeeded: Int
        /// Seconds from release to the contact point for a fastball.
        let fastball: ClosedRange<Double>
        /// Share of pitches that are changeups, which travel `changeupFactor` times slower.
        let changeupChance: Double
        /// Share of pitches that curve sideways (cosmetic, but distracting).
        let curveChance: Double
        /// Timing window in seconds either side of perfect for a fair hit. Contact up to
        /// `BaseballModel.foulWindowFactor` times further off fouls the ball away.
        let window: Double
        /// Extra windup on the first pitch, to get oriented. That pitch is always a fastball.
        var firstWindup: Double = 0
    }

    static let strikesAllowed = 3
    static let windup = 0.45...0.85
    static let changeupFactor = 1.4
    static let curveDrift = 0.06...0.12

    // MARK: - Tuning table (one row per difficulty tier)

    /// Per-tier settings. Edit here to tune. Tiers 1 and 2 open with a slower windup and a fastball.
    static func settings(for tier: Tier) -> Settings {
        //               hits  fastball      changeups  curves  window
        tier.pick(
            /* tier 1 */ Settings(hitsNeeded: 1, fastball: 0.66...0.8, changeupChance: 0, curveChance: 0, window: 0.055,
                                  firstWindup: 0.8),
            /* tier 2 */ Settings(hitsNeeded: 1, fastball: 0.56...0.7, changeupChance: 0.25, curveChance: 0, window: 0.047,
                                  firstWindup: 0.5),
            /* tier 3 */ Settings(hitsNeeded: 1, fastball: 0.46...0.6, changeupChance: 0.35, curveChance: 0.3, window: 0.038),
            /* tier 4 */ Settings(hitsNeeded: 1, fastball: 0.4...0.52, changeupChance: 0.4, curveChance: 0.4, window: 0.034),
            /* tier 5 */ Settings(hitsNeeded: 1, fastball: 0.38...0.49, changeupChance: 0.45, curveChance: 0.45, window: 0.031),
            /* tier 6 */ Settings(hitsNeeded: 1, fastball: 0.37...0.46, changeupChance: 0.5, curveChance: 0.5, window: 0.028)
        )
    }

    static func settings(difficulty: Double) -> Settings {
        settings(for: Tier(difficulty: difficulty))
    }

    static func make(difficulty: Double, rng: inout SeededRNG) -> BaseballPuzzle {
        let settings = settings(difficulty: difficulty)
        let count = settings.hitsNeeded + strikesAllowed - 1
        var pitches = (0..<count).map { _ in pitch(settings, rng: &rng) }
        if settings.firstWindup > 0 {
            let first = pitches[0]
            let travel = first.kind == .changeup ? first.travel / changeupFactor : first.travel
            pitches[0] = .init(kind: .fastball, windup: first.windup + settings.firstWindup, travel: travel, drift: 0)
        }
        return BaseballPuzzle(
            pitches: pitches, hitsNeeded: settings.hitsNeeded, strikesAllowed: strikesAllowed, window: settings.window
        )
    }

    /// One pitch from a tier's settings.
    static func pitch(_ settings: Settings, rng: inout SeededRNG) -> BaseballPuzzle.Pitch {
        let windupTime = Double.lerp(Self.windup.lowerBound, Self.windup.upperBound, rng.unit())
        var travel = Double.lerp(settings.fastball.lowerBound, settings.fastball.upperBound, rng.unit())
        var kind = BaseballPuzzle.Pitch.Kind.fastball
        var drift = 0.0
        if rng.chance(settings.changeupChance) {
            kind = .changeup
            travel *= Self.changeupFactor
        } else if rng.chance(settings.curveChance) {
            kind = .curve
            drift = (rng.chance(0.5) ? 1 : -1) * Double.lerp(Self.curveDrift.lowerBound, Self.curveDrift.upperBound, rng.unit())
        }
        return .init(kind: kind, windup: windupTime, travel: travel, drift: drift)
    }
}
