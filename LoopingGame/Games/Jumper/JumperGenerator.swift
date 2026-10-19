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

    /// Every jump starts as a hop: a tap (Jump let go within `holdThreshold`) rises `hopPeak`.
    /// Still holding at `holdThreshold`, the hop is boosted into a full jump that peaks at `jumpPeak`.
    /// Both shapes are fixed, so a tap of any length is the same hop and a hold the same full jump.
    static let gravity = 44.8
    static let hopPeak = 0.7
    static let jumpPeak = 1.4
    static let holdThreshold = 0.14
    /// Letting go while a full jump is still rising cuts its upward speed to this fraction.
    static let releaseCut = 0.4
    static let hopSpeed = (2 * gravity * hopPeak).squareRoot()
    /// Height and new upward speed where a held hop turns into a full jump.
    static let boostHeight = hopSpeed * holdThreshold - gravity * holdThreshold * holdThreshold / 2
    static let boostSpeed = (2 * gravity * (jumpPeak - boostHeight)).squareRoot()
    /// How long the planned full jumps hold Jump (well past the top of the jump).
    static let fullHold = 0.5
    /// Pressing Duck in mid-air drops the player at this speed (units/s).
    static let fastFallSpeed = 16.0

    /// Walls stand on the ground and must be jumped. Their hitbox is this much lower than drawn.
    /// A wall at least `wallHeight` tall is above a hop (it needs a full jump).
    static let wallHeight = 0.85
    /// Low walls are hopped (under a low ceiling, or with something close behind).
    static let lowWallHeights = 0.3...0.4
    static let wallForgiveness = 0.1
    /// A tall wall can't be cleared from the ground; it stands behind a platform you jump onto first.
    static let tallWallHeight = 1.7
    /// Platforms are blocks you land on (and can stand on).
    static let platformHeight = 0.8
    /// Platform tops in a chain over a pit.
    static let chainHeights = 0.3...1.0
    /// High obstacles hang from the top down to `highBottom` and must be ducked.
    static let highBottom = 0.75
    /// A ceiling hangs just above head height: run under it, but don't jump.
    static let ceilingBottom = 1.25
    /// A low ceiling over a low wall: a hop fits under it, a full jump hits it.
    static let hopCeilingBottom = 1.85
    /// A piston (a wall that rises and sinks) moves between these tops: too tall to jump when up.
    static let pistonLow = 0.45
    static let pistonHigh = 1.9
    /// A gate (a bar over a low wall) drops to this far above its wall, and lifts to `gateOpen`.
    static let gateClosedGap = 0.25
    static let gateOpen = 2.7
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

/// The two jumps: a tap hops, a hold jumps high.
enum JumperJump: Equatable, CaseIterable {
    case hop, full

    var peak: Double { self == .hop ? JumperTuning.hopPeak : JumperTuning.jumpPeak }

    /// Seconds from take-off until it lands back at take-off height.
    var airtime: Double { descent(through: 0) }

    /// Height above take-off `tau` seconds after pressing Jump.
    func height(at tau: Double) -> Double {
        let t = JumperTuning.self
        if self == .hop || tau <= t.holdThreshold {
            return t.hopSpeed * tau - t.gravity * tau * tau / 2
        }
        let dt = tau - t.holdThreshold
        return t.boostHeight + t.boostSpeed * dt - t.gravity * dt * dt / 2
    }

    /// When the jump first rises through `rise` above take-off (0 if it starts above it), or nil if
    /// it never gets that high.
    func ascent(through rise: Double) -> Double? {
        let t = JumperTuning.self
        if rise <= 0 { return 0 }
        if rise > peak { return nil }
        if self == .hop || rise <= t.boostHeight {
            return (t.hopSpeed - (t.hopSpeed * t.hopSpeed - 2 * t.gravity * rise).squareRoot()) / t.gravity
        }
        let v = t.boostSpeed
        return t.holdThreshold + (v - max(0, v * v - 2 * t.gravity * (rise - t.boostHeight)).squareRoot()) / t.gravity
    }

    /// When the jump comes back down through `rise` above take-off (negative: below it).
    func descent(through rise: Double) -> Double {
        let t = JumperTuning.self
        if self == .hop {
            let v = t.hopSpeed
            return (v + max(0, v * v - 2 * t.gravity * rise).squareRoot()) / t.gravity
        }
        let v = t.boostSpeed
        return t.holdThreshold + (v + max(0, v * v - 2 * t.gravity * (rise - t.boostHeight)).squareRoot()) / t.gravity
    }

    /// Middle of the time the jump spends above `rise`: when to have an obstacle that tall pass under.
    func middle(above rise: Double) -> Double {
        ((ascent(through: rise) ?? 0) + descent(through: rise)) / 2
    }
}

