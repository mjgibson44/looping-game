import Foundation

/// Slalom simulation. The skier moves downhill at the puzzle's speed and slides sideways toward
/// the slider's target at up to `SkiTuning.maxLateralSpeed`. Deterministic for a given sequence
/// of `step(dt:)` and target changes.
///
/// In Infinite the course is endless (`SkiEndless`): stretches are laid out ahead of the skier and
/// dropped once they're behind, there's no finish line, and the run ends only on a miss or a crash.
struct SkiModel {
    enum Outcome: Equatable {
        case playing, won, lost
    }

    /// The course held now. On an endless course it's the stretches near the skier, so indices into
    /// it (`nextGate`, `missedGate`, `hitObstacle`) shift as the course behind is dropped.
    private(set) var puzzle: SkiPuzzle
    /// The endless course's generator (nil on a standard course).
    private(set) var endless: SkiEndless?
    private(set) var time: Double = 0
    /// The skier's course y.
    private(set) var distance: Double = 0
    /// The skier's x.
    private(set) var x: Double = SkiTuning.width / 2
    /// Where the slider points; the skier slides toward it.
    private(set) var targetX: Double = SkiTuning.width / 2
    /// Sideways speed of the last step (units/s, positive is right).
    private(set) var lateralVelocity: Double = 0
    /// Smoothed `lateralVelocity`, for drawing the skis' angle and the spray.
    private(set) var lean: Double = 0
    /// Gates passed so far (the score in Infinite).
    private(set) var passedGates = 0
    /// Index into `puzzle.gates` of the next gate. Equals `passedGates` on a standard course.
    private(set) var nextGate = 0
    /// Index into `puzzle.gates` of the gate missed.
    private(set) var missedGate: Int?
    private(set) var hitObstacle: Int?
    private(set) var outcome: Outcome = .playing
    /// Indices of the diamonds picked up so far, in pick-up order. A picked-up diamond is gone.
    private(set) var collectedDiamonds: [Int] = []
    /// Points duel: how well each gate was taken (`SkiGate.accuracy`), in course order. Not kept on an
    /// endless course.
    private(set) var gateAccuracies: [Double] = []
    /// Recent positions for the ski tracks, oldest first. Only the stretch still on screen is kept.
    private(set) var trail: [SkiPoint]

    init(puzzle: SkiPuzzle) {
        self.puzzle = puzzle
        trail = [SkiPoint(x: SkiTuning.width / 2, y: 0)]
    }

    /// An endless course from `seed`. `tierAt` gives the tier after so many seconds of play
    /// (`MiniGameContext.tier(at:)`), and `overdriveAt` the steps past tier 6 (`InfiniteRamp.overdrive`);
    /// each stretch takes them from when the skier reaches it.
    init(endlessSeed seed: UInt64, tierAt: @escaping (Double) -> Tier, overdriveAt: @escaping (Double) -> Double) {
        var endless = SkiEndless(seed: seed, tierAt: tierAt, overdriveAt: overdriveAt)
        puzzle = endless.next()
        self.endless = endless
        trail = [SkiPoint(x: SkiTuning.width / 2, y: 0)]
        extendCourse()
    }

    var isEndless: Bool { endless != nil }

    /// Downhill speed where the skier is now.
    var speed: Double { endless?.speed(at: distance) ?? puzzle.speed }

    var progress: Double { isEndless ? 0 : min(1, max(0, distance / puzzle.finishY)) }

    /// Points duel quality (`MiniGameContext.score`): on a win the average gate accuracy; otherwise the
    /// share of gates passed.
    var quality: Double {
        guard outcome == .won else { return Double(passedGates) / Double(max(1, puzzle.gates.count)) }
        guard !gateAccuracies.isEmpty else { return 1 }
        return gateAccuracies.reduce(0, +) / Double(gateAccuracies.count)
    }

    /// The target as a 0...1 slider position.
    var targetFraction: Double {
        (targetX - SkiTuning.minX) / (SkiTuning.maxX - SkiTuning.minX)
    }

    /// Slider input: 0 is the far left of the steerable range, 1 the far right.
    mutating func steer(toFraction fraction: Double) {
        setTarget(x: Double.lerp(SkiTuning.minX, SkiTuning.maxX, fraction))
    }

    mutating func setTarget(x value: Double) {
        guard outcome == .playing else { return }
        targetX = min(max(value, SkiTuning.minX), SkiTuning.maxX)
    }

    mutating func step(dt: Double) {
        guard outcome == .playing, dt > 0 else { return }
        let tune = SkiTuning.self
        time += dt
        let oldDistance = distance
        let oldX = x
        distance += speed * dt
        let maxMove = tune.maxLateralSpeed * dt
        let move = min(max(targetX - x, -maxMove), maxMove)
        x += move
        lateralVelocity = move / dt
        lean += (lateralVelocity - lean) * min(1, dt / tune.leanSmoothing)

        // Gates crossed during this step, judged where the skier crossed the gate line.
        while nextGate < puzzle.gates.count, puzzle.gates[nextGate].y <= distance {
            let gate = puzzle.gates[nextGate]
            let fraction = (gate.y - oldDistance) / (distance - oldDistance)
            let crossingX = oldX + (x - oldX) * fraction
            guard gate.admits(crossingX) else {
                missedGate = nextGate
                outcome = .lost
                return
            }
            if !isEndless { gateAccuracies.append(gate.accuracy(crossingX)) }
            nextGate += 1
            passedGates += 1
        }

        let skierX = x
        let skierY = distance
        let hitRadius = tune.skierHitRadius
        if let index = puzzle.obstacles.firstIndex(where: { hypot($0.x - skierX, $0.y - skierY) < $0.radius + hitRadius }) {
            hitObstacle = index
            outcome = .lost
            return
        }
        for (index, diamond) in puzzle.diamonds.enumerated() where !collectedDiamonds.contains(index)
            && hypot(diamond.x - skierX, diamond.y - skierY) < tune.diamondRadius + hitRadius {
            collectedDiamonds.append(index)
        }

        recordTrail()

        if isEndless {
            extendCourse()
        } else if distance >= puzzle.finishY {
            outcome = .won
        }
    }

