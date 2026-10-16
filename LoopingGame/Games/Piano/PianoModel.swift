import Foundation

/// Listening phase: the tune plays itself, one lit key per note, driven by `step(dt:)`.
/// Input phase: the player plays it back. Wins the moment the whole tune is entered; a wrong key
/// loses at once.
struct PianoModel: Equatable {
    enum Phase: Equatable { case listening, input }
    enum Outcome: Equatable { case playing, won, lost }

    /// A key that is lit right now, and how far through its lit time it is (0...1).
    struct Flash: Equatable {
        let key: Int
        let progress: Double
    }

    /// Seconds a key the player pressed stays lit.
    static let pressFlash: Double = 0.3

    let puzzle: PianoPuzzle
    private(set) var time: Double = 0
    private(set) var phase: Phase = .listening
    /// How many notes of the tune have started playing. The view plays a sound each time it grows.
    private(set) var notesStarted = 0
    /// Keys the player has entered correctly so far.
    private(set) var entered: [Int] = []
    /// The key pressed out of turn, if the round was lost.
    private(set) var wrongKey: Int?
    private(set) var outcome: Outcome = .playing
    private var lastPressKey: Int?
    private var lastPressTime: Double = 0

    init(puzzle: PianoPuzzle) {
        self.puzzle = puzzle
    }

    /// The key the player should have pressed, once a wrong key has lost the round.
    var expectedKey: Int? {
        guard outcome == .lost, entered.count < puzzle.notes.count else { return nil }
        return puzzle.notes[entered.count]
    }

    /// The key lit right now: the tune's current note while listening, the last press while playing back.
    var flash: Flash? {
        switch phase {
        case .listening:
            guard let index = puzzle.litNote(at: time) else { return nil }
            let progress = (time - puzzle.onset(ofNote: index)) / puzzle.litDuration
            return Flash(key: puzzle.notes[index], progress: min(1, max(0, progress)))
        case .input:
            guard let key = lastPressKey, time - lastPressTime < Self.pressFlash else { return nil }
            return Flash(key: key, progress: min(1, max(0, (time - lastPressTime) / Self.pressFlash)))
        }
    }

    var litKey: Int? { flash?.key }

    mutating func step(dt: Double) {
        guard outcome == .playing else { return }
        time += dt
        guard phase == .listening else { return }
        while notesStarted < puzzle.notes.count, time >= puzzle.onset(ofNote: notesStarted) {
            notesStarted += 1
        }
        if time >= puzzle.playbackDuration {
            notesStarted = puzzle.notes.count
            phase = .input
        }
    }

    /// The player pressed `key`. Returns false when the press is ignored (still listening, or the
    /// round is over), so the view only sounds keys that count.
    @discardableResult
    mutating func press(_ key: Int) -> Bool {
        guard phase == .input, outcome == .playing, (0..<puzzle.keyCount).contains(key) else { return false }
        lastPressKey = key
        lastPressTime = time
        if key == puzzle.notes[entered.count] {
            entered.append(key)
            if entered.count == puzzle.notes.count { outcome = .won }
        } else {
            wrongKey = key
            outcome = .lost
        }
        return true
    }
}

/// Keyboard geometry shared by the view and its tests.
enum PianoLayout {
    /// Note names for the scale `Sound.note` plays (C4 up to E5).
    static let noteNames = ["C", "D", "E", "F", "G", "A", "B", "C", "D", "E"]

    /// Whether a (decorative) black key sits between white key `index` and the next one:
    /// after C, D, F, G and A, but not after E or B.
    static func hasBlackKey(after index: Int) -> Bool {
        [0, 1, 3, 4, 5].contains(index % 7)
    }

    /// The white key under `x` in a row `width` wide of `count` keys with `spacing` between them.
    /// A touch in a gap goes to the nearer key.
    static func key(atX x: Double, width: Double, spacing: Double, count: Int) -> Int {
        guard count > 0, width > 0 else { return 0 }
        let pitch = (width + spacing) / Double(count)
        let index = Int(((x + spacing / 2) / pitch).rounded(.down))
        return min(count - 1, max(0, index))
    }
}
