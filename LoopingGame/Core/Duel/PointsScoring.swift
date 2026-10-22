import Foundation

/// How a game is scored in a Points duel. Every game is worth up to 100 points: a win scores
/// 50 to 100 by how well it was played, a loss 0 to 30 by how far the player got, so any win beats
/// any loss. See docs/DUEL_SCORING.md.
enum PointsScoring {
    enum Measure: Equatable {
        /// Faster is better: full marks at `parShare` of the reward, none at the reward.
        case speed
        /// The game reports its own quality with `ctx.score`.
        case own
        /// Half speed, half the game's own quality.
        case speedAndOwn
    }

    /// The measure a game is scored by, or nil for games left out of Points duels (their wins
    /// would all score the same).
    static func measure(for game: MiniGameID) -> Measure? {
        switch game {
        case .flashCount, .jumper, .ledges:
            nil
        case .cubeCount, .echo, .gridMath, .gridMemory, .memorySequence, .numberOrder, .piano,
             .pictureSelect, .sandwich, .spotDifference, .unscramble, .iceColdBeer, .roadCrossing:
            .speed
        case .pathfinder:
            .speedAndOwn
        case .baseball, .beatTap, .bricks, .tetrisPlacement, .flutter, .ski, .islandGolf, .spaceshipDefense,
             .stacker, .targetPractice, .deer, .innerClock:
            .own
        }
    }

    /// The games a Points duel draws from in a pack.
    static func games(in pack: GamePack) -> [MiniGameID] {
        pack.games.filter { measure(for: $0) != nil }
    }

    /// Finishing within this share of the reward is full marks for speed.
    static let parShare = 0.35

    /// 1 at or under par, falling to 0 at the reward time (the time a win must beat in a run).
    static func speedQuality(elapsed: TimeInterval, reward: TimeInterval) -> Double {
        let par = reward * parShare
        guard reward > par else { return 1 }
        return min(1, max(0, (reward - elapsed) / (reward - par)))
    }

    /// Points for one game. `reported` is what the game passed to `ctx.score`, if anything.
    static func points(for result: MiniGameResult, game: MiniGameDescriptor, tier: Tier,
                       elapsed: TimeInterval, reported: Double?) -> Int {
        let reported = reported.map { min(1, max(0, $0)) }
        switch result {
        case .failure:
            return Int((30 * (reported ?? 0)).rounded())
        case .success:
            let speed = speedQuality(elapsed: elapsed, reward: tier.reward(game.reward))
            let quality: Double
            switch measure(for: game.id) ?? .speed {
            case .speed: quality = speed
            case .own: quality = reported ?? 0.5
            case .speedAndOwn: quality = (speed + (reported ?? 0.5)) / 2
            }
            return 50 + Int((50 * quality).rounded())
        }
    }
}
