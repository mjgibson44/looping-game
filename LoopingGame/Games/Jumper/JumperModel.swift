import Foundation

/// Side-scrolling jumper simulation. Deterministic for a given sequence of `step(dt:)` and inputs.
///
/// In Infinite the course is endless (`JumperEndless`): stretches are laid out ahead of the player and
/// dropped once they're behind, there's no finish, and the run ends only when the player is hit or falls.
struct JumperModel {
    enum Outcome: Equatable {
        case playing, won, lost
    }

    /// The player's path through the air from take-off (or from stepping off an edge).
    struct Flight: Equatable {
        let start: Double
        let height: Double
        /// Upward speed at `start`.
        let velocity: Double
        /// A fast fall drops at a fixed speed instead of under gravity.
        let isFastFall: Bool

        func height(at t: Double) -> Double {
            let dt = t - start
            return isFastFall ? height - JumperTuning.fastFallSpeed * dt
                              : height + velocity * dt - JumperTuning.gravity * dt * dt / 2
        }

        func isRising(at t: Double) -> Bool {
            !isFastFall && velocity - JumperTuning.gravity * (t - start) > 0
        }
    }

    /// The course held now. On an endless course it's the stretches near the player (in world time and
    /// x), so indices into its obstacles (`hitObstacleIndex`) shift as the course behind is dropped.
    private(set) var puzzle: JumperPuzzle
    /// The endless course's generator (nil for a level).
    private(set) var endless: JumperEndless?
    private(set) var time: Double = 0
    /// Height of the player's feet above the ground.
    private(set) var playerBottom: Double = 0
    private(set) var flight: Flight?
    /// A tap on Duck ducks until this time (`JumperTuning.duckDuration` after the tap).
    /// Holding the button doesn't extend it, and a new duck can't start until it ends.
    private(set) var duckEndTime: Double?
    /// When Jump was last tapped in the air. Within `JumperTuning.jumpBuffer` of landing, the player
    /// jumps again as soon as it lands.
    private(set) var bufferedJump: Double?
    private(set) var outcome: Outcome = .playing
    private(set) var hitObstacleIndex: Int?
    /// Obstacles before this index are behind the player for good (the world only scrolls forward).
    private var firstNear = 0
    /// Walls, bars, ceilings and pits the player has got past (platforms are floors and don't count).
    /// The score in Infinite.
    private(set) var cleared = 0
    /// Obstacles before this index have been counted in `cleared`.
    private var clearedIndex = 0

    init(puzzle: JumperPuzzle) {
        self.puzzle = puzzle
    }

    /// An endless course from `seed`. `tierAt` gives the tier after so many seconds of play
    /// (`MiniGameContext.tier(at:)`), and `overdriveAt` the steps past tier 6 (`InfiniteRamp.overdrive`);
    /// each stretch takes them from the moment it starts.
    init(endlessSeed seed: UInt64, tierAt: @escaping (Double) -> Tier, overdriveAt: @escaping (Double) -> Double) {
        var endless = JumperEndless(seed: seed, tierAt: tierAt, overdriveAt: overdriveAt)
        let first = endless.next()
        puzzle = JumperPuzzle(motion: first.motion, obstacles: first.obstacles, finishTime: .infinity, plan: first.plan)
        self.endless = endless
        extendCourse()
    }

    var isEndless: Bool { endless != nil }
    var scroll: Double { endless?.scroll(at: time) ?? puzzle.scroll(at: time) }
    var progress: Double { isEndless ? 0 : min(1, max(0, time / puzzle.finishTime)) }
    var isAirborne: Bool { flight != nil }
    var isDucking: Bool {
        guard !isAirborne else { return false }
        return isDuckActive
    }

    var playerVisualHeight: Double { isDucking ? JumperTuning.duckHeight : JumperTuning.standHeight }
    var playerHitHeight: Double { isDucking ? JumperTuning.duckHitHeight : JumperTuning.standHitHeight }

    /// Jumps from where the player stands. In the air, the tap is remembered for a moment and the
    /// player jumps on landing (so a tap just before touching down isn't lost).
    mutating func jump() {
        guard outcome == .playing else { return }
        if isAirborne {
            bufferedJump = time
            return
        }
        takeOff()
    }

    private mutating func takeOff() {
        flight = Flight(start: time, height: playerBottom, velocity: JumperTuning.jumpSpeed, isFastFall: false)
        duckEndTime = nil  // jumping cancels a duck
        bufferedJump = nil
    }

    /// The duck timer is running (the player may still be fast-falling into it).
    private var isDuckActive: Bool { duckEndTime.map { time < $0 } ?? false }

    /// One fixed-length duck per tap. Ignored while a duck is already running.
    mutating func duck() {
        guard outcome == .playing, !isDuckActive else { return }
        if isAirborne {
            // Duck responds instantly even mid-jump: drop straight down.
            flight = Flight(start: time, height: playerBottom, velocity: 0, isFastFall: true)
        }
        bufferedJump = nil
        duckEndTime = time + JumperTuning.duckDuration
    }

