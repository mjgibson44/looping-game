import SwiftUI

enum MiniGameID: String, CaseIterable, Identifiable, Hashable {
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
    case reaction
    case flutter
    case picturePuzzle
    case echo
    case beatTap
    case marbleMaze

    var id: String { rawValue }
}

enum MiniGameResult: Equatable {
    case success
    case failure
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
    /// Add bonus seconds to the bank without ending the game (a bonus target hit, a perfect round).
    /// Call it the moment the bonus is earned; the HUD shows "+Ns" and plays the bonus sound.
    /// Only counts while the game is playing, so award a finishing bonus before calling `finish`.
    var bonus: @MainActor (TimeInterval) -> Void = { _ in }

    func makeRNG() -> SeededRNG { SeededRNG(seed: seed) }

    var tier: Tier { Tier(difficulty: difficulty) }
}

struct MiniGameDescriptor: Identifiable {
    let id: MiniGameID
    let title: String
    /// Seconds added to the time bank on success.
    let reward: TimeInterval
    let makeView: @MainActor (MiniGameContext) -> AnyView
}
