import Foundation

/// World units: one lane is 1 unit tall, the road is `width` units wide, and the player
/// stands at the fixed column `playerX`. Row 0 is the bottom (start) row.
enum RoadCrossingTuning {
    static let width = 7.0
    static let playerX = 3.5
    static let playerWidth = 0.75
    static let playerHitHalfWidth = 0.3
    /// Cars are this much shorter than drawn at each end.
    static let carInset = 0.1
    /// Seconds a hop takes. For the whole hop the player counts as being in the target row.
    static let hopTime = 0.16
    /// Reaction allowance used by the validation bot: it only hops when the next lane is clear
    /// for the hop plus this long.
    static let botReaction = 0.3
    /// Puzzles the bot can't finish within this many seconds are rejected.
    static let botTimeLimit = 25.0
}

struct RoadCrossingCar: Equatable {
    /// Left edge at time 0, in 0..<period.
    let start: Double
    let length: Double
}

struct RoadCrossingLane: Equatable {
    /// Safe rows have no traffic.
    let isSafe: Bool
    /// Signed speed in units/s (positive moves right).
    let speed: Double
    /// Traffic repeats every `period` units (≥ the road width) and wraps around.
    let period: Double
    let cars: [RoadCrossingCar]

    static let safe = RoadCrossingLane(isSafe: true, speed: 0, period: RoadCrossingTuning.width, cars: [])

    /// Left edge of `car` at time `t`, wrapped into 0..<period.
    func carX(_ car: RoadCrossingCar, at t: Double) -> Double {
        let x = (car.start + speed * t).truncatingRemainder(dividingBy: period)
        return x < 0 ? x + period : x
    }

    /// Whether any car hitbox overlaps the player's column at time `t`.
    func isBlocked(at t: Double) -> Bool {
        isBlocked(from: t, duration: 0)
    }

    /// Whether any car hitbox touches the player's column at any moment in `t...t+duration`.
    func isBlocked(from t: Double, duration: Double) -> Bool {
        guard !isSafe else { return false }
        let tune = RoadCrossingTuning.self
        let left = tune.playerX - tune.playerHitHalfWidth
        let right = tune.playerX + tune.playerHitHalfWidth
        let sweep = abs(speed) * duration
        for car in cars {
            let x = carX(car, at: t)
            var lo = x + tune.carInset
            var hi = x + car.length - tune.carInset
            if speed > 0 { hi += sweep } else { lo -= sweep }
            for k in -1...1 {
                let shift = Double(k) * period
                if lo + shift < right && hi + shift > left { return true }
            }
        }
        return false
    }

    /// Gaps between consecutive cars (including the wrap-around gap), in units.
    var gaps: [Double] {
        guard !cars.isEmpty else { return [] }
        let sorted = cars.sorted { $0.start < $1.start }
        return sorted.indices.map { i in
            let next = i + 1 < sorted.count ? sorted[i + 1].start : sorted[0].start + period
            return next - (sorted[i].start + sorted[i].length)
        }
    }

    /// Seconds a gap keeps the player's column clear as it passes.
    func clearTime(ofGap gap: Double) -> Double {
        let tune = RoadCrossingTuning.self
        return (gap + 2 * tune.carInset - 2 * tune.playerHitHalfWidth) / abs(speed)
    }
}

struct RoadCrossingPuzzle: Equatable {
    /// Bottom to top. The first and last rows are safe.
    let lanes: [RoadCrossingLane]
    /// Validation passes used (1 = first layout worked; > maxAttempts = fallback).
    let attempts: Int

    var rowCount: Int { lanes.count }
    var goalRow: Int { lanes.count - 1 }
}

enum RoadCrossingGenerator {
    struct Params: Equatable {
        var trafficLanes: Int
        var hasMiddleSafeRow: Bool
        var speed: ClosedRange<Double>
        var carLength: ClosedRange<Double>
        /// Guaranteed clear time beyond the hop at the player's column for every gap.
        var gapMargin: Double
        /// Random extra gap length in units.
        var extraGap: ClosedRange<Double>
    }

    // MARK: - Tuning table (one row per difficulty tier)

