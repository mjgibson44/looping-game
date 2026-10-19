import Foundation

/// Deterministic simulation for Marble Maze. The two sticks tilt the board: each one sets the
/// marble's acceleration along its axis, and rolling resistance keeps it controllable. The marble
/// bounces a little off the walls, wins when its centre reaches the goal and is lost when its
/// centre comes over a hole.
struct MarbleMazeModel {
    enum Outcome: Equatable { case playing, won, lost }

    typealias Point = MarbleMazePuzzle.Point

    let puzzle: MarbleMazePuzzle
    let walls: [MarbleMazePuzzle.Segment]
    private(set) var position: Point
    private(set) var vx: Double = 0
    private(set) var vy: Double = 0
    private(set) var time: Double = 0
    private(set) var outcome: Outcome = .playing
    /// The hole the marble fell into.
    private(set) var lostHole: Int?
    private(set) var bonusCollected = false
    /// Counts hard knocks against a wall, for a light haptic.
    private(set) var bumps = 0
    private var lastBump = -1.0

    /// Acceleration at full tilt (cells/s²).
    static let acceleration = 9.0
    /// Rolling resistance (1/s). Terminal speed at full tilt is acceleration / damping.
    static let damping = 2.4
    static let maxSpeed = 5.0
    /// Share of the speed into a wall that comes back out.
    static let restitution = 0.35
    /// The marble never moves further than this in one sub-step, so it can't pass through a wall.
    static let maxMove = 0.05
    /// Impact speed (cells/s) that counts as a bump.
    static let bumpSpeed = 1.2

    init(puzzle: MarbleMazePuzzle) {
        self.puzzle = puzzle
        walls = puzzle.walls
        position = puzzle.start.center
    }

    var speed: Double { hypot(vx, vy) }

    /// Advance by `dt` with the board tilted `tiltX` (−1...1, right is positive) and `tiltY`
    /// (−1...1, up is positive, so it rolls the marble toward the top of the board).
    mutating func step(dt: Double, tiltX: Double, tiltY: Double) {
        guard outcome == .playing else { return }
        time += dt
        let ax = min(max(tiltX, -1), 1) * Self.acceleration
        let ay = -min(max(tiltY, -1), 1) * Self.acceleration
        let reach = (speed + Self.acceleration * dt) * dt
        let count = max(1, Int((reach / Self.maxMove).rounded(.up)))
        let h = dt / Double(count)
        for _ in 0..<count {
            vx += (ax - Self.damping * vx) * h
            vy += (ay - Self.damping * vy) * h
            let s = speed
            if s > Self.maxSpeed {
                vx *= Self.maxSpeed / s
                vy *= Self.maxSpeed / s
            }
            position = Point(x: position.x + vx * h, y: position.y + vy * h)
            collide()
            resolve()
            if outcome != .playing { return }
        }
    }

    /// Pushes the marble out of every wall it overlaps and bounces the speed into that wall.
    private mutating func collide() {
        let contact = MarbleMazePuzzle.contactDistance
        var impact = 0.0
        for _ in 0..<2 {
            for wall in walls {
                let q = wall.closest(to: position)
                let dx = position.x - q.x, dy = position.y - q.y
                let d = hypot(dx, dy)
                guard d < contact else { continue }
                // The centre never reaches a wall's centre line, but fall back to pushing up.
                let nx = d > 1e-9 ? dx / d : 0
                let ny = d > 1e-9 ? dy / d : -1
                position = Point(x: q.x + nx * contact, y: q.y + ny * contact)
                let into = vx * nx + vy * ny
                if into < 0 {
                    vx -= (1 + Self.restitution) * into * nx
                    vy -= (1 + Self.restitution) * into * ny
                    impact = max(impact, -into)
                }
            }
        }
        if impact >= Self.bumpSpeed, time - lastBump > 0.15 {
            bumps += 1
            lastBump = time
        }
    }

    private mutating func resolve() {
        if let bonus = puzzle.bonus, !bonusCollected,
           position.distance(to: bonus) < MarbleMazePuzzle.marbleRadius + MarbleMazePuzzle.bonusRadius * 0.6 {
            bonusCollected = true
        }
        if position.distance(to: puzzle.goal.center) < MarbleMazePuzzle.goalRadius {
            outcome = .won
            return
        }
        if let index = puzzle.holes.firstIndex(where: { position.distance(to: $0) < MarbleMazePuzzle.captureRadius }) {
            outcome = .lost
            lostHole = index
        }
    }
}
