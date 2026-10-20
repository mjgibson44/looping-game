import Foundation

/// One tile to tap. Its centre reaches the bottom of the lanes at `time` (seconds of song time);
/// it can be tapped anywhere on it while it's on screen.
struct BeatTapNote: Equatable {
    let time: Double
    let lane: Int
    /// The MIDI note it plays when hit. Lanes are only where the tile is, as in Piano Tiles: the
    /// tune comes from playing the tiles in order.
    let pitch: Int
    /// The one bonus note, worth extra seconds when hit.
    let isGold: Bool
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

/// Well-known public domain tunes, one note per row of the beat grid. A note is a name and an
/// octave ("C5", "D#5"); each "-" after it holds it for one more row, leaving that row empty.
enum BeatTapSongs {
    static let all: [String] = [
        // Twinkle, Twinkle, Little Star
        "C5 C5 G5 G5 A5 A5 G5- F5 F5 E5 E5 D5 D5 C5- G5 G5 F5 F5 E5 E5 D5- G5 G5 F5 F5 E5 E5 D5- "
            + "C5 C5 G5 G5 A5 A5 G5- F5 F5 E5 E5 D5 D5 C5-",
        // Ode to Joy
        "E5 E5 F5 G5 G5 F5 E5 D5 C5 C5 D5 E5 E5 D5 D5- E5 E5 F5 G5 G5 F5 E5 D5 C5 C5 D5 E5 D5 C5 C5-",
        // Mary Had a Little Lamb
        "E5 D5 C5 D5 E5 E5 E5- D5 D5 D5- E5 G5 G5- E5 D5 C5 D5 E5 E5 E5 E5 D5 D5 E5 D5 C5-",
        // Jingle Bells
        "E5 E5 E5- E5 E5 E5- E5 G5 C5 D5 E5- F5 F5 F5 F5 F5 E5 E5 E5 E5 D5 D5 E5 D5- G5-",
        // Happy Birthday
        "G4 G4 A4 G4 C5 B4- G4 G4 A4 G4 D5 C5- G4 G4 G5 E5 C5 B4 A4- F5 F5 E5 C5 D5 C5-",
        // Für Elise
        "E5 D#5 E5 D#5 E5 B4 D5 C5 A4- C4 E4 A4 B4- E4 G#4 B4 C5- E4 E5 D#5 E5 D#5 E5 B4 D5 C5 A4- "
            + "C4 E4 A4 B4- E4 C5 B4 A4-",
        // London Bridge Is Falling Down
        "G5 A5 G5 F5 E5 F5 G5- D5 E5 F5- E5 F5 G5- G5 A5 G5 F5 E5 F5 G5- D5- G5- E5 C5-",
        // Old MacDonald Had a Farm
        "G5 G5 G5 D5 E5 E5 D5- B5 B5 A5 A5 G5- D5 G5 G5 G5 D5 E5 E5 D5- B5 B5 A5 A5 G5-",
    ]

    /// A tune as (MIDI pitch, rows it lasts).
    static func notes(_ song: String) -> [(pitch: Int, rows: Int)] {
        song.split(separator: " ").map { token in
            let held = token.reversed().prefix { $0 == "-" }.count
            let name = token.dropLast(held)
            let letters: [Character: Int] = ["C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11]
            let sharp = name.contains("#") ? 1 : 0
            let octave = Int(String(name.last!))!
            return (pitch: 12 * (octave + 1) + letters[name.first!]! + sharp, rows: 1 + held)
        }
    }

    static let parsed: [[(pitch: Int, rows: Int)]] = all.map { notes($0) }
}

enum BeatTapGenerator {
    struct Settings: Equatable {
        /// Seconds between rows.
        let beat: Double
        /// Chance that a note adds a second tile, an octave below.
        let chordChance: Double
        let lookAhead: Double
        let hearts: Int
    }

    /// A tile spans this share of a beat, so tiles fill their rows of the grid with a small gap.
    static let tileFraction = 0.9

