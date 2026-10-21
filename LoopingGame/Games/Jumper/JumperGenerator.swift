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
    /// A Jump tapped in the air up to this long before landing jumps again on landing.
    static let jumpBuffer = 0.1

    /// Walls stand on the ground and must be jumped. Their hitbox is this much lower than drawn.
    static let wallHeight = 0.55
    static let wallForgiveness = 0.1
    /// A tall wall can't be cleared from the ground; it stands behind a platform you jump onto first.
    static let tallWallHeight = 1.7
    /// Platforms are blocks you land on (and can stand on).
    static let platformHeight = 0.8
    /// Platform runs: pillars standing in pits, at heights in this range (the first one lower).
    static let pillarHeights = 0.35...1.0
    static let firstPillarHeights = 0.45...0.85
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
    /// A block to land on (a pillar when it stands between pits).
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

/// A platform run: pillars at different heights standing in pits, jumped one after another.
/// Missing a jump drops you into a pit.
struct JumperRun: Equatable {
    /// Indices into `JumperPuzzle.obstacles`: the pillars (`.platform`), in order…
    let pillars: [Int]
    /// …and the pits: before the first pillar, between each pair, and after the last (one more).
    let pits: [Int]
    /// Indices into `JumperPuzzle.plan`: the jump off the ground, then off each pillar (one more than
    /// the pillars). They follow each other in the plan.
    let inputs: [Int]
    /// Per pillar: seconds from landing on it until the planned jump off it.
    let stands: [Double]
    /// Per pillar: a wider pad where you wait `stand` before jumping (otherwise a skinny pillar you
    /// jump off as soon as you land).
    let waits: [Bool]
    /// The run's inputs only have to be this close to the plan (tighter than the rest of the level).
    let tolerance: Double
    /// Per input: how far (s) it can move later, or earlier, before the jump can't work: you land past
    /// the pillar or short of it, step off its edge, or tap so early before landing that the tap is lost.
    let late: [Double]
    let early: [Double]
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
    /// The platform runs in the level, in order.
    let runs: [JumperRun]

    init(motion: JumperMotion, obstacles: [JumperObstacle], finishTime: Double, plan: [JumperInput] = [],
         combos: [JumperCombo] = [], runs: [JumperRun] = []) {
        self.motion = motion
        self.obstacles = obstacles.sorted { $0.x < $1.x }
        self.finishTime = finishTime
        self.plan = plan
        self.combos = combos
        self.runs = runs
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

    /// Per plan input: how far off the plan it may be (a run's own tolerance, otherwise
    /// `JumperGenerator.timingTolerance`).
    var tolerances: [Double] {
        var result = Array(repeating: JumperGenerator.timingTolerance, count: plan.count)
        for run in runs {
            for index in run.inputs { result[index] = run.tolerance }
        }
        return result
    }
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
        /// Chances of the special obstacles (of what isn't a combo or a run); the rest are walls and
        /// high blocks.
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
        /// Chance that the next obstacle (when it isn't a combo) is a platform run. Every level has at
        /// least one.
        var runChance: Double
        /// Pillars in a run.
        var pillars: ClosedRange<Int>
        /// Width of a pillar's top (the runner's hitbox is 0.4 wide).
        var pillarWidth: Double
        /// How far (s) a run's inputs may be off the plan (the rest of the level gets `timingTolerance`).
        var runTolerance: Double
        /// Seconds on each skinny pillar from landing until the planned jump to the next (less when the
        /// pillar passes too quickly).
        var stand: ClosedRange<Double>
        /// Wider "wait" pillars per run (at least one pillar stays skinny), and how long to wait on one
        /// before jumping.
        var waitPillars: ClosedRange<Int>
        var wait: ClosedRange<Double>
        /// Height change from one pillar to the next (up or down).
        var rise: ClosedRange<Double>
    }

    // MARK: - Tuning table (one row per difficulty tier)

