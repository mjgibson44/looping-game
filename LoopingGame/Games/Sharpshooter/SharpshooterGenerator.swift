import Foundation

/// One round of Sharpshooter: the targets in the order they pop up, and the round's limits.
///
/// The range is a square in abstract units, 0...1 across and down (y down), with the crosshair
/// starting in the middle. Each target comes with a few candidate spots; the model puts it on the
/// first one that is clear of the targets already up and of the crosshair, so targets never overlap
/// when they appear.
struct SharpshooterPuzzle: Equatable {
    struct Target: Equatable {
        /// Where it may appear, best first.
        let spots: [CGPoint]
        /// Drift in units per second (it bounces off the range's edges).
        let velocity: CGPoint
    }

    /// A small bonus target that shows for a moment after the `afterHits`-th hit.
    struct Bonus: Equatable {
        let afterHits: Int
        let spots: [CGPoint]
    }

    let targets: [Target]
    /// How many targets are up at once. Hitting one brings up the next.
    let visible: Int
    let radius: Double
    /// Shots beyond one per target. Running short of shots for the targets left loses.
    let spareShots: Int
    /// Seconds on the clock.
    let timeLimit: Double
    /// The clock waits this long, or until the first move or shot, before it starts.
    let grace: Double
    var bonus: Bonus? = nil

    var count: Int { targets.count }
    var shots: Int { count + spareShots }

    static let crosshairStart = CGPoint(x: 0.5, y: 0.5)
    /// Crosshair speed at full stick, in units per second.
    static let aimSpeed = 1.6
    /// The crosshair's centre stays this far inside the range's edges, so it never leaves it.
    static let crosshairMargin = 0.04
    /// A new target keeps this far from the crosshair, so it is never already in the sights.
    static let minFromCrosshair = 0.22
    /// Space left between two targets' rims.
    static let gap = 0.06
    static let bonusRadius = 0.045
    static let bonusDuration = 2.0
    static let bonusSeconds: TimeInterval = 2
    /// Candidate spots per target.
    static let spotCount = 8
}

enum SharpshooterGenerator {
    struct Settings: Equatable {
        let count: Int
        let visible: Int
        let radius: Double
        /// Target drift speed (units per second); 0 is still.
        let speed: Double
        let spareShots: Int
        let timeLimit: Double
        var grace: Double = 0
    }

    // MARK: - Tuning table (one row per difficulty tier)

    /// Per-tier settings. A round lasts at most `grace + timeLimit`, which stays inside the reward
    /// less 3s. Tiers 1 and 2 hold the clock until the player first moves or fires (`grace`).
    static func settings(for tier: Tier) -> Settings {
        tier.pick(
            /* tier 1 */ Settings(count: 5, visible: 1, radius: 0.09, speed: 0, spareShots: 3, timeLimit: 7, grace: 1),
            /* tier 2 */ Settings(count: 6, visible: 2, radius: 0.08, speed: 0, spareShots: 3, timeLimit: 7.4, grace: 0.6),
            /* tier 3 */ Settings(count: 6, visible: 2, radius: 0.074, speed: 0.08, spareShots: 2, timeLimit: 8),
            /* tier 4 */ Settings(count: 6, visible: 3, radius: 0.068, speed: 0.12, spareShots: 2, timeLimit: 8),
            /* tier 5 */ Settings(count: 7, visible: 3, radius: 0.062, speed: 0.16, spareShots: 2, timeLimit: 8),
            /* tier 6 */ Settings(count: 7, visible: 3, radius: 0.056, speed: 0.2, spareShots: 1, timeLimit: 8)
        )
    }

    static func settings(difficulty: Double) -> Settings {
        settings(for: Tier(difficulty: difficulty))
    }

    /// With `bonuses` off there is no bonus target; the rest of the round is the same.
    static func make(difficulty: Double, rng: inout SeededRNG, bonuses: Bool = true) -> SharpshooterPuzzle {
        let s = settings(difficulty: difficulty)
        var targets: [SharpshooterPuzzle.Target] = []
        for _ in 0..<s.count {
            let spots = spots(radius: s.radius, rng: &rng)
            let angle = rng.unit() * 2 * .pi
            targets.append(.init(spots: spots, velocity: CGPoint(x: cos(angle) * s.speed, y: sin(angle) * s.speed)))
        }
        let bonus = SharpshooterPuzzle.Bonus(
            afterHits: Int.random(in: 1...max(1, s.count / 2), using: &rng),
            spots: spots(radius: SharpshooterPuzzle.bonusRadius, rng: &rng)
        )
        return SharpshooterPuzzle(
            targets: targets, visible: s.visible, radius: s.radius, spareShots: s.spareShots,
            timeLimit: s.timeLimit, grace: s.grace, bonus: bonuses ? bonus : nil
        )
    }

    /// Random spots that keep a target of `radius` inside the range.
    private static func spots(radius: Double, rng: inout SeededRNG) -> [CGPoint] {
        let lo = radius + 0.02
        let hi = 1 - lo
        return (0..<SharpshooterPuzzle.spotCount).map { _ in
            CGPoint(x: lo + (hi - lo) * rng.unit(), y: lo + (hi - lo) * rng.unit())
        }
    }
}
