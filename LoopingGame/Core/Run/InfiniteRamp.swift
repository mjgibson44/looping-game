import Foundation

/// How a game gets harder in the Infinite style: it starts at tier 3, steps up a tier every
/// `stepSeconds` of play, and stays at tier 6 from then on.
enum InfiniteRamp {
    static let startTier = Tier.three
    static let stepSeconds: TimeInterval = 10

    static func tier(at elapsed: TimeInterval) -> Tier {
        let steps = Int(max(0, elapsed) / stepSeconds)
        return Tier(rawValue: min(startTier.rawValue + steps, Tier.six.rawValue)) ?? .six
    }
}

extension MiniGameID {
    /// The games that have an Infinite version, in the order the picker lists them.
    static let infiniteGames: [MiniGameID] = [
        .stacker, .iceColdBeer, .baseball, .islandGolf, .ski, .spaceshipDefense, .targetPractice, .jumper,
    ]
}
