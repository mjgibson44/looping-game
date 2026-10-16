import Foundation

/// Lead-in: a short countdown so the player is looking at the field.
/// Showing: the shapes are on screen for the puzzle's flash duration.
/// Input: the shapes are gone; the player types the count and confirms (Confirm is needed because
/// "1" is a prefix of "12").
/// Reveal: a beat to show the result (on a loss, the shapes come back with the right answer).
/// Finished: the round is over and the view reports it.
/// Every timed phase advances only through `step(dt:)`.
struct FlashCountModel: Equatable {
    enum Phase: Equatable { case leadIn, showing, input, reveal, finished }
    enum Outcome: Equatable { case playing, won, lost }

    static let leadInDuration = 0.6
    /// Countdown ticks during the lead-in, evenly spaced from its start.
    static let countdownBeats = 2
    static let winRevealDuration = 0.4
    static let lossRevealDuration = 1.6
    static let maxDigits = 2

    let puzzle: FlashCountPuzzle
    private(set) var phase: Phase = .leadIn
    /// Seconds spent in the current phase.
    private(set) var phaseTime: Double = 0
    /// False until the first step (the run's "Ready" beat holds the game before that).
    private(set) var hasStarted = false
    private(set) var entry: [PadToken] = []
    private(set) var outcome: Outcome = .playing

    init(puzzle: FlashCountPuzzle) {
        self.puzzle = puzzle
    }

    /// How long a phase lasts, or nil if it waits for the player (or never ends).
    func duration(of phase: Phase) -> Double? {
        switch phase {
        case .leadIn: return Self.leadInDuration
        case .showing: return puzzle.flashDuration
        case .reveal: return outcome == .won ? Self.winRevealDuration : Self.lossRevealDuration
        case .input, .finished: return nil
        }
    }

    /// True while time moves the game on (the view runs its game loop only then).
    var isTimed: Bool { duration(of: phase) != nil }

    /// 1...countdownBeats once the lead-in has started, 0 otherwise. Changes on each countdown tick.
    var countdownBeat: Int {
        guard hasStarted, phase == .leadIn else { return 0 }
        let beat = Self.leadInDuration / Double(Self.countdownBeats)
        return min(Self.countdownBeats, Int(phaseTime / beat) + 1)
    }

    var acceptsInput: Bool { phase == .input && outcome == .playing }
    var isComplete: Bool { phase == .finished }

    var enteredValue: Int? {
        guard !entry.isEmpty else { return nil }
        return entry.reduce(0) { value, token in
            if case .digit(let d) = token { return value * 10 + d }
            return value
        }
    }

    mutating func step(dt: Double) {
        guard dt > 0, isTimed else { return }
        hasStarted = true
        var remaining = dt
        // Carry any leftover time into the next phase so long frames keep the timing exact.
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
        case .leadIn: phase = .showing
        case .showing: phase = .input
        case .reveal: phase = .finished
        case .input, .finished: break
        }
    }

    mutating func press(_ token: PadToken) {
        guard acceptsInput, case .digit(let digit) = token, entry.count < Self.maxDigits else { return }
        // A leading zero would never be part of a valid count.
        if entry.isEmpty, digit == 0 { return }
        entry.append(token)
    }

    mutating func delete() {
        guard acceptsInput, !entry.isEmpty else { return }
        entry.removeLast()
    }

    mutating func confirm() {
        guard acceptsInput, let value = enteredValue else { return }
        outcome = value == puzzle.count ? .won : .lost
        phase = .reveal
        phaseTime = 0
    }
}
