import Foundation

/// One round: a bar of `beats` is counted off out loud, then the bar starts again and goes quiet
/// after `audible` beats. The player keeps counting in their head and taps on each of `targets`.
struct KeepCountPuzzle: Equatable {
    /// Beats in a bar (4...8).
    let beats: Int
    /// Seconds between beats.
    let interval: Double
    /// Beats of the second bar still heard and shown before it goes quiet.
    let audible: Int
    /// The beats of the second bar to tap on, 1-based and ascending, all after `audible`.
    let targets: [Int]
    /// A tap must land within this share of a beat of its target, either side.
    let tolerance: Double
    /// Silence before the first beat.
    let leadIn: Double

    /// Seconds either side of a target a tap still counts.
    var halfWindow: Double { interval * tolerance }

    /// When beat `index` (0-based over both bars: 0..<beats is the first bar) sounds.
    func time(ofBeat index: Int) -> Double { leadIn + Double(index) * interval }

    /// When beat `beat` (1-based) of the second bar falls.
    func time(ofTarget beat: Int) -> Double { time(ofBeat: beats + beat - 1) }

    /// When the second bar starts.
    var secondBar: Double { time(ofBeat: beats) }

    /// Every beat that is heard, 0-based over both bars.
    var audibleCount: Int { beats + audible }

    /// The latest the round can run before the result shows: the last target's window closes.
    var lastMoment: Double { time(ofTarget: targets.last ?? beats) + halfWindow }

    /// "Tap on 8", "Tap on 5 and 8".
    var instruction: String {
        "Tap on " + targets.map(String.init).joined(separator: " and ")
    }
}

enum KeepCountGenerator {
    // MARK: - Tier table (tune here)
    //
    // | Tier | Bar  | Heard | Taps                  | Beat       | Within |
    // |------|------|-------|-----------------------|------------|--------|
    // | 1    | 5–6  | 2     | 1, on the last 2      | 0.30–0.35s | 30%    |
    // | 2    | 6–7  | 2     | 1, on the last 2      | 0.29–0.34s | 28%    |
    // | 3    | 8    | 2–3   | 2, both in beats 5–8  | 0.28–0.33s | 27%    |
    // | 4    | 8    | 2–3   | 2, both in beats 5–8  | 0.27–0.32s | 26%    |
    // | 5    | 8    | 2     | 2, both in beats 5–8  | 0.26–0.31s | 25%    |
    // | 6    | 8    | 2     | 2, both in beats 5–8  | 0.25–0.30s | 24%    |
    //
    // "Heard" is how many beats of the second bar still sound before it goes quiet. Matt's calls:
    // 2026-12-08: harder overall. 2026-12-09: much faster (about 170–240 BPM), the second bar always sounds
    // its first two beats so you hear where it starts again, and two taps are always both in beats 5–8.
    struct Settings: Equatable {
        let beats: ClosedRange<Int>
        /// Beats of the second bar heard before it goes quiet. At least 2.
        let heard: ClosedRange<Int>
        /// Seconds between beats, in hundredths.
        let interval: ClosedRange<Double>
        let tolerance: Double
        let taps: Int
        let leadIn: Double
    }

    /// With two taps, both are in these beats of the bar.
    static let twoTapBeats = 5...8

    static func settings(for tier: Tier) -> Settings {
        tier.pick(
            Settings(beats: 5...6, heard: 2...2, interval: 0.30...0.35, tolerance: 0.30, taps: 1, leadIn: 0.7),
            Settings(beats: 6...7, heard: 2...2, interval: 0.29...0.34, tolerance: 0.28, taps: 1, leadIn: 0.5),
            Settings(beats: 8...8, heard: 2...3, interval: 0.28...0.33, tolerance: 0.27, taps: 2, leadIn: 0.5),
            Settings(beats: 8...8, heard: 2...3, interval: 0.27...0.32, tolerance: 0.26, taps: 2, leadIn: 0.5),
            Settings(beats: 8...8, heard: 2...2, interval: 0.26...0.31, tolerance: 0.25, taps: 2, leadIn: 0.5),
            Settings(beats: 8...8, heard: 2...2, interval: 0.25...0.30, tolerance: 0.24, taps: 2, leadIn: 0.5)
        )
    }

    static func make(difficulty: Double, rng: inout SeededRNG) -> KeepCountPuzzle {
        let s = settings(for: Tier(difficulty: difficulty))
        let beats = Int.random(in: s.beats, using: &rng)
        let audible = Int.random(in: s.heard, using: &rng)
        let targets: [Int]
        if s.taps > 1 {
            // Two different beats in 5...8 (the bar is always 8 long when there are two taps).
            let range = max(twoTapBeats.lowerBound, audible + 1)...min(twoTapBeats.upperBound, beats)
            let first = Int.random(in: range.lowerBound...(range.upperBound - 1), using: &rng)
            let second = Int.random(in: (first + 1)...range.upperBound, using: &rng)
            targets = [first, second]
        } else {
            // One of the bar's last two beats.
            targets = [Int.random(in: (beats - 1)...beats, using: &rng)]
        }
        let low = Int((s.interval.lowerBound * 100).rounded()), high = Int((s.interval.upperBound * 100).rounded())
        let interval = Double(Int.random(in: low...high, using: &rng)) / 100
        return KeepCountPuzzle(beats: beats, interval: interval, audible: audible, targets: targets,
                               tolerance: s.tolerance, leadIn: s.leadIn)
    }
}