    /// Button-style input: a press ducks, a release does nothing (ducks can't be held).
    mutating func setDuck(_ pressed: Bool) {
        if pressed { duck() }
    }

    mutating func step(dt: Double) {
        guard outcome == .playing else { return }
        let t = JumperTuning.self
        time += dt
        let obstacles = puzzle.obstacles
        let behind = span.left - 1
        while firstNear < obstacles.count, obstacles[firstNear].x + obstacles[firstNear].width < behind {
            firstNear += 1
        }
        let previous = playerBottom
        if let flight {
            playerBottom = flight.height(at: time)
            if !flight.isRising(at: time), let floor = support(from: previous), playerBottom <= floor {
                playerBottom = floor
                self.flight = nil
                if let pressed = bufferedJump, time - pressed <= t.jumpBuffer + 1e-9 { takeOff() }
                bufferedJump = nil
            }
        } else if let floor = support(from: previous), floor >= playerBottom - 1e-9 {
            playerBottom = floor  // still on the floor (or up a small lip)
        } else {
            // Walked off an edge: start falling.
            flight = Flight(start: time, height: playerBottom, velocity: 0, isFastFall: false)
        }
        if let index = collidingObstacle() {
            hitObstacleIndex = index
            outcome = .lost
            return
        }
        if playerBottom < -t.fallDepth {
            hitObstacleIndex = obstacles.firstIndex { $0.kind == .pit && overlaps($0, inset: 0) }
            outcome = .lost
            return
        }
        let left = span.left
        while clearedIndex < obstacles.count, obstacles[clearedIndex].x + obstacles[clearedIndex].width < left {
            if obstacles[clearedIndex].kind != .platform { cleared += 1 }
            clearedIndex += 1
        }
        if isEndless {
            extendCourse()
        } else if time >= puzzle.finishTime {
            outcome = .won
        }
    }

    /// Endless course: lays out stretches until the course runs `JumperEndless.ahead` seconds past now,
    /// and drops the obstacles (and planned inputs) already behind the player.
    private mutating func extendCourse() {
        guard var endless, endless.endTime < time + JumperEndless.ahead else { return }
        let drop = min(firstNear, clearedIndex)
        var obstacles = Array(puzzle.obstacles[drop...])
        firstNear -= drop
        clearedIndex -= drop
        var plan = puzzle.plan.filter { $0.time >= time - 1 }
        while endless.endTime < time + JumperEndless.ahead {
            let stretch = endless.next()
            obstacles += stretch.obstacles
            plan += stretch.plan
        }
        endless.dropSegments(before: time)
        self.endless = endless
        puzzle = JumperPuzzle(motion: puzzle.motion, obstacles: obstacles, finishTime: .infinity, plan: plan)
    }

    /// The player's hitbox, left and right, in world x.
    private var span: (left: Double, right: Double) {
        let t = JumperTuning.self
        let x = t.playerX + scroll
        return (x - t.playerHitHalfWidth, x + t.playerHitHalfWidth)
    }

    private func overlaps(_ obstacle: JumperObstacle, inset: Double) -> Bool {
        let (left, right) = span
        return obstacle.x + inset < right && obstacle.x + obstacle.width - inset > left
    }

    /// Whether the player's whole hitbox is over the open part of a pit.
    private func isOverPit(_ pit: JumperObstacle) -> Bool {
        let (left, right) = span
        let inset = JumperTuning.pitInset
        return left > pit.x + inset && right < pit.x + pit.width - inset
    }

    /// The highest floor under the player that a player whose feet were at `height` can stand on
    /// (tops up to `snapTolerance` above it), or nil over a pit.
    private func support(from height: Double) -> Double? {
        let reach = height + JumperTuning.snapTolerance
        let obstacles = puzzle.obstacles
        let right = span.right
        var overPit = false
        var platform: Double? = nil
        var index = firstNear
        while index < obstacles.count, obstacles[index].x < right {
            let obstacle = obstacles[index]
            if obstacle.kind == .pit, isOverPit(obstacle) {
                overPit = true
            } else if obstacle.kind == .platform, obstacle.height <= reach, overlaps(obstacle, inset: 0) {
                platform = max(platform ?? obstacle.height, obstacle.height)
            }
            index += 1
        }
        let ground: Double? = 0 <= reach && !overPit ? 0 : nil
        guard let platform else { return ground }
        return max(platform, ground ?? platform)
    }

    /// Index of an obstacle whose hitbox overlaps the player's, if any.
    func collidingObstacle() -> Int? {
        let t = JumperTuning.self
        let (_, right) = span
        let bottom = playerBottom
        let top = bottom + playerHitHeight
        let obstacles = puzzle.obstacles
        var index = firstNear
        while index < obstacles.count {
            let obstacle = obstacles[index]
            if obstacle.x + t.hitInset > right { break }  // obstacles are sorted by x
            switch obstacle.kind {
            case .wall:
                if overlaps(obstacle, inset: t.hitInset), bottom < obstacle.height - t.wallForgiveness { return index }
            case .platform:
                if overlaps(obstacle, inset: t.hitInset), bottom < obstacle.height - t.snapTolerance { return index }
            case .high, .ceiling:
                if overlaps(obstacle, inset: t.hitInset), top > obstacle.height + t.hangingForgiveness { return index }
            case .pit:
                // Down in the pit and reaching its far side.
                if bottom < -t.snapTolerance, overlaps(obstacle, inset: 0), !isOverPit(obstacle) { return index }
            }
            index += 1
        }
        return nil
    }
}

