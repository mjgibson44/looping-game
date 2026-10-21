import Foundation

struct BricksBall: Equatable {
    var x: Double
    var y: Double
    var vx: Double
    var vy: Double
}

/// Breakout simulation. The paddle slides toward the slider's target at up to
/// `BricksTuning.paddleMaxSpeed`; the ball moves at the puzzle's constant speed and is moved in
/// short sub-steps so it never tunnels. Deterministic for a given sequence of `step(dt:)` and targets.
struct BricksModel {
    enum Outcome: Equatable {
        case playing, won, lost
    }

    let puzzle: BricksPuzzle
    private(set) var time: Double = 0
    /// Paddle centre x.
    private(set) var paddleX: Double = BricksTuning.width / 2
    private(set) var targetX: Double = BricksTuning.width / 2
    private(set) var ball: BricksBall
    /// False while the ball is still riding the paddle before launch.
    private(set) var launched = false
    private(set) var alive: [Bool]
    private(set) var bricksLeft: Int
    /// Set once the bonus brick is broken (the view awards it).
    private(set) var bonusEarned = false
    /// Bricks broken so far (the view plays a sound on each).
    private(set) var brokenCount = 0
    private(set) var paddleHits = 0
    /// The ball crossed the paddle's line beside the paddle. It falls out and the round is lost.
    private(set) var missed = false
    private(set) var outcome: Outcome = .playing

    init(puzzle: BricksPuzzle) {
        self.puzzle = puzzle
        alive = Array(repeating: true, count: puzzle.bricks.count)
        bricksLeft = puzzle.bricks.count
        ball = BricksBall(x: BricksTuning.width / 2, y: BricksTuning.paddleY - BricksTuning.ballRadius, vx: 0, vy: 0)
    }

    /// Starts with the ball already in flight (for tests).
    init(puzzle: BricksPuzzle, ball: BricksBall, paddleX: Double = BricksTuning.width / 2) {
        self.init(puzzle: puzzle)
        self.ball = ball
        self.paddleX = paddleX
        targetX = paddleX
        launched = true
    }

    /// Points duel quality, won or lost: the share of the bricks broken (clearing them all is 1).
    var quality: Double {
        puzzle.bricks.isEmpty ? 1 : Double(puzzle.bricks.count - bricksLeft) / Double(puzzle.bricks.count)
    }

    var remaining: Double { max(0, puzzle.duration - time) }
    var progress: Double { min(1, max(0, time / puzzle.duration)) }

    private var paddleRange: ClosedRange<Double> {
        puzzle.paddleWidth / 2...(BricksTuning.width - puzzle.paddleWidth / 2)
    }

    /// The target as a 0...1 slider position.
    var targetFraction: Double {
        (targetX - paddleRange.lowerBound) / (paddleRange.upperBound - paddleRange.lowerBound)
    }

    /// Slider input: 0 puts the paddle against the left wall, 1 against the right.
    mutating func steer(toFraction fraction: Double) {
        setTarget(x: Double.lerp(paddleRange.lowerBound, paddleRange.upperBound, fraction))
    }

    mutating func setTarget(x value: Double) {
        guard outcome == .playing else { return }
        targetX = min(max(value, paddleRange.lowerBound), paddleRange.upperBound)
    }

    mutating func step(dt: Double) {
        guard outcome == .playing, dt > 0 else { return }
        let t = BricksTuning.self
        time += dt
        let maxMove = t.paddleMaxSpeed * dt
        paddleX += min(max(targetX - paddleX, -maxMove), maxMove)

        if !launched {
            ball.x = paddleX
            ball.y = t.paddleY - t.ballRadius
            if time >= t.launchDelay {
                launched = true
                ball.vx = puzzle.ballSpeed * sin(puzzle.launchAngle)
                ball.vy = -puzzle.ballSpeed * cos(puzzle.launchAngle)
            }
        } else {
            moveBall(dt: dt)
            if outcome != .playing { return }
        }

        if time >= puzzle.duration && !missed {
            outcome = .won
        }
    }

