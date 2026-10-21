import Foundation

/// Deterministic simulation for Ice Cold Beer. The two sticks are **rate** controls: deflection
/// sets how fast that end of the bar moves. The ball is constrained to the bar and rolls toward
/// the low end with a = 5/7 · g · sinθ, minus a little rolling resistance.
///
/// Hardcore and Infinite add fire that rises from the bottom of the board and burns the ball if it
/// catches it. Infinite chains boards: sinking the lit hole scores one and deals the next board.
struct IceColdBeerModel {
    enum Outcome: Equatable { case playing, won, lost }
    enum Loss: Equatable { case hole(Int), offLeft, offRight, burned }

    /// Infinite: seconds the ball shows in the lit hole before the next board is dealt.
    static let sinkBeat = 0.45

    private(set) var puzzle: IceColdBeerPuzzle
    /// Whether fire rises from the bottom (hardcore and Infinite).
    let hasFire: Bool
    /// Infinite: boards chain until the player loses, getting harder with `InfiniteRamp`.
    let infinite: Bool
    /// The round's tier, which sets the fire's pace outside Infinite.
    let tier: Tier
    /// Infinite: the round's seed, which each next board's seed is derived from.
    let seed: UInt64
    /// Heights of the bar's left and right ends.
    private(set) var leftY = IceColdBeerPuzzle.barMin
    private(set) var rightY = IceColdBeerPuzzle.barMin
    /// Ball centre x and horizontal velocity. Its height follows the bar.
    private(set) var ballX: Double
    private(set) var ballVX: Double = 0
    /// Play time so far, over every board.
    private(set) var time: Double = 0
    /// Play time on the current board.
    private(set) var boardTime: Double = 0
    private(set) var outcome: Outcome = .playing
    private(set) var loss: Loss?
    /// Whether the ball has dropped into the bonus hole (worth `IceColdBeerPuzzle.bonusSeconds`, once).
    private(set) var bonusCollected = false
    /// Height of the fire's flame tips. The ball burns once its bottom is at or below it.
    private(set) var fireY = IceColdBeerGenerator.fireStart
    /// Infinite: lit holes sunk so far.
    private(set) var score = 0
    /// Infinite: which board this is (0 for the first).
    private(set) var boardIndex = 0
    /// Infinite: seconds left of the beat after sinking the lit hole, before the next board.
    private(set) var sinking: Double = 0

    init(puzzle: IceColdBeerPuzzle, rules: MiniGameRules = .standard, tier: Tier = .one, seed: UInt64 = 0) {
        self.puzzle = puzzle
        hasFire = rules.hardcore || rules.infinite
        infinite = rules.infinite
        self.tier = tier
        self.seed = seed
        ballX = puzzle.startX
    }

    var ballY: Double { barHeight(at: ballX) }
    var ball: IceColdBeerPuzzle.Point { .init(x: ballX, y: ballY) }
    /// Bar angle in radians; positive when the right end is higher.
    var tilt: Double { atan2(rightY - leftY, IceColdBeerPuzzle.width) }

    /// The tier setting the pace right now: the ramp's in Infinite, else the round's.
    var currentTier: Tier { infinite ? InfiniteRamp.tier(at: time) : tier }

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
        if sinking > 0 {
            sinking -= dt
            if sinking <= 0 { dealNextBoard() }
            return
        }
        boardTime += dt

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
        if hasFire, boardTime > IceColdBeerGenerator.fireDelay {
            let rising = min(dt, boardTime - IceColdBeerGenerator.fireDelay)
            fireY = min(fireY + IceColdBeerGenerator.fireRate(for: currentTier) * rising, IceColdBeerPuzzle.height + 0.1)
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
            if infinite {
                score += 1
                sinking = Self.sinkBeat
            } else {
                outcome = .won
            }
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
        if hasFire, fireY >= ballY - IceColdBeerPuzzle.ballRadius {
            outcome = .lost
            loss = .burned
        }
    }

    /// Infinite: the next board at the tier for the time played so far, with the bar back at the
    /// bottom, the ball at the new start and the fire back below the board.
    private mutating func dealNextBoard() {
        sinking = 0
        boardIndex += 1
        puzzle = IceColdBeerGenerator.board(seed: seed, index: boardIndex, tier: currentTier, withBonus: false)
        leftY = IceColdBeerPuzzle.barMin
        rightY = IceColdBeerPuzzle.barMin
        ballX = puzzle.startX
        ballVX = 0
        boardTime = 0
        fireY = IceColdBeerGenerator.fireStart
        bonusCollected = false
    }
}
