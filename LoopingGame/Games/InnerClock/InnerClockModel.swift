import Foundation

/// Count a number of seconds down in your head: tap to start the hidden clock, tap again when you
/// think it has reached zero. Win by stopping within the tolerance of the target.
struct InnerClockModel {
    enum Phase: Equatable {
        /// The target is on show; the clock hasn't started.
        case waiting
        /// The target is hidden and the clock is running.
        case counting
        /// Stopped: the result is on show for `revealDuration` before the outcome counts.
        case done
    }

    enum Outcome: Equatable { case playing, won, lost }

    /// Seconds the result is shown before the game ends.
    static let revealDuration = 1.1
    /// Stopping within this share of the target is a bullseye, worth a bonus.
    static let bullseyeShare = 0.02

    let puzzle: InnerClockPuzzle
    private(set) var phase = Phase.waiting
    /// Seconds since the clock started.
    private(set) var elapsed = 0.0
    private(set) var stoppedAt: Double?
    private(set) var outcome = Outcome.playing
    private var revealTime = 0.0

    init(puzzle: InnerClockPuzzle) {
        self.puzzle = puzzle
    }

    var isHit: Bool { stoppedAt.map(puzzle.window.contains) ?? false }
    /// Positive when stopped late.
    var error: Double? { stoppedAt.map { $0 - puzzle.target } }
    var isBullseye: Bool { error.map { abs($0) <= puzzle.target * Self.bullseyeShare } ?? false }

    /// Points duel: 1 dead on, falling to 0 at the edge of the window. A miss scores nothing (a late
    /// one stops itself at the window's edge, so its closeness says nothing).
    var quality: Double {
        guard isHit, let error else { return 0 }
        return min(1, max(0, 1 - abs(error) / (puzzle.target * puzzle.tolerance)))
    }

    mutating func tap() {
        switch phase {
        case .waiting:
            phase = .counting
        case .counting:
            stop()
        case .done:
            break
        }
    }

    mutating func step(dt: Double) {
        guard outcome == .playing else { return }
        switch phase {
        case .waiting:
            break
        case .counting:
            elapsed += dt
            // Past the window there's nothing to wait for.
            if elapsed > puzzle.window.upperBound { stop() }
        case .done:
            revealTime += dt
            if revealTime >= Self.revealDuration { outcome = isHit ? .won : .lost }
        }
    }

    private mutating func stop() {
        stoppedAt = elapsed
        phase = .done
    }
}
