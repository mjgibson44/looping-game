import Foundation

/// How a game gets harder in the Infinite style: it starts at tier 3 and steps up a tier every
/// `stepSeconds` of play to tier 6. Most games stay at tier 6 from then on; games that should keep
/// getting harder read `level` or `overdrive`, which carry on past it.
enum InfiniteRamp {
    static let startTier = Tier.three
    static let stepSeconds: TimeInterval = 10

    static func tier(at elapsed: TimeInterval) -> Tier {
        Tier(rawValue: min(level(at: elapsed), Tier.six.rawValue)) ?? .six
    }

    /// The level after `elapsed` seconds: the tier's number up to 6, then on up a step every
    /// `stepSeconds` with no top (7 at 40 s, 8 at 50 s...), for games that keep getting harder.
    static func level(at elapsed: TimeInterval) -> Int {
        startTier.rawValue + Int(max(0, elapsed) / stepSeconds)
    }

    /// Steps past tier 6 after `elapsed` seconds, continuous: 0 until tier 6 (30 s), then 1 for every
    /// further `stepSeconds`. Games scale their tier 6 settings by it to keep speeding up.
    static func overdrive(at elapsed: TimeInterval) -> Double {
        let sixAt = Double(Tier.six.rawValue - startTier.rawValue) * stepSeconds
        return max(0, elapsed - sixAt) / stepSeconds
    }
}

extension MiniGameID {
    /// The games that have an Infinite version, in the order the picker lists them.
    static let infiniteGames: [MiniGameID] = [
        .stacker, .iceColdBeer, .baseball, .islandGolf, .ski, .spaceshipDefense, .targetPractice, .jumper,
    ]
}
