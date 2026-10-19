import Foundation

/// World units: the player is 1 unit tall standing, the ground is y = 0, and the
/// visible strip is `viewWidth` units wide. The world scrolls left at the puzzle's speed
/// (which can build up during a round).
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

    /// Fixed jump: from where you stand it rises `jumpPeak` and comes back to the same height
    /// after `jumpDuration`. Gravity carries it further down when it lands lower.
    static let jumpDuration = 0.5
    static let jumpPeak = 1.4
    static let gravity = 8 * jumpPeak / (jumpDuration * jumpDuration)
    static let jumpSpeed = 4 * jumpPeak / jumpDuration
    /// Pressing Duck in mid-air drops the player at this speed (units/s).
    static let fastFallSpeed = 16.0

    /// Walls stand on the ground and must be jumped. Their hitbox is this much lower than drawn.
    static let wallHeight = 0.55
    static let wallForgiveness = 0.1
    /// A tall wall can't be cleared from the ground; it stands behind a platform you jump onto first.
    static let tallWallHeight = 1.7
    /// Platforms are blocks you land on (and can stand on).
    static let platformHeight = 0.8
    /// High obstacles hang from the top down to `highBottom` and must be ducked.
    static let highBottom = 0.75
    /// A ceiling hangs just above head height: run under it, but don't jump.
    static let ceilingBottom = 1.25
    /// Hanging hitboxes start this much below their drawn edge.
    static let hangingForgiveness = 0.07
    /// Horizontal forgiveness on each side of every obstacle.
    static let hitInset = 0.1
    /// Landing on (or reaching) a floor up to this far below its top counts as standing on it.
    static let snapTolerance = 0.1
    /// Ground reaches this far into each side of a pit.
    static let pitInset = 0.1
    /// Falling this far into a pit loses.
    static let fallDepth = 0.3

    /// Seconds before the first action is needed.
    static let leadIn = 0.85
    /// Seconds after the last obstacle clears before the level counts as won.
    static let finishMargin = 0.2
}

enum JumperObstacleKind: Equatable {
    /// On the ground, jump over it (a tall one only from a platform).
    case wall
    /// Hangs low from the top, duck under it.
    case high
    /// Hangs just above head height, don't jump under it.
    case ceiling
    /// A block to land on.
    case platform
    /// A gap in the ground to jump across.
    case pit
}

struct JumperObstacle: Equatable {
    let kind: JumperObstacleKind
    /// World x of the left edge. Screen x = `x - scroll`.
    let x: Double
    let width: Double
    /// Wall and platform: top. High and ceiling: bottom edge. Pit: unused.
    let height: Double
    /// True when this obstacle is the second half of a close pair.
    let isPairFollower: Bool

    init(kind: JumperObstacleKind, x: Double, width: Double, height: Double? = nil, isPairFollower: Bool = false) {
        self.kind = kind
        self.x = x
        self.width = width
        self.height = height ?? Self.defaultHeight(kind)
        self.isPairFollower = isPairFollower
    }

    static func defaultHeight(_ kind: JumperObstacleKind) -> Double {
        let t = JumperTuning.self
        switch kind {
        case .wall: return t.wallHeight
        case .high: return t.highBottom
        case .ceiling: return t.ceilingBottom
        case .platform: return t.platformHeight
        case .pit: return 0
        }
    }
}

/// How far the world has scrolled: a starting speed plus a steady speed-up.
struct JumperMotion: Equatable {
    let speed: Double
    var acceleration: Double = 0

    func scroll(at t: Double) -> Double { speed * t + acceleration * t * t / 2 }
    func speed(at t: Double) -> Double { speed + acceleration * t }

    /// When the world has scrolled `distance` (inverse of `scroll`).
    func time(atScroll distance: Double) -> Double {
        guard acceleration > 0 else { return distance / speed }
        return (-speed + (speed * speed + 2 * acceleration * distance).squareRoot()) / acceleration
    }
}