enum JumperObstacleKind: Equatable {
    /// On the ground, jump over it (a tall one only from a platform).
    case wall
    /// Hangs low from the top, duck under it.
    case high
    /// Hangs from the top: run under it (a low ceiling), or hop under it (a high one).
    case ceiling
    /// A block to land on.
    case platform
    /// A gap in the ground to jump across.
    case pit
}

/// A smooth back-and-forth between `low` and `high`, driven by game time.
struct JumperCycle: Equatable {
    let low: Double
    let high: Double
    let period: Double
    /// A time at which the value is at `low`.
    let lowAt: Double

    func value(at time: Double) -> Double {
        let phase = (time - lowAt) / period
        return low + (high - low) * (1 - cos(2 * .pi * phase)) / 2
    }
}

struct JumperObstacle: Equatable {
    let kind: JumperObstacleKind
    /// World x of the left edge. Screen x = `x - scroll`.
    let x: Double
    let width: Double
    /// Wall and platform: top. High and ceiling: bottom edge. Pit: unused.
    /// For a moving obstacle: its most dangerous reach (the top of a piston, the bottom of a gate).
    let height: Double
    /// True when this obstacle is the second half of a close pair.
    let isPairFollower: Bool
    /// A moving wall (its top) or ceiling (its bottom edge).
    let cycle: JumperCycle?

    init(kind: JumperObstacleKind, x: Double, width: Double, height: Double? = nil, isPairFollower: Bool = false,
         cycle: JumperCycle? = nil) {
        self.kind = kind
        self.x = x
        self.width = width
        self.cycle = cycle
        if let cycle {
            self.height = kind == .wall ? cycle.high : cycle.low
        } else {
            self.height = height ?? Self.defaultHeight(kind)
        }
        self.isPairFollower = isPairFollower
    }

    var isMoving: Bool { cycle != nil }

    /// Top (or bottom edge, for hanging obstacles) at game time `time`.
    func height(at time: Double) -> Double { cycle?.value(at: time) ?? height }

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
    /// Press Jump at `at` and let go `hold` seconds later (0: a tap, which hops).
    case jump(at: Double, hold: Double)
    case duck(at: Double)

    static func hop(at time: Double) -> JumperInput { .jump(at: time, hold: 0) }
    static func fullJump(at time: Double) -> JumperInput { .jump(at: time, hold: JumperTuning.fullHold) }

    var time: Double {
        switch self {
        case .jump(let t, _), .duck(let t): t
        }
    }

    /// The jump this input makes (nil for a duck).
    var jump: JumperJump? {
        guard case .jump(_, let hold) = self else { return nil }
        return hold < JumperTuning.holdThreshold ? .hop : .full
    }

    /// Moves the press (and the release with it).
    func shifted(by offset: Double) -> JumperInput {
        jittered(press: offset, release: offset)
    }

    /// Moves the press and the release by separate amounts (a release can't come before its press).
    func jittered(press: Double, release: Double) -> JumperInput {
        switch self {
        case .jump(let t, let hold): .jump(at: t + press, hold: max(0, hold + release - press))
        case .duck(let t): .duck(at: t + press)
        }
    }

    /// The same press, held for `hold` seconds (ducks are unchanged).
    func held(for hold: Double) -> JumperInput {
        guard case .jump(let t, _) = self else { return self }
        return .jump(at: t, hold: hold)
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
        /// Heights of the walls that need a full jump (a taller wall leaves a shorter jump window).
        var wallHeight: ClosedRange<Double>
        /// Chances of the special obstacles; the rest are walls (some of them low) and high blocks.
        var pitChance: Double
        var stepChance: Double
        var ceilingChance: Double
        /// A low ceiling over a low wall (hop it).
        var hopGateChance: Double
        /// Platforms in a row over a long pit.
        var chainChance: Double
        var chainLength: ClosedRange<Int>
        /// A wall that rises and sinks.
        var pistonChance: Double
        var pistonPeriod: Double
        /// A bar over a low wall that lowers and lifts.
        var gateChance: Double
        var gatePeriod: Double
    }

    // MARK: - Tuning table (one row per difficulty tier)

