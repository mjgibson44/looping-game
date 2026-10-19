import Foundation

/// Side-scrolling jumper simulation. Deterministic for a given sequence of `step(dt:)` and inputs.
struct JumperModel {
    enum Outcome: Equatable {
        case playing, won, lost
    }

    /// The player's path through the air from take-off (or from stepping off an edge), until the
    /// next change (a boost, a cut or a fast fall starts a new one).
    struct Flight: Equatable {
        let start: Double
        let height: Double
        /// Upward speed at `start`.
        let velocity: Double
        /// A fast fall drops at a fixed speed instead of under gravity.
        let isFastFall: Bool
        /// A jump still in its hop: when it took off. Held until `holdThreshold`, it becomes a full jump.
        var hopTakeoff: Double? = nil
        /// Jump is still held for this flight.
        var isHeld = false
        /// A full jump that letting go can still cut short.
        var canCut = false

        func height(at t: Double) -> Double {
            let dt = t - start
            return isFastFall ? height - JumperTuning.fastFallSpeed * dt
                              : height + velocity * dt - JumperTuning.gravity * dt * dt / 2
        }

        func velocity(at t: Double) -> Double {
            isFastFall ? -JumperTuning.fastFallSpeed : velocity - JumperTuning.gravity * (t - start)
        }

        func isRising(at t: Double) -> Bool { velocity(at: t) > 0 }
    }

    let puzzle: JumperPuzzle
    private(set) var time: Double = 0
    /// Height of the player's feet above the ground.
    private(set) var playerBottom: Double = 0
    private(set) var flight: Flight?
    /// A tap on Duck ducks until this time (`JumperTuning.duckDuration` after the tap).
    /// Holding the button doesn't extend it, and a new duck can't start until it ends.
    private(set) var duckEndTime: Double?
    private(set) var outcome: Outcome = .playing
    private(set) var hitObstacleIndex: Int?
    /// The current (or last) jump turned into a full jump.
    private(set) var isFullJump = false

    init(puzzle: JumperPuzzle) {
        self.puzzle = puzzle
    }

    var scroll: Double { puzzle.scroll(at: time) }
    var progress: Double { min(1, max(0, time / puzzle.finishTime)) }
    var isAirborne: Bool { flight != nil }
    var isDucking: Bool {
        guard !isAirborne else { return false }
        return isDuckActive
    }

    var playerVisualHeight: Double { isDucking ? JumperTuning.duckHeight : JumperTuning.standHeight }
    var playerHitHeight: Double { isDucking ? JumperTuning.duckHitHeight : JumperTuning.standHitHeight }

    /// Jump pressed: take off into a hop (ignored in mid-air). Keep holding for a full jump.
    mutating func pressJump() {
        guard outcome == .playing, !isAirborne else { return }
        flight = Flight(start: time, height: playerBottom, velocity: JumperTuning.hopSpeed, isFastFall: false,
                        hopTakeoff: time, isHeld: true)
        isFullJump = false
        duckEndTime = nil  // jumping cancels a duck
    }

    /// Jump let go: before `holdThreshold` the jump stays a hop; while a full jump still rises, it's cut short.
    mutating func releaseJump() {
        guard outcome == .playing, var flight, flight.isHeld else { return }
        flight.isHeld = false
        if flight.canCut, flight.isRising(at: time) {
            flight = Flight(start: time, height: flight.height(at: time),
                            velocity: flight.velocity(at: time) * JumperTuning.releaseCut, isFastFall: false)
        }
        self.flight = flight
    }

    /// Presses Jump (held until `releaseJump`).
    mutating func jump() { pressJump() }

    /// Button-style input for Jump.
    mutating func setJump(_ pressed: Bool) {
        if pressed { pressJump() } else { releaseJump() }
    }

    /// The duck timer is running (the player may still be fast-falling into it).
    private var isDuckActive: Bool { duckEndTime.map { time < $0 } ?? false }

    /// One fixed-length duck per tap. Ignored while a duck is already running.
    mutating func duck() {
        guard outcome == .playing, !isDuckActive else { return }
        if isAirborne {
            // Duck responds instantly even mid-jump: drop straight down.
            flight = Flight(start: time, height: playerBottom, velocity: 0, isFastFall: true)
        }
        duckEndTime = time + JumperTuning.duckDuration
    }

