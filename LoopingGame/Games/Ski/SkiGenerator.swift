import Foundation

/// World units: the slope is `width` units wide and course y grows downhill, from the start
/// (y = 0) to the finish line. The skier is at course y = `distance`; the view shows
/// `lookahead` units of course ahead of the skier and `skierFromBottom` units behind.
enum SkiTuning {
    static let width = 6.0
    /// Visible course height. The canvas is `width × viewHeight` units.
    static let viewHeight = 10.5
    /// The skier sits this far above the bottom of the view.
    static let skierFromBottom = 2.4
    static let lookahead = viewHeight - skierFromBottom

    /// Collision radius of the skier.
    static let skierHitRadius = 0.18
    /// The slider steers the skier's target x within `minX...maxX`.
    static let minX = 0.55
    static let maxX = width - 0.55
    /// The skier slides toward the target no faster than this (units/s).
    static let maxLateralSpeed = 4.4
    /// The course never needs more than this fraction of `maxLateralSpeed` along the racing line.
    static let reachFraction = 0.6
    /// A gate counts when the skier's centre is at least this far inside the poles.
    static let passInset = 0.1

    /// Seconds from the start to the first gate.
    static let leadIn = 1.7
    /// Seconds from the last gate to the finish line.
    static let finishTail = 0.9
    /// No obstacles in the first stretch of course.
    static let startClear = 2.5
    /// Obstacles keep at least this far (edge to centre) from a gate's poles and the line between them,
    /// and from the finish line.
    static let gateClearance = 0.3
    /// Minimum gap between two obstacles' edges.
    static let obstacleSpacing = 0.12

    /// A trail point is recorded every this many units of course (for the ski tracks).
    static let trailSpacing = 0.06
    /// Time constant (s) for the smoothed lean used to draw the skis and spray.
    static let leanSmoothing = 0.1
}

struct SkiPoint: Equatable {
    let x: Double
    let y: Double
}

struct SkiGate: Equatable {
    /// Centre between the poles.
    let x: Double
    let y: Double
    /// Distance between the two poles.
    let opening: Double

    var leftPole: Double { x - opening / 2 }
    var rightPole: Double { x + opening / 2 }

    /// Whether a skier crossing the gate line at `skierX` passes through.
    func admits(_ skierX: Double) -> Bool {
        abs(skierX - x) <= opening / 2 - SkiTuning.passInset
    }
}

enum SkiObstacleKind: Equatable {
    case tree, rock
}

struct SkiObstacle: Equatable {
    let kind: SkiObstacleKind
    let x: Double
    let y: Double
    /// Collision radius.
    let radius: Double
    /// Outline radius factors for rocks (empty for trees).
    let shape: [Double]
}

/// A soft snow mound, purely decorative.
struct SkiBump: Equatable {
    let x: Double
    let y: Double
    let size: Double
}

struct SkiPuzzle: Equatable {
    /// Downhill speed (units/s).
    let speed: Double
    /// Sorted by y.
    let gates: [SkiGate]
    let obstacles: [SkiObstacle]
    /// Forest edge trees beyond the slider's reach. Drawn only, never hit.
    let decor: [SkiObstacle]
    let bumps: [SkiBump]
    let finishY: Double
    /// The racing line: start, every gate centre, then straight down to the finish.
    let waypoints: [SkiPoint]

    init(speed: Double, gates: [SkiGate], obstacles: [SkiObstacle], decor: [SkiObstacle] = [],
         bumps: [SkiBump] = [], finishY: Double) {
        self.speed = speed
        self.gates = gates
        self.obstacles = obstacles
        self.decor = decor
        self.bumps = bumps
        self.finishY = finishY
        var points = [SkiPoint(x: SkiTuning.width / 2, y: 0)]
        points += gates.map { SkiPoint(x: $0.x, y: $0.y) }
        points.append(SkiPoint(x: gates.last?.x ?? SkiTuning.width / 2, y: finishY))
        waypoints = points
    }

    /// Seconds from the start to the finish line.
    var duration: Double { finishY / speed }

    /// The racing line's x at course y (piecewise linear between waypoints).
    func pathX(at y: Double) -> Double {
        guard let first = waypoints.first else { return SkiTuning.width / 2 }
        guard y > first.y else { return first.x }
        for (a, b) in zip(waypoints, waypoints.dropFirst()) where y <= b.y {
            guard b.y > a.y else { return b.x }
            return a.x + (b.x - a.x) * (y - a.y) / (b.y - a.y)
        }
        return waypoints.last?.x ?? first.x
    }

    /// Shortest distance from a point to the racing line.
    func distanceToPath(x: Double, y: Double) -> Double {
        var best = Double.infinity
        for (a, b) in zip(waypoints, waypoints.dropFirst()) {
            best = min(best, Self.segmentDistance(x: x, y: y, from: a, to: b))
        }
        return best
    }

