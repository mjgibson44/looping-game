import Foundation

/// World units: the floor is y = 0 and the ceiling y = `viewHeight`; the visible strip is
/// `viewWidth` units wide. The bird stays at screen x = `birdX` while the world scrolls left at
/// `speed` units/s, so its world x is `birdX + speed * time`.
enum FlutterTuning {
    static let viewWidth = 6.4
    static let viewHeight = 7.5
    /// The canvas also shows this much ground below the floor.
    static let groundDepth = 0.4

    static let birdX = 1.6
    /// Drawn radius of the bird; the hitbox is a little smaller to be fair.
    static let birdRadius = 0.26
    static let hitRadius = 0.22

    static let gravity = 18.0
    /// A flap sets the upward speed to this (it doesn't add up), so a flap always rises
    /// `flapRise` units before falling again.
    static let flapVelocity = 5.4
    static let maxFallSpeed = 9.0
    static var flapRise: Double { flapVelocity * flapVelocity / (2 * gravity) }
    /// The bird starts here and gets one free flap when the round starts (or, on the first tiers,
    /// hovers here for a moment, see `FlutterPuzzle.hover`).
    static let startY = 3.4

    static let pipeWidth = 0.7
    /// Seconds before the first gate's centre reaches the bird (from tier 3; the first tiers give
    /// longer, see `FlutterGenerator.Params.leadIn`).
    static let leadIn = 1.4
    /// A gap's edges (including its movement) stay at least this far from the floor and ceiling.
    static let edgeMargin = 0.7

    /// Reachability: between gates the course never asks the bird to climb faster than
    /// `climbRate` or drop faster than `dropRate` (units/s), leaving `settleTime` to line up.
    /// Steady flapping three to five times a second climbs at about 3–4 units/s.
    static let climbRate = 2.8
    static let dropRate = 3.5
    static let settleTime = 0.15

    /// A moving gap bobs up and down with this period (s).
    static let movePeriod = 2.6

    static let bonusSeconds = 2
    static let bonusRadius = 0.2
    /// The bonus diamond's centre sits this far inside the gap from one of its edges.
    static let bonusInset = 0.25

    /// Points duel: radius of the dot drawn at each gap's centre.
    static let aimDotRadius = 0.07
}

struct FlutterGate: Equatable {
    /// World x of the pipes' centre line.
    let x: Double
    /// Gap centre when not moving (and the centre of its bobbing).
    let baseY: Double
    let gapHeight: Double
    /// Vertical bobbing amplitude (0 for a still gap).
    let amplitude: Double
    /// Bobbing phase (radians).
    let phase: Double

    func gapCenter(at time: Double) -> Double {
        guard amplitude > 0 else { return baseY }
        return baseY + amplitude * sin(phase + 2 * .pi * time / FlutterTuning.movePeriod)
    }

    func gapBottom(at time: Double) -> Double { gapCenter(at: time) - gapHeight / 2 }
    func gapTop(at time: Double) -> Double { gapCenter(at: time) + gapHeight / 2 }
    var minX: Double { x - FlutterTuning.pipeWidth / 2 }
    var maxX: Double { x + FlutterTuning.pipeWidth / 2 }
}

struct FlutterBonus: Equatable {
    let gateIndex: Int
    /// Offset from the gate's gap centre (moves with the gap).
    let offset: Double
}

struct FlutterPuzzle: Equatable {
    let speed: Double
    let gates: [FlutterGate]
    let bonus: FlutterBonus?
    /// Seconds the bird holds its starting height before gravity takes it, unless it flaps first
    /// (0: it opens with a free flap instead). Gives a moment to get oriented on the first tiers.
    var hover: Double = 0

    /// Seconds between the bird's back clearing gate `index - 1` (or the start, for 0) and its front
    /// reaching gate `index`.
    func freeTime(before index: Int) -> Double {
        let r = FlutterTuning.hitRadius
        let entry = (gates[index].minX - r - FlutterTuning.birdX) / speed
        let exit = index == 0 ? 0 : (gates[index - 1].maxX + r - FlutterTuning.birdX) / speed
        return entry - exit
    }

    /// Elapsed seconds at which the bird clears the last gate (the round is won then).
    var finishTime: Double {
        (gates.last!.maxX + FlutterTuning.hitRadius - FlutterTuning.birdX) / speed
    }

    func bonusPosition(at time: Double) -> (x: Double, y: Double)? {
        guard let bonus else { return nil }
        let gate = gates[bonus.gateIndex]
        return (gate.x, gate.gapCenter(at: time) + bonus.offset)
    }
}

enum FlutterGenerator {
    struct Params: Equatable {
        var speed: Double
        var gateCount: Int
        var gapHeight: Double
        /// Distance between consecutive gates' centres (units).
        var spacing: Double
        /// Largest change in gap height from one gate to the next (before the reach limit).
        var swing: Double
        /// Every change is at least this share of `swing` (where the slope allows), so higher tiers
        /// keep making the bird climb and dive.
        var minSwing: Double
        /// Seconds before the first gate's centre reaches the bird.
        var leadIn: Double = FlutterTuning.leadIn
        /// Seconds the bird hovers at the start until the first flap (`FlutterPuzzle.hover`).
        var hover: Double = 0
    }

