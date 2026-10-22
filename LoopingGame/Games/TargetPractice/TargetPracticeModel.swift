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
    /// The arrow struck the bullseye strip across the middle of the target.
    var bullseye = false
    /// The arrow stuck in the barrier.
    var blocked = false
    /// For a hit: how far above (+) or below (−) the target's centre the tip struck.
    var offset: Double?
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

    private(set) var puzzle: TargetPracticePuzzle
    /// Infinite: the run's seed, for building each setup. Nil in a normal round.
    private let endlessSeed: UInt64?
    /// Infinite: setups built so far (the current one is `setup`, from 0).
    private(set) var setup = 0
    /// Targets hit (Infinite's score).
    private(set) var hits = 0
    /// Play time across every setup (it drives the Infinite tier).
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

    /// The arrow that won the round hit the bullseye strip. The view awards the bonus once.
    var bonusEarned: Bool { shots.last?.bullseye == true }

    /// Scored (a Points duel): the average of a shots factor (1 for a first-arrow hit, 2/3 for the
    /// second, 1/3 for the third) and accuracy (1 at the target's centre, 0 at its top or bottom
    /// edge). 0 until an arrow hits.
    var quality: Double {
        guard let index = shots.firstIndex(where: \.hit), let offset = shots[index].offset else { return 0 }
        return Self.quality(arrow: index, of: puzzle.shots, offset: offset, halfHeight: puzzle.targetHalfHeight)
    }

    /// `arrow` is the hitting arrow's index from 0, out of `shots` arrows.
    static func quality(arrow: Int, of shots: Int, offset: Double, halfHeight: Double) -> Double {
        let shotsFactor = Double(max(0, shots - arrow)) / Double(max(1, shots))
        let accuracy = halfHeight > 0 ? min(1, max(0, 1 - abs(offset) / halfHeight)) : 0
        return (shotsFactor + accuracy) / 2
    }

    init(puzzle: TargetPracticePuzzle) {
        self.puzzle = puzzle
        endlessSeed = nil
    }

    /// Infinite: one arrow per setup and a miss ends the run. Every hit scores and builds a new
    /// setup at the `InfiniteRamp` tier for the play time so far.
    init(endlessSeed seed: UInt64, bonuses: Bool = false) {
        endlessSeed = seed
        puzzle = TargetPracticeGenerator.endlessSetup(seed: seed, index: 0, tier: InfiniteRamp.tier(at: 0), bonuses: bonuses)
    }

    var isEndless: Bool { endlessSeed != nil }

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
                if let endlessSeed {
                    nextSetup(seed: endlessSeed)
                } else {
                    outcome = .won
                }
            } else if shotsRemaining == 0 {
                outcome = .lost
            } else {
                phase = .aiming
                phaseStart = time
                lockedAngle = nil
            }
        }
    }

    /// Infinite: clears the last setup away and builds the next one.
    private mutating func nextSetup(seed: UInt64) {
        setup += 1
        puzzle = TargetPracticeGenerator.endlessSetup(seed: seed, index: setup, tier: InfiniteRamp.tier(at: time),
                                                     bonuses: puzzle.bullseye)
        shots = []
        current = nil
        targetTime = 0
        flightTime = 0
        phase = .aiming
        phaseStart = time
        lockedAngle = nil
    }

    private mutating func advanceArrow(dt: Double) {
        guard var shot = current else { return }
        let tune = TargetPracticeTuning.self
        let previous = shot.arc.position(at: flightTime)
        flightTime += dt
        let next = shot.arc.position(at: flightTime)
        shot.trace.append(next)

        let pad = tune.hitForgiveness
        let entry = Self.segment(
            previous, next,
            entersRectFromX: puzzle.targetX - tune.targetHalfWidth - pad, toX: puzzle.targetX + tune.targetHalfWidth + pad,
            fromY: targetY - puzzle.targetHalfHeight - pad, toY: targetY + puzzle.targetHalfHeight + pad
        )
        let hit = entry != nil
        let blocked = puzzle.barrier?.contains(next, pad: 0.03) ?? false
        let landed = next.y <= 0 || next.x >= tune.fieldWidth + 0.5 || flightTime >= tune.maxFlightTime
        if let entry {
            shot.hit = true
            // Where the tip struck decides the bullseye; the arrow stays stuck there.
            shot.bullseye = puzzle.bullseye && abs(entry.y - targetY) <= puzzle.stripHalfHeight + tune.stripForgiveness
            shot.offset = entry.y - targetY
            shot.trace[shot.trace.count - 1] = entry
        } else if blocked {
            shot.blocked = true
        }
        if hit || blocked || landed {
            if hit { hits += 1 }
            shots.append(shot)
            current = nil
            phase = .settling
            phaseStart = time
        } else {
            current = shot
        }
    }

    /// Where segment a→b first touches the rectangle `minX...maxX` × `minY...maxY`, or nil if it
    /// misses (Liang–Barsky clipping). A segment that starts inside touches at `a`.
    static func segment(_ a: TargetPracticePoint, _ b: TargetPracticePoint,
                        entersRectFromX minX: Double, toX maxX: Double,
                        fromY minY: Double, toY maxY: Double) -> TargetPracticePoint? {
        let dx = b.x - a.x, dy = b.y - a.y
        var enter = 0.0, exit = 1.0
        for (p, q) in [(-dx, a.x - minX), (dx, maxX - a.x), (-dy, a.y - minY), (dy, maxY - a.y)] {
            if p == 0 {
                if q < 0 { return nil }
                continue
            }
            let u = q / p
            if p < 0 { enter = max(enter, u) } else { exit = min(exit, u) }
            if enter > exit { return nil }
        }
        return TargetPracticePoint(x: a.x + enter * dx, y: a.y + enter * dy)
    }
}