    /// Per-tier tuning. Edit these to tune the game.
    ///
    /// ┌──────┬───────┬───────┬───────┬────────┬────────────┬───────────┬───────────┬─────┬──────┬─────────┬─────────┬────────────┬──────────────┬─────────────┐
    /// │ Tier │ Speed │ Accel │ Slack │ Pair % │ Pair slack │ Extra gap │ Wall      │ Pit │ Step │ Ceiling │ Hop gap │ Chain (n)  │ Piston (per) │ Gate (per)  │
    /// ├──────┼───────┼───────┼───────┼────────┼────────────┼───────────┼───────────┼─────┼──────┼─────────┼─────────┼────────────┼──────────────┼─────────────┤
    /// │  1   │  6.1  │  0    │ 0.21  │  0.25  │   0.135    │ 0.04–0.26 │ 0.85      │  0  │  0   │   0     │  .15    │ .12 (2)    │  0           │  0          │
    /// │  2   │  6.3  │  0    │ 0.20  │  0.30  │   0.13     │ 0.03–0.24 │ 0.85–0.9  │ .08 │ .1   │   0     │  .12    │ .12 (2–3)  │ .1  (1.0 s)  │  0          │
    /// │  3   │  6.5  │  0    │ 0.19  │  0.35  │   0.125    │ 0.02–0.22 │ 0.85–0.9  │ .08 │ .1   │  .08    │  .1     │ .12 (2–3)  │ .1  (0.9 s)  │ .08 (1.4 s) │
    /// │  4   │  6.7  │  0.15 │ 0.18  │  0.40  │   0.12     │ 0.01–0.2  │ 0.85–0.95 │ .08 │ .1   │  .08    │  .1     │ .14 (2–4)  │ .1  (0.85s)  │ .1  (1.3 s) │
    /// │  5   │  6.9  │  0.25 │ 0.17  │  0.45  │   0.115    │ 0.00–0.17 │ 0.85–0.95 │ .08 │ .1   │  .08    │  .1     │ .15 (3–4)  │ .12 (0.8 s)  │ .12 (1.2 s) │
    /// │  6   │  7.1  │  0.4  │ 0.16  │  0.50  │   0.11     │ 0.00–0.14 │ 0.85–1.0  │ .08 │ .1   │  .1     │  .1     │ .15 (3–4)  │ .12 (0.75s)  │ .12 (1.1 s) │
    /// └──────┴───────┴───────┴───────┴────────┴────────────┴───────────┴───────────┴─────┴──────┴─────────┴─────────┴────────────┴──────────────┴─────────────┘
    /// "Hop gap" is a low ceiling over a low wall. Every level has one hop gap early on (so a tap is
    /// needed), and from tier 2 one step too. Every level needs both a hop and a full jump: playing the
    /// plan with only taps, or only holds, loses. Every level ends by `maxDuration`.
    static func params(for tier: Tier) -> Params {
        tier.pick(
            Params(speed: 6.1, acceleration: 0, slack: 0.21, pairChance: 0.25, pairSlack: 0.135,
                   extraGap: 0.04...0.26, wallHeight: 0.85...0.85, pitChance: 0, stepChance: 0, ceilingChance: 0,
                   hopGateChance: 0.15, chainChance: 0.12, chainLength: 2...2,
                   pistonChance: 0, pistonPeriod: 1.0, gateChance: 0, gatePeriod: 1.4),
            Params(speed: 6.3, acceleration: 0, slack: 0.20, pairChance: 0.30, pairSlack: 0.13,
                   extraGap: 0.03...0.24, wallHeight: 0.85...0.9, pitChance: 0.08, stepChance: 0.1, ceilingChance: 0,
                   hopGateChance: 0.12, chainChance: 0.12, chainLength: 2...3,
                   pistonChance: 0.1, pistonPeriod: 1.0, gateChance: 0, gatePeriod: 1.4),
            Params(speed: 6.5, acceleration: 0, slack: 0.19, pairChance: 0.35, pairSlack: 0.125,
                   extraGap: 0.02...0.22, wallHeight: 0.85...0.9, pitChance: 0.08, stepChance: 0.1, ceilingChance: 0.08,
                   hopGateChance: 0.1, chainChance: 0.12, chainLength: 2...3,
                   pistonChance: 0.1, pistonPeriod: 0.9, gateChance: 0.08, gatePeriod: 1.4),
            Params(speed: 6.7, acceleration: 0.15, slack: 0.18, pairChance: 0.40, pairSlack: 0.12,
                   extraGap: 0.01...0.2, wallHeight: 0.85...0.95, pitChance: 0.08, stepChance: 0.1, ceilingChance: 0.08,
                   hopGateChance: 0.1, chainChance: 0.14, chainLength: 2...4,
                   pistonChance: 0.1, pistonPeriod: 0.85, gateChance: 0.1, gatePeriod: 1.3),
            Params(speed: 6.9, acceleration: 0.25, slack: 0.17, pairChance: 0.45, pairSlack: 0.115,
                   extraGap: 0...0.17, wallHeight: 0.85...0.95, pitChance: 0.08, stepChance: 0.1, ceilingChance: 0.08,
                   hopGateChance: 0.1, chainChance: 0.15, chainLength: 3...4,
                   pistonChance: 0.12, pistonPeriod: 0.8, gateChance: 0.12, gatePeriod: 1.2),
            Params(speed: 7.1, acceleration: 0.4, slack: 0.16, pairChance: 0.50, pairSlack: 0.11,
                   extraGap: 0...0.14, wallHeight: 0.85...1.0, pitChance: 0.08, stepChance: 0.1, ceilingChance: 0.1,
                   hopGateChance: 0.1, chainChance: 0.15, chainLength: 3...4,
                   pistonChance: 0.12, pistonPeriod: 0.75, gateChance: 0.12, gatePeriod: 1.1)
        )
    }

