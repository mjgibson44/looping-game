import Foundation

/// A top-down at-bat. Each pitch winds up, flies at the plate, and is resolved as a hit (the
/// bat's contact moment lands inside the timing window) or a strike (a miss, or no swing).
/// Deterministic for a given sequence of `step(dt:)` and `swing()` calls.
struct BaseballModel {
    enum Outcome: Equatable { case playing, won, lost }

    enum Result: Equatable {
        /// `timing` is the contact error over the window: −1 (early) ... 1 (late).
        case hit(timing: Double)
        case strike
    }

    /// The whole swing, from the bat behind the batter to the follow-through.
    static let swingDuration = 0.2
    /// The bat is square across the plate at this fraction of the swing.
    static let contactFraction = 0.45
    static var contactDelay: Double { swingDuration * contactFraction }
    /// Pause after each pitch resolves, while the hit ball flies or the strike sinks in.
    static let resultDuration = 0.85
    /// Hits are pulled or pushed by up to this angle from straight up the middle (radians).
    static let maxSprayAngle = 50.0 * Double.pi / 180

    /// Bat geometry in field units: the hands pivot beside the plate.
    static let batPivot = (x: 0.36, y: 0.82)
    static let batLength = 0.27
    /// Bat angles in screen radians (0 = pointing right, y down). It rests pointing back at the
    /// catcher and sweeps anticlockwise through the plate to the follow-through.
    static let batRestAngle = Double.pi / 2
    static var batSweep: Double { batRestAngle / contactFraction }

    let puzzle: BaseballPuzzle
    private(set) var time: Double = 0
    private(set) var pitchIndex = 0
    /// Clock for the current pitch, from the start of the windup.
    private(set) var pitchTime: Double = 0
    /// Pitch-clock time the swing started, if the batter has swung at this pitch.
    private(set) var swingStart: Double?
    private var contactChecked = false
    /// How the current pitch ended, once it has.
    private(set) var result: Result?
    /// Seconds since `result` was set.
    private(set) var resultTime: Double = 0
    private(set) var hits = 0
    private(set) var strikes = 0
    private(set) var outcome: Outcome = .playing

    init(puzzle: BaseballPuzzle) {
        self.puzzle = puzzle
    }

    var pitch: BaseballPuzzle.Pitch { puzzle.pitches[min(pitchIndex, puzzle.pitches.count - 1)] }

    var canSwing: Bool { outcome == .playing && result == nil && swingStart == nil }

    /// The pitcher is still winding up.
    var isWindingUp: Bool { result == nil && pitchTime < pitch.windup }

    /// Ball progress from release (0) to the contact point (1), continuing past it. nil before
    /// release.
    var ballProgress: Double? {
        guard pitchTime >= pitch.windup else { return nil }
        return (pitchTime - pitch.windup) / pitch.travel
    }

    /// Where the pitched ball is, or nil before release or once it has been hit.
    var pitchedBall: (x: Double, y: Double)? {
        if case .hit = result { return nil }
        guard let p = ballProgress else { return nil }
        return Self.pitchPosition(p, drift: pitch.drift)
    }

    /// Where the batted ball is while it flies away.
    var battedBall: (x: Double, y: Double)? {
        guard case .hit(let timing) = result else { return nil }
        let contact = Self.pitchPosition(1, drift: pitch.drift)
        let angle = timing * Self.maxSprayAngle
        let speed = 1.2 + 0.8 * (1 - abs(timing))
        let distance = speed * resultTime
        return (contact.x + sin(angle) * distance, contact.y - cos(angle) * distance)
    }

    static func pitchPosition(_ p: Double, drift: Double) -> (x: Double, y: Double) {
        let start = BaseballPuzzle.releasePoint
        return (
            start.x + drift * p * p,
            start.y + (BaseballPuzzle.contactY - start.y) * p
        )
    }

    /// The bat's current angle.
    var batAngle: Double {
        guard let start = swingStart else { return Self.batRestAngle }
        let s = min(max((pitchTime - start) / Self.swingDuration, 0), 1)
        return Self.batRestAngle - Self.batSweep * s
    }

    mutating func swing() {
        guard canSwing else { return }
        swingStart = pitchTime
    }

    mutating func step(dt: Double) {
        guard outcome == .playing else { return }
        time += dt
        if result != nil {
            resultTime += dt
            if resultTime >= Self.resultDuration { finishPitch() }
            return
        }
        pitchTime += dt
        if let start = swingStart, !contactChecked, pitchTime >= start + Self.contactDelay {
            contactChecked = true
            let error = start + Self.contactDelay - pitch.arrival
            if abs(error) <= puzzle.window {
                hits += 1
                result = .hit(timing: error / puzzle.window)
                return
            }
        }
        if let ball = pitchedBall, ball.y >= BaseballPuzzle.catcherY {
            strikes += 1
            result = .strike
        }
    }

    /// After the result beat: end the at-bat or bring the next pitch.
    private mutating func finishPitch() {
        if hits >= puzzle.hitsNeeded {
            outcome = .won
        } else if strikes >= puzzle.strikesAllowed {
            outcome = .lost
        } else {
            pitchIndex += 1
            pitchTime = 0
            swingStart = nil
            contactChecked = false
            result = nil
            resultTime = 0
        }
    }
}