    private mutating func moveBall(dt: Double) {
        let t = BricksTuning.self
        let r = t.ballRadius
        let substeps = max(1, Int((puzzle.ballSpeed * dt / t.maxSubstep).rounded(.up)))
        let h = dt / Double(substeps)
        for _ in 0..<substeps {
            let oldX = ball.x
            let oldY = ball.y
            ball.x += ball.vx * h
            ball.y += ball.vy * h

            // Side and top walls: mirror the overshoot back in.
            if ball.x < r {
                ball.x = 2 * r - ball.x
                ball.vx = abs(ball.vx)
            } else if ball.x > t.width - r {
                ball.x = 2 * (t.width - r) - ball.x
                ball.vx = -abs(ball.vx)
            }
            if ball.y < r {
                ball.y = 2 * r - ball.y
                ball.vy = abs(ball.vy)
            }

            if hitBrick(), bricksLeft == 0 {
                outcome = .won
                return
            }

            // Paddle: judged where the ball's bottom crosses the paddle's top edge.
            let oldBottom = oldY + r
            let bottom = ball.y + r
            if !missed, ball.vy > 0, oldBottom <= t.paddleY, bottom >= t.paddleY {
                let f = (t.paddleY - oldBottom) / (bottom - oldBottom)
                let crossX = oldX + (ball.x - oldX) * f
                let reach = puzzle.paddleWidth / 2 + r * t.paddleEdgeGrace
                if abs(crossX - paddleX) <= reach {
                    // Classic Breakout: where it lands on the paddle sets the angle.
                    let offset = min(max((crossX - paddleX) / (puzzle.paddleWidth / 2), -1), 1)
                    let angle = offset * t.maxBounceAngle
                    ball.vx = puzzle.ballSpeed * sin(angle)
                    ball.vy = -puzzle.ballSpeed * cos(angle)
                    ball.x = crossX
                    ball.y = t.paddleY - r
                    paddleHits += 1
                } else {
                    missed = true
                }
            }

            if ball.y - r > t.height {
                outcome = .lost
                return
            }
        }
    }

    /// Breaks the brick the ball is pressing deepest into (if it's moving into it) and bounces off it.
    /// Returns whether a brick broke.
    private mutating func hitBrick() -> Bool {
        let r = BricksTuning.ballRadius
        var best: (index: Int, depth: Double, nx: Double, ny: Double)?
        for (index, brick) in puzzle.bricks.enumerated() where alive[index] {
            let cx = min(max(ball.x, brick.minX), brick.maxX)
            let cy = min(max(ball.y, brick.minY), brick.maxY)
            let dx = ball.x - cx
            let dy = ball.y - cy
            let d2 = dx * dx + dy * dy
            guard d2 < r * r else { continue }
            // Outward normal of the face the ball is touching.
            var nx = 0.0, ny = 0.0
            if d2 == 0 {
                // Centre inside the brick (can't happen with short sub-steps): bounce back the way it came.
                if abs(ball.vx) > abs(ball.vy) { nx = ball.vx > 0 ? -1 : 1 } else { ny = ball.vy > 0 ? -1 : 1 }
            } else if abs(dx) > abs(dy) {
                nx = dx > 0 ? 1 : -1
            } else if abs(dy) > abs(dx) {
                ny = dy > 0 ? 1 : -1
            } else {
                nx = dx > 0 ? 1 : -1
                ny = dy > 0 ? 1 : -1
            }
            // Only a ball moving into the face hits it, so it can't bounce twice off one contact.
            guard ball.vx * nx + ball.vy * ny < 0 else { continue }
            if best == nil || d2 < best!.depth { best = (index, d2, nx, ny) }
        }
        guard let hit = best else { return false }
        if hit.nx != 0 { ball.vx = abs(ball.vx) * hit.nx }
        if hit.ny != 0 { ball.vy = abs(ball.vy) * hit.ny }
        alive[hit.index] = false
        bricksLeft -= 1
        brokenCount += 1
        if hit.index == puzzle.bonusIndex { bonusEarned = true }
        return true
    }
}
