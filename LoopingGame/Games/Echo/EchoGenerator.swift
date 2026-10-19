import Foundation

/// One sequence to echo back on the four pads (0 top-left, 1 top-right, 2 bottom-left, 3 bottom-right).
struct EchoPuzzle: Equatable {
    static let padCount = 4
    /// The `Sound.note` each pad plays: C, E, G and the C above, well apart so each pad is easy to hear.
    static let padNotes = [0, 2, 4, 7]

    /// Pad indices in playing order.
    let sequence: [Int]
    /// Seconds from one step's start to the next.
    let stepDuration: Double

    /// Silence before the first step.
    static let leadIn: Double = 0.3
    /// Fraction of each step's slot that its pad stays lit. The dark gap after it lets a repeated
    /// pad read as two.
    static let litFraction: Double = 0.65

    var litDuration: Double { stepDuration * Self.litFraction }

    /// When step `index` starts.
    func onset(ofStep index: Int) -> Double {
        Self.leadIn + Double(index) * stepDuration
    }

    /// When the sequence is over and the player can start.
    var playbackDuration: Double { onset(ofStep: sequence.count) }

    /// The index (into `sequence`) of the step lit at `time`, or nil in the lead-in, a gap or after the end.
    func litStep(at time: Double) -> Int? {
        guard time >= Self.leadIn else { return nil }
        let index = Int((time - Self.leadIn) / stepDuration)
        guard index < sequence.count else { return nil }
        return time - onset(ofStep: index) < litDuration ? index : nil
    }
}

enum EchoGenerator {
    struct Settings: Equatable {
        let length: Int
        let stepDuration: Double
    }

    // MARK: - Tuning table (one row per difficulty tier)

    /// Per-tier settings. Edit here to tune.
    static func settings(for tier: Tier) -> Settings {
        //               steps  seconds per step
        tier.pick(
            /* tier 1 */ Settings(length: 5, stepDuration: 0.40),
            /* tier 2 */ Settings(length: 6, stepDuration: 0.38),
            /* tier 3 */ Settings(length: 6, stepDuration: 0.35),
            /* tier 4 */ Settings(length: 7, stepDuration: 0.33),
            /* tier 5 */ Settings(length: 7, stepDuration: 0.31),
            /* tier 6 */ Settings(length: 8, stepDuration: 0.29)
        )
    }

    static func settings(difficulty: Double) -> Settings {
        settings(for: Tier(difficulty: difficulty))
    }

    /// Random pads, never the same pad three times in a row.
    static func make(difficulty: Double, rng: inout SeededRNG) -> EchoPuzzle {
        let settings = settings(difficulty: difficulty)
        var sequence: [Int] = []
        while sequence.count < settings.length {
            let pad = Int.random(in: 0..<EchoPuzzle.padCount, using: &rng)
            if sequence.count >= 2, sequence[sequence.count - 1] == pad, sequence[sequence.count - 2] == pad { continue }
            sequence.append(pad)
        }
        return EchoPuzzle(sequence: sequence, stepDuration: settings.stepDuration)
    }
}
