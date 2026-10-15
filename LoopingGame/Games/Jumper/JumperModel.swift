import Foundation

/// Side-scrolling jumper simulation. Deterministic for a given sequence of `step(dt:)` and inputs.
struct JumperModel {
    enum Outcome: Equatable {
        case playing, won, lost
    }

    let puzzle: JumperPuzzle
    private(set) var time: Double = 0
    private(set) var jumpStartTime: Double?
    /// Set when Duck is pressed mid-air: the player drops straight down from `height`.
    private(set) var fastFall: (startTime: Double, height: Double)?
    /// Whether the Duck button is held. Ducking only takes effect on the ground.
    private(set) var duckHeld = false
    /// A tap ducks for at least `JumperTuning.minDuckDuration`; holding extends it.
    private(set) var duckMinEndTime: Double?
    private(set) var outcome: Outcome = .playing
    private(set) var hitObstacleIndex: Int?

    init(puzzle: JumperPuzzle) {
        self.puzzle = puzzle
    }

    var scroll: Double { puzzle.speed * time }
    var progress: Double { min(1, max(0, time / puzzle.finishTime)) }
    var isAirborne: Bool { jumpStartTime != nil || fastFall != nil }
    var isDucking: Bool {
        guard !isAirborne else { return false }
        return duckHeld || (duckMinEndTime.map { time < $0 } ?? false)
    }

    /// Height of the player's feet above the ground.
    var playerBottom: Double {
        if let fall = fastFall {
            return max(0, fall.height - JumperTuning.fastFallSpeed * (time - fall.startTime))
        }
        guard let start = jumpStartTime else { return 0 }
        let p = min(1, max(0, (time - start) / JumperTuning.jumpDuration))
        return 4 * JumperTuning.jumpPeak * p * (1 - p)
    }

    var playerVisualHeight: Double { isDucking ? JumperTuning.duckHeight : JumperTuning.standHeight }
    var playerHitHeight: Double { isDucking ? JumperTuning.duckHitHeight : JumperTuning.standHitHeight }

    mutating func jump() {
        guard outcome == .playing, !isAirborne else { return }
        jumpStartTime = time
        duckMinEndTime = nil  // jumping cancels a tapped duck
    }

    mutating func setDuck(_ held: Bool) {
        if held, !duckHeld, jumpStartTime != nil {
            // Duck responds instantly even mid-jump: drop straight to the ground.
            fastFall = (time, playerBottom)
            jumpStartTime = nil
        }
        duckHeld = held
        if held { duckMinEndTime = time + JumperTuning.minDuckDuration }
    }

    mutating func step(dt: Double) {
        guard outcome == .playing else { return }
        time += dt
        if let start = jumpStartTime, time - start >= JumperTuning.jumpDuration {
            jumpStartTime = nil
        }
        if fastFall != nil, playerBottom <= 0 {
            fastFall = nil
        }
        if let index = collidingObstacle() {
            hitObstacleIndex = index
            outcome = .lost
            return
        }
        if time >= puzzle.finishTime {
            outcome = .won
        }
    }

    /// Index of an obstacle whose hitbox overlaps the player's, if any.
    func collidingObstacle() -> Int? {
        let t = JumperTuning.self
        let left = t.playerX - t.playerHitHalfWidth
        let right = t.playerX + t.playerHitHalfWidth
        let bottom = playerBottom
        let top = bottom + playerHitHeight
        for (index, obstacle) in puzzle.obstacles.enumerated() {
            let oLeft = obstacle.x + t.hitInset - scroll
            let oRight = obstacle.x + obstacle.width - t.hitInset - scroll
            if oLeft > right { break }  // obstacles are sorted by x
            guard oRight > left else { continue }
            switch obstacle.kind {
            case .low where bottom < t.lowHitHeight: return index
            case .high where top > t.highHitBottom: return index
            default: continue
            }
        }
        return nil
    }
}