    /// Per-tier tuning. Edit these to tune the game.
    ///
    /// ┌──────┬───────┬───────┬───────┬───────────┬───────────┬─────┬──────┬─────────┐
    /// │ Tier │ Speed │ Accel │ Slack │ Extra gap │ Wall      │ Pit │ Step │ Ceiling │
    /// ├──────┼───────┼───────┼───────┼───────────┼───────────┼─────┼──────┼─────────┤
    /// │  1   │  7.0  │  0.2  │ 0.14  │ 0–0.12    │ 0.55–0.75 │ .15 │ .15  │  .10    │
    /// │  2   │  7.6  │  0.3  │ 0.12  │ 0–0.10    │ 0.55–0.85 │ .15 │ .15  │  .15    │
    /// │  3   │  8.2  │  0.4  │ 0.10  │ 0–0.08    │ 0.6–0.95  │ .15 │ .2   │  .15    │
    /// │  4   │  8.8  │  0.5  │ 0.08  │ 0–0.06    │ 0.6–1.0   │ .15 │ .2   │  .2     │
    /// │  5   │  9.4  │  0.6  │ 0.07  │ 0–0.05    │ 0.65–1.05 │ .15 │ .2   │  .2     │
    /// │  6   │ 10.0  │  0.7  │ 0.06  │ 0–0.04    │ 0.7–1.1   │ .15 │ .2   │  .25    │
    /// └──────┴───────┴───────┴───────┴───────────┴───────────┴─────┴──────┴─────────┘
    ///
    /// Jump/duck combos (a wall then an overhead bar, or a bar then a wall):
    /// ┌──────┬─────────┬──────────┬─────────────┬─────────────┐
    /// │ Tier │ Combo % │ Triple % │ Land → bar  │ Bar → jump  │
    /// ├──────┼─────────┼──────────┼─────────────┼─────────────┤
    /// │  1   │  0.30   │   0      │ 0.26–0.32   │ 0.15–0.20   │
    /// │  2   │  0.35   │   0.15   │ 0.22–0.28   │ 0.13–0.17   │
    /// │  3   │  0.40   │   0.25   │ 0.19–0.24   │ 0.12–0.15   │
    /// │  4   │  0.45   │   0.35   │ 0.16–0.21   │ 0.10–0.13   │
    /// │  5   │  0.50   │   0.45   │ 0.14–0.18   │ 0.09–0.12   │
    /// │  6   │  0.55   │   0.55   │ 0.12–0.16   │ 0.08–0.11   │
    /// └──────┴─────────┴──────────┴─────────────┴─────────────┘
    /// "Land → bar" is how long after landing from the wall you have to be ducking; "Bar → jump" is when
    /// the jump is planned after leaving the bar (the wall forgives a little more).
    ///
    /// Platform runs (pillars over pits, jumped back to back):
    /// ┌──────┬───────┬─────────┬───────────┬───────────┬───────────────────────┬─────────────────────┐
    /// │ Tier │ Run % │ Pillars │ Rise/drop │ Tolerance │ Skinny: width, stand  │ Wait: count, wait   │
    /// ├──────┼───────┼─────────┼───────────┼───────────┼───────────────────────┼─────────────────────┤
    /// │  1   │ 0.15  │  2      │ 0.15–0.35 │ ±0.050    │ 0.9,  0.02–0.06       │ 1,    0.28–0.35     │
    /// │  2   │ 0.20  │  2–3    │ 0.2–0.4   │ ±0.045    │ 0.8,  0.01–0.05       │ 1,    0.25–0.32     │
    /// │  3   │ 0.25  │  3      │ 0.2–0.5   │ ±0.040    │ 0.75, 0.01–0.04       │ 1,    0.22–0.30     │
    /// │  4   │ 0.30  │  3–4    │ 0.25–0.55 │ ±0.035    │ 0.7,  0–0.03          │ 1–2,  0.20–0.27     │
    /// │  5   │ 0.35  │  3–4    │ 0.25–0.6  │ ±0.030    │ 0.6,  0–0.02          │ 1–2,  0.17–0.24     │
    /// │  6   │ 0.40  │  4      │ 0.3–0.65  │ ±0.025    │ 0.55, 0–0.01          │ 1–2,  0.15–0.22     │
    /// └──────┴───────┴─────────┴───────────┴───────────┴───────────────────────┴─────────────────────┘
    /// A skinny pillar's top is barely wider than the runner, so you're on it for under a tenth of a
    /// second at the top tier: jump at the right moment to land on the next one, and jump again as you
    /// land (a tap just before landing counts). A wait pillar is wider: land, wait a beat, then jump;
    /// jumping straight away lands short of the next pillar, and waiting too long walks off the edge.
    /// Only the run's jumps get the tighter tolerance; the rest of the level keeps ±`timingTolerance`.
    /// Every level has at least one combo and one run, and ends by `maxDuration`.
    static func params(for tier: Tier) -> Params {
        tier.pick(
            Params(speed: 7.0, acceleration: 0.2, slack: 0.14, extraGap: 0...0.12, wallHeight: 0.55...0.75,
                   pitChance: 0.15, stepChance: 0.15, ceilingChance: 0.10,
                   comboChance: 0.30, tripleChance: 0, landToBar: 0.26...0.32, barToJump: 0.15...0.20,
                   runChance: 0.15, pillars: 2...2, pillarWidth: 0.9, runTolerance: 0.05, stand: 0.02...0.06,
                   waitPillars: 1...1, wait: 0.28...0.35, rise: 0.15...0.35),
            Params(speed: 7.6, acceleration: 0.3, slack: 0.12, extraGap: 0...0.10, wallHeight: 0.55...0.85,
                   pitChance: 0.15, stepChance: 0.15, ceilingChance: 0.15,
                   comboChance: 0.35, tripleChance: 0.15, landToBar: 0.22...0.28, barToJump: 0.13...0.17,
                   runChance: 0.20, pillars: 2...3, pillarWidth: 0.8, runTolerance: 0.045, stand: 0.01...0.05,
                   waitPillars: 1...1, wait: 0.25...0.32, rise: 0.2...0.4),
            Params(speed: 8.2, acceleration: 0.4, slack: 0.10, extraGap: 0...0.08, wallHeight: 0.6...0.95,
                   pitChance: 0.15, stepChance: 0.2, ceilingChance: 0.15,
                   comboChance: 0.40, tripleChance: 0.25, landToBar: 0.19...0.24, barToJump: 0.12...0.15,
                   runChance: 0.25, pillars: 3...3, pillarWidth: 0.75, runTolerance: 0.04, stand: 0.01...0.04,
                   waitPillars: 1...1, wait: 0.22...0.30, rise: 0.2...0.5),
            Params(speed: 8.8, acceleration: 0.5, slack: 0.08, extraGap: 0...0.06, wallHeight: 0.6...1.0,
                   pitChance: 0.15, stepChance: 0.2, ceilingChance: 0.2,
                   comboChance: 0.45, tripleChance: 0.35, landToBar: 0.16...0.21, barToJump: 0.10...0.13,
                   runChance: 0.30, pillars: 3...4, pillarWidth: 0.7, runTolerance: 0.035, stand: 0...0.03,
                   waitPillars: 1...2, wait: 0.20...0.27, rise: 0.25...0.55),
            Params(speed: 9.4, acceleration: 0.6, slack: 0.07, extraGap: 0...0.05, wallHeight: 0.65...1.05,
                   pitChance: 0.15, stepChance: 0.2, ceilingChance: 0.2,
                   comboChance: 0.50, tripleChance: 0.45, landToBar: 0.14...0.18, barToJump: 0.09...0.12,
                   runChance: 0.35, pillars: 3...4, pillarWidth: 0.6, runTolerance: 0.03, stand: 0...0.02,
                   waitPillars: 1...2, wait: 0.17...0.24, rise: 0.25...0.6),
            Params(speed: 10.0, acceleration: 0.7, slack: 0.06, extraGap: 0...0.04, wallHeight: 0.7...1.1,
                   pitChance: 0.15, stepChance: 0.2, ceilingChance: 0.25,
                   comboChance: 0.55, tripleChance: 0.55, landToBar: 0.12...0.16, barToJump: 0.08...0.11,
                   runChance: 0.40, pillars: 4...4, pillarWidth: 0.55, runTolerance: 0.025, stand: 0...0.01,
                   waitPillars: 1...2, wait: 0.15...0.22, rise: 0.3...0.65)
        )
    }