/// One planned input: the generator's perfect run.
enum JumperInput: Equatable {
    case jump(at: Double)
    case duck(at: Double)

    var time: Double {
        switch self {
        case .jump(let t), .duck(let t): t
        }
    }

    func shifted(by offset: Double) -> JumperInput {
        switch self {
        case .jump(let t): .jump(at: t + offset)
        case .duck(let t): .duck(at: t + offset)
        }
    }
}

struct JumperPuzzle: Equatable {
    let motion: JumperMotion
    /// Sorted by x.
    let obstacles: [JumperObstacle]
    /// Elapsed seconds at which the player has cleared everything.
    let finishTime: Double
    /// Inputs that win, with room to spare (see `JumperGenerator.timingTolerance`).
    let plan: [JumperInput]

    init(motion: JumperMotion, obstacles: [JumperObstacle], finishTime: Double, plan: [JumperInput] = []) {
        self.motion = motion
        self.obstacles = obstacles.sorted { $0.x < $1.x }
        self.finishTime = finishTime
        self.plan = plan
    }

    var speed: Double { motion.speed }
    func scroll(at t: Double) -> Double { motion.scroll(at: t) }

    /// Time interval during which the obstacle's hitbox overlaps the player's hitbox horizontally.
    func contactInterval(of obstacle: JumperObstacle) -> ClosedRange<Double> {
        let t = JumperTuning.self
        let start = motion.time(atScroll: max(0, obstacle.x + t.hitInset - (t.playerX + t.playerHitHalfWidth)))
        let end = motion.time(atScroll: max(0, obstacle.x + obstacle.width - t.hitInset - (t.playerX - t.playerHitHalfWidth)))
        return start...end
    }

    /// World x of the finish line.
    var finishX: Double { JumperTuning.playerX + scroll(at: finishTime) }
}

enum JumperGenerator {
    struct Params: Equatable {
        var speed: Double
        /// Speed gained per second (units/s²).
        var acceleration: Double
        /// Free time (s) between finishing one action and needing the next.
        var slack: Double
        /// Probability that a wall or high block forms a close pair with the previous one.
        var pairChance: Double
        /// Tighter slack used inside a close pair.
        var pairSlack: Double
        /// Additional random spacing (s) between ordinary obstacles.
        var extraGap: ClosedRange<Double>
        /// Wall heights (a taller wall leaves a shorter jump window).
        var wallHeight: ClosedRange<Double>
        /// Chances of the special obstacles; the rest are walls and high blocks.
        var pitChance: Double
        var stepChance: Double
        var ceilingChance: Double
    }

    // MARK: - Tuning table (one row per difficulty tier)

