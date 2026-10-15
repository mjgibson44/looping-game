import Foundation

/// Forward-only road crossing. Deterministic for a given sequence of `step(dt:)` and hops.
struct RoadCrossingModel {
    enum Outcome: Equatable {
        case playing, won, lost
    }

    let puzzle: RoadCrossingPuzzle
    private(set) var time: Double = 0
    /// The row the player is in or hopping to. During a hop this is already the target row.
    private(set) var row = 0
    private(set) var hopStartTime: Double?
    /// Hops tapped while already hopping; each starts the moment the previous one lands.
    private(set) var queuedHops = 0
    private(set) var outcome: Outcome = .playing

    init(puzzle: RoadCrossingPuzzle) {
        self.puzzle = puzzle
    }

    var isHopping: Bool { hopStartTime != nil }

    /// 0...1 progress of the current hop (1 when standing still).
    var hopProgress: Double {
        guard let start = hopStartTime else { return 1 }
        return min(1, max(0, (time - start) / RoadCrossingTuning.hopTime))
    }

    /// The lane that can hit the player: the lane being left for the first half of a hop,
    /// then the lane being entered. Matches where the player is drawn.
    var collisionRow: Int {
        isHopping && hopProgress < 0.5 ? row - 1 : row
    }

    /// Continuous row position for drawing.
    var visualRow: Double {
        guard isHopping else { return Double(row) }
        let p = hopProgress
        let eased = p * p * (3 - 2 * p)
        return Double(row - 1) + eased
    }

    static let maxQueuedHops = 10

    mutating func hop() {
        guard outcome == .playing, row + queuedHops < puzzle.goalRow else { return }
        if isHopping {
            queuedHops = min(queuedHops + 1, Self.maxQueuedHops)
            return
        }
        startHop()
    }

    private mutating func startHop() {
        row += 1
        hopStartTime = time
    }

    mutating func step(dt: Double) {
        guard outcome == .playing else { return }
        time += dt
        if let start = hopStartTime, time - start >= RoadCrossingTuning.hopTime {
            hopStartTime = nil
            if row == puzzle.goalRow {
                outcome = .won
                return
            }
            if queuedHops > 0 {
                queuedHops -= 1
                startHop()
            }
        }
        if puzzle.lanes[collisionRow].isBlocked(at: time) {
            outcome = .lost
        }
    }
}
