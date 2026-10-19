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

    init(kind: JumperObstacleKind, x: Double, width: Double, height: Double? = nil) {
        self.kind = kind
        self.x = x
        self.width = width
        self.height = height ?? Self.defaultHeight(kind)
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

    var isDuck: Bool {
        if case .duck = self { return true }
        return false
    }

    func shifted(by offset: Double) -> JumperInput {
        switch self {
        case .jump(let t): .jump(at: t + offset)
        case .duck(let t): .duck(at: t + offset)
        }
    }
}

/// Jump/duck combos: a wall and an overhead bar (a `.high` block) so close together that the second
/// action has to follow the first straight away.
struct JumperCombo: Equatable {
    enum Beat: Equatable {
        case jump, duck
    }

    enum Pattern: Equatable, CaseIterable {
        /// Jump a wall, then duck under a bar as you land.
        case jumpDuck
        /// Duck under a bar, then jump a wall straight out of the duck.
        case duckJump
        case jumpDuckJump
        case duckJumpDuck

        var beats: [Beat] {
            switch self {
            case .jumpDuck: [.jump, .duck]
            case .duckJump: [.duck, .jump]
            case .jumpDuckJump: [.jump, .duck, .jump]
            case .duckJumpDuck: [.duck, .jump, .duck]
            }
        }
    }

    let pattern: Pattern
    /// One per beat: indices into `JumperPuzzle.obstacles` (a wall for a jump, a `.high` bar for a duck)…
    let obstacles: [Int]
    /// …and into `JumperPuzzle.plan`.
    let inputs: [Int]
    /// One per change of action: seconds from landing until the bar arrives (jump → duck), or from
    /// leaving the bar until the planned jump (duck → jump).
    let gaps: [Double]
}

struct JumperPuzzle: Equatable {
    let motion: JumperMotion
    /// Sorted by x.
    let obstacles: [JumperObstacle]
    /// Elapsed seconds at which the player has cleared everything.
    let finishTime: Double
    /// Inputs that win, with room to spare (see `JumperGenerator.timingTolerance`).
    let plan: [JumperInput]
    /// The jump/duck combos in the level, in order.
    let combos: [JumperCombo]

    init(motion: JumperMotion, obstacles: [JumperObstacle], finishTime: Double, plan: [JumperInput] = [],
         combos: [JumperCombo] = []) {
        self.motion = motion
        self.obstacles = obstacles.sorted { $0.x < $1.x }
        self.finishTime = finishTime
        self.plan = plan
        self.combos = combos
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
        /// Additional random spacing (s) between ordinary obstacles.
        var extraGap: ClosedRange<Double>
        /// Wall heights (a taller wall leaves a shorter jump window).
        var wallHeight: ClosedRange<Double>
        /// Chances of the special obstacles; the rest are walls and high blocks.
        var pitChance: Double
        var stepChance: Double
        var ceilingChance: Double
        /// Chance that the next obstacle is a jump/duck combo (every level has at least one).
        var comboChance: Double
        /// Chance that a combo has three beats (jump–duck–jump or duck–jump–duck) instead of two.
        var tripleChance: Double
        /// Jump → duck: seconds from landing until the bar arrives (duck by then).
        var landToBar: ClosedRange<Double>
        /// Duck → jump: seconds from leaving the bar until the planned jump.
        var barToJump: ClosedRange<Double>
    }

    // MARK: - Tuning table (one row per difficulty tier)

