import CoreGraphics
import Foundation

/// One round: where the dot sits, and how round the circle around it must be.
struct PerfectCirclePuzzle: Equatable {
    /// The dot to draw around, on a 0...1 board (y down).
    let dot: CGPoint
    /// The roundness needed to win, 0...1 (see `PerfectCircleModel.roundness`).
    let threshold: Double

    /// "81%".
    static func percent(_ value: Double) -> String { "\(Int((value * 100 + 1e-9).rounded(.down)))%" }
}

enum PerfectCircleGenerator {
    // MARK: - Tier table (tune here)
    //
    // Roundness is 1 minus twice the average radial wobble, so a 10%-off oval (1.1 : 0.9) scores
    // about 87% and a 5%-off one about 94%.
    //
    // | Tier | Needs | Dot off centre |
    // |------|-------|----------------|
    // | 1    | 70%   | 0              |
    // | 2    | 76%   | up to 0.04     |
    // | 3    | 81%   | up to 0.06     |
    // | 4    | 85%   | up to 0.08     |
    // | 5    | 88%   | up to 0.10     |
    // | 6    | 90%   | up to 0.12     |
    struct Settings: Equatable {
        let threshold: Double
        /// The dot sits at most this far from the board's centre on each axis.
        let dotSpread: Double
    }

    static func settings(for tier: Tier) -> Settings {
        Settings(
            threshold: tier.pick(0.70, 0.76, 0.81, 0.85, 0.88, 0.90),
            dotSpread: tier.pick(0, 0.04, 0.06, 0.08, 0.10, 0.12)
        )
    }

    static func make(difficulty: Double, rng: inout SeededRNG) -> PerfectCirclePuzzle {
        let settings = settings(for: Tier(difficulty: difficulty))
        let x = 0.5 + (rng.unit() * 2 - 1) * settings.dotSpread
        let y = 0.5 + (rng.unit() * 2 - 1) * settings.dotSpread
        return PerfectCirclePuzzle(dot: CGPoint(x: x, y: y), threshold: settings.threshold)
    }
}
