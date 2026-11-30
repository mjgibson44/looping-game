import Foundation

/// Deterministic simulation for Sharpshooter. A stick moves the crosshair (faster the further it is
/// pushed, slowly near the middle for fine aim) and Fire shoots where it points. Hit every target
/// before the clock runs out, without running out of shots.
struct SharpshooterModel {
    enum Outcome: Equatable { case playing, won, lost }

    struct LiveTarget: Identifiable, Equatable {
        let id: Int
        var position: CGPoint
        var velocity: CGPoint
    }

    enum MarkKind: Equatable { case hit, miss, bonus }

    /// A shot's ring (a hit) or dot (a miss), fading out where it landed.
    struct Mark: Equatable {
        let position: CGPoint
        let kind: MarkKind
        let size: Double
        var age: Double = 0
    }

    static let markDuration = 0.4

    let puzzle: SharpshooterPuzzle
    private(set) var crosshair = SharpshooterPuzzle.crosshairStart
    /// The stick, each axis -1...1, y down.
    private(set) var stick = CGPoint.zero
    private(set) var time: Double = 0
    /// Seconds on the round's clock (it waits for the grace period).
    private(set) var clock: Double = 0
    private(set) var started = false
    private(set) var targets: [LiveTarget] = []
    private(set) var spawned = 0
    private(set) var hits = 0
    private(set) var shots = 0
    private(set) var marks: [Mark] = []
    private(set) var outcome: Outcome = .playing
    /// Seconds since the bonus target appeared, while it is up.
    private(set) var bonusAge: Double?
    private(set) var bonusPosition: CGPoint?
    /// The bonus target was hit. The view awards the bonus once when this turns true.
    private(set) var bonusEarned = false

    init(puzzle: SharpshooterPuzzle) {
        self.puzzle = puzzle
        for _ in 0..<min(puzzle.visible, puzzle.count) { spawnNext() }
    }

    var remaining: Double { max(0, puzzle.timeLimit - clock) }
    var shotsLeft: Int { puzzle.shots - shots }

    /// Points duel: on a win, the share of shots that hit something; otherwise the share of targets hit.
    var quality: Double {
        guard outcome == .won else { return Double(hits) / Double(puzzle.count) }
        guard shots > 0 else { return 0 }
        return Double(hits + (bonusEarned ? 1 : 0)) / Double(shots)
    }

    /// Sets the stick. Moving it starts the clock.
    mutating func setStick(x: Double, y: Double) {
        let length: Double = hypot(x, y)
        stick = length > 1 ? CGPoint(x: x / length, y: y / length) : CGPoint(x: x, y: y)
        if length > 0.15 { started = true }
    }

    mutating func fire() {
        guard outcome == .playing, shotsLeft > 0 else { return }
        started = true
        shots += 1
        let hit = targets
            .filter { Self.distance($0.position, crosshair) <= puzzle.radius }
            .min { Self.distance($0.position, crosshair) < Self.distance($1.position, crosshair) }
        if let hit {
            targets.removeAll { $0.id == hit.id }
            hits += 1
            marks.append(Mark(position: hit.position, kind: .hit, size: puzzle.radius))
            if hits == puzzle.count {
                outcome = .won
                return
            }
            spawnNext()
            if let bonus = puzzle.bonus, hits == bonus.afterHits, bonusAge == nil, !bonusEarned {
                bonusPosition = place(bonus.spots, radius: SharpshooterPuzzle.bonusRadius)
                bonusAge = 0
            }
        } else if let at = bonusPosition, Self.distance(at, crosshair) <= SharpshooterPuzzle.bonusRadius {
            bonusEarned = true
            bonusPosition = nil
            bonusAge = nil
            marks.append(Mark(position: at, kind: .bonus, size: SharpshooterPuzzle.bonusRadius))
        } else {
            marks.append(Mark(position: crosshair, kind: .miss, size: puzzle.radius * 0.25))
        }
        if shotsLeft < puzzle.count - hits { outcome = .lost }
    }

    mutating func step(dt: Double) {
        ageMarks(dt)
        guard outcome == .playing else { return }
        time += dt
        if !started, time >= puzzle.grace { started = true }
        if started { clock += dt }

        // Squared response: fine aim near the middle of the stick, full speed at the rim.
        let speed = SharpshooterPuzzle.aimSpeed * Double(hypot(stick.x, stick.y))
        let edge = SharpshooterPuzzle.crosshairMargin
        let x: Double = Double(crosshair.x) + Double(stick.x) * speed * dt
        let y: Double = Double(crosshair.y) + Double(stick.y) * speed * dt
        crosshair = CGPoint(x: min(max(x, edge), 1 - edge), y: min(max(y, edge), 1 - edge))

        let lo = CGFloat(puzzle.radius)
        let hi = 1 - lo
        let dt = CGFloat(dt)
        for index in targets.indices {
            var t = targets[index]
            t.position.x += t.velocity.x * dt
            t.position.y += t.velocity.y * dt
            if t.position.x < lo { t.position.x = 2 * lo - t.position.x; t.velocity.x = -t.velocity.x }
            if t.position.x > hi { t.position.x = 2 * hi - t.position.x; t.velocity.x = -t.velocity.x }
            if t.position.y < lo { t.position.y = 2 * lo - t.position.y; t.velocity.y = -t.velocity.y }
            if t.position.y > hi { t.position.y = 2 * hi - t.position.y; t.velocity.y = -t.velocity.y }
            targets[index] = t
        }

        if let age = bonusAge {
            let next = age + dt
            if next > SharpshooterPuzzle.bonusDuration {
                bonusAge = nil
                bonusPosition = nil
            } else {
                bonusAge = next
            }
        }

        if clock >= puzzle.timeLimit { outcome = .lost }
    }

    // MARK: - Internals

    static func distance(_ a: CGPoint, _ b: CGPoint) -> Double {
        Double(hypot(a.x - b.x, a.y - b.y))
    }

    private mutating func ageMarks(_ dt: Double) {
        guard !marks.isEmpty else { return }
        for index in marks.indices { marks[index].age += dt }
        marks.removeAll { $0.age >= Self.markDuration }
    }

    private mutating func spawnNext() {
        guard spawned < puzzle.count else { return }
        let target = puzzle.targets[spawned]
        targets.append(LiveTarget(id: spawned, position: place(target.spots, radius: puzzle.radius), velocity: target.velocity))
        spawned += 1
    }

    /// The first spot clear of the crosshair and the targets up (and the bonus target), or failing
    /// that the one furthest from them.
    private func place(_ spots: [CGPoint], radius: Double) -> CGPoint {
        func clearance(_ p: CGPoint) -> Double {
            var worst = Self.distance(p, crosshair) / SharpshooterPuzzle.minFromCrosshair
            for t in targets {
                worst = min(worst, Self.distance(p, t.position) / (radius + puzzle.radius + SharpshooterPuzzle.gap))
            }
            if let b = bonusPosition {
                worst = min(worst, Self.distance(p, b) / (radius + SharpshooterPuzzle.bonusRadius + SharpshooterPuzzle.gap))
            }
            return worst
        }
        return spots.first { clearance($0) >= 1 } ?? spots.max { clearance($0) < clearance($1) }!
    }
}
