import Foundation

/// Lead-in: a short countdown with the shape to count, so the player knows what to look for.
/// Flurry: the shapes cross the field.
/// Input: they've all gone; the player types the count. Each digit is checked as it's typed
/// (`DigitAnswer`): a wrong digit loses, and the last right digit wins.
/// Reveal: a beat to show the result (on a loss, the targets come back lined up and numbered).
/// Finished: the round is over and the view reports it.
/// Every timed phase advances only through `step(dt:)`.
struct FlurryModel: Equatable {
    enum Phase: Equatable { case leadIn, flurry, input, reveal, finished }
    enum Outcome: Equatable { case playing, won, lost }

    static let leadInDuration = 1.0
    static let countdownBeats = 3
    static let winRevealDuration = 0.4
    static let lossRevealDuration = 1.8

    let puzzle: FlurryPuzzle
    private(set) var phase: Phase = .leadIn
    /// Seconds spent in the current phase.
    private(set) var phaseTime: Double = 0
    private(set) var hasStarted = false
    private(set) var entry: [PadToken] = []
    private(set) var outcome: Outcome = .playing

    init(puzzle: FlurryPuzzle) {
        self.puzzle = puzzle
    }

    func duration(of phase: Phase) -> Double? {
        switch phase {
        case .leadIn: return Self.leadInDuration
        case .flurry: return puzzle.duration
        case .reveal: return outcome == .won ? Self.winRevealDuration : Self.lossRevealDuration
        case .input, .finished: return nil
        }
    }

    var isTimed: Bool { duration(of: phase) != nil }

    /// 1...countdownBeats during the lead-in once it has started, 0 otherwise.
    var countdownBeat: Int {
        guard hasStarted, phase == .leadIn else { return 0 }
        let beat = Self.leadInDuration / Double(Self.countdownBeats)
        return min(Self.countdownBeats, Int(phaseTime / beat) + 1)
    }

    var acceptsInput: Bool { phase == .input && outcome == .playing }
    var isComplete: Bool { phase == .finished }

    mutating func step(dt: Double) {
        guard dt > 0, isTimed else { return }
        hasStarted = true
        var remaining = dt
        while remaining > 0, let limit = duration(of: phase) {
            let left = limit - phaseTime
            if remaining < left {
                phaseTime += remaining
                return
            }
            remaining -= max(0, left)
            advance()
        }
    }

    private mutating func advance() {
        phaseTime = 0
        switch phase {
        case .leadIn: phase = .flurry
        case .flurry: phase = .input
        case .reveal: phase = .finished
        case .input, .finished: break
        }
    }

    mutating func press(_ token: PadToken) {
        guard acceptsInput, case .digit = token else { return }
        entry.append(token)
        switch DigitAnswer.check(entry, against: puzzle.count) {
        case .partial: return
        case .correct: outcome = .won
        case .wrong: outcome = .lost
        }
        phase = .reveal
        phaseTime = 0
    }
}