    /// The whole round, from the first frame to reporting the win, fits in this many seconds.
    static let songLength: Double = 6.5
    /// The view waits this long after the last note before reporting the win.
    static let finishDelay: Double = 0.4
    /// Silence before the first note starts falling.
    static let leadIn: Double = 0.3
    /// Two notes in the same lane are at least this far apart, so a lane is never hammered. A row
    /// never reuses a lane of the row before, so this is two beats of the fastest tier.
    static let minSameLaneGap: Double = 0.26
    /// The octave-below harmony is left out under this pitch, where it would just rumble.
    static let lowestHarmony = 48

    // MARK: - Tuning table (one row per difficulty tier)

    /// Per-tier settings. Edit here to tune.
    static func settings(for tier: Tier) -> Settings {
        // A row is `beat / lookAhead` of the lane tall (about a quarter); `lookAhead` is the time a
        // tile takes to cross the lanes. From tier 3 both drop sharply: more tiles a second, and
        // they scroll faster.
        // One heart everywhere: any miss (a stray tap or a tile let through) loses.
        //               beat  chords  scroll  hearts
        tier.pick(
            /* tier 1 */ Settings(beat: 0.26, chordChance: 0.08, lookAhead: 1.06, hearts: 1),
            /* tier 2 */ Settings(beat: 0.24, chordChance: 0.12, lookAhead: 1.0, hearts: 1),
            /* tier 3 */ Settings(beat: 0.18, chordChance: 0.16, lookAhead: 0.76, hearts: 1),
            /* tier 4 */ Settings(beat: 0.16, chordChance: 0.2, lookAhead: 0.68, hearts: 1),
            /* tier 5 */ Settings(beat: 0.145, chordChance: 0.25, lookAhead: 0.62, hearts: 1),
            /* tier 6 */ Settings(beat: 0.13, chordChance: 0.3, lookAhead: 0.56, hearts: 1)
        )
    }

    static func settings(difficulty: Double) -> Settings {
        settings(for: Tier(difficulty: difficulty))
    }

    /// A random song from the start, one note per row (a held note leaves the rows after it empty),
    /// looping if the round outlasts it. Each row's tile goes in a random lane the row before didn't
    /// use. On higher tiers some notes add a second tile an octave below.
    static func make(difficulty: Double, rng: inout SeededRNG) -> BeatTapChart {
        let s = settings(difficulty: difficulty)
        let tileLength = s.beat * tileFraction
        // The first tile starts just above the lanes; the last one leaves the bottom in time.
        let firstTime = leadIn + s.lookAhead + tileLength / 2
        let lastTime = songLength - finishDelay - tileLength / 2
        let slotCount = Int(((lastTime - firstTime) / s.beat).rounded(.down)) + 1
        let song = BeatTapSongs.parsed[Int.random(in: 0..<BeatTapSongs.parsed.count, using: &rng)]

        var notes: [BeatTapNote] = []
        var previousLanes: [Int] = []
        var slot = 0
        var index = 0
        while slot < slotCount {
            let note = song[index % song.count]
            let time = firstTime + Double(slot) * s.beat
            var free = (0..<BeatTapChart.laneCount).filter { !previousLanes.contains($0) }.shuffled(using: &rng)
            var lanes = [free.removeFirst()]
            notes.append(BeatTapNote(time: time, lane: lanes[0], pitch: note.pitch, isGold: false))
            if slot > 0, note.pitch - 12 >= lowestHarmony, rng.chance(s.chordChance) {
                lanes.append(free.removeFirst())
                notes.append(BeatTapNote(time: time, lane: lanes[1], pitch: note.pitch - 12, isGold: false))
            }
            previousLanes = lanes
            slot += note.rows
            index += 1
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
            notes[gold] = BeatTapNote(time: note.time, lane: note.lane, pitch: note.pitch, isGold: true)
        }
        return BeatTapChart(notes: notes, lookAhead: s.lookAhead, tileLength: tileLength, hearts: s.hearts,
                            beat: s.beat, firstBeat: firstTime)
    }
}