    static func params(difficulty: Double) -> Params {
        params(for: Tier(difficulty: difficulty))
    }

    /// Every level is over by this many seconds (the reward minus 3).
    static let maxDuration = 6.0
    /// Every planned press and release can be this many seconds early or late and still win.
    static let timingTolerance = 0.06
    static let maxAttempts = 40
    /// A moving obstacle is only used when its press window is at least this wide (a gate's hop over
    /// its wall is tighter to begin with).
    static let minPistonWindow = 0.2
    static let minGateWindow = 0.18
    /// Low walls are this share of the plain walls.
    static let lowWallChance = 0.2

    static func generate(difficulty: Double, rng: inout SeededRNG) -> JumperPuzzle {
        let tier = Tier(difficulty: difficulty)
        let p = params(for: tier)
        for _ in 0..<maxAttempts {
            let puzzle = layout(p, needsStep: tier >= .two, rng: &rng)
            if isFair(puzzle) { return puzzle }
        }
        // Practically unreachable: retry with roomier spacing and only the forced obstacles as specials.
        var simpler = p
        simpler.pairChance = 0
        simpler.pitChance = 0
        simpler.ceilingChance = 0
        simpler.chainChance = 0
        simpler.pistonChance = 0
        simpler.gateChance = 0
        simpler.slack = max(p.slack, 0.21)
        for _ in 0..<maxAttempts {
            let puzzle = layout(simpler, needsStep: tier >= .two, rng: &rng)
            if isFair(puzzle) { return puzzle }
        }
        return fallback(p)
    }

    /// A level is kept when its plan survives timing errors and it needs both a hop and a full jump.
    static func isFair(_ puzzle: JumperPuzzle) -> Bool {
        isRobust(puzzle) && needsBothJumps(puzzle)
    }

    /// Whether the plan wins with every press early, late, or alternately early and late, and every
    /// release moved the same way (same hold) or the opposite way (each hold `2 × timingTolerance`
    /// longer or shorter).
    static func isRobust(_ puzzle: JumperPuzzle) -> Bool {
        let d = timingTolerance
        let presses: [(Int) -> Double] = [{ _ in 0 }, { _ in -d }, { _ in d },
                                          { $0.isMultiple(of: 2) ? -d : d }, { $0.isMultiple(of: 2) ? d : -d }]
        for (index, press) in presses.enumerated() {
            for opposite in index == 0 ? [false] : [false, true] {
                let inputs = puzzle.plan.enumerated().map { i, input in
                    input.jittered(press: press(i), release: opposite ? -press(i) : press(i))
                }
                if run(puzzle, inputs: inputs).outcome != .won { return false }
            }
        }
        return true
    }

    /// Playing the plan's presses with only taps loses, and with every jump held loses.
    static func needsBothJumps(_ puzzle: JumperPuzzle) -> Bool {
        run(puzzle, inputs: puzzle.plan.map { $0.held(for: 0) }).outcome == .lost
            && run(puzzle, inputs: puzzle.plan.map { $0.held(for: JumperTuning.fullHold) }).outcome == .lost
    }

    /// Plays a list of inputs (sorted by time) through the model. A jump is let go before the next
    /// one is pressed. Stops after `maxSteps`.
    static func run(_ puzzle: JumperPuzzle, inputs: [JumperInput], dt: Double = 1.0 / 120,
                    maxSteps: Int = 2_400) -> JumperModel {
        enum Event { case press, release, duck }
        var events: [(time: Double, order: Int, event: Event)] = []
        let jumpTimes = inputs.compactMap { $0.jump == nil ? nil : $0.time }
        for (index, input) in inputs.enumerated() {
            switch input {
            case .duck(let t):
                events.append((t, 2 * index, .duck))
            case .jump(let t, let hold):
                let nextPress = jumpTimes.first { $0 > t } ?? .infinity
                events.append((t, 2 * index, .press))
                events.append((min(t + hold, nextPress - 1e-6), 2 * index + 1, .release))
            }
        }
        events.sort { ($0.time, $0.order) < ($1.time, $1.order) }
        var model = JumperModel(puzzle: puzzle)
        var next = 0
        var steps = 0
        while model.outcome == .playing && steps < maxSteps {
            while next < events.count, model.time >= events[next].time {
                switch events[next].event {
                case .press: model.pressJump()
                case .release: model.releaseJump()
                case .duck: model.duck()
                }
                next += 1
            }
            model.step(dt: dt)
            steps += 1
        }
        return model
    }

