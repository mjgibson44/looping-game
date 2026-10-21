import Foundation

/// One shot at an island green, with retro-golf's three-tap swing meter:
/// 1. **Swing**: the marker leaves the sweet spot and slides left; further left is more power.
/// 2. **Set**: locks the power; the marker heads back right.
/// 3. **Hit**: commits. Where the marker sits against the sweet spot sets the curve.
/// Running off the right edge of the meter is a mishit. The ball must come to rest on the green.
/// Stopping in the bullseye around the pin earns a bonus, and holing it a bigger one.
/// In Infinite there's one shot per green and no win: every ball that stops on the green scores
/// and brings a fresh green from the tier at the current play time (`InfiniteRamp`); the first
/// shot that misses ends it.
/// Scored (a Points duel), a ball on the green scores by how close to the pin it stopped (`quality`).
struct IslandGolfModel {
    enum Outcome: Equatable { case playing, won, lost }
    enum Phase: Equatable { case aiming, backswing, downswing, flying, rolling, done }

    typealias Point = IslandGolfPuzzle.Point

    /// A resolved shot: the ground track is a quadratic curve from the tee through `control`
    /// to `end`, then a straight roll to `rest`.
    struct Shot: Equatable {
        let control: Point
        let end: Point
        let rest: Point
        let carry: Double
        /// Apex height above the ground track (yards), for drawing.
        let peak: Double
        let landsOnGreen: Bool
        let restsOnGreen: Bool
        let whiff: Bool
        /// Dropped in the cup: a hole in one. `rest` is then the pin.
        var holed = false
        /// Came to rest in the bullseye (and wasn't holed).
        var bullseye = false
    }

    static let bullseyeBonus: TimeInterval = 2
    static let holeInOneBonus: TimeInterval = 5

    // MARK: Swing meter (retro-golf's feel)

    /// Marker rest position across the meter (0 = far left, 1 = far right).
    static let sweetSpot = 0.75
    static let backswingDuration = 0.72
    static let downswingDuration = 0.57

    // MARK: Shot physics (retro-golf's HoleScene)

    /// Fraction of carry the ball curves sideways per unit of accuracy, for a 7 iron.
    static let curveFactor = 0.7
    static let curveReferenceYards = 160.0
    /// Longer clubs curve more for the same swing error.
    static let curveClubExponent = 1.9
    /// Yards of push per mph of wind on a full shot.
    static let windYardsPerMph = 2.2
    static let windReferenceYards = 250.0
    /// Roll after landing on the green, as a fraction of retro-golf's fairway roll (the green
    /// is soft and the target is small).
    static let greenRollGrip = 0.25

    // MARK: Pacing

    static let aimStep = 1.0
    static let maxAim = 30.0
    static let flightDuration = 1.5
    static let rollDuration = 0.45
    /// Pause on the result before the round reports.
    static let resultPause = 0.6

    /// The green being played. Infinite replaces it after every shot that holds the green.
    private(set) var puzzle: IslandGolfPuzzle
    /// Infinite rules: one shot per green, endless greens, no win.
    let infinite: Bool
    /// Infinite: the run's seed, from which each green's own seed is derived.
    private let seed: UInt64
    /// Infinite: greens held so far. The current green's index.
    private(set) var greens = 0
    /// Infinite: the score, points for every green held by how close to the pin the ball stopped
    /// (`greenPoints`), with a big bonus for a hole in one.
    private(set) var points = 0
    /// Infinite: what the last green scored, for the result word.
    private(set) var lastPoints = 0
    /// Infinite: the tier the current green was drawn from.
    private(set) var tier: Tier?
    /// Degrees, 0 straight up the hole, positive right.
    private(set) var aim: Double = 0
    private(set) var phase: Phase = .aiming
    /// Meter marker position, 0...1.
    private(set) var marker = Self.sweetSpot
    private var backswingGoingLeft = true
    private(set) var lockedPower: Double = 0
    /// Where the power was locked, kept on the meter for reference.
    private(set) var backswingMark: Double?
    private(set) var shot: Shot?
    private(set) var phaseTime: Double = 0
    private(set) var time: Double = 0
    private(set) var outcome: Outcome = .playing

    init(puzzle: IslandGolfPuzzle) {
        self.puzzle = puzzle
        infinite = false
        seed = 0
    }

    /// An endless Infinite round, starting at `InfiniteRamp.startTier`.
    init(infiniteSeed seed: UInt64) {
        let tier = InfiniteRamp.tier(at: 0)
        puzzle = IslandGolfGenerator.infiniteGreen(seed: seed, index: 0, tier: tier)
        infinite = true
        self.seed = seed
        self.tier = tier
    }

    var canAim: Bool { phase == .aiming && outcome == .playing }