    /// Per-tier tuning. Edit these to tune the game.
    ///
    /// ┌──────┬───────┬───────┬──────┬─────────┬───────┬───────────┐
    /// │ Tier │ Speed │ Gates │ Gap  │ Spacing │ Swing │ Min swing │
    /// ├──────┼───────┼───────┼──────┼─────────┼───────┼───────────┤
    /// │  1   │  3.4  │   5   │ 2.1  │   3.8   │  1.6  │   50%     │
    /// │  2   │  3.8  │   5   │ 1.95 │   4.0   │  1.9  │   55%     │
    /// │  3   │  4.2  │   6   │ 1.72 │   4.2   │  2.2  │   60%     │
    /// │  4   │  4.5  │   6   │ 1.6  │   4.4   │  2.4  │   65%     │
    /// │  5   │  4.8  │   6   │ 1.5  │   4.5   │  2.6  │   70%     │
    /// │  6   │  5.1  │   7   │ 1.42 │   4.6   │  2.8  │   75%     │
    /// └──────┴───────┴───────┴──────┴─────────┴───────┴───────────┘
    /// One flap rises about 0.8 and the bird is 0.44 across, so a gap under about 1.3 can't be
    /// flown through.
    /// Tiers 1 and 2 also give time to get oriented: the bird hovers for 1 s (0.6 s) until the first
    /// flap, and the first gate arrives after 2.1 s (1.8 s) instead of 1.4 s.
    /// Gaps never move. A swing is also capped by how far the bird can climb or drop between two
    /// gates, so wider spacing on high tiers leaves room for the bigger ones. The course scrolls
    /// at a fixed speed, so its length (at most the reward minus 3 s) is set by the gate count,
    /// spacing and speed.
    static func params(for tier: Tier) -> Params {
        tier.pick(
            Params(speed: 3.4, gateCount: 5, gapHeight: 2.1, spacing: 3.8, swing: 1.6, minSwing: 0.5,
                   leadIn: 2.1, hover: 1.0),
            Params(speed: 3.8, gateCount: 5, gapHeight: 1.95, spacing: 4.0, swing: 1.9, minSwing: 0.55,
                   leadIn: 1.8, hover: 0.6),
            Params(speed: 4.2, gateCount: 6, gapHeight: 1.72, spacing: 4.2, swing: 2.2, minSwing: 0.6),
            Params(speed: 4.5, gateCount: 6, gapHeight: 1.6, spacing: 4.4, swing: 2.4, minSwing: 0.65),
            Params(speed: 4.8, gateCount: 6, gapHeight: 1.5, spacing: 4.5, swing: 2.6, minSwing: 0.7),
            Params(speed: 5.1, gateCount: 7, gapHeight: 1.42, spacing: 4.6, swing: 2.8, minSwing: 0.75)
        )
    }

    static func params(difficulty: Double) -> Params {
        params(for: Tier(difficulty: difficulty))
    }

    /// The largest rise and drop (in gap centre, counting both gaps' bobbing) the bird can manage
    /// in `freeTime` seconds.
    static func reach(freeTime: Double) -> (up: Double, down: Double) {
        let t = max(0, freeTime - FlutterTuning.settleTime)
        return (FlutterTuning.climbRate * t, FlutterTuning.dropRate * t)
    }

    /// With `bonuses` off (no time bank to pay into) there is no bonus diamond; the gates are the same.
    static func generate(difficulty: Double, rng: inout SeededRNG, bonuses: Bool = true) -> FlutterPuzzle {
        let p = params(difficulty: difficulty)
        let tune = FlutterTuning.self
        var gates: [FlutterGate] = []
        var previousY = tune.startY
        var previousAmplitude = 0.0

        for index in 0..<p.gateCount {
            let x = tune.birdX + p.speed * p.leadIn + Double(index) * p.spacing
            let amplitude = 0.0
            let phase = 0.0
            let low = tune.edgeMargin + p.gapHeight / 2 + amplitude
            let high = tune.viewHeight - tune.edgeMargin - p.gapHeight / 2 - amplitude

            let entry = (x - tune.pipeWidth / 2 - tune.hitRadius - tune.birdX) / p.speed
            let exit = index == 0 ? 0 : (x - p.spacing + tune.pipeWidth / 2 + tune.hitRadius - tune.birdX) / p.speed
            let reach = reach(freeTime: entry - exit)
            let bob = amplitude + previousAmplitude
            let up = max(0, min(index == 0 ? .infinity : p.swing, reach.up - bob))
            let down = max(0, min(index == 0 ? .infinity : p.swing, reach.down - bob))
            let lo = max(low, previousY - down)
            let hi = min(high, previousY + up)

            let y: Double
            if index == 0 {
                y = Double.lerp(lo, hi, rng.unit())
            } else {
                // A real swing: at least the tier's minimum share of its swing, up or down, where it fits.
                let magnitude = Double.lerp(p.swing * p.minSwing, p.swing, rng.unit())
                let roomUp = hi - previousY
                let roomDown = previousY - lo
                var goUp = rng.chance(0.5)
                // Turn round when the chosen way is too short and the other way has more room.
                if goUp, roomUp < magnitude, roomDown > roomUp { goUp = false }
                else if !goUp, roomDown < magnitude, roomUp > roomDown { goUp = true }
                y = min(max(previousY + (goUp ? magnitude : -magnitude), lo), hi)
            }
            gates.append(FlutterGate(x: x, baseY: y, gapHeight: p.gapHeight, amplitude: amplitude, phase: phase))
            previousY = y
            previousAmplitude = amplitude
        }

        // The bonus: a diamond tucked under the top lip or over the bottom lip of a later gate.
        let bonusGate = 1 + Int(rng.unit() * Double(p.gateCount - 1))
        let side = rng.chance(0.5) ? 1.0 : -1.0
        let bonus = FlutterBonus(gateIndex: bonusGate, offset: side * (p.gapHeight / 2 - tune.bonusInset))
        return FlutterPuzzle(speed: p.speed, gates: gates, bonus: bonuses ? bonus : nil, hover: p.hover)
    }
}
