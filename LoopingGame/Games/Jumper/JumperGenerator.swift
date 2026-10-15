import Foundation

/// World units: the player is 1 unit tall standing, the ground is y = 0, and the
/// visible strip is `viewWidth` units wide. The world scrolls left at `speed` units/s.
enum JumperTuning {
    static let viewWidth = 9.0
    /// Canvas shows world y in `-groundDepth ... viewHeight - groundDepth`.
    static let viewHeight = 4.0
    static let groundDepth = 0.5

    /// Player centre x on screen (fixed).
    static let playerX = 1.8
    static let playerWidth = 0.6
    static let playerHitHalfWidth = 0.2
    static let standHeight = 1.0
    static let standHitHeight = 0.9
    static let duckHeight = 0.55
    static let duckHitHeight = 0.45
    /// Each tap on Duck keeps the player down exactly this long (holding doesn't extend it).
    static let duckDuration = 0.55
    /// How early before a hanging obstacle's contact a player is assumed to tap Duck.
    static let duckLeadPad = 0.04

    /// Fixed parabolic jump: quick and snappy.
    static let jumpDuration = 0.5
    static let jumpPeak = 1.4
    /// Pressing Duck in mid-air drops the player at this speed (units/s).
    static let fastFallSpeed = 16.0

    /// Low obstacles sit on the ground and must be jumped.
    static let lowHeight = 0.55
    static let lowHitHeight = 0.45
    /// High obstacles hang from the ceiling down to `highBottom` and must be ducked.
    static let highBottom = 0.75
    static let highHitBottom = 0.82
    /// Horizontal forgiveness on each side of every obstacle.
    static let hitInset = 0.1

    /// Seconds before the first obstacle reaches the player.
    static let leadIn = 1.5
    /// Seconds after the last obstacle clears before the level counts as won.
    static let finishMargin = 0.4
}

enum JumperObstacleKind: Equatable {
    case low
    case high
}

struct JumperObstacle: Equatable {
    let kind: JumperObstacleKind
    /// World x of the left edge. Screen x = `x - scroll`.
    let x: Double
    let width: Double
    /// True when this obstacle is the second half of a close pair.
    let isPairFollower: Bool
}

struct JumperPuzzle {
    let speed: Double
    let obstacles: [JumperObstacle]
    /// Elapsed seconds at which the player has cleared everything.
    let finishTime: Double

    /// Time interval during which the obstacle's hitbox overlaps the player's hitbox horizontally.
    func contactInterval(of obstacle: JumperObstacle) -> ClosedRange<Double> {
        let t = JumperTuning.self
        let start = (obstacle.x + t.hitInset - (t.playerX + t.playerHitHalfWidth)) / speed
        let end = (obstacle.x + obstacle.width - t.hitInset - (t.playerX - t.playerHitHalfWidth)) / speed
        return start...end
    }

    /// World x of the finish line.
    var finishX: Double { JumperTuning.playerX + speed * finishTime }
}

enum JumperGenerator {
    struct Params: Equatable {
        var speed: Double
        var obstacleCount: Int
        /// Probability that an obstacle forms a close pair with the previous one.
        var pairChance: Double
        /// Free time (s) between finishing one action and needing the next.
        var slack: Double
        /// Tighter slack used inside a close pair.
        var pairSlack: Double
        /// Additional random spacing (s) between ordinary obstacles.
        var extraGap: ClosedRange<Double>
    }