    /// Lateral speed (units/s) the racing line needs between waypoints `index - 1` and `index`.
    func lateralSpeed(intoWaypoint index: Int) -> Double {
        let a = waypoints[index - 1], b = waypoints[index]
        return abs(b.x - a.x) / ((b.y - a.y) / speed)
    }

    static func segmentDistance(x: Double, y: Double, from a: SkiPoint, to b: SkiPoint) -> Double {
        let dx = b.x - a.x, dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        let t = lengthSquared == 0 ? 0 : min(max(((x - a.x) * dx + (y - a.y) * dy) / lengthSquared, 0), 1)
        return hypot(x - (a.x + dx * t), y - (a.y + dy * t))
    }
}

enum SkiGenerator {
    struct Params: Equatable {
        /// Downhill speed (units/s).
        var speed: Double
        var gateCount: Int
        /// Distance between a gate's poles.
        var opening: Double
        /// Seconds between consecutive gates.
        var gapTime: ClosedRange<Double>
        /// How far each gate centre sits left or right of the slope's centre line.
        var offset: ClosedRange<Double>
        var obstacleCount: Int
        /// Extra clearance (beyond both radii) between obstacles and the racing line.
        var corridorMargin: Double
        /// Chance a gate sits on the same side as the previous one instead of alternating.
        var sameSideChance: Double
    }

    // MARK: - Tuning table (one row per difficulty tier)

    /// Per-tier settings. Edit here to tune.
    /// - speed: downhill speed (units/s; the slope is 6 units wide)
    /// - gates: number of gates
    /// - open: distance between the poles (units)
    /// - gap: seconds between gates
    /// - offset: gate centre's distance from the slope's centre line (always more than half the
    ///   opening, so going straight misses the first gate)
    /// - obst: trees and rocks on the course
    /// - corridor: clearance between obstacles and the racing line, beyond both radii (units)
    /// - same: chance two gates in a row sit on the same side
    static func params(for tier: Tier) -> Params {
        //               speed  gates  open  gap         offset      obst  corridor  same
        tier.pick(
            /* tier 1 */ Params(speed: 4.2, gateCount: 8, opening: 1.25, gapTime: 1.0...1.25, offset: 0.8...1.3,
                                obstacleCount: 24, corridorMargin: 0.32, sameSideChance: 0.1),
            /* tier 2 */ Params(speed: 4.8, gateCount: 9, opening: 1.1, gapTime: 0.95...1.15, offset: 0.75...1.4,
                                obstacleCount: 32, corridorMargin: 0.34, sameSideChance: 0.15),
            /* tier 3 */ Params(speed: 5.4, gateCount: 10, opening: 1.05, gapTime: 0.9...1.1, offset: 0.7...1.3,
                                obstacleCount: 40, corridorMargin: 0.34, sameSideChance: 0.2),
            /* tier 4 */ Params(speed: 6.0, gateCount: 11, opening: 1.0, gapTime: 0.85...1.0, offset: 0.65...1.2,
                                obstacleCount: 46, corridorMargin: 0.34, sameSideChance: 0.25)
        )
    }

    static func params(difficulty: Double) -> Params {
        params(for: Tier(difficulty: difficulty))
    }

    static let placementAttempts = 60
    static let treeShare = 0.6
    /// Share of the non-blocker obstacles placed just outside the racing line's clear corridor.
    static let lineHuggingShare = 0.5
    static let treeRadius = 0.3...0.42
    static let rockRadius = 0.2...0.3