    /// Per-tier tuning. Edit these to tune the game.
    ///
    /// ┌──────┬───────┬───────┬───────┬───────────┬───────────┬─────┬──────┬─────────┐
    /// │ Tier │ Speed │ Accel │ Slack │ Extra gap │ Wall      │ Pit │ Step │ Ceiling │
    /// ├──────┼───────┼───────┼───────┼───────────┼───────────┼─────┼──────┼─────────┤
    /// │  1   │  6.1  │  0    │ 0.21  │ 0.04–0.26 │ 0.55      │  0  │  0   │   0     │
    /// │  2   │  6.3  │  0    │ 0.20  │ 0.03–0.24 │ 0.55–0.65 │ .15 │ .15  │   0     │
    /// │  3   │  6.5  │  0    │ 0.19  │ 0.02–0.22 │ 0.55–0.7  │ .15 │ .2   │  .1     │
    /// │  4   │  6.7  │  0.15 │ 0.18  │ 0.01–0.2  │ 0.55–0.75 │ .15 │ .2   │  .15    │
    /// │  5   │  6.9  │  0.25 │ 0.17  │ 0.00–0.17 │ 0.55–0.8  │ .15 │ .25  │  .15    │
    /// │  6   │  7.1  │  0.4  │ 0.16  │ 0.00–0.14 │ 0.55–0.85 │ .15 │ .25  │  .2     │
    /// └──────┴───────┴───────┴───────┴───────────┴───────────┴─────┴──────┴─────────┘
    ///
    /// Jump/duck combos (a wall then an overhead bar, or a bar then a wall):
    /// ┌──────┬─────────┬──────────┬─────────────┬─────────────┐
    /// │ Tier │ Combo % │ Triple % │ Land → bar  │ Bar → jump  │
    /// ├──────┼─────────┼──────────┼─────────────┼─────────────┤
    /// │  1   │  0.10   │   0      │ 0.32–0.40   │ 0.18–0.24   │
    /// │  2   │  0.30   │   0      │ 0.28–0.35   │ 0.16–0.21   │
    /// │  3   │  0.35   │   0      │ 0.24–0.30   │ 0.14–0.18   │
    /// │  4   │  0.40   │   0.25   │ 0.20–0.26   │ 0.12–0.16   │
    /// │  5   │  0.45   │   0.35   │ 0.17–0.22   │ 0.11–0.14   │
    /// │  6   │  0.50   │   0.45   │ 0.14–0.19   │ 0.10–0.13   │
    /// └──────┴─────────┴──────────┴─────────────┴─────────────┘
    /// "Land → bar" is how long after landing from the wall you have to be ducking; "Bar → jump" is when
    /// the jump is planned after leaving the bar (the wall forgives about 0.1–0.15 s more).
    /// Tier 1 is the old tier 3. From tier 2 every level has at least one step (a platform to land on
    /// with a wall behind it too tall to clear from the ground). Every level has at least one combo and
    /// ends by `maxDuration`.
    static func params(for tier: Tier) -> Params {
        tier.pick(
            Params(speed: 6.1, acceleration: 0, slack: 0.21, extraGap: 0.04...0.26, wallHeight: 0.55...0.55,
                   pitChance: 0, stepChance: 0, ceilingChance: 0,
                   comboChance: 0.10, tripleChance: 0, landToBar: 0.32...0.40, barToJump: 0.18...0.24),
            Params(speed: 6.3, acceleration: 0, slack: 0.20, extraGap: 0.03...0.24, wallHeight: 0.55...0.65,
                   pitChance: 0.15, stepChance: 0.15, ceilingChance: 0,
                   comboChance: 0.30, tripleChance: 0, landToBar: 0.28...0.35, barToJump: 0.16...0.21),
            Params(speed: 6.5, acceleration: 0, slack: 0.19, extraGap: 0.02...0.22, wallHeight: 0.55...0.7,
                   pitChance: 0.15, stepChance: 0.2, ceilingChance: 0.1,
                   comboChance: 0.35, tripleChance: 0, landToBar: 0.24...0.30, barToJump: 0.14...0.18),
            Params(speed: 6.7, acceleration: 0.15, slack: 0.18, extraGap: 0.01...0.2, wallHeight: 0.55...0.75,
                   pitChance: 0.15, stepChance: 0.2, ceilingChance: 0.15,
                   comboChance: 0.40, tripleChance: 0.25, landToBar: 0.20...0.26, barToJump: 0.12...0.16),
            Params(speed: 6.9, acceleration: 0.25, slack: 0.17, extraGap: 0...0.17, wallHeight: 0.55...0.8,
                   pitChance: 0.15, stepChance: 0.25, ceilingChance: 0.15,
                   comboChance: 0.45, tripleChance: 0.35, landToBar: 0.17...0.22, barToJump: 0.11...0.14),
            Params(speed: 7.1, acceleration: 0.4, slack: 0.16, extraGap: 0...0.14, wallHeight: 0.55...0.85,
                   pitChance: 0.15, stepChance: 0.25, ceilingChance: 0.2,
                   comboChance: 0.50, tripleChance: 0.45, landToBar: 0.14...0.19, barToJump: 0.10...0.13)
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
    /// Upper bound on simulation steps in `advance` (a minute of play).
    static let maxSteps = 7200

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
            if isComplete(puzzle, needsStep: needsStep), isRobust(puzzle) { return puzzle }
        }
        // Practically unreachable: retry with roomier spacing, tier 1 combos and only the step as a
        // special obstacle.
        var simpler = p
        let roomy = params(for: .one)
        simpler.pitChance = 0
        simpler.ceilingChance = 0
        simpler.comboChance = 0
        simpler.tripleChance = 0
        simpler.landToBar = roomy.landToBar
        simpler.barToJump = roomy.barToJump
        simpler.slack = max(p.slack, 0.21)
        for _ in 0..<maxAttempts {
            let puzzle = layout(simpler, needsStep: needsStep, rng: &rng)
            if isComplete(puzzle, needsStep: needsStep), isRobust(puzzle) { return puzzle }
        }
        return fallback(p)
    }

