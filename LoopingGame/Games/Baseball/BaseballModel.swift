import Foundation

/// A top-down at-bat. Each pitch winds up, flies at the plate, and is resolved as a hit (the
/// bat's contact moment lands inside the timing window, so the ball goes fair), a foul (contact,
/// but early or late enough that it goes foul) or a strike (a miss, or no swing). Fouls count
/// as strikes. A fair hit inside the narrow cone straight up centre field earns a bonus.
/// In Infinite the at-bat never ends in a win: every fair hit scores, a single strike or foul is
/// out, and each pitch comes from the tier at the current play time (`InfiniteRamp`).
/// Scored (a Points duel) is exactly `scoredPitches` pitches, each scored by how close to the
/// middle of the window the contact was (`quality`); it's won if any of them was hit fair.
/// Deterministic for a given sequence of `step(dt:)` and `swing()` calls.
struct BaseballModel {
    enum Outcome: Equatable { case playing, won, lost }

    enum Result: Equatable {
        /// `timing` is the contact error over the window: −1 (early) ... 1 (late).
        case hit(timing: Double)
        /// Contact outside the fair window. `timing` is still the error over the window, so |timing| > 1.
        case foul(timing: Double)
        case strike
    }

    /// The whole swing, from the bat behind the batter to the follow-through.
    static let swingDuration = 0.2
    /// The bat is square across the plate at this fraction of the swing.
    static let contactFraction = 0.45
    static var contactDelay: Double { swingDuration * contactFraction }
    /// Pause after a strike or foul before the next pitch.
    static let resultDuration = 0.45
    /// Pause after a fair hit, while the ball flies, before the at-bat ends.
    static let hitResultDuration = 0.8
    /// Contact this many fair windows either side of perfect still touches the ball, but fouls it off.
    static let foulWindowFactor = 2.0
    /// The foul lines are this far either side of straight up the middle (radians).
    static let foulLineAngle = Double.pi / 4
    /// The widest a foul ball flies from straight up the middle (radians).
    static let maxFoulAngle = 80.0 * Double.pi / 180
    /// A hit within this angle either side of straight up the middle (radians) is "down the
    /// middle" and earns `middleBonus`. 10° is the middle quarter of the fair timing window.
    static let middleConeAngle = 10.0 * Double.pi / 180
    static let middleBonus: TimeInterval = 2
    /// Scored rules: the at-bat is always this many pitches.
    static let scoredPitches = 3

    /// Bat geometry in field units: the hands pivot beside the plate.
    static let batPivot = (x: 0.36, y: 0.82)
    static let batLength = 0.27
    /// Bat angles in screen radians (0 = pointing right, y down). It rests pointing back at the
    /// catcher and sweeps anticlockwise through the plate to the follow-through.
    static let batRestAngle = Double.pi / 2
    static var batSweep: Double { batRestAngle / contactFraction }

    let puzzle: BaseballPuzzle
    /// Infinite rules: endless pitches, no win, and one strike or foul ends it.
    let infinite: Bool
    /// Scored rules: exactly `scoredPitches` pitches, won if any was hit fair.
    let scored: Bool
    /// Draws Infinite's pitches. Unused otherwise.
    private var rng: SeededRNG
    /// The pitch being thrown (or about to be).
    private(set) var pitch: BaseballPuzzle.Pitch
    /// Infinite: the tier the current pitch was drawn from.
    private(set) var tier: Tier?
    /// The fair timing window for the current pitch, in seconds either side of perfect.
    private(set) var window: Double
    private(set) var time: Double = 0
    private(set) var pitchIndex = 0
    /// Clock for the current pitch, from the start of the windup.
    private(set) var pitchTime: Double = 0
    /// Pitch-clock time the swing started, if the batter has swung at this pitch.
    private(set) var swingStart: Double?
    private var contactChecked = false
    /// How the current pitch ended, once it has.
    private(set) var result: Result? {
        didSet { if let result { results.append(result) } }
    }
    /// How each pitch so far ended, oldest first (the current one too, once it has).
    private(set) var results: [Result] = []
    /// Seconds since `result` was set.
    private(set) var resultTime: Double = 0
    private(set) var hits = 0
    /// Infinite: the score, points for every fair hit by how close to the middle it was (`hitPoints`).
    private(set) var points = 0
    /// Infinite: what the last hit scored, for the result word.
    private(set) var lastPoints = 0
    private(set) var strikes = 0
    private(set) var outcome: Outcome = .playing

    init(puzzle: BaseballPuzzle, scored: Bool = false) {
        self.puzzle = puzzle
        infinite = false
        self.scored = scored
        rng = SeededRNG(seed: 0)
        pitch = puzzle.pitches[0]
        window = puzzle.window
    }