    /// The widest run of press times (between `from` and `to`, from flat ground) at which `jump` clears
    /// every one of `obstacles` (walls and hanging blocks, moving or not).
    static func widestWindow(_ jump: JumperJump, over obstacles: [JumperObstacle], motion: JumperMotion,
                             from: Double, to: Double) -> ClosedRange<Double>? {
        let t = JumperTuning.self
        let probe = JumperPuzzle(motion: motion, obstacles: obstacles, finishTime: 0)
        let contacts = probe.obstacles.map { ($0, probe.contactInterval(of: $0)) }
        func clears(pressedAt press: Double) -> Bool {
            for (obstacle, contact) in contacts {
                var time = contact.lowerBound
                while time <= contact.upperBound {
                    let bottom = time <= press ? 0 : max(0, jump.height(at: time - press))
                    let edge = obstacle.height(at: time)
                    switch obstacle.kind {
                    case .wall:
                        if bottom < edge - t.wallForgiveness { return false }
                    case .ceiling, .high:
                        if bottom + t.standHitHeight > edge + t.hangingForgiveness { return false }
                    case .platform, .pit:
                        break
                    }
                    time += 1.0 / 240
                }
            }
            return true
        }
        let step = 0.005
        guard to >= from else { return nil }
        var best: ClosedRange<Double>?
        var runStart: Double?
        for i in 0...Int((to - from) / step) {
            let press = from + Double(i) * step
            guard clears(pressedAt: press) else {
                runStart = nil
                continue
            }
            let run = (runStart ?? press)...press
            runStart = run.lowerBound
            if best.map({ run.upperBound - run.lowerBound > $0.upperBound - $0.lowerBound }) ?? true { best = run }
        }
        return best
    }

    private enum Feature {
        case wall, lowWall, high, pit, step, ceiling, hopGate, chain, piston, gate
    }

