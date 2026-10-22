import Foundation

/// Deterministic simulation for Ice Cold Beer. The two sticks are **rate** controls: deflection
/// sets how fast that end of the bar moves. The ball is constrained to the bar and rolls toward
/// the low end with a = 5/7 · g · sinθ, minus a little rolling resistance.
///
/// Hardcore adds fire that rises from the bottom of the board and burns the ball if it catches it.
struct IceColdBeerModel {
    enum Outcome: Equatable { case playing, won, lost }
    enum Loss: Equatable { case hole(Int), offLeft, offRight, burned }

    private(set) var puzzle: IceColdBeerPuzzle
    /// Whether fire rises from the bottom (hardcore).
    let hasFire: Bool
    /// The round's tier, which sets the fire's pace.
    let tier: Tier
    /// Heights of the bar's left and right ends.
    private(set) var leftY = IceColdBeerPuzzle.barMin
    private(set) var rightY = IceColdBeerPuzzle.barMin
    /// Ball centre x and horizontal velocity. Its height follows the bar.
    private(set) var ballX: Double
    private(set) var ballVX: Double = 0
    /// Play time so far.
    private(set) var time: Double = 0
    private(set) var outcome: Outcome = .playing
    private(set) var loss: Loss?
    /// The hole the ball fell into, if it did.
    private(set) var sunkHole: IceColdBeerPuzzle.Point?
    /// Whether the ball has dropped into the bonus hole (worth `IceColdBeerPuzzle.bonusSeconds`, once).
    private(set) var bonusCollected = false
    /// Height of the fire's flame tips. The ball burns once its bottom is at or below it.
    private(set) var fireY = IceColdBeerGenerator.fireStart

    /// The board `puzzle`, with hardcore's fire if `rules` ask for it.
    init(puzzle: IceColdBeerPuzzle, rules: MiniGameRules = .standard, tier: Tier = .one) {
        self.puzzle = puzzle
        hasFire = rules.hardcore
        self.tier = tier
        ballX = puzzle.startX
    }

    var ballY: Double { barHeight(at: ballX) }
    var ball: IceColdBeerPuzzle.Point { .init(x: ballX, y: ballY) }
    /// Bar angle in radians; positive when the right end is higher.
    var tilt: Double { atan2(rightY - leftY, IceColdBeerPuzzle.width) }
    /// The tier setting the fire's pace.
    var currentTier: Tier { tier }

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

        // The fire rises at a steady rate once its delay is up.
        if hasFire, time > IceColdBeerGenerator.fireDelay {
            let rising = min(dt, time - IceColdBeerGenerator.fireDelay)
            let rate = IceColdBeerGenerator.fireRate(for: currentTier)
            fireY = min(fireY + rate * rising, IceColdBeerPuzzle.height + 0.1)
        }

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
        let holes = puzzle.holes
        if let index = holes.firstIndex(where: { ball.distance(to: $0) < capture }) {
            outcome = .lost
            loss = .hole(index)
            sunkHole = holes[index]
            return
        }
        // The bonus hole pays out once and closes; the ball stays on the bar and play goes on.
        if !bonusCollected, let bonus = puzzle.bonus, ball.distance(to: bonus) < capture {
            bonusCollected = true
        }
        if hasFire, fireY >= ballY - IceColdBeerPuzzle.ballRadius {
            outcome = .lost
            loss = .burned
        }
    }
}