    /// Endless course: lays out stretches until the course reaches `SkiEndless.ahead` past the skier,
    /// and drops what's further than `SkiEndless.behind` behind.
    private mutating func extendCourse() {
        guard var endless, endless.endY < distance + SkiEndless.ahead else { return }
        let cutoff = distance - SkiEndless.behind
        let old = puzzle
        let keptGates = old.gates.enumerated().filter { $0.offset >= nextGate || $0.element.y >= cutoff }.map(\.element)
        nextGate -= old.gates.count - keptGates.count
        var gates = keptGates
        var obstacles = old.obstacles.filter { $0.y + $0.radius >= cutoff }
        var detours = old.detours.filter { $0.y >= cutoff }
        var decor = old.decor.filter { $0.y + $0.radius >= cutoff }
        var bumps = old.bumps.filter { $0.y + $0.size >= cutoff }
        // The racing line starts from the last point dropped, so it still runs under the skier.
        let start = old.waypoints.last { $0.y < cutoff } ?? old.waypoints[0]
        var finishY = old.finishY
        while endless.endY < distance + SkiEndless.ahead {
            let stretch = endless.next()
            gates += stretch.gates
            obstacles += stretch.obstacles
            detours += stretch.detours
            decor += stretch.decor
            bumps += stretch.bumps
            finishY = stretch.finishY
        }
        endless.dropSegments(before: distance)
        self.endless = endless
        puzzle = SkiPuzzle(speed: old.speed, gates: gates, obstacles: obstacles, detours: detours, decor: decor,
                           bumps: bumps, finishY: finishY, start: start)
    }

    private mutating func recordTrail() {
        if let last = trail.last, distance - last.y >= SkiTuning.trailSpacing {
            trail.append(SkiPoint(x: x, y: distance))
        }
        let cutoff = distance - SkiTuning.skierFromBottom - 0.5
        if let first = trail.first, first.y < cutoff {
            trail.removeAll { $0.y < cutoff }
        }
    }
}

/// Lays out an endless slalom (Infinite) one stretch of `gatesPerStretch` gates at a time, each from
/// the seed and the stretch's index (never the system RNG). Each stretch carries on from the last gate
/// of the one before, at the tier (and, past tier 6, the overdrive) of the moment the skier reaches it:
/// downhill speed doesn't depend on steering, so that moment is known when the stretch is laid out.
/// The skier's speed is the speed of the stretch it's in, so past tier 6 it creeps up a stretch at a
/// time until `SkiGenerator.endlessCeiling`.
struct SkiEndless {
    static let gatesPerStretch = 4
    /// The course is laid out at least this far (units) past the skier: beyond the top of the view.
    static let ahead = SkiTuning.lookahead + 4
    /// Course further than this behind the skier (units) is dropped: below the bottom of the view.
    static let behind = SkiTuning.skierFromBottom + 2

    struct Segment: Equatable {
        /// Course y where the stretch starts (its first gate is below it).
        let startY: Double
        let speed: Double
        let tier: Tier
        /// Steps past tier 6 the stretch was laid out at.
        let overdrive: Double
    }

    let seed: UInt64
    let tierAt: (Double) -> Tier
    let overdriveAt: (Double) -> Double
    /// Stretches laid out so far.
    private(set) var count = 0
    /// The stretches' speeds, in course order. Those wholly behind the skier are dropped.
    private(set) var segments: [Segment] = []
    /// Course y where the course laid out so far ends (its last gate).
    private(set) var endY = 0.0
    /// Seconds of play until the skier reaches `endY`.
    private(set) var endTime = 0.0
    private(set) var lastGate: SkiGate?

    init(seed: UInt64, tierAt: @escaping (Double) -> Tier, overdriveAt: @escaping (Double) -> Double) {
        self.seed = seed
        self.tierAt = tierAt
        self.overdriveAt = overdriveAt
    }

    /// The seed for stretch `index`.
    static func stretchSeed(_ seed: UInt64, index: Int) -> UInt64 {
        var mix = SeededRNG(seed: seed &+ UInt64(index + 1) &* 0xD1B5_4A32_D192_ED03)
        return mix.next()
    }

    /// Lays out the next stretch.
    mutating func next() -> SkiPuzzle {
        let tier = tierAt(endTime)
        let overdrive = overdriveAt(endTime)
        var rng = SeededRNG(seed: Self.stretchSeed(seed, index: count))
        let stretch = SkiGenerator.stretch(for: tier, overdrive: overdrive, gates: Self.gatesPerStretch,
                                           after: lastGate, rng: &rng)
        segments.append(Segment(startY: endY, speed: stretch.speed, tier: tier, overdrive: overdrive))
        endTime += (stretch.finishY - endY) / stretch.speed
        endY = stretch.finishY
        lastGate = stretch.gates.last
        count += 1
        return stretch
    }

    func segment(at y: Double) -> Segment? {
        segments.last { $0.startY <= y } ?? segments.first
    }

    func speed(at y: Double) -> Double { segment(at: y)?.speed ?? 0 }

    mutating func dropSegments(before y: Double) {
        while segments.count > 1, segments[1].startY <= y { segments.removeFirst() }
    }
}