    static func params(difficulty: Double) -> Params {
        params(for: Tier(difficulty: difficulty))
    }

    /// Every level is over by this many seconds (the reward minus 3).
    static let maxDuration = 7.0
    /// Every planned input can be this many seconds early or late and still win.
    static let timingTolerance = 0.06
    static let maxAttempts = 30
    /// Upper bound on simulation steps in `advance` (a minute of play).
    static let maxSteps = 7200
    /// How long after a combo's or run's last input the fairness check keeps playing.
    static let groupTail = 0.7
    /// Spare time (s) kept at the start and end of the time on a pillar beyond the run tolerance. The
    /// late end needs more: an input lands on the next 1/120 s step, and so does touching down.
    static let pillarMargins = (early: 0.004, late: 0.02)

    private static let tune = JumperTuning.self

    /// Time from take-off until a jump comes back down through `rise` above where it started.
    static func descendTime(through rise: Double) -> Double {
        let v = tune.jumpSpeed, g = tune.gravity
        return (v + (v * v - 2 * g * rise).squareRoot()) / g
    }

    /// Time from take-off until a jump first rises through `rise` above where it started (0 for a drop).
    static func ascendTime(through rise: Double) -> Double {
        guard rise > 0 else { return 0 }
        let v = tune.jumpSpeed, g = tune.gravity
        return (v - (v * v - 2 * g * rise).squareRoot()) / g
    }

