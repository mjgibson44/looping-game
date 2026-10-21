import Foundation

/// World units: the board is `width × height`, with y growing downward from the top wall (y = 0).
/// The paddle's top edge sits at `paddleY`; a ball that drops past the bottom (y = `height`) is lost.
enum BricksTuning {
    static let width = 10.0
    static let height = 11.5

    static let ballRadius = 0.2
    /// The ball never travels further than this in one collision sub-step (well under its radius,
    /// so it can't tunnel through a brick or the paddle).
    static let maxSubstep = 0.08

    /// Top edge of the paddle.
    static let paddleY = 10.5
    static let paddleHeight = 0.32
    /// The paddle slides toward the slider's target no faster than this (units/s).
    static let paddleMaxSpeed = 24.0
    /// A ball whose centre is this far past the paddle's end (in ball radii) still counts as a hit.
    static let paddleEdgeGrace = 0.6
    /// Ball angle from vertical when it leaves the paddle's very end. The centre sends it straight up.
    static let maxBounceAngle = 60.0 * .pi / 180

    /// The ball rides the paddle this long before it launches.
    static let launchDelay = 0.4
    /// Launch angle from vertical (either side).
    static let launchAngle = (10.0 * .pi / 180)...(28.0 * .pi / 180)

    static let columns = 8
    static let sideMargin = 0.3
    /// Top edge of the first brick row (leaves a lane above the bricks for the ball).
    static let brickTop = 1.1
    static let brickHeight = 0.55
    static let brickGap = 0.12

    static let bonusSeconds = 3
    /// Columns the bonus brick can sit in: every column but the middle two.
    static let bonusColumns = [0, 1, 2, 5, 6, 7]

    static var brickWidth: Double {
        (width - 2 * sideMargin - Double(columns - 1) * brickGap) / Double(columns)
    }
}

/// Axis-aligned rectangle in board units (y down).
struct BricksRect: Equatable {
    let minX: Double
    let minY: Double
    let maxX: Double
    let maxY: Double

    var midX: Double { (minX + maxX) / 2 }
    var midY: Double { (minY + maxY) / 2 }
    var width: Double { maxX - minX }
    var height: Double { maxY - minY }
}

struct BricksPuzzle: Equatable {
    /// Seconds the ball must stay alive (counted from the start, including the launch delay).
    let duration: Double
    let ballSpeed: Double
    let paddleWidth: Double
    let bricks: [BricksRect]
    /// Index into `bricks` of the special brick worth `BricksTuning.bonusSeconds`.
    let bonusIndex: Int?
    /// Launch direction: angle from straight up, positive to the right.
    let launchAngle: Double
}

enum BricksGenerator {
    struct Params: Equatable {
        var duration: Double
        var ballSpeed: Double
        var paddleWidth: Double
        var rows: Int
    }

    /// Per-tier tuning. Edit these to tune the game.
    ///
    /// ┌──────┬──────────┬────────────┬────────┬──────┐
    /// │ Tier │ Survive  │ Ball speed │ Paddle │ Rows │
    /// ├──────┼──────────┼────────────┼────────┼──────┤
    /// │  1   │  6.5 s   │   12.0     │  2.1   │  4   │
    /// │  2   │  7.0 s   │   13.0     │  1.9   │  4   │
    /// │  3   │  7.5 s   │   13.8     │  1.75  │  5   │
    /// │  4   │  7.5 s   │   14.6     │  1.62  │  5   │
    /// │  5   │  8.0 s   │   15.3     │  1.52  │  6   │
    /// │  6   │  8.0 s   │   16.0     │  1.45  │  6   │
    /// └──────┴──────────┴────────────┴────────┴──────┘
    /// The board is 10 units wide, so the paddle goes from 21% to 14.5% of it.
    /// A round never lasts longer than `duration`, which must stay at most the reward minus 3 s.
    static func params(for tier: Tier) -> Params {
        tier.pick(
            Params(duration: 6.5, ballSpeed: 12.0, paddleWidth: 2.1, rows: 4),
            Params(duration: 7.0, ballSpeed: 13.0, paddleWidth: 1.9, rows: 4),
            Params(duration: 7.5, ballSpeed: 13.8, paddleWidth: 1.75, rows: 5),
            Params(duration: 7.5, ballSpeed: 14.6, paddleWidth: 1.62, rows: 5),
            Params(duration: 8.0, ballSpeed: 15.3, paddleWidth: 1.52, rows: 6),
            Params(duration: 8.0, ballSpeed: 16.0, paddleWidth: 1.45, rows: 6)
        )
    }

    static func params(difficulty: Double) -> Params {
        params(for: Tier(difficulty: difficulty))
    }

    /// The rectangle of the brick at a grid position.
    static func brickRect(row: Int, column: Int) -> BricksRect {
        let t = BricksTuning.self
        let x = t.sideMargin + Double(column) * (t.brickWidth + t.brickGap)
        let y = t.brickTop + Double(row) * (t.brickHeight + t.brickGap)
        return BricksRect(minX: x, minY: y, maxX: x + t.brickWidth, maxY: y + t.brickHeight)
    }

    /// With `bonuses` off (no time bank to pay into) the bonus brick is a plain brick; the layout is the same.
    static func generate(difficulty: Double, rng: inout SeededRNG, bonuses: Bool = true) -> BricksPuzzle {
        let p = params(difficulty: difficulty)
        let t = BricksTuning.self
        var bricks: [BricksRect] = []
        for row in 0..<p.rows {
            for column in 0..<t.columns {
                bricks.append(brickRect(row: row, column: column))
            }
        }
        // The bonus brick sits in the front row, so the ball can always reach it, but off to one side
        // of the centre the ball launches up: getting it means angling the ball off the paddle's end.
        let bonusRow = p.rows - 1
        let sideColumns = t.bonusColumns
        let bonusColumn = sideColumns[Int(rng.unit() * Double(sideColumns.count))]
        let angle = Double.lerp(t.launchAngle.lowerBound, t.launchAngle.upperBound, rng.unit())
        let side = rng.chance(0.5) ? 1.0 : -1.0
        return BricksPuzzle(
            duration: p.duration,
            ballSpeed: p.ballSpeed,
            paddleWidth: p.paddleWidth,
            bricks: bricks,
            bonusIndex: bonuses ? bonusRow * t.columns + bonusColumn : nil,
            launchAngle: angle * side
        )
    }
}