    /// Per-tier tuning. Edit these to tune the game.
    ///
    /// ┌──────┬───────┬───────┬───────┬────────┬────────────┬───────────┬───────────┬─────┬──────┬─────────┐
    /// │ Tier │ Speed │ Accel │ Slack │ Pair % │ Pair slack │ Extra gap │ Wall      │ Pit │ Step │ Ceiling │
    /// ├──────┼───────┼───────┼───────┼────────┼────────────┼───────────┼───────────┼─────┼──────┼─────────┤
    /// │  1   │  6.1  │  0    │ 0.21  │  0.30  │   0.135    │ 0.04–0.26 │ 0.55      │  0  │  0   │   0     │
    /// │  2   │  6.3  │  0    │ 0.20  │  0.30  │   0.13     │ 0.03–0.24 │ 0.55–0.65 │ .15 │ .15  │   0     │
    /// │  3   │  6.5  │  0    │ 0.19  │  0.35  │   0.125    │ 0.02–0.22 │ 0.55–0.7  │ .15 │ .2   │  .1     │
    /// │  4   │  6.7  │  0.15 │ 0.18  │  0.40  │   0.12     │ 0.01–0.2  │ 0.55–0.75 │ .15 │ .2   │  .15    │
    /// │  5   │  6.9  │  0.25 │ 0.17  │  0.45  │   0.115    │ 0.00–0.17 │ 0.55–0.8  │ .15 │ .25  │  .15    │
    /// │  6   │  7.1  │  0.4  │ 0.16  │  0.50  │   0.11     │ 0.00–0.14 │ 0.55–0.85 │ .15 │ .25  │  .2     │
    /// └──────┴───────┴───────┴───────┴────────┴────────────┴───────────┴───────────┴─────┴──────┴─────────┘
    /// Tier 1 is the old tier 3. From tier 2 every level has at least one step (a platform to land on
    /// with a wall behind it too tall to clear from the ground). Every level ends by `maxDuration`.
    static func params(for tier: Tier) -> Params {
        tier.pick(
            Params(speed: 6.1, acceleration: 0, slack: 0.21, pairChance: 0.30, pairSlack: 0.135,
                   extraGap: 0.04...0.26, wallHeight: 0.55...0.55, pitChance: 0, stepChance: 0, ceilingChance: 0),
            Params(speed: 6.3, acceleration: 0, slack: 0.20, pairChance: 0.30, pairSlack: 0.13,
                   extraGap: 0.03...0.24, wallHeight: 0.55...0.65, pitChance: 0.15, stepChance: 0.15, ceilingChance: 0),
            Params(speed: 6.5, acceleration: 0, slack: 0.19, pairChance: 0.35, pairSlack: 0.125,
                   extraGap: 0.02...0.22, wallHeight: 0.55...0.7, pitChance: 0.15, stepChance: 0.2, ceilingChance: 0.1),
            Params(speed: 6.7, acceleration: 0.15, slack: 0.18, pairChance: 0.40, pairSlack: 0.12,
                   extraGap: 0.01...0.2, wallHeight: 0.55...0.75, pitChance: 0.15, stepChance: 0.2, ceilingChance: 0.15),
            Params(speed: 6.9, acceleration: 0.25, slack: 0.17, pairChance: 0.45, pairSlack: 0.115,
                   extraGap: 0...0.17, wallHeight: 0.55...0.8, pitChance: 0.15, stepChance: 0.25, ceilingChance: 0.15),
            Params(speed: 7.1, acceleration: 0.4, slack: 0.16, pairChance: 0.50, pairSlack: 0.11,
                   extraGap: 0...0.14, wallHeight: 0.55...0.85, pitChance: 0.15, stepChance: 0.25, ceilingChance: 0.2)
        )
    }

    static func params(difficulty: Double) -> Params {
        params(for: Tier(difficulty: difficulty))
    }

    /// Every level is over by this many seconds (the reward minus 3).
    static let maxDuration = 6.0
    /// Every planned input can be this many seconds early or late and still win.
    static let timingTolerance = 0.06
    static let maxAttempts = 30

    /// Time from take-off until a jump comes back down through `rise` above where it started.
    static func descendTime(through rise: Double) -> Double {
        let t = JumperTuning.self
        let v = t.jumpSpeed, g = t.gravity
        return (v + (v * v - 2 * g * rise).squareRoot()) / g
    }

    static func generate(difficulty: Double, rng: inout SeededRNG) -> JumperPuzzle {
        let p = params(difficulty: difficulty)
        let needsStep = Tier(difficulty: difficulty) >= .two
        for _ in 0..<maxAttempts {
            let puzzle = layout(p, needsStep: needsStep, rng: &rng)
            if isRobust(puzzle) { return puzzle }
        }
        // Practically unreachable: retry with roomier spacing and only the step as a special obstacle.
        var simpler = p
        simpler.pairChance = 0
        simpler.pitChance = 0
        simpler.ceilingChance = 0
        simpler.slack = max(p.slack, 0.21)
        for _ in 0..<maxAttempts {
            let puzzle = layout(simpler, needsStep: needsStep, rng: &rng)
            if isRobust(puzzle) { return puzzle }
        }
        return fallback(p)
    }