    /// Seconds earned once the ball has stopped: the hole in one or the bullseye, else nil.
    var bonusSeconds: TimeInterval? {
        guard phase == .done, let shot else { return nil }
        if shot.holed { return Self.holeInOneBonus }
        return shot.bullseye ? Self.bullseyeBonus : nil
    }

    /// Infinite: up to this many points for a ball on the green, by how close to the pin it stopped
    /// (the same measure as a Points duel's), at least 1...
    static let maxGreenPoints = 10
    /// ...and this many for a hole in one.
    static let holeInOnePoints = 30

    static func greenPoints(quality: Double, holed: Bool) -> Int {
        holed ? holeInOnePoints : max(1, Int((Double(maxGreenPoints) * quality).rounded()))
    }

    /// Scored: how close to the pin the ball stopped, 1 when holed falling linearly to 0 at the
    /// green's edge (measured out from the pin through the ball). 0 off the green or before it stops.
    var quality: Double {
        guard phase == .done, let shot, shot.restsOnGreen else { return 0 }
        return Self.quality(rest: shot.rest, holed: shot.holed, on: puzzle)
    }

    static func quality(rest: Point, holed: Bool, on puzzle: IslandGolfPuzzle) -> Double {
        if holed { return 1 }
        let edge = puzzle.edgeDistance(fromPinThrough: rest)
        guard edge > 0 else { return 0 }
        return min(1, max(0, 1 - rest.distance(to: puzzle.pin) / edge))
    }

    /// A mishit only dribbles, so it doesn't hang in the air as long.
    var flightDuration: Double { shot?.whiff == true ? 0.5 : Self.flightDuration }

    /// Meter position whose power carries the ball to the pin and rolls out on it in calm air.
    var pinMarker: Double {
        let carry = puzzle.pinDistance / (1 + Self.rollFraction(carry: puzzle.pinDistance))
        let power = min(1, carry / puzzle.club.yards)
        return Self.sweetSpot * (1 - power)
    }

    /// The button's label for the next tap.
    var swingLabel: String {
        switch phase {
        case .aiming: "Swing"
        case .backswing: "Set"
        case .downswing: "Hit"
        case .flying, .rolling, .done: "…"
        }
    }

    var canSwing: Bool { outcome == .playing && [.aiming, .backswing, .downswing].contains(phase) }

    mutating func nudgeAim(by steps: Double) {
        guard canAim else { return }
        aim = min(max(aim + steps * Self.aimStep, -Self.maxAim), Self.maxAim)
    }

    /// The swing button: start the backswing, lock the power, then commit the shot.
    mutating func tapSwing() {
        guard outcome == .playing else { return }
        switch phase {
        case .aiming:
            marker = Self.sweetSpot
            backswingGoingLeft = true
            backswingMark = nil
            phase = .backswing
        case .backswing:
            backswingMark = marker
            lockedPower = min(max((Self.sweetSpot - marker) / Self.sweetSpot, 0), 1)
            phase = .downswing
        case .downswing:
            launch(Self.shot(for: puzzle, aim: aim, power: max(0.05, lockedPower), accuracy: Self.sweetSpot - marker))
        case .flying, .rolling, .done:
            break
        }
    }

    mutating func step(dt: Double) {
        guard outcome == .playing else { return }
        time += dt
        switch phase {
        case .aiming:
            break
        case .backswing:
            marker += (backswingGoingLeft ? -1 : 1) * Self.sweetSpot / Self.backswingDuration * dt
            if marker <= 0 {
                marker = 0
                backswingGoingLeft = false
            }
            if marker >= 1 {
                marker = 1
                launch(Self.whiff(aim: aim))
            }
        case .downswing:
            marker += dt / Self.downswingDuration
            if marker >= 1 {
                marker = 1
                launch(Self.whiff(aim: aim))
            }
        case .flying:
            phaseTime += dt
            if phaseTime >= flightDuration {
                phaseTime = 0
                phase = shot?.landsOnGreen == true ? .rolling : .done
            }
        case .rolling:
            phaseTime += dt
            if phaseTime >= Self.rollDuration {
                phaseTime = 0
                phase = .done
                // Infinite scores the green the moment the ball stops on it.
                if infinite, let shot, shot.restsOnGreen {
                    greens += 1
                    lastPoints = Self.greenPoints(quality: quality, holed: shot.holed)
                    points += lastPoints
                }
            }
        case .done:
            phaseTime += dt
            if phaseTime >= Self.resultPause {
                let held = shot?.restsOnGreen == true
                if infinite && held {
                    nextGreen()
                } else {
                    outcome = held ? .won : .lost
                }
            }
        }
    }

