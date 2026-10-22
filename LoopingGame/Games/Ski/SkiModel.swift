import Foundation

/// Slalom simulation. The skier moves downhill at the puzzle's speed and slides sideways toward
/// the slider's target at up to `SkiTuning.maxLateralSpeed`. Deterministic for a given sequence
/// of `step(dt:)` and target changes.
struct SkiModel {
    enum Outcome: Equatable {
        case playing, won, lost
    }

    let puzzle: SkiPuzzle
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
    /// Gates passed so far.
    private(set) var passedGates = 0
    /// Index into `puzzle.gates` of the next gate. Equals `passedGates`.
    private(set) var nextGate = 0
    /// Index into `puzzle.gates` of the gate missed.
    private(set) var missedGate: Int?
    private(set) var hitObstacle: Int?
    private(set) var outcome: Outcome = .playing
    /// Indices of the diamonds picked up so far, in pick-up order. A picked-up diamond is gone.
    private(set) var collectedDiamonds: [Int] = []
    /// Points duel: how well each gate was taken (`SkiGate.accuracy`), in course order.
    private(set) var gateAccuracies: [Double] = []
    /// Recent positions for the ski tracks, oldest first. Only the stretch still on screen is kept.
    private(set) var trail: [SkiPoint]

    init(puzzle: SkiPuzzle) {
        self.puzzle = puzzle
        trail = [SkiPoint(x: SkiTuning.width / 2, y: 0)]
    }

    var progress: Double { min(1, max(0, distance / puzzle.finishY)) }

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
        distance += puzzle.speed * dt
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
            gateAccuracies.append(gate.accuracy(crossingX))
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

        if distance >= puzzle.finishY {
            outcome = .won
        }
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