/// Lays out an endless Jumper course (Infinite) one stretch of about `JumperGenerator.stretchDuration`
/// seconds at a time, each from the seed and the stretch's index (never the system RNG), at the tier of
/// the moment it starts (and, past tier 6, its overdrive). The world scrolls by time alone, so that
/// moment is known when the stretch is laid out. Each stretch runs at its own steady speed
/// (`JumperGenerator.endlessParams`), which past tier 6 creeps up a stretch at a time until
/// `JumperGenerator.endlessCeiling`.
///
/// A stretch starts where the one before ends: `finishMargin` after the player is clear of its last
/// obstacle, so the player is on the ground with nothing near, just as at the start of a level. Its
/// first action is due `leadIn` later (more if the last duck could still be running), so each stretch
/// is checked on its own by the generator's fairness checks and holds up joined to the one before.
struct JumperEndless {
    /// Seconds from the start of a stretch (after the first) to its first action.
    static let leadIn = 0.15
    /// The course is laid out at least this many seconds past now (the view shows well under one).
    static let ahead = 1.5

    struct Segment: Equatable {
        /// World time and scroll where the stretch starts.
        let startTime: Double
        let startScroll: Double
        let speed: Double
        let tier: Tier
        /// Steps past tier 6 the stretch was laid out at.
        let overdrive: Double
    }

    let seed: UInt64
    let tierAt: (Double) -> Tier
    let overdriveAt: (Double) -> Double
    /// Stretches laid out so far.
    private(set) var count = 0
    /// The stretches' speeds, in time order. Those wholly past are dropped.
    private(set) var segments: [Segment] = []
    /// World time and scroll where the course laid out so far ends.
    private(set) var endTime = 0.0
    private(set) var endScroll = 0.0
    /// World time at which the last planned duck has run out.
    private(set) var duckFree = -Double.infinity

    init(seed: UInt64, tierAt: @escaping (Double) -> Tier, overdriveAt: @escaping (Double) -> Double) {
        self.seed = seed
        self.tierAt = tierAt
        self.overdriveAt = overdriveAt
    }

    /// The seed for stretch `index`.
    static func stretchSeed(_ seed: UInt64, index: Int) -> UInt64 {
        var mix = SeededRNG(seed: seed &+ UInt64(index + 1) &* 0xD1B5_4A32_D192_ED03)
        return mix.next()
    }

    /// Seconds from the start of the next stretch to its first action: a level's lead-in for the first,
    /// and for the rest at least long enough that a duck still running from the stretch before (tapped
    /// up to the timing tolerance late) has ended, the same gap a level keeps between two ducks.
    var nextLeadIn: Double {
        guard count > 0 else { return JumperTuning.leadIn }
        return max(Self.leadIn, duckFree - endTime + 2 * JumperGenerator.timingTolerance + 0.03)
    }

    /// Lays out the next stretch, in world time and x.
    mutating func next() -> JumperPuzzle {
        let tier = tierAt(endTime)
        let overdrive = overdriveAt(endTime)
        var rng = SeededRNG(seed: Self.stretchSeed(seed, index: count))
        let local = JumperGenerator.stretch(for: tier, overdrive: overdrive, leadIn: nextLeadIn, rng: &rng)
        let (start, offset) = (endTime, endScroll)
        segments.append(Segment(startTime: start, startScroll: offset, speed: local.speed, tier: tier,
                                overdrive: overdrive))
        if let duck = local.plan.last(where: \.isDuck) {
            duckFree = start + duck.time + JumperTuning.duckDuration
        }
        endTime += local.finishTime
        endScroll += local.scroll(at: local.finishTime)
        count += 1
        let obstacles = local.obstacles.map {
            JumperObstacle(kind: $0.kind, x: $0.x + offset, width: $0.width, height: $0.height)
        }
        return JumperPuzzle(motion: local.motion, obstacles: obstacles, finishTime: endTime,
                            plan: local.plan.map { $0.shifted(by: start) })
    }

    func segment(at t: Double) -> Segment? {
        segments.last { $0.startTime <= t } ?? segments.first
    }

    func scroll(at t: Double) -> Double {
        guard let s = segment(at: t) else { return 0 }
        return s.startScroll + s.speed * (t - s.startTime)
    }

    func speed(at t: Double) -> Double { segment(at: t)?.speed ?? 0 }

    mutating func dropSegments(before t: Double) {
        while segments.count > 1, segments[1].startTime <= t { segments.removeFirst() }
    }
}
