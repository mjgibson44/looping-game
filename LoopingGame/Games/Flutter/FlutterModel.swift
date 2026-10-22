import Foundation

/// Side-scrolling flapper. Gravity pulls the bird down; each flap sets its upward speed.
/// Deterministic for a given sequence of `step(dt:)` and flaps.
struct FlutterModel {
    enum Outcome: Equatable {
        case playing, won, lost
    }

    let puzzle: FlutterPuzzle
    private(set) var time: Double = 0
    /// Height of the bird's centre above the floor.
    private(set) var y: Double = FlutterTuning.startY
    /// Upward speed (negative when falling). The round opens with one free flap, or a hover.
    private(set) var vy: Double
    private(set) var flapCount = 0
    /// Gates cleared so far (also the index of the next gate).
    private(set) var passedGates = 0
    private(set) var hitGate: Int?
    /// The bird hit the floor or the ceiling.
    private(set) var hitBounds = false
    private(set) var bonusEarned = false
    private(set) var outcome: Outcome = .playing
    /// Points duel: how close to its gap's centre the bird crossed each gate's centre line so far
    /// (`FlutterModel.accuracy`), one entry per gate crossed, in order.
    private(set) var gateAccuracies: [Double] = []

    init(puzzle: FlutterPuzzle) {
        self.puzzle = puzzle
        vy = puzzle.hover > 0 ? 0 : FlutterTuning.flapVelocity
    }

    /// The bird is still holding its starting height: no flap yet and the hover hasn't run out.
    var isHovering: Bool { flapCount == 0 && time < puzzle.hover }

    var scroll: Double { puzzle.speed * time }
    /// The bird's world x.
    var birdWorldX: Double { FlutterTuning.birdX + scroll }

    mutating func flap() {
        guard outcome == .playing else { return }
        vy = FlutterTuning.flapVelocity
        flapCount += 1
    }

    mutating func step(dt: Double) {
        guard outcome == .playing, dt > 0 else { return }
        let tune = FlutterTuning.self
        let hovering = isHovering
        time += dt
        if !hovering {
            vy = max(vy - tune.gravity * dt, -tune.maxFallSpeed)
            y += vy * dt
        }

        let r = tune.hitRadius
        if y - r <= 0 || y + r >= tune.viewHeight {
            hitBounds = true
            outcome = .lost
            return
        }

        let bx = birdWorldX
        for index in passedGates..<puzzle.gates.count {
            let gate = puzzle.gates[index]
            if gate.minX > bx + r { break }
            if hitsPipes(gate) {
                hitGate = index
                outcome = .lost
                return
            }
        }

        while gateAccuracies.count < puzzle.gates.count, puzzle.gates[gateAccuracies.count].x <= bx {
            let gate = puzzle.gates[gateAccuracies.count]
            gateAccuracies.append(Self.accuracy(offset: y - gate.gapCenter(at: time), gapHeight: gate.gapHeight))
        }

        if !bonusEarned, let bonus = puzzle.bonusPosition(at: time),
           hypot(bonus.x - bx, bonus.y - y) < r + tune.bonusRadius {
            bonusEarned = true
        }

        while passedGates < puzzle.gates.count, puzzle.gates[passedGates].maxX < bx - r {
            passedGates += 1
        }
        if passedGates == puzzle.gates.count {
            outcome = .won
        }
    }

    /// How well a gate was flown, from the bird's height above (or below) the gap's centre as it
    /// crossed the gate's centre line: 1 dead centre, 0 at the furthest it could be without touching
    /// a pipe (half the gap less the bird's radius).
    static func accuracy(offset: Double, gapHeight: Double) -> Double {
        let limit = gapHeight / 2 - FlutterTuning.hitRadius
        guard limit > 0 else { return 1 }
        return min(1, max(0, 1 - abs(offset) / limit))
    }

    /// Points duel quality (`MiniGameContext.score`): on a win the average gate accuracy; otherwise the
    /// share of gates passed.
    var quality: Double {
        guard outcome == .won else { return Double(passedGates) / Double(max(1, puzzle.gates.count)) }
        guard !gateAccuracies.isEmpty else { return 1 }
        return gateAccuracies.reduce(0, +) / Double(gateAccuracies.count)
    }

    /// Whether the bird's circle overlaps the gate's lower or upper pipe.
    private func hitsPipes(_ gate: FlutterGate) -> Bool {
        let r = FlutterTuning.hitRadius
        let bx = birdWorldX
        let cx = min(max(bx, gate.minX), gate.maxX)
        let dx = bx - cx
        let bottom = gate.gapBottom(at: time)
        let top = gate.gapTop(at: time)
        // Nearest point on the bottom pipe (y ≤ bottom) and on the top pipe (y ≥ top).
        let below = y < bottom ? 0 : y - bottom
        let above = y > top ? 0 : top - y
        return dx * dx + below * below < r * r || dx * dx + above * above < r * r
    }
}
