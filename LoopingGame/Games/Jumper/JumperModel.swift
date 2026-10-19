import Foundation

/// Side-scrolling jumper simulation. Deterministic for a given sequence of `step(dt:)` and inputs.
struct JumperModel {
    enum Outcome: Equatable {
        case playing, won, lost
    }

    /// The player's path through the air from take-off (or from stepping off an edge).
    struct Flight: Equatable {
        let start: Double
        let height: Double
        /// Upward speed at `start`.
        let velocity: Double
        /// A fast fall drops at a fixed speed instead of under gravity.
        let isFastFall: Bool

        func height(at t: Double) -> Double {
            let dt = t - start
            return isFastFall ? height - JumperTuning.fastFallSpeed * dt
                              : height + velocity * dt - JumperTuning.gravity * dt * dt / 2
        }

        func isRising(at t: Double) -> Bool {
            !isFastFall && velocity - JumperTuning.gravity * (t - start) > 0
        }
    }

    let puzzle: JumperPuzzle
    private(set) var time: Double = 0
    /// Height of the player's feet above the ground.
    private(set) var playerBottom: Double = 0
    private(set) var flight: Flight?
    /// A tap on Duck ducks until this time (`JumperTuning.duckDuration` after the tap).
    /// Holding the button doesn't extend it, and a new duck can't start until it ends.
    private(set) var duckEndTime: Double?
    /// When Jump was last tapped in the air. Within `JumperTuning.jumpBuffer` of landing, the player
    /// jumps again as soon as it lands.
    private(set) var bufferedJump: Double?
    private(set) var outcome: Outcome = .playing
    private(set) var hitObstacleIndex: Int?
    /// Obstacles before this index are behind the player for good (the world only scrolls forward).
    private var firstNear = 0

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

    /// Jumps from where the player stands. In the air, the tap is remembered for a moment and the
    /// player jumps on landing (so a tap just before touching down isn't lost).
    mutating func jump() {
        guard outcome == .playing else { return }
        if isAirborne {
            bufferedJump = time
            return
        }
        takeOff()
    }

    private mutating func takeOff() {
        flight = Flight(start: time, height: playerBottom, velocity: JumperTuning.jumpSpeed, isFastFall: false)
        duckEndTime = nil  // jumping cancels a duck
        bufferedJump = nil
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
        bufferedJump = nil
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
        let obstacles = puzzle.obstacles
        let behind = span.left - 1
        while firstNear < obstacles.count, obstacles[firstNear].x + obstacles[firstNear].width < behind {
            firstNear += 1
        }
        let previous = playerBottom
        if let flight {
            playerBottom = flight.height(at: time)
            if !flight.isRising(at: time), let floor = support(from: previous), playerBottom <= floor {
                playerBottom = floor
                self.flight = nil
                if let pressed = bufferedJump, time - pressed <= t.jumpBuffer + 1e-9 { takeOff() }
                bufferedJump = nil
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
            hitObstacleIndex = obstacles.firstIndex { $0.kind == .pit && overlaps($0, inset: 0) }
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
        let obstacles = puzzle.obstacles
        let right = span.right
        var overPit = false
        var platform: Double? = nil
        var index = firstNear
        while index < obstacles.count, obstacles[index].x < right {
            let obstacle = obstacles[index]
            if obstacle.kind == .pit, isOverPit(obstacle) {
                overPit = true
            } else if obstacle.kind == .platform, obstacle.height <= reach, overlaps(obstacle, inset: 0) {
                platform = max(platform ?? obstacle.height, obstacle.height)
            }
            index += 1
        }
        let ground: Double? = 0 <= reach && !overPit ? 0 : nil
        guard let platform else { return ground }
        return max(platform, ground ?? platform)
    }

    /// Index of an obstacle whose hitbox overlaps the player's, if any.
    func collidingObstacle() -> Int? {
        let t = JumperTuning.self
        let (_, right) = span
        let bottom = playerBottom
        let top = bottom + playerHitHeight
        let obstacles = puzzle.obstacles
        var index = firstNear
        while index < obstacles.count {
            let obstacle = obstacles[index]
            if obstacle.x + t.hitInset > right { break }  // obstacles are sorted by x
            switch obstacle.kind {
            case .wall:
                if overlaps(obstacle, inset: t.hitInset), bottom < obstacle.height - t.wallForgiveness { return index }
            case .platform:
                if overlaps(obstacle, inset: t.hitInset), bottom < obstacle.height - t.snapTolerance { return index }
            case .high, .ceiling:
                if overlaps(obstacle, inset: t.hitInset), top > obstacle.height + t.hangingForgiveness { return index }
            case .pit:
                // Down in the pit and reaching its far side.
                if bottom < -t.snapTolerance, overlaps(obstacle, inset: 0), !isOverPit(obstacle) { return index }
            }
            index += 1
        }
        return nil
    }
}
