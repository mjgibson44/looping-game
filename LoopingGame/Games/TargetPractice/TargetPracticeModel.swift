import Foundation

struct TargetPracticePoint: Equatable {
    var x: Double
    var y: Double
}

/// Exact projectile motion from the bow.
struct TargetPracticeArc: Equatable {
    let angleDegrees: Double
    let speed: Double

    func position(at t: Double) -> TargetPracticePoint {
        let tune = TargetPracticeTuning.self
        let theta = angleDegrees * .pi / 180
        return TargetPracticePoint(
            x: tune.bowX + speed * cos(theta) * t,
            y: tune.bowY + speed * sin(theta) * t - 0.5 * tune.gravity * t * t
        )
    }

    /// Direction of travel in radians (screen-independent, y up).
    func heading(at t: Double) -> Double {
        let theta = angleDegrees * .pi / 180
        return atan2(speed * sin(theta) - TargetPracticeTuning.gravity * t, speed * cos(theta))
    }
}

struct TargetPracticeShot: Equatable {
    let arc: TargetPracticeArc
    var trace: [TargetPracticePoint]
    var hit: Bool
    /// The arrow stuck in the barrier.
    var blocked = false
}

struct TargetPracticeModel {
    enum Outcome: Equatable {
        case playing, won, lost
    }

    enum Phase: Equatable {
        case aiming
        case powering
        case flying
        /// Waiting a moment after a shot resolved.
        case settling
    }

    let puzzle: TargetPracticePuzzle
    private(set) var time: Double = 0
    private(set) var phase: Phase = .aiming
    private(set) var phaseStart: Double = 0
    private(set) var lockedAngle: Double?
    /// Finished shots, oldest first.
    private(set) var shots: [TargetPracticeShot] = []
    /// The arrow in flight.
    private(set) var current: TargetPracticeShot?
    private(set) var flightTime: Double = 0
    private(set) var outcome: Outcome = .playing
    /// Clock for the moving target; it stops once an arrow hits so the arrow stays stuck in it.
    private(set) var targetTime: Double = 0

    /// Where the target centre is right now.
    var targetY: Double { puzzle.targetY(at: targetTime) }

    init(puzzle: TargetPracticePuzzle) {
        self.puzzle = puzzle
    }

    var shotsFired: Int { shots.count + (current == nil ? 0 : 1) }
    var shotsRemaining: Int { puzzle.shots - shotsFired }

    /// Angle shown by the aim line (sweeping while aiming, locked afterwards).
    var displayAngle: Double {
        if phase == .aiming {
            return .lerp(TargetPracticeTuning.minAngle, TargetPracticeTuning.maxAngle,
                         Self.triangle(time - phaseStart, period: puzzle.aimPeriod))
        }
        return lockedAngle ?? current?.arc.angleDegrees ?? TargetPracticeTuning.minAngle
    }

    /// Power meter value 0...1 (only meaningful while powering).
    var displayPower: Double {
        phase == .powering ? Self.triangle(time - phaseStart, period: puzzle.powerPeriod) : 0
    }

    /// 0 → 1 → 0 triangle wave starting at 0.
    static func triangle(_ t: Double, period: Double) -> Double {
        let f = (t / period).truncatingRemainder(dividingBy: 1)
        return 1 - abs(f * 2 - 1)
    }

    /// The single button: lock angle, then lock power and fire.
    mutating func tap() {
        guard outcome == .playing else { return }
        switch phase {
        case .aiming:
            lockedAngle = displayAngle
            phase = .powering
            phaseStart = time
        case .powering:
            fire(angleDegrees: lockedAngle ?? displayAngle, power: displayPower)
        case .flying, .settling:
            break
        }
    }

    /// Launch an arrow. Exposed for tests; the UI goes through `tap()`.
    mutating func fire(angleDegrees: Double, power: Double) {
        guard outcome == .playing, shotsRemaining > 0, current == nil else { return }
        let tune = TargetPracticeTuning.self
        let angle = min(tune.maxAngle, max(tune.minAngle, angleDegrees))
        let arc = TargetPracticeArc(angleDegrees: angle, speed: tune.speed(forPower: min(1, max(0, power))))
        current = TargetPracticeShot(arc: arc, trace: [arc.position(at: 0)], hit: false)
        lockedAngle = angle
        flightTime = 0
        phase = .flying
        phaseStart = time
    }

    mutating func step(dt: Double) {
        guard outcome == .playing else { return }
        time += dt
        if !shots.contains(where: \.hit) { targetTime += dt }
        switch phase {
        case .aiming, .powering:
            break
        case .flying:
            advanceArrow(dt: dt)
        case .settling:
            guard time - phaseStart >= TargetPracticeTuning.settleTime else { return }
            if shots.last?.hit == true {
                outcome = .won
            } else if shotsRemaining == 0 {
                outcome = .lost
            } else {
                phase = .aiming
                phaseStart = time
                lockedAngle = nil
            }
        }
    }

    private mutating func advanceArrow(dt: Double) {
        guard var shot = current else { return }
        let tune = TargetPracticeTuning.self
        let previous = shot.arc.position(at: flightTime)
        flightTime += dt
        let next = shot.arc.position(at: flightTime)
        shot.trace.append(next)

        let hit = Self.segment(previous, next, passesWithin: puzzle.targetRadius + tune.hitForgiveness,
                               of: TargetPracticePoint(x: puzzle.targetX, y: targetY))
        let blocked = puzzle.barrier?.contains(next, pad: 0.03) ?? false
        let landed = next.y <= 0 || next.x >= tune.fieldWidth + 0.5 || flightTime >= tune.maxFlightTime
        if hit {
            shot.hit = true
        } else if blocked {
            shot.blocked = true
        }
        if hit || blocked || landed {
            shots.append(shot)
            current = nil
            phase = .settling
            phaseStart = time
        } else {
            current = shot
        }
    }

    /// Whether segment a→b comes within `radius` of `c`.
    static func segment(_ a: TargetPracticePoint, _ b: TargetPracticePoint,
                        passesWithin radius: Double, of c: TargetPracticePoint) -> Bool {
        let dx = b.x - a.x, dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        var u = 0.0
        if lengthSquared > 0 {
            u = min(1, max(0, ((c.x - a.x) * dx + (c.y - a.y) * dy) / lengthSquared))
        }
        let px = a.x + u * dx - c.x, py = a.y + u * dy - c.y
        return px * px + py * py <= radius * radius
    }
}
