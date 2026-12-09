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
    // | Tier | Bar  | Quiet beats | Beat       | Within | Taps |
    // |------|------|-------------|------------|--------|------|
    // | 1    | 5–6  | 3–4         | 0.32–0.38s | 28%    | 1    |
    // | 2    | 6–7  | 4–5         | 0.31–0.37s | 26%    | 1    |
    // | 3    | 6–8  | 5–6         | 0.30–0.36s | 24%    | 2    |
    // | 4    | 7–8  | 6–7         | 0.29–0.35s | 22%    | 2    |
    // | 5    | 8    | 6–8         | 0.28–0.34s | 20%    | 2    |
    // | 6    | 8    | 7–8         | 0.27–0.33s | 18%    | 2    |
    //
    // Matt (2026-12-08): harder overall, so the windows are tighter, more beats go quiet and two taps start at tier 3.
    // Matt (2026-12-09): a lot faster, about 160–180 BPM at tier 1 up to 180–220 at tier 6.
    // "Quiet beats" is how many beats of the second bar go by unheard up to the last tap.
    struct Settings: Equatable {
        let beats: ClosedRange<Int>
        let quiet: ClosedRange<Int>
        /// Seconds between beats, in hundredths.
        let interval: ClosedRange<Double>
        let tolerance: Double
        let taps: Int
        let leadIn: Double
    }

    static func settings(for tier: Tier) -> Settings {
        tier.pick(
            Settings(beats: 5...6, quiet: 3...4, interval: 0.32...0.38, tolerance: 0.28, taps: 1, leadIn: 0.7),
            Settings(beats: 6...7, quiet: 4...5, interval: 0.31...0.37, tolerance: 0.26, taps: 1, leadIn: 0.5),
            Settings(beats: 6...8, quiet: 5...6, interval: 0.30...0.36, tolerance: 0.24, taps: 2, leadIn: 0.5),
            Settings(beats: 7...8, quiet: 6...7, interval: 0.29...0.35, tolerance: 0.22, taps: 2, leadIn: 0.5),
            Settings(beats: 8...8, quiet: 6...8, interval: 0.28...0.34, tolerance: 0.20, taps: 2, leadIn: 0.5),
            Settings(beats: 8...8, quiet: 7...8, interval: 0.27...0.33, tolerance: 0.18, taps: 2, leadIn: 0.5)
        )
    }

    static func make(difficulty: Double, rng: inout SeededRNG) -> KeepCountPuzzle {
        let s = settings(for: Tier(difficulty: difficulty))
        let beats = Int.random(in: s.beats, using: &rng)
        let quiet = min(beats, Int.random(in: s.quiet, using: &rng))
        // The last tap is on one of the bar's last three beats, and at least `quiet` beats in.
        let last = Int.random(in: max(quiet, beats - 2)...beats, using: &rng)
        let audible = last - quiet
        var targets = [last]
        if s.taps > 1 {
            // An earlier tap, in the quiet part, at least two beats before the last.
            let first = audible + 1, latest = last - 2
            if first <= latest { targets.insert(Int.random(in: first...latest, using: &rng), at: 0) }
        }
        let low = Int((s.interval.lowerBound * 100).rounded()), high = Int((s.interval.upperBound * 100).rounded())
        let interval = Double(Int.random(in: low...high, using: &rng)) / 100
        return KeepCountPuzzle(beats: beats, interval: interval, audible: audible, targets: targets,
                               tolerance: s.tolerance, leadIn: s.leadIn)
    }
}
