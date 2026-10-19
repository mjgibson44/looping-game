import Foundation

/// The panel waits, maybe shows decoy flashes, then flashes for real. Tapping during the real flash
/// wins, and the reaction time (measured on the game clock) sets the speed bonus. A tap before it
/// (including on a decoy) is a false start, and no tap within the window is too slow. Both lose.
struct ReactionModel: Equatable {
    enum Outcome: Equatable { case playing, won, lost }

    /// What the panel shows right now.
    enum Display: Equatable {
        case waiting
        /// Decoy flash number `index`.
        case decoy(Int)
        /// The real flash: tap now.
        case go
    }

    enum Loss: Equatable {
        /// Tapped while the panel was calm, before the real flash.
        case falseStart
        /// Tapped a decoy flash.
        case decoy
        /// Didn't tap within the window.
        case tooSlow
    }

    /// Seconds the reaction time stays on screen after a win before the round reports. It counts
    /// against the bank, so it is part of the win time the reward must cover.
    static let resultHold: Double = 0.5

    /// Bonus seconds for a reaction time: the faster, the more. Edit here to tune.
    static func bonus(forReaction seconds: Double) -> Int {
        switch seconds {
        case ..<0.28: 3
        case ..<0.38: 2
        case ..<0.5: 1
        default: 0
        }
    }

    let puzzle: ReactionPuzzle
    private(set) var time: Double = 0
    private(set) var outcome: Outcome = .playing
    private(set) var loss: Loss?
    /// Seconds from the real flash to the tap, once won.
    private(set) var reactionTime: Double?
    /// Flashes (decoys and the real one) that have appeared. The view plays a tick each time it grows.
    private(set) var flashesShown = 0

    init(puzzle: ReactionPuzzle) {
        self.puzzle = puzzle
    }

    var display: Display {
        if time >= puzzle.flashTime { return .go }
        if let index = puzzle.decoy(at: time) { return .decoy(index) }
        return .waiting
    }

    /// Bonus seconds earned, once won.
    var bonus: Int { reactionTime.map(Self.bonus(forReaction:)) ?? 0 }

    /// Reaction time in whole milliseconds, once won.
    var reactionMilliseconds: Int? { reactionTime.map { Int(($0 * 1000).rounded()) } }

    mutating func step(dt: Double) {
        guard outcome == .playing else { return }
        time += dt
        let started = puzzle.decoys.filter { time >= $0 }.count + (time >= puzzle.flashTime ? 1 : 0)
        flashesShown = max(flashesShown, started)
        if time > puzzle.deadline {
            loss = .tooSlow
            outcome = .lost
        }
    }

    /// The player touched the panel. Returns false once the round is over.
    @discardableResult
    mutating func tap() -> Bool {
        guard outcome == .playing else { return false }
        switch display {
        case .go:
            reactionTime = time - puzzle.flashTime
            outcome = .won
        case .decoy:
            loss = .decoy
            outcome = .lost
        case .waiting:
            loss = .falseStart
            outcome = .lost
        }
        return true
    }
}
