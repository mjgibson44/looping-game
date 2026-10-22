import Foundation

/// Deterministic simulation for Ice Cold Beer. The two sticks are **rate** controls: deflection
/// sets how fast that end of the bar moves. The ball is constrained to the bar and rolls toward
/// the low end with a = 5/7 · g · sinθ, minus a little rolling resistance.
///
/// Hardcore and Infinite add fire that rises from the bottom of the board and burns the ball if it
/// catches it. Infinite (`init(climbSeed:)`) is an endless climb with no lit hole: the board
/// (`IceColdBeerClimb`) goes up forever, the camera follows the ball, and the score is the height
/// climbed.
struct IceColdBeerModel {
    enum Outcome: Equatable { case playing, won, lost }
    enum Loss: Equatable { case hole(Int), offLeft, offRight, burned }

    /// Infinite: the height of the view (the normal board's), in board units.
    static let viewHeight = IceColdBeerPuzzle.height
    /// Infinite: the camera keeps the ball between these fractions of the view up from its bottom...
    static let follow = 0.35...0.45
    /// ...easing toward that band at this rate (1/s), so it scrolls smoothly...
    static let cameraRate = 6.0
    /// ...and following the ball back down at most this far below the highest it's been.
    static let followBack = 0.3
    /// Infinite: board units of height per point of score (a normal board's height is about 12).
    static let heightPerPoint = 0.1

    /// The normal game's board. In Infinite it only carries the ball's start and gravity; the holes
    /// are the climb's.
    private(set) var puzzle: IceColdBeerPuzzle
    /// Infinite: the endless board.
    private(set) var climb: IceColdBeerClimb?
    /// Whether fire rises from the bottom (hardcore and Infinite).
    let hasFire: Bool
    /// The round's tier, which sets the fire's pace outside Infinite.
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
    /// Infinite: world height of the bottom of the view.
    private(set) var cameraY = 0.0
    /// Infinite: the highest the camera has been.
    private(set) var cameraPeak = 0.0
    /// Infinite: the highest the ball has been.
    private(set) var bestHeight = IceColdBeerPuzzle.barMin
    /// Infinite: height climbed, one point per `heightPerPoint`.
    private(set) var score = 0

    /// The normal game (and hardcore's fire) on `puzzle`. Infinite is `init(climbSeed:)`.
    init(puzzle: IceColdBeerPuzzle, rules: MiniGameRules = .standard, tier: Tier = .one) {
        self.puzzle = puzzle
        hasFire = rules.hardcore
        self.tier = tier
        ballX = puzzle.startX
    }

    /// Infinite: an endless climb from `seed`, with fire.
    init(climbSeed seed: UInt64) {
        var climb = IceColdBeerClimb(seed: seed)
        climb.layOut(through: Self.viewHeight + IceColdBeerClimb.bandHeight)
        self.climb = climb
        // No lit hole: the target is out of reach and never drawn.
        puzzle = IceColdBeerPuzzle(
            holes: [], target: .init(x: 0.5, y: .infinity), startX: climb.startX,
            gravity: IceColdBeerGenerator.gravity, clearance: 0
        )
        hasFire = true
        tier = InfiniteRamp.startTier
        ballX = climb.startX
    }

    var infinite: Bool { climb != nil }
    var ballY: Double { barHeight(at: ballX) }
    var ball: IceColdBeerPuzzle.Point { .init(x: ballX, y: ballY) }
    /// Bar angle in radians; positive when the right end is higher.
    var tilt: Double { atan2(rightY - leftY, IceColdBeerPuzzle.width) }
    /// The holes on the board: the puzzle's, or in Infinite those of the climb's bands held now.
    var holes: [IceColdBeerPuzzle.Point] { climb?.holes ?? puzzle.holes }

    /// The tier setting the fire's pace outside Infinite (Infinite's fire follows
    /// `IceColdBeerGenerator.climbFireRate(time:)`).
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

        // Move each end at its own rate, keeping both on the rails and the tilt within limits. The
        // rails have no top in Infinite.
        let speed = IceColdBeerPuzzle.endSpeed
        let tiltLimit = IceColdBeerPuzzle.maxTilt
        let lo = IceColdBeerPuzzle.barMin, hi = infinite ? .infinity : IceColdBeerPuzzle.barMax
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

        // The fire rises at a steady rate once its delay is up. In Infinite it keeps speeding up, and
        // hurries to catch up when it's fallen behind the ball.
        if hasFire, time > IceColdBeerGenerator.fireDelay {
            let rising = min(dt, time - IceColdBeerGenerator.fireDelay)
            if infinite {
                let rate = IceColdBeerGenerator.climbFireRate(time: time)
                    + IceColdBeerGenerator.catchUp(gap: ballY - IceColdBeerPuzzle.ballRadius - fireY)
                fireY += rate * rising
            } else {
                let rate = IceColdBeerGenerator.fireRate(for: currentTier)
                fireY = min(fireY + rate * rising, IceColdBeerPuzzle.height + 0.1)
            }
        }

        if infinite { climbStep(dt: dt) }
        resolve()
    }

    /// Infinite: scrolls the camera after the ball, lays out the board ahead of it, drops what's far
    /// below, and scores the height.
    private mutating func climbStep(dt: Double) {
        let h = Self.viewHeight
        let y = ballY
        var goal = min(max(cameraY, y - Self.follow.upperBound * h), y - Self.follow.lowerBound * h)
        goal = max(goal, cameraPeak - Self.followBack, 0)
        cameraY += (goal - cameraY) * (1 - exp(-Self.cameraRate * dt))
        // Never let the ball leave the view, however fast it moves.
        cameraY = max(min(cameraY, y - 0.1), y - (h - 0.12), 0)
        cameraPeak = max(cameraPeak, cameraY)

        climb?.layOut(through: cameraY + h + IceColdBeerClimb.bandHeight)
        climb?.drop(below: cameraY - IceColdBeerClimb.bandHeight)

        if y > bestHeight {
            bestHeight = y
            score = max(score, Int(((bestHeight - IceColdBeerPuzzle.barMin) / Self.heightPerPoint + 1e-9).rounded(.down)))
        }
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
        if !infinite, ball.distance(to: puzzle.target) < capture {
            outcome = .won
            return
        }
        let holes = self.holes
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