    /// Time to drop `depth` after stepping off an edge.
    static func fallTime(_ depth: Double) -> Double {
        (2 * max(0, depth) / tune.gravity).squareRoot()
    }

    static func generate(difficulty: Double, rng: inout SeededRNG) -> JumperPuzzle {
        generate(params(difficulty: difficulty), leadIn: tune.leadIn, duration: maxDuration, rng: &rng)
    }

    // MARK: - Endless (Infinite)

    /// Seconds of play in one stretch of an endless course.
    static let stretchDuration = 5.0
    /// An endless course runs each tier at a steady speed: the speed a level of that tier has built up
    /// to this many seconds in.
    static let endlessSpeedUpTime = 3.0

    /// Infinite: the hardest an endless course gets, reached `overdriveSteps` steps past tier 6
    /// (`InfiniteRamp.overdrive`, 130 s of play). From tier 6's endless settings every setting moves
    /// steadily toward this row, then stays there:
    ///
    /// ┌─────────┬───────┬───────┬───────────┬───────────┬─────────┬─────────┬──────────┬─────────────┬────────────┐
    /// │         │ Speed │ Slack │ Extra gap │ Wall      │ Ceiling │ Combo % │ Triple % │ Land → bar  │ Bar → jump │
    /// ├─────────┼───────┼───────┼───────────┼───────────┼─────────┼─────────┼──────────┼─────────────┼────────────┤
    /// │ Tier 6  │ 12.1  │ 0.06  │ 0–0.04    │ 0.7–1.1   │  .25    │  0.55   │  0.55    │ 0.12–0.16   │ 0.08–0.11  │
    /// │ Ceiling │ 14.5  │ 0.03  │ 0–0.01    │ 0.75–1.15 │  .30    │  0.85   │  0.90    │ 0.10–0.13   │ 0.07–0.09  │
    /// └─────────┴───────┴───────┴───────────┴───────────┴─────────┴─────────┴──────────┴─────────────┴────────────┘
    /// Platform runs: 4 → 4–5 pillars, waits 0.15–0.22 → 0.13–0.19 s, rises 0.3–0.65 → 0.35–0.7. Skinny
    /// pillars widen with the speed so the time on one stays tier 6's (already the least the run
    /// tolerance allows), and every timing tolerance stays tier 6's.
    ///
    /// A stretch is already full (a run, a combo and a few more fill its 5 s, and a jump always takes
    /// `jumpDuration`), so past tier 6 it gets harder through speed and what's in it (mostly triple
    /// combos, closer together, taller walls, longer runs) rather than more obstacles a second. The
    /// ceiling is as hard as stays fair: at 14.5 units/s a wall comes into view only a quarter of a
    /// second before its jump is due, about a player's reaction time.
    static let endlessCeiling = Params(
        speed: 14.5, acceleration: 0, slack: 0.03, extraGap: 0...0.01, wallHeight: 0.75...1.15,
        pitChance: 0.15, stepChance: 0.2, ceilingChance: 0.30,
        comboChance: 0.85, tripleChance: 0.90, landToBar: 0.10...0.13, barToJump: 0.07...0.09,
        runChance: 0.40, pillars: 4...5, pillarWidth: 0.55, runTolerance: 0.025, stand: 0...0.01,
        waitPillars: 1...2, wait: 0.13...0.19, rise: 0.35...0.7)
    /// Overdrive steps (10 s each) from tier 6 to `endlessCeiling`.
    static let overdriveSteps = 10.0

    /// A tier's settings for an endless course: no speed-up within a stretch (the speed steps up with
    /// the tier instead). Past tier 6, `overdrive` steps (`InfiniteRamp.overdrive`) move them toward
    /// `endlessCeiling`.
    static func endlessParams(for tier: Tier, overdrive: Double = 0) -> Params {
        var p = params(for: tier)
        p.speed += p.acceleration * endlessSpeedUpTime
        p.acceleration = 0
        guard overdrive > 0 else { return p }
        let c = endlessCeiling
        let f = min(1, overdrive / overdriveSteps)
        func mix(_ a: Double, _ b: Double) -> Double { Double.lerp(a, b, f) }
        func mix(_ a: ClosedRange<Double>, _ b: ClosedRange<Double>) -> ClosedRange<Double> {
            mix(a.lowerBound, b.lowerBound)...mix(a.upperBound, b.upperBound)
        }
        // Time on a skinny pillar (its top plus the runner's hitbox, over the speed) stays as it was.
        let onTop = (p.pillarWidth + 2 * tune.playerHitHalfWidth) / p.speed
        p.speed = mix(p.speed, c.speed)
        p.pillarWidth = onTop * p.speed - 2 * tune.playerHitHalfWidth
        p.slack = mix(p.slack, c.slack)
        p.extraGap = mix(p.extraGap, c.extraGap)
        p.wallHeight = mix(p.wallHeight, c.wallHeight)
        p.pitChance = mix(p.pitChance, c.pitChance)
        p.stepChance = mix(p.stepChance, c.stepChance)
        p.ceilingChance = mix(p.ceilingChance, c.ceilingChance)
        p.comboChance = mix(p.comboChance, c.comboChance)
        p.tripleChance = mix(p.tripleChance, c.tripleChance)
        p.landToBar = mix(p.landToBar, c.landToBar)
        p.barToJump = mix(p.barToJump, c.barToJump)
        p.runChance = mix(p.runChance, c.runChance)
        p.pillars = Int.lerp(p.pillars.lowerBound, c.pillars.lowerBound, f)...Int.lerp(p.pillars.upperBound, c.pillars.upperBound, f)
        p.wait = mix(p.wait, c.wait)
        p.rise = mix(p.rise, c.rise)
        return p
    }