    /// Whether the plan wins on time, and when every input is early, late, or alternately early and late.
    static func isRobust(_ puzzle: JumperPuzzle) -> Bool {
        let d = timingTolerance
        let patterns: [(Int) -> Double] = [{ _ in 0 }, { _ in -d }, { _ in d },
                                           { $0.isMultiple(of: 2) ? -d : d }, { $0.isMultiple(of: 2) ? d : -d }]
        return patterns.allSatisfy { offset in
            let inputs = puzzle.plan.enumerated().map { $0.element.shifted(by: offset($0.offset)) }
            return run(puzzle, inputs: inputs).outcome == .won
        }
    }

    /// Plays a list of inputs (sorted by time) through the model.
    static func run(_ puzzle: JumperPuzzle, inputs: [JumperInput], dt: Double = 1.0 / 120) -> JumperModel {
        var model = JumperModel(puzzle: puzzle)
        var next = 0
        while model.outcome == .playing && model.time < 60 {
            while next < inputs.count, model.time >= inputs[next].time {
                switch inputs[next] {
                case .jump: model.jump()
                case .duck: model.duck()
                }
                next += 1
            }
            model.step(dt: dt)
        }
        return model
    }

    private enum Feature {
        case wall, high, pit, step, ceiling
    }

    /// Lays obstacles out in time: each one is placed from when its first action is due, and the next
    /// one starts once the player is free again (landed, or past and done ducking) plus some slack.
    private static func layout(_ p: Params, needsStep: Bool, rng: inout SeededRNG) -> JumperPuzzle {
        let t = JumperTuning.self
        let motion = JumperMotion(speed: p.speed, acceleration: p.acceleration)
        let half = t.jumpDuration / 2
        /// World x of an obstacle whose centre passes the player's centre at time `time`.
        func centred(at time: Double, width: Double) -> Double { t.playerX + motion.scroll(at: time) - width / 2 }
        /// World x of an obstacle whose (inset) front reaches the player's front at time `time`.
        func arriving(at time: Double) -> Double { t.playerX + t.playerHitHalfWidth - t.hitInset + motion.scroll(at: time) }

        var obstacles: [JumperObstacle] = []
        var plan: [JumperInput] = []
        /// When the player can next jump, and next duck.
        var freeJump = t.leadIn
        var freeDuck = t.leadIn
        var previous: (feature: Feature, wasPair: Bool)?
        let forcedStep = needsStep ? 1 + Int(rng.unit() * 3) : -1

        for index in 0..<40 {
            var feature: Feature
            var isPair = false
            if index == forcedStep {
                feature = .step
            } else if let prev = previous, !prev.wasPair, prev.feature == .wall || prev.feature == .high,
                      rng.chance(p.pairChance) {
                isPair = true
                feature = prev.feature == .wall ? .high : .wall
            } else {
                let roll = rng.unit()
                if roll < p.pitChance {
                    feature = .pit
                } else if roll < p.pitChance + p.stepChance {
                    feature = .step
                } else if roll < p.pitChance + p.stepChance + p.ceilingChance {
                    feature = .ceiling
                } else {
                    feature = rng.chance(0.55) ? .wall : .high
                }
            }
            let gap = index == 0 ? 0 : (isPair ? p.pairSlack
                                                : p.slack + Double.lerp(p.extraGap.lowerBound, p.extraGap.upperBound, rng.unit()))
            var start = index == 0 ? t.leadIn : freeJump + gap

            var added: [JumperObstacle] = []
            var inputs: [JumperInput] = []
            var nextJump = 0.0, nextDuck = 0.0
            switch feature {
            case .wall:
                let width = Double.lerp(0.5, 0.7, rng.unit())
                let height = Double.lerp(p.wallHeight.lowerBound, p.wallHeight.upperBound, rng.unit())
                added = [JumperObstacle(kind: .wall, x: centred(at: start + half, width: width), width: width,
                                        height: height, isPairFollower: isPair)]
                inputs = [.jump(at: start)]
                nextJump = start + t.jumpDuration
                nextDuck = nextJump
            case .high:
                // A duck can't start until the previous one has run out.
                if index > 0 { start = max(start, freeDuck + 2 * timingTolerance + 0.03) }
                let width = Double.lerp(0.8, 1.5, rng.unit())
                let contact = (width - 2 * t.hitInset + 2 * t.playerHitHalfWidth) / motion.speed(at: start)
                // Tap in the middle of the window that keeps the player down for the whole contact.
                let contactStart = start + (t.duckDuration - contact) / 2
                added = [JumperObstacle(kind: .high, x: arriving(at: contactStart), width: width, isPairFollower: isPair)]
                inputs = [.duck(at: start)]
                nextJump = contactStart + contact
                nextDuck = start + t.duckDuration
            case .pit:
                let width = motion.speed(at: start) * Double.lerp(0.26, 0.36, rng.unit())
                added = [JumperObstacle(kind: .pit, x: centred(at: start + half, width: width), width: width)]
                inputs = [.jump(at: start)]
                nextJump = start + t.jumpDuration
                nextDuck = nextJump
            case .step:
                // Jump onto the platform, stand a moment, then jump the tall wall at its far end.
                let front = arriving(at: start + 0.24)
                let landed = start + descendTime(through: t.platformHeight)
                let secondJump = landed + p.slack + Double.lerp(0, 0.12, rng.unit())
                let wallWidth = Double.lerp(0.45, 0.6, rng.unit())
                let wallX = centred(at: secondJump + half, width: wallWidth)
                added = [JumperObstacle(kind: .platform, x: front, width: wallX - front),
                         JumperObstacle(kind: .wall, x: wallX, width: wallWidth, height: t.tallWallHeight)]
                inputs = [.jump(at: start), .jump(at: secondJump)]
                nextJump = secondJump + descendTime(through: -t.platformHeight)
                nextDuck = nextJump
            case .ceiling:
                // Run under the ceiling, then jump the wall right after it.
                let width = motion.speed(at: start) * Double.lerp(0.3, 0.45, rng.unit())
                let ceiling = JumperObstacle(kind: .ceiling, x: arriving(at: start), width: width)
                let clear = start + (width - 2 * t.hitInset + 2 * t.playerHitHalfWidth) / motion.speed(at: start)
                let jump = clear + 0.1 + Double.lerp(0, 0.06, rng.unit())
                let wallWidth = Double.lerp(0.5, 0.65, rng.unit())
                let height = Double.lerp(p.wallHeight.lowerBound, p.wallHeight.upperBound, rng.unit())
                added = [ceiling, JumperObstacle(kind: .wall, x: centred(at: jump + half, width: wallWidth),
                                                 width: wallWidth, height: height)]
                inputs = [.jump(at: jump)]
                nextJump = jump + t.jumpDuration
                nextDuck = nextJump
            }
            // Stop once the next obstacle wouldn't be cleared in time.
            if nextJump + t.finishMargin > maxDuration { break }
            obstacles += added
            plan += inputs
            freeJump = nextJump
            freeDuck = nextDuck
            previous = (feature, isPair)
        }
        let finish = freeJump + t.finishMargin
        return JumperPuzzle(motion: motion, obstacles: obstacles, finishTime: finish, plan: plan)
    }

    /// Plain, evenly spaced walls. Practically unreachable.
    private static func fallback(_ p: Params) -> JumperPuzzle {
        let t = JumperTuning.self
        let motion = JumperMotion(speed: p.speed)
        var obstacles: [JumperObstacle] = []
        var plan: [JumperInput] = []
        var jump = t.leadIn
        while jump + t.jumpDuration + t.finishMargin <= maxDuration {
            obstacles.append(JumperObstacle(kind: .wall, x: t.playerX + motion.scroll(at: jump + t.jumpDuration / 2) - 0.3,
                                            width: 0.6))
            plan.append(.jump(at: jump))
            jump += t.jumpDuration + 0.4
        }
        return JumperPuzzle(motion: motion, obstacles: obstacles, finishTime: jump - 0.4 + t.finishMargin, plan: plan)
    }
}
