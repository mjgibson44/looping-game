import Foundation

/// Show phase: the whole sequence is on screen for `studyDuration`, driven by `step(dt:)`.
/// Input phase: the sequence is hidden and the player re-enters it. Wins the moment the entry
/// equals the sequence; loses if a full-length entry is wrong.
struct MemorySequenceModel: Equatable {
    enum Phase: Equatable { case showing, input }
    enum Outcome: Equatable { case playing, won, lost }

    let puzzle: MemorySequencePuzzle
    private(set) var elapsed: Double = 0
    private(set) var phase: Phase = .showing
    private(set) var entry: [PadToken] = []
    private(set) var outcome: Outcome = .playing

    /// The study phase lasts until `startEarly()` (Puzzle Precision), with no time limit.
    let untimedStudy: Bool

    init(puzzle: MemorySequencePuzzle, untimedStudy: Bool = false) {
        self.puzzle = puzzle
        self.untimedStudy = untimedStudy
    }

    /// 1 when the sequence first appears, falling to 0 when it's hidden.
    var studyRemainingFraction: Double {
        guard phase == .showing else { return 0 }
        return max(0, 1 - elapsed / puzzle.studyDuration)
    }

    mutating func step(dt: Double) {
        guard phase == .showing else { return }
        elapsed += dt
        if !untimedStudy, elapsed >= puzzle.studyDuration { phase = .input }
    }

    /// The player is ready before the study time runs out: hide the sequence and start input.
    mutating func startEarly() {
        guard phase == .showing else { return }
        phase = .input
    }

    mutating func enter(_ token: PadToken) {
        guard phase == .input, outcome == .playing, entry.count < puzzle.tokens.count else { return }
        entry.append(token)
        if entry == puzzle.tokens {
            outcome = .won
        } else if entry.count == puzzle.tokens.count {
            outcome = .lost
        }
    }

    mutating func delete() {
        guard phase == .input, outcome == .playing, !entry.isEmpty else { return }
        entry.removeLast()
    }
}