    /// An endless Infinite at-bat, starting at `InfiniteRamp.startTier`.
    init(infiniteSeed seed: UInt64) {
        infinite = true
        scored = false
        rng = SeededRNG(seed: seed)
        let tier = InfiniteRamp.tier(at: 0)
        let settings = BaseballGenerator.settings(for: tier)
        pitch = BaseballGenerator.pitch(settings, rng: &rng)
        self.tier = tier
        window = settings.window
        puzzle = BaseballPuzzle(pitches: [pitch], hitsNeeded: .max, strikesAllowed: 1, window: window)
    }

    /// Scored: one pitch's share of the quality. A fair hit scores by how close to perfect the
    /// contact was (1 dead centre, 0 at the edge of the fair window); anything else scores 0.
    static func pitchQuality(_ result: Result) -> Double {
        guard case .hit(let timing) = result else { return 0 }
        return max(0, 1 - abs(timing))
    }

    /// Scored: the average pitch quality over all `scoredPitches` pitches (pitches not yet thrown
    /// count as 0).
    var quality: Double {
        results.prefix(Self.scoredPitches).map(Self.pitchQuality).reduce(0, +) / Double(Self.scoredPitches)
    }

    /// Infinite: up to this many points a hit...
    static let maxHitPoints = 10

    /// ...by how close to dead centre the contact was (the same measure as a Points duel's), at least
    /// 1 for any fair hit.
    static func hitPoints(timing: Double) -> Int {
        max(1, Int((Double(maxHitPoints) * pitchQuality(.hit(timing: timing))).rounded()))
    }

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
        if contactTiming != nil { return nil }
        guard let p = ballProgress else { return nil }
        return Self.pitchPosition(p, drift: pitch.drift)
    }

    /// Contact timing over the fair window, for a hit or a foul.
    var contactTiming: Double? {
        switch result {
        case .hit(let timing), .foul(let timing): timing
        default: nil
        }
    }

    /// The at-bat's hit went down the middle (inside `middleConeAngle`).
    var hitDownTheMiddle: Bool {
        guard case .hit(let timing) = result else { return false }
        return Self.isDownTheMiddle(timing: timing)
    }

    static func isDownTheMiddle(timing: Double) -> Bool {
        abs(timing) <= 1 && abs(sprayAngle(timing: timing)) <= middleConeAngle
    }

    /// Spray angle from straight up the middle for a contact timing: fair inside ±1, foul beyond.
    static func sprayAngle(timing: Double) -> Double {
        let magnitude = abs(timing)
        let angle: Double
        if magnitude <= 1 {
            angle = magnitude * foulLineAngle * 0.9
        } else {
            let past = min((magnitude - 1) / (foulWindowFactor - 1), 1)
            angle = foulLineAngle + 0.08 + past * (maxFoulAngle - foulLineAngle - 0.08)
        }
        return timing < 0 ? -angle : angle
    }

    /// Where the batted ball is while it flies away.
    var battedBall: (x: Double, y: Double)? {
        guard let timing = contactTiming else { return nil }
        let contact = Self.pitchPosition(1, drift: pitch.drift)
        let angle = Self.sprayAngle(timing: timing)
        let speed = 1.2 + 0.8 * (1 - min(abs(timing), 1))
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
        if let result {
            resultTime += dt
            let pause = if case .hit = result { Self.hitResultDuration } else { Self.resultDuration }
            if resultTime >= pause { finishPitch() }
            return
        }
        pitchTime += dt
        if let start = swingStart, !contactChecked, pitchTime >= start + Self.contactDelay {
            contactChecked = true
            let error = start + Self.contactDelay - pitch.arrival
            if abs(error) <= window {
                hits += 1
                if infinite {
                    lastPoints = Self.hitPoints(timing: error / window)
                    points += lastPoints
                }
                result = .hit(timing: error / window)
                return
            }
            if abs(error) <= window * Self.foulWindowFactor {
                strikes += 1
                result = .foul(timing: error / window)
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
        if scored, results.count >= Self.scoredPitches {
            outcome = hits > 0 ? .won : .lost
        } else if scored {
            nextPitch()
        } else if !infinite && hits >= puzzle.hitsNeeded {
            outcome = .won
        } else if strikes >= puzzle.strikesAllowed {
            outcome = .lost
        } else {
            nextPitch()
        }
    }

    /// Bring the next pitch.
    private mutating func nextPitch() {
        pitchIndex += 1
        if infinite {
            let tier = InfiniteRamp.tier(at: time)
            let settings = BaseballGenerator.settings(for: tier)
            pitch = BaseballGenerator.pitch(settings, rng: &rng)
            self.tier = tier
            window = settings.window
        } else {
            pitch = puzzle.pitches[min(pitchIndex, puzzle.pitches.count - 1)]
        }
        pitchTime = 0
        swingStart = nil
        contactChecked = false
        result = nil
        resultTime = 0
    }
}
