import SwiftUI

enum MiniGameID: String, CaseIterable, Identifiable, Hashable, Codable {
    case cubeCount
    case memorySequence
    case gridMath
    case pictureSelect
    case stacker
    case tetrisPlacement
    case jumper
    case targetPractice
    case spotDifference
    case spaceshipDefense
    case iceColdBeer
    case roadCrossing
    case numberOrder
    case baseball
    case islandGolf
    case sandwich
    case pathfinder
    case piano
    case flashCount
    case gridMemory
    case ski
    case bricks
    case unscramble
    case flutter
    case echo
    case beatTap
    case ledges

    var id: String { rawValue }
}

enum MiniGameResult: Equatable {
    case success
    case failure
}

/// Rule changes the run's mode makes to a game. A game that has nothing to change ignores them.
struct MiniGameRules: Equatable {
    /// Bonus targets and finishing bonuses are offered. Off where there's no time bank to pay them
    /// into (the Lives style, Infinite, Duel): hide bonus targets and hints and never call `bonus`.
    var bonuses = true
    /// Lives Expert's harsher rules. Stacker: a block that reaches the far edge without being dropped
    /// loses. Ice Cold Beer: fire rises from the bottom and burns the ball if it catches it.
    var hardcore = false
    /// Expert difficulty (Timed or Lives, and Expert duels). Stacker: the block doesn't bounce back, so
    /// reaching the far edge without a drop loses (Infinite plays it this way too).
    var expert = false
    /// Infinite style: the game never ends in a win. It keeps going, getting harder over time
    /// (`InfiniteRamp`), until the player loses, and reports its score with `MiniGameContext.progress`.
    var infinite = false
    /// Points duel: the game is scored by how well it was played, not just won or lost. A game with
    /// its own measure (`PointsScoring.measure`) reports it with `MiniGameContext.score` right before
    /// it finishes, and may show a guide for it (a dot in the centre of each gate).
    var scored = false

    static let standard = MiniGameRules()
}

/// Everything a mini game receives from the run (or practice mode).
struct MiniGameContext {
    /// 0.0 (easiest) ... 1.0 (hardest). Games map this onto their own parameters.
    let difficulty: Double
    /// Seed for this round's puzzle. Use `makeRNG()` and never the system RNG for layout decisions.
    let seed: UInt64
    /// Report the outcome. Safe to call more than once; only the first call counts.
    let finish: @MainActor (MiniGameResult) -> Void
    /// Take time from the bank without ending the game.
    let penalize: @MainActor (TimeInterval) -> Void
    /// Earn bonus seconds without ending the game (a bonus target hit, a perfect round). Call it the
    /// moment the bonus is earned; it plays the bonus sound. The seconds are paid only if the game
    /// is then won, so award a finishing bonus before calling `finish(.success)`.
    var bonus: @MainActor (TimeInterval) -> Void = { _ in }
    var rules = MiniGameRules.standard
    /// Infinite style: report the score so far (rows stacked, gates passed, hits) whenever it changes.
    var progress: @MainActor (Int) -> Void = { _ in }
    /// Points duel: how well the game was played, 0...1, reported right before `finish`. On a win it's
    /// the quality of the win (1 is perfect); on a loss, how far the player got before losing.
    var score: @MainActor (Double) -> Void = { _ in }

    func makeRNG() -> SeededRNG { SeededRNG(seed: seed) }

    var tier: Tier { Tier(difficulty: difficulty) }

    /// The tier after `elapsed` seconds of play: `ctx.tier` normally, the Infinite ramp in Infinite.
    func tier(at elapsed: TimeInterval) -> Tier {
        rules.infinite ? InfiniteRamp.tier(at: elapsed) : tier
    }
}

struct MiniGameDescriptor: Identifiable {
    let id: MiniGameID
    let title: String
    /// Seconds added to the time bank on success.
    let reward: TimeInterval
    let makeView: @MainActor (MiniGameContext) -> AnyView
}
