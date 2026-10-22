import Foundation

/// One countdown: the seconds to count down in your head, and how close the stop must be.
struct InnerClockPuzzle: Equatable {
    /// Seconds, in tenths (3.4), never more than `InnerClockGenerator.maxTarget`.
    let target: Double
    /// The stop must land within this share of `target`, either side.
    let tolerance: Double

    var window: ClosedRange<Double> { target * (1 - tolerance)...target * (1 + tolerance) }

    /// "3s" or "3.4s".
    var targetText: String { InnerClockPuzzle.format(target, digits: 1) }

    /// Seconds with up to `digits` decimals, dropping a trailing ".0".
    static func format(_ seconds: Double, digits: Int) -> String {
        let text = String(format: "%.\(digits)f", seconds)
        return (text.hasSuffix(".0") ? String(text.dropLast(2)) : text) + "s"
    }
}

enum InnerClockGenerator {
    static let maxTarget = 5.0

    // MARK: - Tier table (tune here)
    //
    // | Tier | Target    | Within |
    // |------|-----------|--------|
    // | 1    | 2.0–3.5s  | 15%    |
    // | 2    | 2.0–4.0s  | 14%    |
    // | 3    | 2.5–4.5s  | 13%    |
    // | 4    | 2.5–5.0s  | 12%    |
    // | 5    | 3.0–5.0s  | 11%    |
    // | 6    | 3.0–5.0s  | 10%    |
    struct Settings: Equatable {
        let targets: ClosedRange<Double>
        let tolerance: Double
    }

    static func settings(for tier: Tier) -> Settings {
        Settings(
            targets: tier.pick(2.0...3.5, 2.0...4.0, 2.5...4.5, 2.5...5.0, 3.0...5.0, 3.0...5.0),
            tolerance: tier.pick(0.15, 0.14, 0.13, 0.12, 0.11, 0.10)
        )
    }

    static func make(difficulty: Double, rng: inout SeededRNG) -> InnerClockPuzzle {
        let settings = settings(for: Tier(difficulty: difficulty))
        // Whole tenths in the range.
        let low = Int((settings.targets.lowerBound * 10).rounded())
        let high = Int((min(settings.targets.upperBound, maxTarget) * 10).rounded())
        let tenths = Int.random(in: low...high, using: &rng)
        return InnerClockPuzzle(target: Double(tenths) / 10, tolerance: settings.tolerance)
    }
}