    /// Per-tier tuning. Edit these to tune the game.
    ///
    /// ┌──────┬───────┬───────────┬────────┬───────┬────────────┬────────────┐
    /// │ Tier │ Speed │ Obstacles │ Pair % │ Slack │ Pair slack │ Extra gap  │
    /// ├──────┼───────┼───────────┼────────┼───────┼────────────┼────────────┤
    /// │  1   │  5.2  │     9     │  0     │ 0.26  │   0.16     │ 0.13–0.45  │
    /// │  2   │  5.7  │    10     │  0.15  │ 0.23  │   0.15     │ 0.09–0.41  │
    /// │  3   │  6.1  │    11     │  0.30  │ 0.21  │   0.135    │ 0.05–0.36  │
    /// │  4   │  6.5  │    12     │  0.40  │ 0.18  │   0.12     │ 0.00–0.30  │
    /// └──────┴───────┴───────────┴────────┴───────┴────────────┴────────────┘
    /// Extra gap is the old continuous lerp (0.2...0.55 → 0...0.3) evaluated at each tier's difficulty.
    static func params(for tier: Tier) -> Params {
        tier.pick(
            Params(speed: 5.2, obstacleCount: 9, pairChance: 0, slack: 0.26, pairSlack: 0.16, extraGap: 0.13...0.45),
            Params(speed: 5.7, obstacleCount: 10, pairChance: 0.15, slack: 0.23, pairSlack: 0.15, extraGap: 0.09...0.41),
            Params(speed: 6.1, obstacleCount: 11, pairChance: 0.30, slack: 0.21, pairSlack: 0.135, extraGap: 0.05...0.36),
            Params(speed: 6.5, obstacleCount: 12, pairChance: 0.40, slack: 0.18, pairSlack: 0.12, extraGap: 0...0.30)
        )
    }

    static func params(difficulty: Double) -> Params {
        params(for: Tier(difficulty: difficulty))
    }

    /// Half the duration of horizontal contact for an obstacle of the given width.
    static func halfContact(width: Double, speed: Double) -> Double {
        let t = JumperTuning.self
        return (width - 2 * t.hitInset + 2 * t.playerHitHalfWidth) / (2 * speed)
    }

    /// Time the player needs before an obstacle's contact centre (to start a jump or be ducking).
    static func leadTime(kind: JumperObstacleKind, halfContact: Double) -> Double {
        kind == .low ? JumperTuning.jumpDuration / 2 : halfContact
    }

    static func generate(difficulty: Double, rng: inout SeededRNG) -> JumperPuzzle {
        let p = params(difficulty: difficulty)
        var obstacles: [JumperObstacle] = []
        var previous: (kind: JumperObstacleKind, center: Double, half: Double, wasPair: Bool)?

        for _ in 0..<p.obstacleCount {
            var kind: JumperObstacleKind = rng.chance(0.55) ? .low : .high
            var isPair = false
            var center = JumperTuning.leadIn

            if let prev = previous {
                isPair = !prev.wasPair && rng.chance(p.pairChance)
                if isPair { kind = prev.kind == .low ? .high : .low }
            }

            let width = kind == .low
                ? Double.lerp(0.5, 0.7, rng.unit())
                : Double.lerp(0.8, 1.5, rng.unit())
            let half = halfContact(width: width, speed: p.speed)

            if let prev = previous {
                // The previous action must be finished (landed / passed under), then slack, then
                // the next action must have started.
                var exitPrev = leadTime(kind: prev.kind, halfContact: prev.half)
                if prev.kind == .high, kind == .high {
                    // The previous duck has to run out before the next one can start.
                    exitPrev = max(exitPrev, JumperTuning.duckDuration - prev.half - JumperTuning.duckLeadPad)
                }
                let enterNext = leadTime(kind: kind, halfContact: half)
                let extra = isPair ? 0 : Double.lerp(p.extraGap.lowerBound, p.extraGap.upperBound, rng.unit())
                center = prev.center + exitPrev + (isPair ? p.pairSlack : p.slack) + enterNext + extra
            }

            let x = JumperTuning.playerX + p.speed * center - width / 2
            obstacles.append(JumperObstacle(kind: kind, x: x, width: width, isPairFollower: isPair))
            previous = (kind, center, half, isPair)
        }

        let last = previous!
        let finish = last.center + max(last.half, JumperTuning.jumpDuration / 2) + JumperTuning.finishMargin
        return JumperPuzzle(speed: p.speed, obstacles: obstacles, finishTime: finish)
    }
}