    /// Per-tier settings. Edit here to tune.
    /// - lanes: traffic lanes (the start and goal rows, and the optional middle safe row, come on top)
    /// - middle: whether there is a safe row halfway
    /// - speed: car speed range in units/s (each lane picks one speed)
    /// - car: car length range in units
    /// - margin: guaranteed clear time beyond the hop at the player's column for every gap (s)
    /// - extra: random extra gap length on top of the minimum (units)
    static func params(for tier: Tier) -> Params {
        //               lanes  middle  speed       car         margin  extra
        tier.pick(
            /* tier 1 */ Params(trafficLanes: 7, hasMiddleSafeRow: true, speed: 1.5...3.0, carLength: 1.0...2.0,
                                gapMargin: 0.9, extraGap: 0...2.15),
            /* tier 2 */ Params(trafficLanes: 7, hasMiddleSafeRow: false, speed: 1.7...3.3, carLength: 1.0...2.15,
                                gapMargin: 0.9, extraGap: 0...1.95),
            /* tier 3 */ Params(trafficLanes: 8, hasMiddleSafeRow: false, speed: 1.8...3.5, carLength: 1.0...2.3,
                                gapMargin: 0.8, extraGap: 0...1.75),
            /* tier 4 */ Params(trafficLanes: 9, hasMiddleSafeRow: false, speed: 2.0...3.8, carLength: 1.0...2.4,
                                gapMargin: 0.7, extraGap: 0...1.5)
        )
    }

    static func params(difficulty: Double) -> Params {
        params(for: Tier(difficulty: difficulty))
    }

    static let maxAttempts = 200

    static func generate(difficulty: Double, rng: inout SeededRNG) -> RoadCrossingPuzzle {
        let p = params(difficulty: difficulty)
        var lanes = makeLanes(p, rng: &rng)
        for attempt in 1...maxAttempts {
            let candidate = RoadCrossingPuzzle(lanes: lanes, attempts: attempt)
            let result = RoadCrossingBot.run(candidate, dt: 1.0 / 120)
            if result.won { return candidate }
            // Repair: re-roll the traffic lanes around where the bot got stuck or hit.
            var rows = Array(result.row...min(result.row + 2, lanes.count - 1)).filter { !lanes[$0].isSafe }
            // Out of time on (or hopping into) a safe row: the slow part was behind, so re-roll the
            // two traffic lanes below instead (otherwise nothing would change and the loop would repeat).
            if rows.isEmpty {
                rows = Array((0..<result.row).reversed().filter { !lanes[$0].isSafe }.prefix(2))
            }
            for row in rows {
                let speed = Double.lerp(p.speed.lowerBound, p.speed.upperBound, rng.unit())
                lanes[row] = makeLane(speed: speed * (lanes[row].speed < 0 ? -1 : 1), p, rng: &rng)
            }
        }
        // Fallback: sparse, slow traffic (single short car per lane). Practically unreachable.
        let fallback = [RoadCrossingLane.safe]
            + (0..<p.trafficLanes).map { i in
                RoadCrossingLane(isSafe: false, speed: i.isMultiple(of: 2) ? 1.5 : -1.5, period: 12,
                                 cars: [RoadCrossingCar(start: Double(i) * 1.7, length: 1)])
            }
            + [RoadCrossingLane.safe]
        return RoadCrossingPuzzle(lanes: fallback, attempts: maxAttempts + 1)
    }

    private static func makeLanes(_ p: Params, rng: inout SeededRNG) -> [RoadCrossingLane] {
        var lanes: [RoadCrossingLane] = [.safe]
        var previousDirection: Double = rng.chance(0.5) ? 1 : -1
        let middle = p.trafficLanes / 2
        for i in 0..<p.trafficLanes {
            if p.hasMiddleSafeRow && i == middle { lanes.append(.safe) }
            // Mostly alternate directions, sometimes repeat.
            let direction = rng.chance(0.7) ? -previousDirection : previousDirection
            previousDirection = direction
            let speed = Double.lerp(p.speed.lowerBound, p.speed.upperBound, rng.unit())
            lanes.append(makeLane(speed: speed * direction, p, rng: &rng))
        }
        lanes.append(.safe)
        return lanes
    }