    /// Every level has a combo, and from tier 2 a step.
    private static func isComplete(_ puzzle: JumperPuzzle, needsStep: Bool) -> Bool {
        !puzzle.combos.isEmpty && (!needsStep || puzzle.obstacles.contains { $0.kind == .platform })
    }

    /// Whether the plan wins on time, when every input is early, late, or alternately early and late,
    /// and when the inputs of each combo are early, on time or late in every combination.
    static func isRobust(_ puzzle: JumperPuzzle) -> Bool {
        let d = timingTolerance
        let patterns: [(Int) -> Double] = [{ _ in 0 }, { _ in -d }, { _ in d },
                                           { $0.isMultiple(of: 2) ? -d : d }, { $0.isMultiple(of: 2) ? d : -d }]
        let whole = patterns.allSatisfy { offset in
            let inputs = puzzle.plan.enumerated().map { $0.element.shifted(by: offset($0.offset)) }
            return run(puzzle, inputs: inputs).outcome == .won
        }
        return whole && puzzle.combos.allSatisfy { combosHold(puzzle, $0, tolerance: d) }
    }

    /// Every combination of early (−`tolerance`), on time and late for the combo's inputs (the rest of
    /// the plan on time) gets through the combo.
    static func combosHold(_ puzzle: JumperPuzzle, _ combo: JumperCombo, tolerance d: Double,
                           dt: Double = 1.0 / 120) -> Bool {
        guard let first = combo.inputs.first, let last = combo.inputs.last else { return true }
        // Play on time up to just before the combo, then try each combination from that snapshot.
        var start = JumperModel(puzzle: puzzle)
        let applied = advance(&start, inputs: puzzle.plan, until: puzzle.plan[first].time - d - 2 * dt, dt: dt)
        guard start.outcome == .playing else { return false }
        let end = puzzle.plan[last].time + d + 1.0
        let count = combo.inputs.count
        var combinations = 1
        for _ in 0..<count { combinations *= 3 }
        for code in 0..<combinations {
            var inputs = puzzle.plan
            var rest = code
            for index in combo.inputs {
                inputs[index] = inputs[index].shifted(by: Double(rest % 3 - 1) * d)
                rest /= 3
            }
            inputs.sort { $0.time < $1.time }
            var model = start
            advance(&model, inputs: inputs, from: applied, until: end, dt: dt)
            if model.outcome == .lost { return false }
        }
        return true
    }

    /// Plays a list of inputs (sorted by time) through the model.
    static func run(_ puzzle: JumperPuzzle, inputs: [JumperInput], dt: Double = 1.0 / 120) -> JumperModel {
        var model = JumperModel(puzzle: puzzle)
        advance(&model, inputs: inputs, dt: dt)
        return model
    }

    /// Steps the model, applying each input (sorted by time, from index `start`) once the model's time
    /// reaches it, until the round ends, `end` is reached or `maxSteps` have run.
    /// Returns the index of the first input not yet applied.
    @discardableResult
    static func advance(_ model: inout JumperModel, inputs: [JumperInput], from start: Int = 0,
                        until end: Double = .infinity, dt: Double) -> Int {
        var next = start
        for _ in 0..<maxSteps {
            guard model.outcome == .playing, model.time < end else { break }
            while next < inputs.count, model.time >= inputs[next].time {
                if inputs[next].isDuck { model.duck() } else { model.jump() }
                next += 1
            }
            model.step(dt: dt)
        }
        return next
    }

    private enum Feature: Equatable {
        case wall, high, pit, step, ceiling
        case combo(JumperCombo.Pattern)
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
        /// When the player's hitbox has passed an obstacle that `arrives` at `time` and is `width` wide.
        func leaving(_ time: Double, width: Double) -> Double {
            motion.time(atScroll: motion.scroll(at: time) + width - 2 * t.hitInset + 2 * t.playerHitHalfWidth)
        }
        func pick(_ range: ClosedRange<Double>) -> Double { Double.lerp(range.lowerBound, range.upperBound, rng.unit()) }

        var obstacles: [JumperObstacle] = []
        var plan: [JumperInput] = []
        var combos: [JumperCombo] = []
        /// When the player can next jump, and next duck.
        var freeJump = t.leadIn
        var freeDuck = t.leadIn
        let forcedStep = needsStep ? 1 + Int(rng.unit() * 3) : -1
        // One of the first few obstacles is always a combo.
        let comboSlots = (0...2).filter { $0 != forcedStep }
        let forcedCombo = comboSlots[min(comboSlots.count - 1, Int(rng.unit() * Double(comboSlots.count)))]