    /// Infinite: tee up a fresh green from the tier at the current play time.
    private mutating func nextGreen() {
        let tier = InfiniteRamp.tier(at: time)
        puzzle = IslandGolfGenerator.infiniteGreen(seed: seed, index: greens, tier: tier)
        self.tier = tier
        aim = 0
        phase = .aiming
        marker = Self.sweetSpot
        backswingGoingLeft = true
        lockedPower = 0
        backswingMark = nil
        shot = nil
        phaseTime = 0
    }

    private mutating func launch(_ shot: Shot) {
        self.shot = shot
        phaseTime = 0
        phase = .flying
    }

    // MARK: Drawing helpers

    /// The ball's ground position and height above it right now.
    var ball: (position: Point, height: Double) {
        guard let shot else { return (Point(x: 0, y: 0), 0) }
        switch phase {
        case .flying:
            let t = min(phaseTime / flightDuration, 1)
            let u = 1 - t
            let position = Point(
                x: 2 * u * t * shot.control.x + t * t * shot.end.x,
                y: 2 * u * t * shot.control.y + t * t * shot.end.y
            )
            return (position, shot.peak * sin(Double.pi * t))
        case .rolling:
            let t = min(phaseTime / Self.rollDuration, 1)
            let eased = 1 - (1 - t) * (1 - t)
            return (Point(x: shot.end.x + (shot.rest.x - shot.end.x) * eased,
                          y: shot.end.y + (shot.rest.y - shot.end.y) * eased), 0)
        case .done:
            return (shot.landsOnGreen ? shot.rest : shot.end, 0)
        case .aiming, .backswing, .downswing:
            return (Point(x: 0, y: 0), 0)
        }
    }

    // MARK: Physics

    static func rollFraction(carry: Double) -> Double {
        min(carry * 0.09, 22) / carry * greenRollGrip
    }

    /// retro-golf's approach shot: carry from power, pushed along and across by the wind, curved
    /// sideways by the swing accuracy (more for longer clubs), then a short roll on the green.
    static func shot(for puzzle: IslandGolfPuzzle, aim: Double, power: Double, accuracy: Double) -> Shot {
        let a = aim * Double.pi / 180
        let dir = Point(x: sin(a), y: cos(a))
        let perp = Point(x: cos(a), y: -sin(a))  // right of travel
        let wind = puzzle.windVector
        let along = wind.x * dir.x + wind.y * dir.y
        let cross = wind.x * perp.x + wind.y * perp.y

        let baseCarry = max(10, puzzle.club.yards * power)
        let windScale = baseCarry / windReferenceYards
        let carry = max(10, baseCarry + along * windYardsPerMph * windScale)
        let clubAmplifier = pow(puzzle.club.yards / curveReferenceYards, curveClubExponent)
        let lateral = accuracy * curveFactor * clubAmplifier * carry + cross * windYardsPerMph * windScale

        let end = Point(x: dir.x * carry + perp.x * lateral, y: dir.y * carry + perp.y * lateral)
        let control = Point(x: dir.x * carry * 0.55 + perp.x * lateral * 0.15,
                            y: dir.y * carry * 0.55 + perp.y * lateral * 0.15)
        let landsOnGreen = puzzle.isOnGreen(end)
        var rest = end
        var holed = false
        if landsOnGreen {
            let roll = carry * rollFraction(carry: carry)
            let hx = end.x - control.x, hy = end.y - control.y
            let length = max(1e-9, hypot(hx, hy))
            rest = Point(x: end.x + hx / length * roll, y: end.y + hy / length * roll)
            // The ball drops if it lands in the cup or rolls over it.
            if distance(from: puzzle.pin, toSegment: end, rest) <= IslandGolfPuzzle.cupRadius {
                holed = true
                rest = puzzle.pin
            }
        }
        let restsOnGreen = landsOnGreen && puzzle.isOnGreen(rest)
        return Shot(
            control: control, end: end, rest: rest, carry: carry, peak: min(carry * 0.18, 26),
            landsOnGreen: landsOnGreen, restsOnGreen: restsOnGreen, whiff: false,
            holed: holed, bullseye: restsOnGreen && !holed && puzzle.isInBullseye(rest)
        )
    }

    /// Shortest distance from `p` to the segment a→b.
    static func distance(from p: Point, toSegment a: Point, _ b: Point) -> Double {
        let dx = b.x - a.x, dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        let u = lengthSquared > 0 ? min(1, max(0, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSquared)) : 0
        return hypot(a.x + u * dx - p.x, a.y + u * dy - p.y)
    }

    /// A topped shot that dribbles off the tee into the water.
    static func whiff(aim: Double) -> Shot {
        let a = aim * Double.pi / 180
        let end = Point(x: sin(a) * 8, y: cos(a) * 8)
        return Shot(control: Point(x: end.x / 2, y: end.y / 2), end: end, rest: end, carry: 8, peak: 0,
                    landsOnGreen: false, restsOnGreen: false, whiff: true)
    }
}