    /// Lays obstacles out in time: each one is placed from when its first action is due, and the next
    /// one starts once the player is free again (landed, or past and done ducking) plus some slack.
    private static func layout(_ p: Params, needsStep: Bool, rng: inout SeededRNG) -> JumperPuzzle {
        let t = JumperTuning.self
        let tol = timingTolerance
        /// Extra room beyond the timing tolerance wherever the plan has to be robust.
        let margin = tol + 0.02
        let motion = JumperMotion(speed: p.speed, acceleration: p.acceleration)
        /// World x of an obstacle whose centre passes the player's centre at time `time`.
        func centred(at time: Double, width: Double) -> Double { t.playerX + motion.scroll(at: time) - width / 2 }
        /// World x of an obstacle whose (inset) front reaches the player's front at time `time`.
        func arriving(at time: Double) -> Double { t.playerX + t.playerHitHalfWidth - t.hitInset + motion.scroll(at: time) }
        /// World x of the player's back and front edges at time `time`.
        func back(at time: Double) -> Double { t.playerX - t.playerHitHalfWidth + motion.scroll(at: time) }
        func front(at time: Double) -> Double { t.playerX + t.playerHitHalfWidth + motion.scroll(at: time) }
        func lerp(_ range: ClosedRange<Double>) -> Double { Double.lerp(range.lowerBound, range.upperBound, rng.unit()) }
        /// A wall of `height` placed so the jump pressed at `press` passes over it in the middle of its window.
        func wall(_ jump: JumperJump, at press: Double, width: Double, height: Double,
                  isPair: Bool = false, cycle: JumperCycle? = nil) -> JumperObstacle {
            let mid = jump.middle(above: (cycle?.low ?? height) - t.wallForgiveness)
            return JumperObstacle(kind: .wall, x: centred(at: press + mid, width: width), width: width,
                                  height: height, isPairFollower: isPair, cycle: cycle)
        }

        /// Tries a few random phases for a moving obstacle and keeps the one whose press window is the
        /// narrowest that is still `minWidth` wide, with the press in the middle of it.
        func timed(_ jump: JumperJump, period: Double, start: Double, earliest: Double, minWidth: Double,
                   _ make: (_ lowAt: Double) -> [JumperObstacle]) -> (obstacles: [JumperObstacle], press: Double)? {
            var best: (obstacles: [JumperObstacle], press: Double, width: Double)?
            for _ in 0..<5 {
                let candidate = make(start + rng.unit() * period)
                guard let window = widestWindow(jump, over: candidate, motion: motion, from: earliest, to: start + 0.7)
                else { continue }
                let width = window.upperBound - window.lowerBound
                if width >= minWidth, width < best?.width ?? .infinity {
                    best = (candidate, (window.lowerBound + window.upperBound) / 2, width)
                }
            }
            return best.map { ($0.obstacles, $0.press) }
        }

        var obstacles: [JumperObstacle] = []
        var plan: [JumperInput] = []
        /// When the player can next jump, and next duck.
        var freeJump = t.leadIn
        var freeDuck = t.leadIn
        var previous: (feature: Feature, wasPair: Bool)?
        /// World x where the last hanging obstacle ends.
        var lastHangingEnd = -Double.infinity
        // One hop gap and (from tier 2) one step early in every level, at different places.
        let forcedHop = Int(rng.unit() * 3)
        let forcedStep = needsStep ? (forcedHop + 1 + Int(rng.unit() * 2)) % 3 : -1

        for index in 0..<40 {
            var feature: Feature
            var isPair = false
            if index == forcedHop {
                feature = .hopGate
            } else if index == forcedStep {
                feature = .step
            } else if let prev = previous, !prev.wasPair, prev.feature == .wall || prev.feature == .high,
                      rng.chance(p.pairChance) {
                isPair = true
                feature = prev.feature == .wall ? .high : .wall
            } else {
                let specials: [(Feature, Double)] = [(.pit, p.pitChance), (.step, p.stepChance), (.ceiling, p.ceilingChance),
                                                     (.hopGate, p.hopGateChance), (.chain, p.chainChance),
                                                     (.piston, p.pistonChance), (.gate, p.gateChance)]
                var roll = rng.unit()
                feature = rng.chance(0.55) ? (rng.chance(lowWallChance) ? .lowWall : .wall) : .high
                for (special, chance) in specials {
                    if roll < chance {
                        feature = special
                        break
                    }
                    roll -= chance
                }
                // A long chain waits until the forced obstacles are in, so it can't crowd them out.
                if feature == .chain, index < max(forcedHop, forcedStep) { feature = .wall }
            }
            let gap = index == 0 ? 0 : (isPair ? p.pairSlack : p.slack + lerp(p.extraGap))
            var start = index == 0 ? t.leadIn : freeJump + gap
            /// A moving obstacle's press can move earlier, but not so close to the last landing that both
            /// could be off by `timingTolerance` the wrong way.
            let earliestPress = index == 0 ? t.leadIn : freeJump + 0.09
            /// A hanging obstacle can't reach the player before this time (it would overlap the last one).
            let hangingFree = motion.time(atScroll: max(0, lastHangingEnd + 0.05 - arriving(at: 0)))

            var added: [JumperObstacle] = []
            var inputs: [JumperInput] = []
            var nextJump = 0.0, nextDuck = 0.0
            switch feature {
            case .wall:
                added = [wall(.full, at: start, width: lerp(0.5...0.7), height: lerp(p.wallHeight), isPair: isPair)]
                inputs = [.fullJump(at: start)]
                nextJump = start + JumperJump.full.airtime
                nextDuck = nextJump
            case .lowWall:
                added = [wall(.hop, at: start, width: lerp(0.45...0.6), height: lerp(t.lowWallHeights))]
                inputs = [.hop(at: start)]
                nextJump = start + JumperJump.hop.airtime
                nextDuck = nextJump
            case .high:
                // A duck can't start until the previous one has run out.
                if index > 0 { start = max(start, freeDuck + 2 * tol + 0.03) }
                let width = lerp(0.8...1.5)
                let contact = (width - 2 * t.hitInset + 2 * t.playerHitHalfWidth) / motion.speed(at: start)
                // Tap in the middle of the window that keeps the player down for the whole contact.
                var contactStart = start + (t.duckDuration - contact) / 2
                if contactStart < hangingFree {
                    start += hangingFree - contactStart
                    contactStart = hangingFree
                }
                added = [JumperObstacle(kind: .high, x: arriving(at: contactStart), width: width, isPairFollower: isPair)]
                inputs = [.duck(at: start)]
                nextJump = contactStart + contact
                nextDuck = start + t.duckDuration
            case .pit:
                let air = JumperJump.full.airtime
                let width = motion.speed(at: start) * lerp(0.32...0.4)
                added = [JumperObstacle(kind: .pit, x: centred(at: start + air / 2, width: width), width: width)]
                inputs = [.fullJump(at: start)]
                nextJump = start + air
                nextDuck = nextJump
            case .step:
                // Jump onto the platform, stand a moment, then jump the tall wall at its far end.
                let rise = t.platformHeight
                let platformFront = arriving(at: start + JumperJump.full.middle(above: rise) - 0.02)
                let landed = start + JumperJump.full.descent(through: rise)
                let secondJump = landed + p.slack + lerp(0...0.12)
                let wallWidth = lerp(0.45...0.6)
                let mid = JumperJump.full.middle(above: t.tallWallHeight - t.wallForgiveness - rise)
                let wallX = centred(at: secondJump + mid, width: wallWidth)
                added = [JumperObstacle(kind: .platform, x: platformFront, width: wallX - platformFront),
                         JumperObstacle(kind: .wall, x: wallX, width: wallWidth, height: t.tallWallHeight)]
                inputs = [.fullJump(at: start), .fullJump(at: secondJump)]
                nextJump = secondJump + JumperJump.full.descent(through: -rise)
                nextDuck = nextJump
            case .ceiling:
                // Run under the ceiling, then jump the wall right after it.
                start = max(start, hangingFree)
                let width = motion.speed(at: start) * lerp(0.3...0.45)
                let ceiling = JumperObstacle(kind: .ceiling, x: arriving(at: start), width: width)
                let clear = start + (width - 2 * t.hitInset + 2 * t.playerHitHalfWidth) / motion.speed(at: start)
                let jump = clear + 0.1 + lerp(0...0.06)
                added = [ceiling, wall(.full, at: jump, width: lerp(0.5...0.65), height: lerp(p.wallHeight))]
                inputs = [.fullJump(at: jump)]
                nextJump = jump + JumperJump.full.airtime
                nextDuck = nextJump
            case .hopGate:
                // Hop a low wall under a low ceiling that a full jump would hit.
                let low = wall(.hop, at: start, width: lerp(0.45...0.6), height: lerp(t.lowWallHeights))
                let ceilingX = arriving(at: max(t.leadIn - 0.04, hangingFree, start - lerp(0.05...0.15)))
                let ceilingEnd = back(at: start + 0.45) + t.hitInset + lerp(0...0.4)
                added = [JumperObstacle(kind: .ceiling, x: ceilingX, width: ceilingEnd - ceilingX, height: t.hopCeilingBottom),
                         low]
                inputs = [.hop(at: start)]
                nextJump = start + JumperJump.hop.airtime
                nextDuck = nextJump
            case .piston:
                // A wall that rises too tall to jump and sinks again: jump so it's down while you pass.
                let width = lerp(0.5...0.6)
                let x = centred(at: start + JumperJump.full.middle(above: t.pistonLow + 0.1), width: width)
                guard let found = timed(.full, period: p.pistonPeriod, start: start, earliest: earliestPress, minWidth: minPistonWindow, { lowAt in
                    let cycle = JumperCycle(low: t.pistonLow, high: t.pistonHigh, period: p.pistonPeriod, lowAt: lowAt)
                    return [JumperObstacle(kind: .wall, x: x, width: width, cycle: cycle)]
                }) else { continue }
                added = found.obstacles
                inputs = [.fullJump(at: found.press)]
                nextJump = found.press + JumperJump.full.airtime
                nextDuck = nextJump
            case .gate:
                // A bar over a low wall drops nearly onto it and lifts again: hop through while it's up.
                let width = lerp(0.45...0.55)
                let height = lerp(0.2...0.25)
                let low = wall(.hop, at: start, width: width, height: height)
                guard let found = timed(.hop, period: p.gatePeriod, start: start, earliest: earliestPress, minWidth: minGateWindow, { lowAt in
                    let cycle = JumperCycle(low: height + t.gateClosedGap, high: t.gateOpen, period: p.gatePeriod, lowAt: lowAt)
                    return [JumperObstacle(kind: .ceiling, x: low.x - 0.3, width: width + 0.6, cycle: cycle), low]
                }), found.obstacles[0].x >= arriving(at: hangingFree) else { continue }
                added = found.obstacles
                inputs = [.hop(at: found.press)]
                nextJump = found.press + JumperJump.hop.airtime
                nextDuck = nextJump
            case .chain:
                // Platforms in a row over a long pit. Hop links are short with a quick next press (a full
                // jump is still in the air for it); full links are higher than a hop or longer than one.
                let count = Int.lerp(p.chainLength.lowerBound, p.chainLength.upperBound, rng.unit())
                var press = start
                var level = 0.0
                let pitX = back(at: start + tol + 0.05) - t.pitInset
                var platforms: [JumperObstacle] = []
                for _ in 0..<count {
                    let lowest = t.chainHeights.lowerBound - level, highest = t.chainHeights.upperBound - level
                    var jump = JumperJump.hop
                    var rise = 0.0
                    /// When the player's front may reach the platform's: above it, with room either side.
                    var earliest = 0.0, latest = 0.0
                    if level + 0.85 <= t.chainHeights.upperBound, rng.chance(0.5) {
                        // Too high for a hop.
                        jump = .full
                        rise = Double.lerp(0.85, min(1.0, highest), rng.unit())
                        earliest = (jump.ascent(through: rise) ?? 0) + margin
                        latest = jump.descent(through: rise) - margin
                    } else if rng.chance(0.5) {
                        // Too far for a hop.
                        jump = .full
                        rise = Double.lerp(max(-0.4, lowest), min(0.3, highest), rng.unit())
                        earliest = max((jump.ascent(through: rise) ?? 0) + margin, JumperJump.hop.descent(through: rise) + 0.03)
                        latest = jump.descent(through: rise) - margin
                    } else {
                        rise = Double.lerp(max(-0.5, lowest), min(0.3, highest), rng.unit())
                        earliest = (jump.ascent(through: rise) ?? 0) + margin
                        latest = jump.descent(through: rise) - margin
                    }
                    let landed = press + jump.descent(through: rise)
                    let nextPress = landed + 2 * tol + lerp(0.03...0.07)
                    let platformX = arriving(at: press + Double.lerp(earliest, max(earliest, latest), 0.3 + 0.7 * rng.unit()))
                    let end = back(at: nextPress + tol + 0.03)
                    level += rise
                    platforms.append(JumperObstacle(kind: .platform, x: platformX, width: end - platformX, height: level))
                    inputs.append(jump == .hop ? .hop(at: press) : .fullJump(at: press))
                    press = nextPress
                }
                // Back down to the ground beyond the pit.
                let jump: JumperJump = rng.chance(0.6) ? .hop : .full
                let landed = press + jump.descent(through: -level)
                let pitEnd = front(at: landed - tol - 0.03) + t.pitInset
                inputs.append(jump == .hop ? .hop(at: press) : .fullJump(at: press))
                added = [JumperObstacle(kind: .pit, x: pitX, width: pitEnd - pitX)] + platforms
                nextJump = landed
                nextDuck = landed
            }
            // Skip what wouldn't be cleared in time (and stop once even a wall wouldn't be).
            if nextJump + t.finishMargin > maxDuration {
                if [.wall, .lowWall, .high].contains(feature) { break }
                continue
            }
            obstacles += added
            plan += inputs
            freeJump = nextJump
            freeDuck = nextDuck
            previous = (feature, isPair)
            for obstacle in added where obstacle.kind == .high || obstacle.kind == .ceiling {
                lastHangingEnd = max(lastHangingEnd, obstacle.x + obstacle.width)
            }
        }
        let finish = freeJump + t.finishMargin
        return JumperPuzzle(motion: motion, obstacles: obstacles, finishTime: finish,
                            plan: plan.sorted { $0.time < $1.time })
    }