        for index in 0..<40 {
            var feature: Feature
            if index == forcedStep {
                feature = .step
            } else if index == forcedCombo || rng.chance(p.comboChance) {
                let triple = rng.chance(p.tripleChance)
                let jumpFirst = rng.chance(0.5)
                feature = .combo(triple ? (jumpFirst ? .jumpDuckJump : .duckJumpDuck)
                                        : (jumpFirst ? .jumpDuck : .duckJump))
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
            let gap = index == 0 ? 0 : p.slack + pick(p.extraGap)
            var start = index == 0 ? t.leadIn : freeJump + gap

            var added: [JumperObstacle] = []
            var inputs: [JumperInput] = []
            var combo: JumperCombo?
            var nextJump = 0.0, nextDuck = 0.0
            switch feature {
            case .wall:
                let width = Double.lerp(0.5, 0.7, rng.unit())
                let height = pick(p.wallHeight)
                added = [JumperObstacle(kind: .wall, x: centred(at: start + half, width: width), width: width,
                                        height: height)]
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
                added = [JumperObstacle(kind: .high, x: arriving(at: contactStart), width: width)]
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
                let height = pick(p.wallHeight)
                added = [ceiling, JumperObstacle(kind: .wall, x: centred(at: jump + half, width: wallWidth),
                                                 width: wallWidth, height: height)]
                inputs = [.jump(at: jump)]
                nextJump = jump + t.jumpDuration
                nextDuck = nextJump
            case .combo(let pattern):
                let beats = pattern.beats
                if beats[0] == .duck, index > 0 { start = max(start, freeDuck + 2 * timingTolerance + 0.03) }
                var landing = 0.0, wallEnd = 0.0, barEnd = 0.0
                var gaps: [Double] = []
                var obstacleIndices: [Int] = [], inputIndices: [Int] = []
                for (beat, action) in beats.enumerated() {
                    obstacleIndices.append(obstacles.count + added.count)
                    inputIndices.append(plan.count + inputs.count)
                    switch action {
                    case .jump:
                        // First beat: jump at `start`. After a bar: jump `barToJump` after leaving it.
                        var jump = start
                        if beat > 0 {
                            let g = pick(p.barToJump)
                            gaps.append(g)
                            jump = barEnd + g
                        }
                        let width = Double.lerp(0.5, 0.65, rng.unit())
                        let wall = JumperObstacle(kind: .wall, x: centred(at: jump + half, width: width), width: width,
                                                  height: pick(p.wallHeight))
                        added.append(wall)
                        inputs.append(.jump(at: jump))
                        landing = jump + t.jumpDuration
                        wallEnd = motion.time(atScroll: wall.x + width - t.hitInset - (t.playerX - t.playerHitHalfWidth))
                        nextJump = landing
                        nextDuck = landing
                    case .duck:
                        let width = Double.lerp(0.8, 1.3, rng.unit())
                        let duck, contactStart: Double
                        if beat == 0 {
                            // As a lone high block: the contact sits in the middle of the duck.
                            duck = start
                            let contact = leaving(start, width: width) - start
                            contactStart = start + (t.duckDuration - contact) / 2
                        } else {
                            // After a wall: the bar arrives `landToBar` after landing. Tap in the middle of
                            // the window that is past the wall (a duck in the air drops you straight down)
                            // and keeps you down until the bar has passed.
                            let g = pick(p.landToBar)
                            gaps.append(g)
                            contactStart = landing + g
                            let earliest = max(leaving(contactStart, width: width) - t.duckDuration, wallEnd + 0.03)
                            duck = (earliest + contactStart) / 2
                        }
                        added.append(JumperObstacle(kind: .high, x: arriving(at: contactStart), width: width))
                        inputs.append(.duck(at: duck))
                        barEnd = leaving(contactStart, width: width)
                        nextJump = barEnd
                        nextDuck = duck + t.duckDuration
                    }
                }
                combo = JumperCombo(pattern: pattern, obstacles: obstacleIndices, inputs: inputIndices, gaps: gaps)
            }
            // Stop once the next obstacle wouldn't be cleared in time.
            if nextJump + t.finishMargin > maxDuration { break }
            obstacles += added
            plan += inputs
            if let combo { combos.append(combo) }
            freeJump = nextJump
            freeDuck = nextDuck
        }
        let finish = freeJump + t.finishMargin
        return JumperPuzzle(motion: motion, obstacles: obstacles, finishTime: finish, plan: plan, combos: combos)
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
