import Foundation

/// One tune to play back: the keys on the keyboard and the notes, as key indices from the left.
/// Key `i` plays `Sound.note(i)`, so the keyboard is always the lowest `keyCount` notes of the scale.
struct PianoPuzzle: Equatable {
    let keyCount: Int
    /// Key indices in 0..<keyCount, in playing order.
    let notes: [Int]
    /// Seconds from one note's start to the next.
    let noteDuration: Double

    /// Silence before the first note.
    static let leadIn: Double = 0.4
    /// Fraction of each note's slot that its key stays lit. The dark gap after it lets a repeated
    /// note read as two.
    static let litFraction: Double = 0.7

    var litDuration: Double { noteDuration * Self.litFraction }

    /// When note `index` starts.
    func onset(ofNote index: Int) -> Double {
        Self.leadIn + Double(index) * noteDuration
    }

    /// When the tune is over and the player can start.
    var playbackDuration: Double { onset(ofNote: notes.count) }

    /// The index (into `notes`) of the note lit at `time`, or nil in the lead-in, a gap or after the end.
    func litNote(at time: Double) -> Int? {
        guard time >= Self.leadIn else { return nil }
        let index = Int((time - Self.leadIn) / noteDuration)
        guard index < notes.count else { return nil }
        return time - onset(ofNote: index) < litDuration ? index : nil
    }
}

enum PianoGenerator {
    struct Settings: Equatable {
        let keys: Int
        let notes: Int
        let noteDuration: Double
    }

    /// The most keys any tier shows. More than this and the keys get too narrow to tap reliably on
    /// an iPhone, so the top tiers get harder through longer, faster tunes instead.
    static let maxKeys = 7

    // MARK: - Tuning table (one row per difficulty tier)

    /// Per-tier settings. Edit here to tune.
    static func settings(for tier: Tier) -> Settings {
        //               keys  notes  seconds per note
        tier.pick(
            /* tier 1 */ Settings(keys: 5, notes: 5, noteDuration: 0.55),
            /* tier 2 */ Settings(keys: 6, notes: 5, noteDuration: 0.5),
            /* tier 3 */ Settings(keys: 7, notes: 6, noteDuration: 0.45),
            /* tier 4 */ Settings(keys: 7, notes: 7, noteDuration: 0.4),
            /* tier 5 */ Settings(keys: 7, notes: 8, noteDuration: 0.37),
            /* tier 6 */ Settings(keys: 7, notes: 9, noteDuration: 0.34)
        )
    }

    static func settings(difficulty: Double) -> Settings {
        settings(for: Tier(difficulty: difficulty))
    }

    /// Random notes on the lowest `keys` keys, never the same note three times in a row.
    static func make(difficulty: Double, rng: inout SeededRNG) -> PianoPuzzle {
        let settings = settings(difficulty: difficulty)
        let keyCount = min(settings.keys, Sound.noteCount)
        var notes: [Int] = []
        while notes.count < settings.notes {
            let note = Int.random(in: 0..<keyCount, using: &rng)
            if notes.count >= 2, notes[notes.count - 1] == note, notes[notes.count - 2] == note { continue }
            notes.append(note)
        }
        return PianoPuzzle(keyCount: keyCount, notes: notes, noteDuration: settings.noteDuration)
    }
}