    /// Minimum gap (units) so the player's column stays clear for `hopTime + gapMargin`.
    static func minimumGap(speed: Double, gapMargin: Double) -> Double {
        let tune = RoadCrossingTuning.self
        return abs(speed) * (tune.hopTime + gapMargin) + 2 * tune.playerHitHalfWidth - 2 * tune.carInset
    }

    private static func makeLane(speed: Double, _ p: Params, rng: inout SeededRNG) -> RoadCrossingLane {
        let minGap = minimumGap(speed: speed, gapMargin: p.gapMargin)
        var cars: [RoadCrossingCar] = []
        var cursor = 0.0
        // Lay out car + gap pairs until the loop is at least a screen wide (and has 2+ cars).
        while cursor < RoadCrossingTuning.width + 1 || cars.count < 2 {
            let length = Double.lerp(p.carLength.lowerBound, p.carLength.upperBound, rng.unit())
            let gap = minGap + Double.lerp(p.extraGap.lowerBound, p.extraGap.upperBound, rng.unit())
            cars.append(RoadCrossingCar(start: cursor, length: length))
            cursor += length + gap
        }
        let period = cursor
        let offset = rng.unit() * period
        let shifted = cars.map { car in
            RoadCrossingCar(start: (car.start + offset).truncatingRemainder(dividingBy: period), length: car.length)
        }
        return RoadCrossingLane(isSafe: false, speed: speed, period: period, cars: shifted)
    }
}

/// "Waits for a gap" player: hops when the next row stays clear for the hop plus a reaction
/// allowance and (like a person) glances one lane further so it doesn't hop into a lane it
/// can't leave. Used to validate puzzles and in tests.
enum RoadCrossingBot {
    struct Result {
        var won: Bool
        var time: Double
        /// Row the bot ended on (where it was hit, or stuck when time ran out).
        var row: Int
    }

    static func run(_ puzzle: RoadCrossingPuzzle, dt: Double,
                    reaction: Double = RoadCrossingTuning.botReaction,
                    timeLimit: Double = RoadCrossingTuning.botTimeLimit) -> Result {
        var model = RoadCrossingModel(puzzle: puzzle)
        while model.outcome == .playing && model.time < timeLimit {
            if shouldHop(model, reaction: reaction) { model.hop() }
            model.step(dt: dt)
        }
        return Result(won: model.outcome == .won, time: model.time, row: model.row)
    }

    /// Returns the completion time, or nil if the bot was hit or ran out of time.
    static func solve(_ puzzle: RoadCrossingPuzzle, dt: Double,
                      reaction: Double = RoadCrossingTuning.botReaction,
                      timeLimit: Double = RoadCrossingTuning.botTimeLimit) -> Double? {
        let result = run(puzzle, dt: dt, reaction: reaction, timeLimit: timeLimit)
        return result.won ? result.time : nil
    }

    /// How far ahead (s) the bot looks for an opening in the lane after next.
    static let lookahead = 2.5

    static func shouldHop(_ model: RoadCrossingModel, reaction: Double) -> Bool {
        guard !model.isHopping, model.row < model.puzzle.goalRow else { return false }
        let lanes = model.puzzle.lanes
        let t = model.time
        let need = RoadCrossingTuning.hopTime + reaction
        let target = model.row + 1
        guard !lanes[target].isBlocked(from: t, duration: need) else { return false }
        // About to be hit where we stand: go now.
        if lanes[model.row].isBlocked(from: t, duration: need) { return true }
        // Target is a safe row (or the goal): always fine.
        if lanes[target].isSafe || target == model.puzzle.goalRow || lanes[target + 1].isSafe { return true }
        // Look one lane further, like a person would: only commit if the lane after next
        // opens up while the target lane is still clear.
        var next = t + RoadCrossingTuning.hopTime + 0.1
        while next < t + lookahead {
            if lanes[target].isBlocked(from: t, duration: next - t) { return false }
            if !lanes[target + 1].isBlocked(from: next, duration: need) { return true }
            next += 0.05
        }
        return true  // the target lane stays clear for a long time
    }
}
