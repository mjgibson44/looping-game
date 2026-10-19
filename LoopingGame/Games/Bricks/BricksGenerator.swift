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
    static let brickTop = 1.5
    static let brickHeight = 0.55
    static let brickGap = 0.12

    static let bonusSeconds = 3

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
    /// │  1   │  5.5 s   │    7.5     │  3.0   │  3   │
    /// │  2   │  6.0 s   │    8.4     │  2.7   │  3   │
    /// │  3   │  6.5 s   │    9.3     │  2.4   │  4   │
    /// │  4   │  7.0 s   │   10.2     │  2.15  │  4   │
    /// │  5   │  7.5 s   │   11.1     │  1.9   │  5   │
    /// │  6   │  8.0 s   │   12.0     │  1.7   │  5   │
    /// └──────┴──────────┴────────────┴────────┴──────┘
    /// The board is 10 units wide, so the paddle goes from 30% to 17% of it.
    /// A round never lasts longer than `duration`, which must stay at most the reward minus 3 s.
    static func params(for tier: Tier) -> Params {
        tier.pick(
            Params(duration: 5.5, ballSpeed: 7.5, paddleWidth: 3.0, rows: 3),
            Params(duration: 6.0, ballSpeed: 8.4, paddleWidth: 2.7, rows: 3),
            Params(duration: 6.5, ballSpeed: 9.3, paddleWidth: 2.4, rows: 4),
            Params(duration: 7.0, ballSpeed: 10.2, paddleWidth: 2.15, rows: 4),
            Params(duration: 7.5, ballSpeed: 11.1, paddleWidth: 1.9, rows: 5),
            Params(duration: 8.0, ballSpeed: 12.0, paddleWidth: 1.7, rows: 5)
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

    static func generate(difficulty: Double, rng: inout SeededRNG) -> BricksPuzzle {
        let p = params(difficulty: difficulty)
        let t = BricksTuning.self
        var bricks: [BricksRect] = []
        for row in 0..<p.rows {
            for column in 0..<t.columns {
                bricks.append(brickRect(row: row, column: column))
            }
        }
        // The bonus brick sits in the upper half of the wall, behind at least one other row's worth
        // of risk: going for it means aiming the ball up there.
        let bonusRow = Int(rng.unit() * Double((p.rows + 1) / 2))
        let bonusColumn = Int(rng.unit() * Double(t.columns))
        let angle = Double.lerp(t.launchAngle.lowerBound, t.launchAngle.upperBound, rng.unit())
        let side = rng.chance(0.5) ? 1.0 : -1.0
        return BricksPuzzle(
            duration: p.duration,
            ballSpeed: p.ballSpeed,
            paddleWidth: p.paddleWidth,
            bricks: bricks,
            bonusIndex: bonusRow * t.columns + bonusColumn,
            launchAngle: angle * side
        )
    }
}
