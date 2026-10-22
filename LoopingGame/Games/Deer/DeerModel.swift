import Foundation

/// The road, seen from the driver's seat, in metres: `x` across the road (0 is its middle, where
/// the car drives), `z` ahead of the driver's eye.
enum DeerTuning {
    static let roadHalfWidth = 3.0
    /// The front of the car, ahead of the driver's eye.
    static let hoodZ = 2.0
    /// How far ahead of the car the deer appears. The car's speed is set so it covers this in the
    /// reaction window.
    static let deerGap = 8.0
    /// The view's half-width at 1 metre ahead: a point `z` ahead is in view up to `viewHalfWidth * z`
    /// either side of the driver. The view draws with this.
    static let viewHalfWidth = 2.0 / 3
    /// How far the deer's middle starts outside the view, in metres: its head and antlers (which
    /// reach about a metre ahead of its middle) are in view from the moment it appears.
    static let startOutOfView = 0.6
    /// A braking car stops with this share of the gap to the deer still to go.
    static let stopShare = 0.7
    /// Braking too soon stops the car over this many metres.
    static let earlyStopDistance = 6.0
    /// Past this far off the road on its far side, the deer is gone and the car is safe.
    static let clearMargin = 1.5
    /// Seconds the stopped car waits once the deer is gone before the win counts.
    static let winPause = 0.25
}

/// A drive down a country road. A deer jumps out ahead; brake before it reaches the car to win.
/// Braking before the deer appears loses, so you can't just brake straight away.
struct DeerModel {
    enum Outcome: Equatable { case playing, won, lost }

    let puzzle: DeerPuzzle
    private(set) var time = 0.0
    private(set) var speed: Double
    /// Metres the car has driven.
    private(set) var distance = 0.0
    private(set) var brakedAt: Double?
    private(set) var hit = false
    private(set) var outcome = Outcome.playing
    private var deceleration = 0.0
    private var stoppedClearAt: Double?

    init(puzzle: DeerPuzzle) {
        self.puzzle = puzzle
        speed = DeerTuning.deerGap / puzzle.window
    }

    /// The speed the car drives at until it brakes.
    var cruiseSpeed: Double { DeerTuning.deerGap / puzzle.window }

    var deerVisible: Bool { time >= puzzle.deerAt }
    var tooSoon: Bool { brakedAt.map { $0 < puzzle.deerAt } ?? false }
    /// Seconds from the deer appearing to the brake, once braked in time.
    var reaction: Double? {
        guard let brakedAt, brakedAt >= puzzle.deerAt else { return nil }
        return brakedAt - puzzle.deerAt
    }

    /// Where the deer is on the road (the car drives at a steady speed until the deer is out).
    private var deerWorldZ: Double { cruiseSpeed * puzzle.deerAt + DeerTuning.hoodZ + DeerTuning.deerGap }
    /// The deer's distance ahead of the driver's eye.
    var deerZ: Double { deerWorldZ - distance }
    /// The deer runs in from the edge of the view, nose first, and on across the road: it covers
    /// the distance to the car in the reaction window.
    var deerX: Double {
        let start = (puzzle.fromLeft ? -1 : 1) * Self.startOffset
        return start - start / puzzle.window * max(0, time - puzzle.deerAt)
    }

    /// How far to the side of the car the deer starts: its middle just out of view.
    static var startOffset: Double {
        DeerTuning.viewHalfWidth * (DeerTuning.hoodZ + DeerTuning.deerGap) + DeerTuning.startOutOfView
    }
    /// Seconds the deer has been running, for its gallop.
    var deerTime: Double { max(0, time - puzzle.deerAt) }
    var deerFacesRight: Bool { puzzle.fromLeft }
    /// The deer has crossed and left the road on its far side.
    var deerCleared: Bool {
        let edge = DeerTuning.roadHalfWidth + DeerTuning.clearMargin
        return puzzle.fromLeft ? deerX > edge : deerX < -edge
    }

    /// Points duel: 1 for braking within half the window, falling to 0 at the last moment.
    var quality: Double {
        guard let reaction else { return 0 }
        return min(1, max(0, (puzzle.window - reaction) / (puzzle.window * 0.5)))
    }

    mutating func brake() {
        guard outcome == .playing, brakedAt == nil else { return }
        brakedAt = time
        if time < puzzle.deerAt {
            deceleration = speed * speed / (2 * DeerTuning.earlyStopDistance)
            outcome = .lost
        } else {
            // Stop short of the deer, however late the brake came.
            let gap = max(0.01, deerZ - DeerTuning.hoodZ)
            deceleration = speed * speed / (2 * gap * DeerTuning.stopShare)
        }
    }

    mutating func step(dt: Double) {
        guard outcome == .playing else { return }
        time += dt
        if brakedAt != nil { speed = max(0, speed - deceleration * dt) }
        distance += speed * dt
        if brakedAt == nil {
            if time >= puzzle.deerAt + puzzle.window {
                distance = deerWorldZ - DeerTuning.hoodZ
                hit = true
                outcome = .lost
            }
            return
        }
        // Braked in time: never closer than a hair from the deer, however the steps fall.
        distance = min(distance, deerWorldZ - DeerTuning.hoodZ - 0.05)
        if speed == 0, deerCleared {
            stoppedClearAt = stoppedClearAt ?? time
            if time - stoppedClearAt! >= DeerTuning.winPause { outcome = .won }
        }
    }
}