    /// Button-style input: a press ducks, a release does nothing (ducks can't be held).
    mutating func setDuck(_ pressed: Bool) {
        if pressed { duck() }
    }

    mutating func step(dt: Double) {
        guard outcome == .playing else { return }
        let t = JumperTuning.self
        time += dt
        if var hop = flight, let takeoff = hop.hopTakeoff, time >= takeoff + t.holdThreshold {
            // The hop's deciding moment: still held, it's boosted into a full jump.
            hop.hopTakeoff = nil
            if hop.isHeld {
                let boost = takeoff + t.holdThreshold
                hop = Flight(start: boost, height: hop.height(at: boost), velocity: t.boostSpeed, isFastFall: false,
                             isHeld: true, canCut: true)
                isFullJump = true
            }
            flight = hop
        }
        let previous = playerBottom
        if let flight {
            playerBottom = flight.height(at: time)
            if !flight.isRising(at: time), let floor = support(from: previous), playerBottom <= floor {
                playerBottom = floor
                self.flight = nil
            }
        } else if let floor = support(from: previous), floor >= playerBottom - 1e-9 {
            playerBottom = floor  // still on the floor (or up a small lip)
        } else {
            // Walked off an edge: start falling.
            flight = Flight(start: time, height: playerBottom, velocity: 0, isFastFall: false)
        }
        if let index = collidingObstacle() {
            hitObstacleIndex = index
            outcome = .lost
            return
        }
        if playerBottom < -t.fallDepth {
            hitObstacleIndex = puzzle.obstacles.firstIndex { $0.kind == .pit && overlaps($0, inset: 0) }
            outcome = .lost
            return
        }
        if time >= puzzle.finishTime {
            outcome = .won
        }
    }

    /// The player's hitbox, left and right, in world x.
    private var span: (left: Double, right: Double) {
        let t = JumperTuning.self
        let x = t.playerX + scroll
        return (x - t.playerHitHalfWidth, x + t.playerHitHalfWidth)
    }

    private func overlaps(_ obstacle: JumperObstacle, inset: Double) -> Bool {
        let (left, right) = span
        return obstacle.x + inset < right && obstacle.x + obstacle.width - inset > left
    }

    /// Whether the player's whole hitbox is over the open part of a pit.
    private func isOverPit(_ pit: JumperObstacle) -> Bool {
        let (left, right) = span
        let inset = JumperTuning.pitInset
        return left > pit.x + inset && right < pit.x + pit.width - inset
    }

    /// The highest floor under the player that a player whose feet were at `height` can stand on
    /// (tops up to `snapTolerance` above it), or nil over a pit.
    private func support(from height: Double) -> Double? {
        let reach = height + JumperTuning.snapTolerance
        var floor: Double? = nil
        if 0 <= reach, !puzzle.obstacles.contains(where: { $0.kind == .pit && isOverPit($0) }) {
            floor = 0
        }
        for obstacle in puzzle.obstacles where obstacle.kind == .platform && obstacle.height <= reach
            && overlaps(obstacle, inset: 0) {
            floor = max(floor ?? obstacle.height, obstacle.height)
        }
        return floor
    }

    /// Index of an obstacle whose hitbox overlaps the player's, if any.
    func collidingObstacle() -> Int? {
        let t = JumperTuning.self
        let (_, right) = span
        let bottom = playerBottom
        let top = bottom + playerHitHeight
        for (index, obstacle) in puzzle.obstacles.enumerated() {
            if obstacle.x + t.hitInset > right { break }  // obstacles are sorted by x
            switch obstacle.kind {
            case .wall:
                if overlaps(obstacle, inset: t.hitInset), bottom < obstacle.height(at: time) - t.wallForgiveness {
                    return index
                }
            case .platform:
                if overlaps(obstacle, inset: t.hitInset), bottom < obstacle.height - t.snapTolerance { return index }
            case .high, .ceiling:
                if overlaps(obstacle, inset: t.hitInset), top > obstacle.height(at: time) + t.hangingForgiveness {
                    return index
                }
            case .pit:
                // Down in the pit and reaching its far side.
                if bottom < -t.snapTolerance, overlaps(obstacle, inset: 0), !isOverPit(obstacle) { return index }
            }
        }
        return nil
    }
}