    /// One stretch of an endless course, in its own time and space (starting at time 0, scroll 0, with
    /// the player on the ground). The first obstacle's action is due at `leadIn`, and the stretch ends
    /// (`finishTime`) `finishMargin` after the player is clear of its last obstacle. It passes the same
    /// fairness checks as a level, and has a combo and a platform run like one.
    static func stretch(for tier: Tier, overdrive: Double = 0, leadIn: Double, rng: inout SeededRNG) -> JumperPuzzle {
        generate(endlessParams(for: tier, overdrive: overdrive), leadIn: leadIn, duration: stretchDuration, rng: &rng)
    }

    /// A level (or stretch) whose first action is due at `leadIn`, cleared by `duration`.
    static func generate(_ p: Params, leadIn: Double, duration: Double, rng: inout SeededRNG) -> JumperPuzzle {
        let needsRun = true
        for _ in 0..<maxAttempts {
            let puzzle = layout(p, needsRun: needsRun, leadIn: leadIn, duration: duration, rng: &rng)
            if isComplete(puzzle, needsRun: needsRun), isRobust(puzzle) { return puzzle }
        }
        // Practically unreachable: retry with roomier spacing, tier 1 combos and runs, and no other
        // special obstacles.
        var simpler = p
        let roomy = params(for: .one)
        simpler.pitChance = 0
        simpler.stepChance = 0
        simpler.ceilingChance = 0
        simpler.comboChance = 0
        simpler.tripleChance = 0
        simpler.runChance = 0
        simpler.landToBar = roomy.landToBar
        simpler.barToJump = roomy.barToJump
        simpler.pillars = roomy.pillars
        simpler.stand = roomy.stand
        simpler.waitPillars = roomy.waitPillars
        simpler.wait = roomy.wait
        simpler.rise = roomy.rise
        simpler.pillarWidth = roomy.pillarWidth
        simpler.runTolerance = roomy.runTolerance
        simpler.slack = max(p.slack, roomy.slack)
        for _ in 0..<maxAttempts {
            let puzzle = layout(simpler, needsRun: needsRun, leadIn: leadIn, duration: duration, rng: &rng)
            if isComplete(puzzle, needsRun: needsRun), isRobust(puzzle) { return puzzle }
        }
        return fallback(p, leadIn: leadIn, duration: duration)
    }

    /// Every level has a combo and a platform run.
    private static func isComplete(_ puzzle: JumperPuzzle, needsRun: Bool) -> Bool {
        !puzzle.combos.isEmpty && (!needsRun || !puzzle.runs.isEmpty)
    }

    /// Whether the plan wins on time, when every input is early, late, or alternately early and late,
    /// and when the inputs of each combo and each run are early, on time or late in every combination.
    static func isRobust(_ puzzle: JumperPuzzle) -> Bool {
        let tolerances = puzzle.tolerances
        let patterns: [(Int) -> Double] = [{ _ in 0 }, { _ in -1 }, { _ in 1 },
                                           { $0.isMultiple(of: 2) ? -1 : 1 }, { $0.isMultiple(of: 2) ? 1 : -1 }]
        for sign in patterns {
            let inputs = puzzle.plan.enumerated().map { $0.element.shifted(by: sign($0.offset) * tolerances[$0.offset]) }
            if run(puzzle, inputs: inputs).outcome != .won { return false }
        }
        return puzzle.combos.allSatisfy { groupHolds(puzzle, inputs: $0.inputs, tolerance: timingTolerance) }
            && puzzle.runs.allSatisfy { groupHolds(puzzle, inputs: $0.inputs, tolerance: $0.tolerance) }
    }