    static func generate(difficulty: Double, rng: inout SeededRNG) -> SkiPuzzle {
        let p = params(difficulty: difficulty)
        let tune = SkiTuning.self
        let centre = tune.width / 2
        let maxLateral = tune.reachFraction * tune.maxLateralSpeed

        // Gates: mostly alternating sides. Each gate's offset is capped so the straight line from
        // the previous gate needs at most `maxLateral` sideways.
        var gates: [SkiGate] = []
        var side: Double = rng.chance(0.5) ? 1 : -1
        var previousOffset = 0.0
        var y = p.speed * tune.leadIn
        for index in 0..<p.gateCount {
            let upper: Double
            if index == 0 {
                upper = min(p.offset.upperBound, maxLateral * tune.leadIn)
            } else {
                let gap = Double.lerp(p.gapTime.lowerBound, p.gapTime.upperBound, rng.unit())
                y += p.speed * gap
                if rng.chance(p.sameSideChance) {
                    // Same side: the line moves at most offset.upperBound - offset.lowerBound sideways.
                    upper = p.offset.upperBound
                } else {
                    side = -side
                    upper = min(p.offset.upperBound, maxLateral * gap - previousOffset)
                }
            }
            let offset = Double.lerp(p.offset.lowerBound, max(p.offset.lowerBound, upper), rng.unit())
            gates.append(SkiGate(x: centre + side * offset, y: y, opening: p.opening))
            previousOffset = offset
        }
        let finishY = y + p.speed * tune.finishTail
        let course = SkiPuzzle(speed: p.speed, gates: gates, obstacles: [], finishY: finishY)

        // Obstacles: rejection sampling, keeping clear of the racing line, gates and each other.
        var obstacles: [SkiObstacle] = []
        func place(_ candidate: (inout SeededRNG, Double) -> (x: Double, y: Double)) {
            for _ in 0..<placementAttempts {
                let isTree = rng.chance(treeShare)
                let range = isTree ? treeRadius : rockRadius
                let radius = Double.lerp(range.lowerBound, range.upperBound, rng.unit())
                let (x, oy) = candidate(&rng, radius)
                guard x > 0.2, x < tune.width - 0.2, oy >= tune.startClear, oy <= finishY - 0.4,
                      fits(x: x, y: oy, radius: radius, course: course, margin: p.corridorMargin, others: obstacles)
                else { continue }
                let shape: [Double] = isTree ? [] : (0..<7).map { _ in Double.lerp(0.78, 1.08, rng.unit()) }
                obstacles.append(SkiObstacle(kind: isTree ? .tree : .rock, x: x, y: oy, radius: radius, shape: shape))
                return
            }
        }
        // Blockers: one just past each gate, straight below it, where a skier who keeps going
        // the same way ends up. Pushed sideways off the line if it would sit on it.
        for (gate, next) in zip(gates, gates.dropFirst()) where obstacles.count < p.obstacleCount {
            place { rng, _ in
                let y = gate.y + (next.y - gate.y) * Double.lerp(0.35, 0.65, rng.unit())
                let away: Double = next.x > gate.x ? -1 : 1
                return (gate.x + away * Double.lerp(0, 0.5, rng.unit()), y)
            }
        }
        // The rest: about half hug the racing line, the others anywhere on the slope.
        var failures = 0
        while obstacles.count < p.obstacleCount, failures < 3 {
            let before = obstacles.count
            if rng.chance(lineHuggingShare) {
                place { rng, radius in
                    let y = Double.lerp(tune.startClear, finishY - 0.4, rng.unit())
                    let side: Double = rng.chance(0.5) ? -1 : 1
                    let gap = radius + tune.skierHitRadius + p.corridorMargin + Double.lerp(0.02, 0.6, rng.unit())
                    return (course.pathX(at: y) + side * gap, y)
                }
            } else {
                place { rng, _ in
                    (Double.lerp(0.2, tune.width - 0.2, rng.unit()), Double.lerp(tune.startClear, finishY - 0.4, rng.unit()))
                }
            }
            if obstacles.count == before { failures += 1 }
        }

        // Decoration (drawn only): forest edges beyond the slider's reach, and snow mounds.
        var decor: [SkiObstacle] = []
        for edge in [-1.0, 1.0] {
            var dy = -tune.skierFromBottom - 1
            while dy < finishY + tune.lookahead + 1 {
                let radius = Double.lerp(0.32, 0.48, rng.unit())
                let inset = Double.lerp(0.15, 0.55, rng.unit())
                let x = edge < 0 ? -inset : tune.width + inset
                let overlaps = obstacles.contains { hypot($0.x - x, $0.y - dy) < $0.radius + radius }
                if !overlaps {
                    decor.append(SkiObstacle(kind: .tree, x: x, y: dy, radius: radius, shape: []))
                }
                dy += Double.lerp(0.9, 1.8, rng.unit())
            }
        }
        var bumps: [SkiBump] = []
        var by = -tune.skierFromBottom
        while by < finishY + tune.lookahead {
            let x = Double.lerp(0.3, tune.width - 0.3, rng.unit())
            let size = Double.lerp(0.35, 0.8, rng.unit())
            bumps.append(SkiBump(x: x, y: by, size: size))
            by += Double.lerp(0.6, 1.4, rng.unit())
        }

        return SkiPuzzle(speed: p.speed, gates: gates, obstacles: obstacles, decor: decor, bumps: bumps,
                         finishY: finishY)
    }

    /// Whether an obstacle at (x, y) keeps clear of the racing line (by both radii plus `margin`),
    /// every gate, the finish line and the obstacles already placed.
    static func fits(x: Double, y: Double, radius: Double, course: SkiPuzzle, margin: Double,
                     others: [SkiObstacle]) -> Bool {
        let tune = SkiTuning.self
        if course.distanceToPath(x: x, y: y) < radius + tune.skierHitRadius + margin { return false }
        for gate in course.gates {
            let left = SkiPoint(x: gate.leftPole, y: gate.y)
            let right = SkiPoint(x: gate.rightPole, y: gate.y)
            if SkiPuzzle.segmentDistance(x: x, y: y, from: left, to: right) < radius + tune.gateClearance {
                return false
            }
        }
        if abs(y - course.finishY) < radius + tune.gateClearance { return false }
        for other in others where hypot(other.x - x, other.y - y) < other.radius + radius + tune.obstacleSpacing {
            return false
        }
        return true
    }
}
