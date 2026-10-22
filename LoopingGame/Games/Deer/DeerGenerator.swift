import Foundation

/// One drive: when the deer jumps out, how long there is to brake, and which verge it comes from.
struct DeerPuzzle: Equatable {
    /// Seconds of driving before the deer appears.
    let deerAt: Double
    /// Seconds from the deer appearing to it reaching the car: the time there is to react.
    let window: Double
    /// The deer runs in from the left; otherwise from the right.
    let fromLeft: Bool
}

enum DeerGenerator {
    // MARK: - Tier table (tune here)
    //
    // | Tier | Reaction window |
    // |------|-----------------|
    // | 1    | 350ms           |
    // | 2    | 325ms           |
    // | 3    | 300ms           |
    // | 4    | 275ms           |
    // | 5    | 250ms           |
    // | 6    | 230ms           |
    //
    // The car drives faster as the window shrinks (the deer always appears the same distance
    // ahead), so the higher tiers look harder too.
    static func window(for tier: Tier) -> Double {
        tier.pick(0.35, 0.325, 0.3, 0.275, 0.25, 0.23)
    }

    /// Seconds of driving before the deer, so the moment can't be anticipated.
    static let delay: ClosedRange<Double> = 1.0...3.2

    static func make(difficulty: Double, rng: inout SeededRNG) -> DeerPuzzle {
        DeerPuzzle(
            deerAt: Double.lerp(delay.lowerBound, delay.upperBound, rng.unit()),
            window: window(for: Tier(difficulty: difficulty)),
            fromLeft: rng.chance(0.5)
        )
    }
}
