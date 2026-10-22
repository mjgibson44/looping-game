import Foundation

/// One tile to tap. Its centre reaches the bottom of the lanes at `time` (seconds of song time);
/// it can be tapped anywhere on it while it's on screen.
struct BeatTapNote: Equatable {
    let time: Double
    let lane: Int
    /// The MIDI note it plays when hit. Lanes are only where the tile is, as in Piano Tiles: the
    /// tune comes from playing the tiles in order.
    let pitch: Int
}

/// A short song: notes sorted by time (then lane), plus how it plays.
struct BeatTapChart: Equatable {
    static let laneCount = 4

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

    /// Every pitch the chart plays, for rendering the tones before the song starts.
    var pitches: [Int] { Array(Set(notes.map(\.pitch))).sorted() }
}

/// The tune the tiles play: a major scale, up to the octave and back down, over and over.
enum BeatTapScale {
    /// Semitones above the root of each step of a major scale, root to octave.
    static let steps = [0, 2, 4, 5, 7, 9, 11, 12]
    /// Roots the scale starts on, C4 to G4, so the top note stays at or below G5.
    static let roots = 60...67

    /// The `index`th note of the scale on `root`, going up first (or down from the octave first).
    static func pitch(root: Int, index: Int, descendingFirst: Bool) -> Int {
        let period = 2 * (steps.count - 1)
        let i = (index + (descendingFirst ? steps.count - 1 : 0)) % period
        return root + steps[i < steps.count ? i : period - i]
    }
}

enum BeatTapGenerator {
    struct Settings: Equatable {
        /// Seconds between rows.
        let beat: Double
        /// Chance that a note adds a second tile, an octave below.
        let chordChance: Double
        let lookAhead: Double
        let hearts: Int
        /// Silence before the first tile starts falling.
        var leadIn: Double = BeatTapGenerator.leadIn
    }

    /// A tile spans this share of a beat, so tiles fill their rows of the grid with a small gap.
    static let tileFraction = 0.9

    /// The whole round, from the first frame to reporting the win, fits in this many seconds.
    static let songLength: Double = 6.5
    /// The view waits this long after the last note before reporting the win.
    static let finishDelay: Double = 0.4
    /// Silence before the first note starts falling (from tier 3; the first tiers wait longer).
    static let leadIn: Double = 0.3
    /// Two notes in the same lane are at least this far apart, so a lane is never hammered. A row
    /// never reuses a lane of the row before, so this is two beats of the fastest tier.
    static let minSameLaneGap: Double = 0.3
    /// Two-tile rows are at least this many rows apart (three single rows between them), so the
    /// fast tiers never string them back to back or alternate them with singles.
    static let minRowsBetweenDoubles = 4

    // MARK: - Tuning table (one row per difficulty tier)

    /// Per-tier settings. Edit here to tune.
    static func settings(for tier: Tier) -> Settings {
        // A row is `beat / lookAhead` of the lane tall (about a quarter); `lookAhead` is the time a
        // tile takes to cross the lanes. Both drop sharply at tier 3 (more tiles a second, and they
        // scroll faster), then ease up gently through tier 6.
        // One heart everywhere: any miss (a stray tap or a tile let through) loses.
        // Tiers 1 and 2 scroll slower and wait a little longer before the first tile, so there's a
        // moment to see the lanes before the first tap is due (about 2 s in at tier 1).
        //               beat  chords  scroll  hearts
        tier.pick(
            /* tier 1 */ Settings(beat: 0.27, chordChance: 0.06, lookAhead: 1.2, hearts: 1, leadIn: 0.6),
            /* tier 2 */ Settings(beat: 0.24, chordChance: 0.1, lookAhead: 1.04, hearts: 1, leadIn: 0.45),
            /* tier 3 */ Settings(beat: 0.18, chordChance: 0.16, lookAhead: 0.76, hearts: 1),
            /* tier 4 */ Settings(beat: 0.175, chordChance: 0.17, lookAhead: 0.74, hearts: 1),
            /* tier 5 */ Settings(beat: 0.165, chordChance: 0.18, lookAhead: 0.71, hearts: 1),
            /* tier 6 */ Settings(beat: 0.155, chordChance: 0.19, lookAhead: 0.68, hearts: 1)
        )
    }

    static func settings(difficulty: Double) -> Settings {
        settings(for: Tier(difficulty: difficulty))
    }

    /// A major scale in a random key, one note on every row with no empty rows, going up and down
    /// until the round ends. Each row's tile goes in a random lane the row before didn't use. Some
    /// rows add a second tile an octave below, more on higher tiers, but never close together.
    static func make(difficulty: Double, rng: inout SeededRNG) -> BeatTapChart {
        let s = settings(difficulty: difficulty)
        let tileLength = s.beat * tileFraction
        // The first tile starts just above the lanes; the last one leaves the bottom in time.
        let firstTime = s.leadIn + s.lookAhead + tileLength / 2
        let lastTime = songLength - finishDelay - tileLength / 2
        let slotCount = Int(((lastTime - firstTime) / s.beat).rounded(.down)) + 1
        let root = Int.random(in: BeatTapScale.roots, using: &rng)
        let descendingFirst = rng.chance(0.5)

        var notes: [BeatTapNote] = []
        var previousLanes: [Int] = []
        var lastDouble = -minRowsBetweenDoubles
        for slot in 0..<slotCount {
            let pitch = BeatTapScale.pitch(root: root, index: slot, descendingFirst: descendingFirst)
            let time = firstTime + Double(slot) * s.beat
            var free = (0..<BeatTapChart.laneCount).filter { !previousLanes.contains($0) }.shuffled(using: &rng)
            var lanes = [free.removeFirst()]
            notes.append(BeatTapNote(time: time, lane: lanes[0], pitch: pitch))
            if slot > 0, slot - lastDouble >= minRowsBetweenDoubles, rng.chance(s.chordChance) {
                lastDouble = slot
                lanes.append(free.removeFirst())
                notes.append(BeatTapNote(time: time, lane: lanes[1], pitch: pitch - 12))
            }
            previousLanes = lanes
        }
        notes.sort { ($0.time, $0.lane) < ($1.time, $1.lane) }
        return BeatTapChart(notes: notes, lookAhead: s.lookAhead, tileLength: tileLength, hearts: s.hearts,
                            beat: s.beat, firstBeat: firstTime)
    }
}
