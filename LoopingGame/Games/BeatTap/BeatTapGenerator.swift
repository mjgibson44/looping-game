import Foundation

/// One tile to tap. Its centre reaches the bottom of the lanes at `time` (seconds of song time);
/// it can be tapped anywhere on it while it's on screen.
struct BeatTapNote: Equatable {
    let time: Double
    /// Also the note it plays when hit: `BeatTapChart.laneNotes[lane]`.
    let lane: Int
    /// The one bonus note, worth extra seconds when hit.
    let isGold: Bool
}

/// A short song: notes sorted by time (then lane), plus how it plays.
struct BeatTapChart: Equatable {
    static let laneCount = 4
    /// Each lane plays one note of a D major 7th chord, low to high: D4, F♯4, A4, C♯5 (MIDI).
    static let laneNotes = [62, 66, 69, 73]

    let notes: [BeatTapNote]
    /// Seconds a point takes to scroll from the top of the lanes to the bottom.
    let lookAhead: Double
    /// Seconds of song time one tile spans (its height on screen is `tileLength / lookAhead` of a lane).
    let tileLength: Double
    /// Misses the player can take; the last one loses.
    let hearts: Int
    /// Seconds between rhythm slots, and when the first slot reaches the hit line: the beat grid.
    var beat: Double = 0.5
    var firstBeat: Double = 0

    /// When the last tile has been judged at the latest: it has scrolled fully off the bottom.
    var endTime: Double { (notes.last?.time ?? 0) + tileLength / 2 }
}

enum BeatTapGenerator {
    struct Settings: Equatable {
        /// Seconds between rows. Every row has a tile.
        let beat: Double
        /// Chance that a note is a two-lane chord.
        let chordChance: Double
        let lookAhead: Double
        let hearts: Int
    }

    /// A tile spans this share of a beat, so tiles fill their rows of the grid with a small gap.
    static let tileFraction = 0.9

    /// The whole round, from the first frame to reporting the win, fits in this many seconds.
    static let songLength: Double = 8
    /// The view waits this long after the last note before reporting the win.
    static let finishDelay: Double = 0.4
    /// Silence before the first note starts falling.
    static let leadIn: Double = 0.3
    /// Two notes in the same lane are at least this far apart, so a lane is never hammered.
    static let minSameLaneGap: Double = 0.3

    // MARK: - Tuning table (one row per difficulty tier)

    /// Per-tier settings. Edit here to tune.
    static func settings(for tier: Tier) -> Settings {
        // A row is `beat / lookAhead` of the lane tall (about a quarter); `lookAhead` is the time a
        // tile takes to cross the lanes.
        // One heart everywhere: any miss (a stray tap or a tile let through) loses.
        //               beat  chords  scroll  hearts
        tier.pick(
            /* tier 1 */ Settings(beat: 0.26, chordChance: 0.08, lookAhead: 1.06, hearts: 1),
            /* tier 2 */ Settings(beat: 0.24, chordChance: 0.12, lookAhead: 1.0, hearts: 1),
            /* tier 3 */ Settings(beat: 0.22, chordChance: 0.16, lookAhead: 0.92, hearts: 1),
            /* tier 4 */ Settings(beat: 0.21, chordChance: 0.2, lookAhead: 0.86, hearts: 1),
            /* tier 5 */ Settings(beat: 0.195, chordChance: 0.25, lookAhead: 0.8, hearts: 1),
            /* tier 6 */ Settings(beat: 0.18, chordChance: 0.3, lookAhead: 0.76, hearts: 1)
        )
    }

    static func settings(difficulty: Double) -> Settings {
        settings(for: Tier(difficulty: difficulty))
    }

    /// A melody on a steady rhythm, one tile on every row: a random walk across the chord's lanes
    /// that ends on D, with (on higher tiers) a harmony note a fifth away (D with A, F♯ with C♯).
    static func make(difficulty: Double, rng: inout SeededRNG) -> BeatTapChart {
        let s = settings(difficulty: difficulty)
        let tileLength = s.beat * tileFraction
        // The first tile starts just above the lanes; the last one leaves the bottom in time.
        let firstTime = leadIn + s.lookAhead + tileLength / 2
        let lastTime = songLength - finishDelay - tileLength / 2
        let slotCount = Int(((lastTime - firstTime) / s.beat).rounded(.down)) + 1

        var notes: [BeatTapNote] = []
        var laneFreeAt = Array(repeating: -Double.infinity, count: BeatTapChart.laneCount)
        let lanes = 0..<BeatTapChart.laneCount
        var lane = Int.random(in: 1...2, using: &rng)
        let steps = [-2, -1, -1, 0, 1, 1, 2]

        func fits(_ l: Int, at time: Double) -> Bool {
            lanes.contains(l) && time >= laneFreeAt[l]
        }
        func place(_ l: Int, at time: Double) {
            notes.append(BeatTapNote(time: time, lane: l, isGold: false))
            laneFreeAt[l] = time + minSameLaneGap
        }

        for slot in 0..<slotCount {
            let time = firstTime + Double(slot) * s.beat
            let isFirst = slot == 0, isLast = slot == slotCount - 1
            // Next melody note: a small step, reflected off the outer lanes. The last note resolves
            // to D when its lane is free.
            let top = lanes.upperBound - 1
            var candidates = steps.shuffled(using: &rng).map { step -> Int in
                let l = lane + step
                return l < 0 ? -l : (l > top ? 2 * top - l : l)
            }
            if isLast { candidates.insert(0, at: 0) }
            if isFirst { candidates.insert(lane, at: 0) }
            // Every row gets a tile: if no melody step is free, the free lane nearest the last one.
            // A lane is only blocked by the row before (beats are longer than half the same-lane
            // gap), and that row holds at most two tiles, so a lane is always free.
            let fallback = lanes.filter { fits($0, at: time) }.sorted { abs($0 - lane) < abs($1 - lane) }
            guard let next = candidates.first(where: { fits($0, at: time) }) ?? fallback.first else { continue }
            lane = next
            place(next, at: time)
            if !isFirst, rng.chance(s.chordChance) {
                let harmony = (next + 2) % BeatTapChart.laneCount
                if fits(harmony, at: time) { place(harmony, at: time) }
            }
        }
        notes.sort { ($0.time, $0.lane) < ($1.time, $1.lane) }

        // One gold note: a lone note in the middle third of the song.
        let middle = notes.indices.filter { index in
            let note = notes[index]
            let alone = !notes.contains { $0.time == note.time && $0.lane != note.lane }
            return alone && index >= notes.count / 3 && index < notes.count * 2 / 3
        }
        if let gold = middle.randomElement(using: &rng) {
            let note = notes[gold]
            notes[gold] = BeatTapNote(time: note.time, lane: note.lane, isGold: true)
        }
        return BeatTapChart(notes: notes, lookAhead: s.lookAhead, tileLength: tileLength, hearts: s.hearts,
                            beat: s.beat, firstBeat: firstTime)
    }
}