    /// Every combination of early (−`tolerance`), on time and late for the combo's inputs (the rest of
    /// the plan on time) gets through the combo.
    static func combosHold(_ puzzle: JumperPuzzle, _ combo: JumperCombo, tolerance d: Double,
                           dt: Double = 1.0 / 120) -> Bool {
        groupHolds(puzzle, inputs: combo.inputs, tolerance: d, dt: dt)
    }

    /// Every combination of early, on time and late (by the run's tolerance) for the run's jumps gets
    /// across the run.
    static func runHolds(_ puzzle: JumperPuzzle, _ run: JumperRun, dt: Double = 1.0 / 120) -> Bool {
        groupHolds(puzzle, inputs: run.inputs, tolerance: run.tolerance, dt: dt)
    }

    /// Plays the plan on time up to a group of consecutive plan inputs, then tries every combination
    /// of early (−`tolerance`), on time and late for them, playing on for `groupTail` after the last.
    /// It branches from a snapshot before each input, so shared prefixes are simulated once.
    static func groupHolds(_ puzzle: JumperPuzzle, inputs group: [Int], tolerance d: Double,
                           dt: Double = 1.0 / 120) -> Bool {
        guard let first = group.first, let last = group.last else { return true }
        let plan = puzzle.plan
        var start = JumperModel(puzzle: puzzle)
        let applied = advance(&start, inputs: plan, until: plan[first].time - d - 2 * dt, dt: dt)
        guard start.outcome == .playing, applied == first else { return false }
        let end = plan[last].time + d + groupTail

        func explore(_ model: JumperModel, _ k: Int) -> Bool {
            for offset in [-d, 0, d] {
                var branch = model
                let input = plan[group[k]].shifted(by: offset)
                advance(&branch, inputs: [], until: input.time, dt: dt)
                if branch.outcome == .lost { return false }
                if input.isDuck { branch.duck() } else { branch.jump() }
                if k + 1 < group.count {
                    advance(&branch, inputs: [], until: plan[group[k + 1]].time - d - 2 * dt, dt: dt)
                    if branch.outcome == .lost || !explore(branch, k + 1) { return false }
                } else {
                    advance(&branch, inputs: plan, from: last + 1, until: end, dt: dt)
                    if branch.outcome == .lost { return false }
                }
            }
            return true
        }
        return explore(start, 0)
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
        case run(pillars: Int)
    }

