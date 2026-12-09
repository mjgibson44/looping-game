import Foundation

/// A bar is counted off, then starts again and goes quiet: keep counting in your head and tap on the
/// beats asked for. Each tap is judged against the next target: within the window it's a hit,
/// anywhere else (or no tap before the window closes) loses.
struct KeepCountModel: Equatable {
    enum Phase: Equatable {
        /// The first bar is playing: listen. Taps are ignored.
        case listening
        /// The second bar: tap on the targets.
        case counting
        /// The result is on show for `revealDuration` before the outcome counts.
        case done
    }

    enum Outcome: Equatable { case playing, won, lost }

    /// Seconds the result is shown before the game ends.
    static let revealDuration = 1.1
    /// A tap within this share of a beat of its target is a bullseye.
    static let bullseyeShare = 0.06

    let puzzle: KeepCountPuzzle
    private(set) var time = 0.0
    /// Seconds off each target that was tapped, in order (negative is early).
    private(set) var errors: [Double] = []
    /// Set when the round is lost: the target that was missed, and the tap if there was one.
    private(set) var missedTarget: Int?
    private(set) var missedTap: Double?
    private(set) var phase = Phase.listening
    private(set) var outcome = Outcome.playing
    private var revealTime = 0.0

    init(puzzle: KeepCountPuzzle) {
        self.puzzle = puzzle
    }

    /// Beats heard so far (0-based count over both bars); the view plays a sound as it goes up.
    var heardBeats: Int {
        guard time >= puzzle.leadIn else { return 0 }
        return min(puzzle.audibleCount, Int(((time - puzzle.leadIn) / puzzle.interval).rounded(.down)) + 1)
    }

    /// The target the next tap is judged against, 1-based beat of the second bar.
    var nextTarget: Int? {
        errors.count < puzzle.targets.count ? puzzle.targets[errors.count] : nil
    }

    var isWon: Bool { missedTarget == nil && errors.count == puzzle.targets.count }
    var isBullseye: Bool {
        isWon && errors.allSatisfy { abs($0) <= puzzle.interval * Self.bullseyeShare }
    }

    /// Points duel: 1 with every tap dead on, falling to 0 at the window's edge. A loss is half
    /// credit for the taps that hit.
    var quality: Double {
        guard !puzzle.targets.isEmpty else { return 0 }
        let count = Double(puzzle.targets.count)
        guard isWon else { return 0.5 * Double(errors.count) / count }
        return errors.reduce(0) { $0 + max(0, 1 - abs($1) / puzzle.halfWindow) } / count
    }

    mutating func tap() {
        guard phase == .counting, let target = nextTarget else { return }
        let error = time - puzzle.time(ofTarget: target)
        if abs(error) <= puzzle.halfWindow {
            errors.append(error)
            if nextTarget == nil { phase = .done }
        } else {
            missedTarget = target
            missedTap = time
            phase = .done
        }
    }

    mutating func step(dt: Double) {
        guard outcome == .playing else { return }
        time += dt
        switch phase {
        case .listening:
            // Taps open half a beat before the second bar, so a jumpy finger isn't lost early.
            if time >= puzzle.secondBar - puzzle.interval / 2 { phase = .counting }
        case .counting:
            if let target = nextTarget, time > puzzle.time(ofTarget: target) + puzzle.halfWindow {
                missedTarget = target
                phase = .done
            }
        case .done:
            revealTime += dt
            if revealTime >= Self.revealDuration { outcome = isWon ? .won : .lost }
        }
    }
}
