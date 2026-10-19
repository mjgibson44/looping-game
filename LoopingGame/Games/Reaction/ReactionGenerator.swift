import Foundation

/// One round: when the real flash comes, how long the player has to tap it, and any decoy flashes
/// (which must not be tapped) before it. Times are seconds of game-loop time from the start.
struct ReactionPuzzle: Equatable {
    /// When the panel flashes for real.
    let flashTime: Double
    /// Seconds after the flash before the round is lost as too slow.
    let window: Double
    /// Start times of the decoy flashes, in order, all before `flashTime`.
    let decoys: [Double]
    /// How long each decoy stays up.
    let decoyDuration: Double

    /// The decoy showing at `time`, or nil.
    func decoy(at time: Double) -> Int? {
        decoys.firstIndex { time >= $0 && time < $0 + decoyDuration }
    }

    /// The last moment a tap still counts.
    var deadline: Double { flashTime + window }
}

enum ReactionGenerator {
    struct Settings: Equatable {
        /// Seconds the player has to tap after the real flash.
        let window: Double
        /// Decoy flashes before the real one (inclusive range).
        let decoys: ClosedRange<Int>
        let decoyDuration: Double
    }

    /// The real flash lands in this range, as the player was promised.
    static let earliestFlash: Double = 1.0
    static let latestFlash: Double = 3.0
    /// Nothing flashes before this, so the round never opens with a flash.
    static let quietStart: Double = 0.45
    /// Calm time between a decoy going away and the next flash.
    static let minGap: Double = 0.35

    // MARK: - Tuning table (one row per difficulty tier)

    /// Per-tier settings. Edit here to tune.
    static func settings(for tier: Tier) -> Settings {
        //               window   decoys   decoy seconds
        tier.pick(
            /* tier 1 */ Settings(window: 1.0, decoys: 0...0, decoyDuration: 0.45),
            /* tier 2 */ Settings(window: 0.9, decoys: 0...0, decoyDuration: 0.45),
            /* tier 3 */ Settings(window: 0.8, decoys: 0...1, decoyDuration: 0.45),
            /* tier 4 */ Settings(window: 0.75, decoys: 1...1, decoyDuration: 0.4),
            /* tier 5 */ Settings(window: 0.7, decoys: 1...2, decoyDuration: 0.35),
            /* tier 6 */ Settings(window: 0.65, decoys: 2...2, decoyDuration: 0.35)
        )
    }

    static func settings(difficulty: Double) -> Settings {
        settings(for: Tier(difficulty: difficulty))
    }

    static func make(difficulty: Double, rng: inout SeededRNG) -> ReactionPuzzle {
        let settings = settings(difficulty: difficulty)
        let count = Int.random(in: settings.decoys, using: &rng)
        let slot = settings.decoyDuration + minGap
        // Room for every decoy (and a calm gap) between the quiet start and the real flash.
        let earliest = max(earliestFlash, quietStart + Double(count) * slot)
        let flashTime = Double.lerp(earliest, latestFlash, rng.unit())

        // Split the time before the flash into one slot per decoy and put each one at a random
        // point inside its own slot, so decoys never overlap and never touch the real flash.
        var decoys: [Double] = []
        if count > 0 {
            let span = (flashTime - quietStart) / Double(count)
            for index in 0..<count {
                let slack = max(0, span - slot)
                decoys.append(quietStart + Double(index) * span + slack * rng.unit())
            }
        }
        return ReactionPuzzle(flashTime: flashTime, window: settings.window, decoys: decoys,
                              decoyDuration: settings.decoyDuration)
    }
}