    /// Lays obstacles out in time: each one is placed from when its first action is due, and the next
    /// one starts once the player is free again (landed, or past and done ducking) plus some slack.
    static func layout(_ p: Params, needsRun: Bool, leadIn: Double = JumperTuning.leadIn, duration: Double = maxDuration,
                       rng: inout SeededRNG) -> JumperPuzzle {
        let t = tune
        let tolerance = timingTolerance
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
        /// World x of the player's hitbox edges at `time`.
        func leftEdge(at time: Double) -> Double { t.playerX - t.playerHitHalfWidth + motion.scroll(at: time) }
        func rightEdge(at time: Double) -> Double { t.playerX + t.playerHitHalfWidth + motion.scroll(at: time) }
        func pick(_ range: ClosedRange<Double>) -> Double { Double.lerp(range.lowerBound, range.upperBound, rng.unit()) }

        var obstacles: [JumperObstacle] = []
        var plan: [JumperInput] = []
        var combos: [JumperCombo] = []
        var runs: [JumperRun] = []
        /// When the player can next jump, and next duck.
        var freeJump = leadIn
        var freeDuck = leadIn
        /// Whether the last feature ended under a bar: standing up (or jumping) too soon hits it.
        var endedUnderBar = false
        // One of the first few obstacles is always a combo, and from tier 2 another is a run.
        // The run comes first or second: pillars go by too fast late in a fast level.
        let forcedRun = needsRun ? Int(rng.unit() * 2) : -1
        let comboSlots = (0...2).filter { $0 != forcedRun }
        let forcedCombo = comboSlots[min(comboSlots.count - 1, Int(rng.unit() * Double(comboSlots.count)))]

        /// Obstacles placed so far, and how many didn't fit before the end (then only short ones are tried).
        var index = 0
        var misses = 0
        for _ in 0..<60 {
            var feature: Feature
            if misses > 0 {
                feature = rng.chance(0.4) ? .wall : (rng.chance(0.5) ? .high : .pit)
            } else if index == forcedRun {
                feature = .run(pillars: Int.lerp(p.pillars.lowerBound, p.pillars.upperBound, rng.unit()))
            } else if index == forcedCombo || rng.chance(p.comboChance) {
                let triple = rng.chance(p.tripleChance)
                let jumpFirst = rng.chance(0.5)
                feature = .combo(triple ? (jumpFirst ? .jumpDuckJump : .duckJumpDuck)
                                        : (jumpFirst ? .jumpDuck : .duckJump))
            } else if rng.chance(p.runChance) {
                feature = .run(pillars: Int.lerp(p.pillars.lowerBound, p.pillars.upperBound, rng.unit()))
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
            var gap = index == 0 ? 0 : p.slack + pick(p.extraGap)
            // Out from under a bar, a jump (which stands you up) needs a moment even when early.
            if endedUnderBar { gap = max(gap, tolerance + 0.03) }
            var start = index == 0 ? leadIn : freeJump + gap

            var added: [JumperObstacle] = []
            var inputs: [JumperInput] = []
            var combo: JumperCombo?
            var run: JumperRun?
            var nextJump = 0.0, nextDuck = 0.0
            var underBar = false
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
                if index > 0 { start = max(start, freeDuck + 2 * tolerance + 0.03) }
                let width = Double.lerp(0.8, 1.5, rng.unit())
                let contact = (width - 2 * t.hitInset + 2 * t.playerHitHalfWidth) / motion.speed(at: start)
                // Tap in the middle of the window that keeps the player down for the whole contact.
                let contactStart = start + (t.duckDuration - contact) / 2
                added = [JumperObstacle(kind: .high, x: arriving(at: contactStart), width: width)]
                inputs = [.duck(at: start)]
                nextJump = contactStart + contact
                nextDuck = start + t.duckDuration
                underBar = true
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
                if beats[0] == .duck, index > 0 { start = max(start, freeDuck + 2 * tolerance + 0.03) }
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
                        underBar = false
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
                        underBar = true
                    }
                }
                combo = JumperCombo(pattern: pattern, obstacles: obstacleIndices, inputs: inputIndices, gaps: gaps)
            case .run(let count):
                // Ground → pillar → … → pillar → ground, over a pit before, between and after the pillars.
                // Each pillar is placed from when the jump onto it lands, so a jump up to `tol` early or late
                // still lands on it, and the jump off it (`stand` after landing, up to `tol` late) still
                // takes off before the player runs off its far edge. Most pillars are skinny (jump again as
                // you land); a few are wider pads where the jump off comes a beat after landing, and
                // jumping straight away lands short of the next one.
                let tol = p.runTolerance
                var heights: [Double] = []
                var height = pick(t.firstPillarHeights)
                for i in 0..<count {
                    if i > 0 {
                        let change = pick(p.rise)
                        var up = rng.chance(0.5)
                        if height + change > t.pillarHeights.upperBound { up = false }
                        if height - change < t.pillarHeights.lowerBound { up = true }
                        height = min(t.pillarHeights.upperBound, max(t.pillarHeights.lowerBound,
                                                                     up ? height + change : height - change))
                    }
                    heights.append(height)
                }
                // Which pillars make you wait: at least one, and at least one skinny pillar too.
                let waitCount = min(count - 1, Int.lerp(p.waitPillars.lowerBound, p.waitPillars.upperBound, rng.unit()))
                var waits = Array(repeating: false, count: count)
                var waitSlots = Array(0..<count)
                for _ in 0..<waitCount {
                    let slot = waitSlots.remove(at: min(waitSlots.count - 1, Int(rng.unit() * Double(waitSlots.count))))
                    waits[slot] = true
                }
                var pillarIndices: [Int] = [], pitIndices: [Int] = [], inputIndices: [Int] = []
                var stands: [Double] = [], late: [Double] = [], early: [Double] = []
                var jump = start
                var from = 0.0
                // The ground ends a little after the latest jump off it.
                var pitStart = leftEdge(at: jump + tol + 0.08) - t.pitInset
                /// When the player's left edge passes the far edge of the pillar it stands on.
                var leave = 0.0
                var fits = true
                /// How early the jump off the previous pillar (or ground) can come before it lands short.
                func earlyLimit(short: Double) -> Double {
                    guard let stand = stands.last else { return short }
                    // A tap before landing jumps on landing (`stand` early); a tap long before is lost.
                    return stand > short + 0.03 ? short : stand + t.jumpBuffer
                }
                for (height, isWait) in zip(heights, waits) {
                    let land = jump + descendTime(through: height - from)
                    let stand: Double
                    let arrive: Double
                    let pillarLeave: Double
                    if isWait {
                        // Wide enough to land within `tol` and jump `stand` later within `tol`.
                        stand = pick(p.wait)
                        let extra = Double.lerp(0, 0.04, rng.unit())
                        arrive = land - tol - pillarMargins.early - extra / 2
                        pillarLeave = land + stand + tol + pillarMargins.late + extra / 2
                    } else {
                        let onTop = (p.pillarWidth + 2 * t.playerHitHalfWidth) / motion.speed(at: land)
                        let room = onTop - 2 * tol - pillarMargins.early - pillarMargins.late
                        guard room >= 0 else {
                            fits = false
                            break
                        }
                        stand = min(pick(p.stand), room)
                        arrive = land - tol - (room - stand) / 2 - pillarMargins.early
                        pillarLeave = motion.time(atScroll: motion.scroll(at: arrive) + p.pillarWidth
                                                  + 2 * t.playerHitHalfWidth)
                    }
                    let front = rightEdge(at: arrive)
                    let back = leftEdge(at: pillarLeave)
                    pitIndices.append(obstacles.count + added.count)
                    added.append(JumperObstacle(kind: .pit, x: pitStart, width: front - pitStart))
                    pillarIndices.append(obstacles.count + added.count)
                    added.append(JumperObstacle(kind: .platform, x: front, width: back - front, height: height))
                    inputIndices.append(plan.count + inputs.count)
                    inputs.append(.jump(at: jump))
                    // Late: you land past the pillar (from the ground) or step off the one you're on.
                    late.append(from == 0 ? pillarLeave - land : leave - jump)
                    // Early: you land short of it (you can still land if you reach it no more than
                    // `snapTolerance` below its top).
                    let fallSpeed = (t.jumpSpeed * t.jumpSpeed - 2 * t.gravity * (height - from)).squareRoot()
                    early.append(earlyLimit(short: land - arrive + t.snapTolerance / fallSpeed))
                    stands.append(stand)
                    leave = pillarLeave
                    pitStart = back
                    from = height
                    jump = land + stand
                }
                if !fits {
                    added = []
                    inputs = []
                    nextJump = .infinity
                    break
                }
                // Back to the ground: the far side of the last pit is reached before an early jump comes
                // down past the ground, and late enough that stepping off the last pillar falls in. After
                // a wait, jumping straight away lands in the pit.
                let down = descendTime(through: -from - t.snapTolerance)
                var lo = (leave - jump) + fallTime(from + t.snapTolerance) + 0.03
                if waits.last == true { lo = max(lo, down - (stands.last ?? 0) + 0.05) }
                let hi = max(lo, down - tol - 0.03)
                let reach = jump + Double.lerp(lo, hi, Double.lerp(0.2, 0.8, rng.unit()))
                let groundStart = rightEdge(at: reach) + t.pitInset
                pitIndices.append(obstacles.count + added.count)
                added.append(JumperObstacle(kind: .pit, x: pitStart, width: groundStart - pitStart))
                inputIndices.append(plan.count + inputs.count)
                inputs.append(.jump(at: jump))
                late.append(leave - jump)
                early.append(earlyLimit(short: jump + down - reach))
                nextJump = jump + descendTime(through: -from)
                nextDuck = nextJump
                run = JumperRun(pillars: pillarIndices, pits: pitIndices, inputs: inputIndices, stands: stands,
                                waits: waits, tolerance: tol, late: late, early: early)
            }
            // When it wouldn't be cleared in time, try a couple of short obstacles instead, then stop.
            if nextJump + t.finishMargin > duration {
                misses += 1
                if misses > 3 { break }
                continue
            }
            index += 1
            obstacles += added
            plan += inputs
            if let combo { combos.append(combo) }
            if let run { runs.append(run) }
            freeJump = nextJump
            freeDuck = nextDuck
            endedUnderBar = underBar
        }
        let finish = freeJump + t.finishMargin
        return JumperPuzzle(motion: motion, obstacles: obstacles, finishTime: finish, plan: plan, combos: combos,
                            runs: runs)
    }

    /// Plain, evenly spaced walls. Practically unreachable.
    private static func fallback(_ p: Params, leadIn: Double, duration: Double) -> JumperPuzzle {
        let t = tune
        let motion = JumperMotion(speed: p.speed)
        var obstacles: [JumperObstacle] = []
        var plan: [JumperInput] = []
        var jump = leadIn
        while jump + t.jumpDuration + t.finishMargin <= duration {
            obstacles.append(JumperObstacle(kind: .wall, x: t.playerX + motion.scroll(at: jump + t.jumpDuration / 2) - 0.3,
                                            width: 0.6))
            plan.append(.jump(at: jump))
            jump += t.jumpDuration + 0.4
        }
        return JumperPuzzle(motion: motion, obstacles: obstacles, finishTime: jump - 0.4 + t.finishMargin, plan: plan)
    }
}
