import Foundation

/// Deterministic simulation for Ice Cold Beer. The two sticks are **rate** controls: deflection
/// sets how fast that end of the bar moves. The ball is constrained to the bar and rolls toward
/// the low end with a = 5/7 · g · sinθ, minus a little rolling resistance.
struct IceColdBeerModel {
    enum Outcome: Equatable { case playing, won, lost }
    enum Loss: Equatable { case hole(Int), offLeft, offRight }

    let puzzle: IceColdBeerPuzzle
    /// Heights of the bar's left and right ends.
    private(set) var leftY = IceColdBeerPuzzle.barMin
    private(set) var rightY = IceColdBeerPuzzle.barMin
    /// Ball centre x and horizontal velocity. Its height follows the bar.
    private(set) var ballX: Double
    private(set) var ballVX: Double = 0
    private(set) var time: Double = 0
    private(set) var outcome: Outcome = .playing
    private(set) var loss: Loss?
    /// Whether the ball has dropped into the bonus hole (worth `IceColdBeerPuzzle.bonusSeconds`, once).
    private(set) var bonusCollected = false

    init(puzzle: IceColdBeerPuzzle) {
        self.puzzle = puzzle
        ballX = puzzle.startX
    }

    var ballY: Double { barHeight(at: ballX) }
    var ball: IceColdBeerPuzzle.Point { .init(x: ballX, y: ballY) }
    /// Bar angle in radians; positive when the right end is higher.
    var tilt: Double { atan2(rightY - leftY, IceColdBeerPuzzle.width) }

    func barHeight(at x: Double) -> Double {
        leftY + (rightY - leftY) * x / IceColdBeerPuzzle.width
    }

    /// Stick deflection to end speed fraction. Squared (sign-preserving) for fine control near centre.
    static func response(_ stick: Double) -> Double {
        let s = min(max(stick, -1), 1)
        return s * abs(s)
    }

    /// Advance by `dt` with the sticks at `left` / `right` (each −1...1, up is positive).
    mutating func step(dt: Double, left: Double, right: Double) {
        guard outcome == .playing else { return }
        time += dt

        // Move each end at its own rate, keeping both on the rails and the tilt within limits.
        let speed = IceColdBeerPuzzle.endSpeed
        let tiltLimit = IceColdBeerPuzzle.maxTilt
        let lo = IceColdBeerPuzzle.barMin, hi = IceColdBeerPuzzle.barMax
        let newLeft = leftY + Self.response(left) * speed * dt
        leftY = min(max(newLeft, max(lo, rightY - tiltLimit)), min(hi, rightY + tiltLimit))
        let newRight = rightY + Self.response(right) * speed * dt
        rightY = min(max(newRight, max(lo, leftY - tiltLimit)), min(hi, leftY + tiltLimit))

        // Roll along the bar (semi-implicit Euler on the horizontal component).
        let theta = tilt
        let along = -puzzle.gravity * IceColdBeerPuzzle.rollingFactor * sin(theta)
        let ax = along * cos(theta) - IceColdBeerPuzzle.friction * ballVX
        ballVX += ax * dt
        ballX += ballVX * dt

        resolve()
    }

    private mutating func resolve() {
        if ballX < 0 {
            outcome = .lost
            loss = .offLeft
            return
        }
        if ballX > IceColdBeerPuzzle.width {
            outcome = .lost
            loss = .offRight
            return
        }
        let ball = self.ball
        let capture = IceColdBeerPuzzle.captureRadius
        if ball.distance(to: puzzle.target) < capture {
            outcome = .won
            return
        }
        if let index = puzzle.holes.firstIndex(where: { ball.distance(to: $0) < capture }) {
            outcome = .lost
            loss = .hole(index)
            return
        }
        // The bonus hole pays out once and closes; the ball stays on the bar and play goes on.
        if !bonusCollected, let bonus = puzzle.bonus, ball.distance(to: bonus) < capture {
            bonusCollected = true
        }
    }
}