    /// Full-jump walls and hop gaps, evenly spaced. Practically unreachable.
    private static func fallback(_ p: Params) -> JumperPuzzle {
        let t = JumperTuning.self
        let motion = JumperMotion(speed: p.speed)
        var obstacles: [JumperObstacle] = []
        var plan: [JumperInput] = []
        var press = t.leadIn
        var hop = true
        func x(at time: Double) -> Double { t.playerX + motion.scroll(at: time) }
        while true {
            let jump: JumperJump = hop ? .hop : .full
            if press + jump.airtime + t.finishMargin > maxDuration { break }
            let height = hop ? 0.35 : t.wallHeight
            let mid = jump.middle(above: height - t.wallForgiveness)
            obstacles.append(JumperObstacle(kind: .wall, x: x(at: press + mid) - 0.25, width: 0.5, height: height))
            if hop {
                let ceilingX = x(at: press - 0.1) + t.playerHitHalfWidth - t.hitInset
                let end = x(at: press + 0.45) - t.playerHitHalfWidth + t.hitInset
                obstacles.append(JumperObstacle(kind: .ceiling, x: ceilingX, width: end - ceilingX,
                                                height: t.hopCeilingBottom))
            }
            plan.append(hop ? .hop(at: press) : .fullJump(at: press))
            press += jump.airtime + 0.4
            hop.toggle()
        }
        let last = plan.last.map { $0.time + ($0.jump ?? .full).airtime } ?? t.leadIn
        return JumperPuzzle(motion: motion, obstacles: obstacles, finishTime: last + t.finishMargin, plan: plan)
    }
}
