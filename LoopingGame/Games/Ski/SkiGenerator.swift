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
    static let leadIn = 1.5
    /// Seconds from the last gate to the finish line.
    static let finishTail = 0.6
    /// No obstacles in the first stretch of course: this many seconds of skiing, so there's a
    /// moment to get ready at any speed.
    static let startClearTime = 1.2

    /// Where obstacles may start (units down the course) at this tier's speed.
    static func startClear(for p: SkiGenerator.Params) -> Double { p.speed * startClearTime }
    /// Obstacles keep at least this far (edge to centre) from a gate's poles and the line between them,
    /// and from the finish line.
    static let gateClearance = 0.3
    /// Minimum gap between two obstacles' edges.
    static let obstacleSpacing = 0.12

    /// Bonus diamonds: pick-up radius, seconds each one adds, and the clearance obstacles keep from
    /// the line that collects them.
    static let diamondRadius = 0.18
    static let diamondSeconds = 2.0
    static let diamondMargin = 0.1
    /// Reaching a diamond and then the gate takes this fraction of `maxLateralSpeed`: possible, but only just.
    static let diamondReach = 0.85

    /// A trail point is recorded every this many units of course (for the ski tracks).
    static let trailSpacing = 0.06
    /// Time constant (s) for the smoothed lean used to draw the skis and spray.
    static let leanSmoothing = 0.1
    /// Points duel: radius of the dot drawn at each gate's centre.
    static let aimDotRadius = 0.07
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

    /// Points duel: how well a skier crossing at `skierX` took the gate. 1 dead centre, 0 at the edge
    /// of what passes (`admits`).
    func accuracy(_ skierX: Double) -> Double {
        let limit = opening / 2 - SkiTuning.passInset
        guard limit > 0 else { return 1 }
        return min(1, max(0, 1 - abs(skierX - x) / limit))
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
    /// Points between gates where the racing line swings round a boulder sitting on the straight line.
    let detours: [SkiPoint]
    /// Bonus diamonds just outside some gates. Optional and risky.
    let diamonds: [SkiPoint]
    /// Forest edge trees beyond the slider's reach. Drawn only, never hit.
    let decor: [SkiObstacle]
    let bumps: [SkiBump]
    let finishY: Double
    /// The racing line: start, every gate centre (and detour), then straight down to the finish.
    let waypoints: [SkiPoint]
    /// The racing line with a swerve out to every diamond.
    let bonusWaypoints: [SkiPoint]

    /// `start` is where the racing line begins: the top of the slope, or (for a stretch of an endless
    /// course) the last gate of the stretch before. Points at or above it are left off the line, and
    /// so is the finish when it sits level with the last gate.
    init(speed: Double, gates: [SkiGate], obstacles: [SkiObstacle], detours: [SkiPoint] = [],
         diamonds: [SkiPoint] = [], decor: [SkiObstacle] = [], bumps: [SkiBump] = [], finishY: Double,
         start: SkiPoint = SkiPoint(x: SkiTuning.width / 2, y: 0)) {
        self.speed = speed
        self.gates = gates
        self.obstacles = obstacles
        self.detours = detours
        self.diamonds = diamonds
        self.decor = decor
        self.bumps = bumps
        self.finishY = finishY
        let line = (gates.map { SkiPoint(x: $0.x, y: $0.y) } + detours).sorted { $0.y < $1.y }.filter { $0.y > start.y }
        let last = line.last ?? start
        let finish = finishY > last.y ? [SkiPoint(x: gates.last?.x ?? last.x, y: finishY)] : []
        waypoints = [start] + line + finish
        bonusWaypoints = [start] + (line + diamonds.filter { $0.y > start.y }).sorted { $0.y < $1.y } + finish
    }

    /// Seconds from the start to the finish line.
    var duration: Double { finishY / speed }

    /// The racing line's x at course y (piecewise linear between waypoints).
    func pathX(at y: Double) -> Double { Self.x(at: y, along: waypoints) }

    /// Shortest distance from a point to the racing line.
    func distanceToPath(x: Double, y: Double) -> Double { Self.distance(x: x, y: y, to: waypoints) }

    /// Lateral speed (units/s) the racing line needs between waypoints `index - 1` and `index`.
    func lateralSpeed(intoWaypoint index: Int) -> Double {
        lateralSpeed(from: waypoints[index - 1], to: waypoints[index])
    }

    func lateralSpeed(from a: SkiPoint, to b: SkiPoint) -> Double {
        abs(b.x - a.x) / ((b.y - a.y) / speed)
    }

    static func x(at y: Double, along points: [SkiPoint]) -> Double {
        guard let first = points.first else { return SkiTuning.width / 2 }
        guard y > first.y else { return first.x }
        for (a, b) in zip(points, points.dropFirst()) where y <= b.y {
            guard b.y > a.y else { return b.x }
            return a.x + (b.x - a.x) * (y - a.y) / (b.y - a.y)
        }
        return points.last?.x ?? first.x
    }

    static func distance(x: Double, y: Double, to points: [SkiPoint]) -> Double {
        var best = Double.infinity
        for (a, b) in zip(points, points.dropFirst()) {
            best = min(best, segmentDistance(x: x, y: y, from: a, to: b))
        }
        return best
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
        /// Chance of a boulder right on the straight line between two gates (the racing line swings round it).
        var lineRockChance: Double
        /// Where that boulder prefers to sit along the gap (0 = previous gate, 1 = next gate). Later
        /// means a late swerve just before the gate.
        var lineRockAt: Double
        /// Chance each gate after the first gets a rock just in front of it, beside the racing line.
        var guardChance: Double
        /// Most bonus diamonds on a course.
        var diamonds: Int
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
    /// - line: chance of a boulder on the straight line between two gates, and where along the gap
    /// - guard: chance of a rock just in front of each gate, beside the racing line
    /// - gems: most bonus diamonds
    /// Every course is over within `maxDuration`.
    static func params(for tier: Tier) -> Params {
        //               speed  gates  open  gap           offset       obst  corridor  same  line@  guard  gems
        tier.pick(
            /* tier 1 */ Params(speed: 5.2, gateCount: 5, opening: 1.25, gapTime: 0.95...1.05, offset: 0.8...1.3,
                                obstacleCount: 22, corridorMargin: 0.32, sameSideChance: 0.1, lineRockChance: 0.5,
                                lineRockAt: 0.45, guardChance: 0.2, diamonds: 1),
            /* tier 2 */ Params(speed: 5.6, gateCount: 5, opening: 1.15, gapTime: 0.9...1.0, offset: 0.75...1.3,
                                obstacleCount: 27, corridorMargin: 0.3, sameSideChance: 0.1, lineRockChance: 0.65,
                                lineRockAt: 0.5, guardChance: 0.35, diamonds: 1),
            /* tier 3 */ Params(speed: 6.0, gateCount: 6, opening: 1.1, gapTime: 0.8...0.86, offset: 0.7...1.2,
                                obstacleCount: 31, corridorMargin: 0.3, sameSideChance: 0.15, lineRockChance: 0.75,
                                lineRockAt: 0.55, guardChance: 0.5, diamonds: 2),
            /* tier 4 */ Params(speed: 6.4, gateCount: 6, opening: 1.05, gapTime: 0.78...0.85, offset: 0.65...1.2,
                                obstacleCount: 35, corridorMargin: 0.28, sameSideChance: 0.15, lineRockChance: 0.85,
                                lineRockAt: 0.6, guardChance: 0.65, diamonds: 2),
            /* tier 5 */ Params(speed: 6.8, gateCount: 6, opening: 1.0, gapTime: 0.76...0.84, offset: 0.6...1.2,
                                obstacleCount: 40, corridorMargin: 0.27, sameSideChance: 0.2, lineRockChance: 0.92,
                                lineRockAt: 0.65, guardChance: 0.8, diamonds: 2),
            /* tier 6 */ Params(speed: 7.2, gateCount: 6, opening: 0.95, gapTime: 0.74...0.82, offset: 0.6...1.15,
                                obstacleCount: 44, corridorMargin: 0.26, sameSideChance: 0.2, lineRockChance: 1.0,
                                lineRockAt: 0.7, guardChance: 0.95, diamonds: 2)
        )
    }

    static func params(difficulty: Double) -> Params {
        params(for: Tier(difficulty: difficulty))
    }

    /// Every course is skied within this many seconds (the reward minus 3).
    static let maxDuration = 6.0
    static let placementAttempts = 60
    static let treeShare = 0.6
    /// Share of the non-blocker obstacles placed just outside the racing line's clear corridor.
    static let lineHuggingShare = 0.5
    static let treeRadius = 0.3...0.42
    static let rockRadius = 0.2...0.3
    static let boulderRadius = 0.28...0.36

    /// A course from the top of the slope to the finish line. Without `bonuses` it has no diamonds.
    static func generate(difficulty: Double, bonuses: Bool = true, rng: inout SeededRNG) -> SkiPuzzle {
        var p = params(difficulty: difficulty)
        if !bonuses { p.diamonds = 0 }
        return build(p, after: nil, endless: false, rng: &rng)
    }

    // MARK: - Endless (Infinite)

    /// Infinite: the hardest an endless course gets, reached `overdriveSteps` steps past tier 6
    /// (`InfiniteRamp.overdrive`, 130 s of play). From tier 6 every setting moves steadily toward this
    /// row, then stays there:
    ///
    /// ┌────────────┬───────┬──────┬───────────┬─────────┬──────────┬───────┬───────┐
    /// │            │ Speed │ Open │ Gap (s)   │ Obst/gap│ Corridor │ Line@ │ Guard │
    /// ├────────────┼───────┼──────┼───────────┼─────────┼──────────┼───────┼───────┤
    /// │ Tier 6     │  7.2  │ 0.95 │ 0.74–0.82 │  8.8    │  0.26    │ 0.70  │ 0.95  │
    /// │ Ceiling    │ 10.8  │ 0.80 │ 0.68–0.76 │ 14.8    │  0.20    │ 0.75  │ 1.0   │
    /// └────────────┴───────┴──────┴───────────┴─────────┴──────────┴───────┴───────┘
    ///
    /// The ceiling is as tight as stays fair: at 10.8 units/s a gate shows 0.75 s before the skier
    /// reaches it (about a reaction time plus the swing across); a 0.68 s gap is the shortest in which
    /// the racing line can still swing from one side's widest offset to the other side's narrowest
    /// within `reachFraction` of the lateral speed; line rocks placed later than 75% of a gap mostly no
    /// longer fit a swing round them, so there'd be fewer of them; and a 0.8 opening leaves the skier
    /// ±0.3 to pass.
    static let endlessCeiling = Params(speed: 10.8, gateCount: 6, opening: 0.8, gapTime: 0.68...0.76,
                                       offset: 0.6...1.15, obstacleCount: 74, corridorMargin: 0.2,
                                       sameSideChance: 0.2, lineRockChance: 1.0, lineRockAt: 0.75,
                                       guardChance: 1.0, diamonds: 0)
    /// Overdrive steps (10 s each) from tier 6 to `endlessCeiling`.
    static let overdriveSteps = 10.0

    /// Infinite: the settings for a stretch at `tier`, `overdrive` steps past tier 6
    /// (`InfiniteRamp.overdrive`). With no overdrive, the tier's own row (without diamonds).
    static func endlessParams(for tier: Tier, overdrive: Double = 0) -> Params {
        var p = params(for: tier)
        p.diamonds = 0
        guard overdrive > 0 else { return p }
        let c = endlessCeiling
        let f = min(1, overdrive / overdriveSteps)
        func mix(_ a: Double, _ b: Double) -> Double { Double.lerp(a, b, f) }
        p.speed = mix(p.speed, c.speed)
        p.opening = mix(p.opening, c.opening)
        p.gapTime = mix(p.gapTime.lowerBound, c.gapTime.lowerBound)...mix(p.gapTime.upperBound, c.gapTime.upperBound)
        p.offset = mix(p.offset.lowerBound, c.offset.lowerBound)...mix(p.offset.upperBound, c.offset.upperBound)
        p.obstacleCount = Int.lerp(p.obstacleCount, c.obstacleCount, f)
        p.corridorMargin = mix(p.corridorMargin, c.corridorMargin)
        p.sameSideChance = mix(p.sameSideChance, c.sameSideChance)
        p.lineRockChance = mix(p.lineRockChance, c.lineRockChance)
        p.lineRockAt = mix(p.lineRockAt, c.lineRockAt)
        p.guardChance = mix(p.guardChance, c.guardChance)
        return p
    }

    /// One stretch of an endless course: `gates` gates continuing from `previous` (the last gate of the
    /// stretch before; nil for the first stretch, which starts at the top of the slope). It has no
    /// finish line and no diamonds, and ends at its last gate. Course y is the endless course's own.
    /// Obstacles keep a full corridor's clearance (above and below) from the gate it starts from and
    /// the gate it ends at, so stretches join without one's obstacles crowding the other's racing line.
    /// Past tier 6, `overdrive` makes it faster and tighter (`endlessParams`).
    static func stretch(for tier: Tier, overdrive: Double = 0, gates count: Int, after previous: SkiGate?,
                        rng: inout SeededRNG) -> SkiPuzzle {
        var p = endlessParams(for: tier, overdrive: overdrive)
        // The tier's obstacles per gap between gates.
        p.obstacleCount = Int((Double(p.obstacleCount * count) / Double(p.gateCount - 1)).rounded())
        p.gateCount = count
        return build(p, after: previous, endless: true, rng: &rng)
    }

    /// Lays out a course. `p.gateCount` new gates follow `previous` (or the start of the slope).
    private static func build(_ p: Params, after previous: SkiGate?, endless: Bool, rng: inout SeededRNG) -> SkiPuzzle {
        let tune = SkiTuning.self
        let centre = tune.width / 2
        let maxLateral = tune.reachFraction * tune.maxLateralSpeed

        // Gates: mostly alternating sides. Each gate's offset is capped so the straight line from
        // the previous gate needs at most `maxLateral` sideways. A stretch that follows another starts
        // from that one's last gate (kept as gate 0 while laying out, and left out of the result).
        var gates: [SkiGate] = []
        var side: Double
        var previousOffset = 0.0
        var y: Double
        let firstNew: Int
        if let previous {
            gates = [previous]
            side = previous.x < centre ? -1 : 1
            previousOffset = abs(previous.x - centre)
            y = previous.y
            firstNew = 1
        } else {
            side = rng.chance(0.5) ? 1 : -1
            y = p.speed * tune.leadIn
            firstNew = 0
        }
        /// Per gap: whether to try a boulder on the straight line. Half of those gaps keep the same
        /// side, where the swing round a boulder always fits; on an alternating swing it only sometimes does.
        var rockGaps: [Bool] = []
        for index in firstNew..<(firstNew + p.gateCount) {
            let upper: Double
            if index == 0 {
                upper = min(p.offset.upperBound, maxLateral * tune.leadIn)
            } else {
                let gap = Double.lerp(p.gapTime.lowerBound, p.gapTime.upperBound, rng.unit())
                y += p.speed * gap
                let rock = rng.chance(p.lineRockChance)
                rockGaps.append(rock)
                if rng.chance(p.sameSideChance) || (rock && rng.chance(0.5)) {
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
        let finishY = endless ? y : y + p.speed * tune.finishTail
        let start = previous.map { SkiPoint(x: $0.x, y: $0.y) } ?? SkiPoint(x: centre, y: 0)

        // Where obstacles may go. A standard course: from `startClear` to just before the finish. An
        // endless stretch: a corridor's clearance (plus the obstacle's radius) inside the gates it
        // starts and ends at. `lowY...highY` is the range without the radius, for sampling.
        let band = tune.skierHitRadius + p.corridorMargin
        let lowY = previous == nil ? tune.startClear(for: p) : start.y + band
        let highY = endless ? finishY - band : finishY - 0.4
        func allowed(_ oy: Double, radius: Double) -> Bool {
            guard endless else { return oy >= lowY && oy <= highY }
            return oy >= (previous == nil ? lowY : lowY + radius) && oy <= highY - radius
        }

        // Boulders right on the straight line between gates, with the racing line swinging round them.
        var rocks: [(detour: SkiPoint, boulder: SkiObstacle)] = []
        for (index, (a, b)) in zip(gates, gates.dropFirst()).enumerated() where rockGaps[index] {
            if let rock = lineRock(from: a, to: b, p, minY: lowY, rng: &rng) { rocks.append(rock) }
        }
        var course = SkiPuzzle(speed: p.speed, gates: gates, obstacles: [], detours: rocks.map(\.detour), finishY: finishY,
                               start: start)
        var obstacles: [SkiObstacle] = []
        rocks = rocks.filter { rock in
            let boulder = rock.boulder
            guard allowed(boulder.y, radius: boulder.radius),
                  fits(x: boulder.x, y: boulder.y, radius: boulder.radius, course: course, margin: p.corridorMargin,
                       others: obstacles) else { return false }
            obstacles.append(boulder)
            return true
        }
        let detours = rocks.map(\.detour)
        course = SkiPuzzle(speed: p.speed, gates: gates, obstacles: [], detours: detours, finishY: finishY, start: start)

        // Diamonds: just outside the far pole of a gate, a little before it. Grabbing one means swinging
        // wide and cutting back into the gate at nearly full speed.
        var diamonds: [SkiPoint] = []
        // Gates are tried in random order until the course has its diamonds, so busy courses still get some.
        for gate in gates.dropFirst().shuffled(using: &rng) where diamonds.count < p.diamonds {
            guard let previous = course.waypoints.last(where: { $0.y < gate.y - 1e-9 }) else { continue }
            let away: Double = gate.x == previous.x ? (rng.chance(0.5) ? 1 : -1) : (gate.x > previous.x ? 1 : -1)
            let out = gate.opening / 2 + Double.lerp(0.25, 0.4, rng.unit())
            let diamond = SkiPoint(x: gate.x + away * out,
                                   y: gate.y - p.speed * out / (tune.diamondReach * tune.maxLateralSpeed))
            let into = [previous, diamond, SkiPoint(x: gate.x, y: gate.y)]
            guard diamond.x >= tune.minX + 0.05, diamond.x <= tune.maxX - 0.05, diamond.y - previous.y > 0.5,
                  course.lateralSpeed(from: previous, to: diamond) <= 0.9 * tune.maxLateralSpeed,
                  course.distanceToPath(x: diamond.x, y: diamond.y) >= 0.5,
                  obstacles.allSatisfy({ SkiPuzzle.distance(x: $0.x, y: $0.y, to: into)
                                         >= $0.radius + tune.skierHitRadius + tune.diamondMargin })
            else { continue }
            diamonds.append(diamond)
        }
        course = SkiPuzzle(speed: p.speed, gates: gates, obstacles: [], detours: detours, diamonds: diamonds,
                           finishY: finishY, start: start)

        // Other obstacles: rejection sampling, keeping clear of the racing line, gates and each other.
        func place(_ candidate: (inout SeededRNG, Double) -> (x: Double, y: Double)) {
            for _ in 0..<placementAttempts {
                let isTree = rng.chance(treeShare)
                let range = isTree ? treeRadius : rockRadius
                let radius = Double.lerp(range.lowerBound, range.upperBound, rng.unit())
                let (x, oy) = candidate(&rng, radius)
                guard x > 0.2, x < tune.width - 0.2, allowed(oy, radius: radius),
                      fits(x: x, y: oy, radius: radius, course: course, margin: p.corridorMargin, others: obstacles)
                else { continue }
                let shape: [Double] = isTree ? [] : rockShape(&rng)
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
        // Guards: a rock just in front of a gate, right beside the racing line, so the skier has to
        // thread into the gate.
        for gate in gates.dropFirst() where obstacles.count < p.obstacleCount && rng.chance(p.guardChance) {
            place { rng, radius in
                let y = gate.y - Double.lerp(0.5, 1.1, rng.unit())
                let side: Double = rng.chance(0.5) ? -1 : 1
                let gap = radius + tune.skierHitRadius + p.corridorMargin + Double.lerp(0, 0.15, rng.unit())
                return (course.pathX(at: y) + side * gap, y)
            }
        }
        // The rest: about half hug the racing line, the others anywhere on the slope.
        var failures = 0
        while obstacles.count < p.obstacleCount, failures < 3 {
            let before = obstacles.count
            if rng.chance(lineHuggingShare) {
                place { rng, radius in
                    let y = Double.lerp(lowY, highY, rng.unit())
                    let side: Double = rng.chance(0.5) ? -1 : 1
                    let gap = radius + tune.skierHitRadius + p.corridorMargin + Double.lerp(0.02, 0.6, rng.unit())
                    return (course.pathX(at: y) + side * gap, y)
                }
            } else {
                place { rng, _ in
                    (Double.lerp(0.2, tune.width - 0.2, rng.unit()), Double.lerp(lowY, highY, rng.unit()))
                }
            }
            if obstacles.count == before { failures += 1 }
        }

        // Decoration (drawn only): forest edges beyond the slider's reach, and snow mounds. A course
        // covers what's on screen at the start and the finish; an endless stretch covers its own length.
        let decorFrom = previous == nil ? -tune.skierFromBottom - 1 : start.y
        let decorTo = endless ? finishY : finishY + tune.lookahead + 1
        var decor: [SkiObstacle] = []
        for edge in [-1.0, 1.0] {
            var dy = decorFrom
            while dy < decorTo {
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
        var by = previous == nil ? -tune.skierFromBottom : start.y
        while by < (endless ? finishY : finishY + tune.lookahead) {
            let x = Double.lerp(0.3, tune.width - 0.3, rng.unit())
            let size = Double.lerp(0.35, 0.8, rng.unit())
            bumps.append(SkiBump(x: x, y: by, size: size))
            by += Double.lerp(0.6, 1.4, rng.unit())
        }

        return SkiPuzzle(speed: p.speed, gates: Array(gates[firstNew...]), obstacles: obstacles, detours: detours,
                         diamonds: diamonds, decor: decor, bumps: bumps, finishY: finishY, start: start)
    }

    private static func rockShape(_ rng: inout SeededRNG) -> [Double] {
        (0..<7).map { _ in Double.lerp(0.78, 1.08, rng.unit()) }
    }

    /// A boulder on the straight line from gate `a` to gate `b`, and the point beside it the racing line
    /// swings through instead. Nil when no swing fits within the lateral speed limit.
    private static func lineRock(from a: SkiGate, to b: SkiGate, _ p: Params, minY: Double,
                                 rng: inout SeededRNG) -> (detour: SkiPoint, boulder: SkiObstacle)? {
        let tune = SkiTuning.self
        let maxLateral = tune.reachFraction * tune.maxLateralSpeed
        let radius = Double.lerp(boulderRadius.lowerBound, boulderRadius.upperBound, rng.unit())
        let shape = rockShape(&rng)
        // Near the tier's preferred spot first, then a little either side.
        let at = p.lineRockAt
        var fractions = [at, at - 0.05, at + 0.05, at - 0.1, at + 0.1, at - 0.15].map { min(0.8, max(0.3, $0)) }
        let shift = Int(rng.unit() * 3)
        fractions = Array(fractions[shift..<3] + fractions[..<shift] + fractions[3...])
        let sides: [Double] = rng.chance(0.5) ? [1, -1] : [-1, 1]
        let from = SkiPoint(x: a.x, y: a.y), to = SkiPoint(x: b.x, y: b.y)
        for f in fractions {
            let bx = a.x + (b.x - a.x) * f, by = a.y + (b.y - a.y) * f
            guard by >= minY else { continue }
            for side in sides {
                var d = radius + tune.skierHitRadius + p.corridorMargin
                while d < 1.8 {
                    let detour = SkiPoint(x: bx + side * d, y: by)
                    guard detour.x >= tune.minX + 0.2, detour.x <= tune.maxX - 0.2 else { break }
                    let clearance = SkiPuzzle.distance(x: bx, y: by, to: [from, detour, to]) - radius - tune.skierHitRadius
                    if clearance >= p.corridorMargin {
                        let speedIn = abs(detour.x - a.x) / ((by - a.y) / p.speed)
                        let speedOut = abs(b.x - detour.x) / ((b.y - by) / p.speed)
                        if speedIn <= maxLateral, speedOut <= maxLateral {
                            return (detour, SkiObstacle(kind: .rock, x: bx, y: by, radius: radius, shape: shape))
                        }
                        break  // swinging wider only needs more speed
                    }
                    d += 0.05
                }
            }
        }
        return nil
    }

    /// Whether an obstacle at (x, y) keeps clear of the racing line (by both radii plus `margin`),
    /// the swerves out to the diamonds, every gate, the finish line and the obstacles already placed.
    static func fits(x: Double, y: Double, radius: Double, course: SkiPuzzle, margin: Double,
                     others: [SkiObstacle]) -> Bool {
        let tune = SkiTuning.self
        if course.distanceToPath(x: x, y: y) < radius + tune.skierHitRadius + margin { return false }
        if !course.diamonds.isEmpty,
           SkiPuzzle.distance(x: x, y: y, to: course.bonusWaypoints) < radius + tune.skierHitRadius + tune.diamondMargin {
            return false
        }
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
