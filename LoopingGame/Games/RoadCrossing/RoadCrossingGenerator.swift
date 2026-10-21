import Foundation

/// World units: one lane is 1 unit tall and the road is `width` units wide, split into one
/// column per unit. The player hops forward and sideways between cell centres and starts in the
/// middle column, at x = `playerX`. Row 0 is the bottom (start) row.
enum RoadCrossingTuning {
    static let width = 7.0
    static let columns = 7
    static let startColumn = 3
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
    /// Width of the bonus diamond, and seconds it adds when the player touches it.
    static let bonusWidth = 0.6
    static let bonusSeconds = 2.0

    /// Centre x of a column.
    static func x(ofColumn column: Int) -> Double { Double(column) + 0.5 }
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
    /// A bonus diamond riding along with the traffic in place of a car (at most one lane has one).
    var bonus: RoadCrossingCar?

    static let safe = RoadCrossingLane(isSafe: true, speed: 0, period: RoadCrossingTuning.width, cars: [])

    /// Left edge of `car` at time `t`, wrapped into 0..<period.
    func carX(_ car: RoadCrossingCar, at t: Double) -> Double {
        let x = (car.start + speed * t).truncatingRemainder(dividingBy: period)
        return x < 0 ? x + period : x
    }

    /// Whether any car hitbox overlaps a player standing at `x` at time `t`.
    func isBlocked(at t: Double, x playerX: Double = RoadCrossingTuning.playerX) -> Bool {
        isBlocked(from: t, duration: 0, x: playerX)
    }

    /// Whether any car hitbox touches a player standing at `x` at any moment in `t...t+duration`.
    func isBlocked(from t: Double, duration: Double, x playerX: Double = RoadCrossingTuning.playerX) -> Bool {
        guard !isSafe else { return false }
        let tune = RoadCrossingTuning.self
        let left = playerX - tune.playerHitHalfWidth
        let right = playerX + tune.playerHitHalfWidth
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

    /// Whether the bonus diamond touches a player standing at `x` at time `t`.
    func touchesBonus(at t: Double, x playerX: Double) -> Bool {
        guard let bonus else { return false }
        let left = carX(bonus, at: t)
        let half = RoadCrossingTuning.playerHitHalfWidth
        return (-1...1).contains { k in
            let shift = Double(k) * period
            return left + shift < playerX + half && left + bonus.length + shift > playerX - half
        }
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
    /// The lane carrying the bonus diamond, if this round has one.
    var bonusRow: Int? { lanes.firstIndex { $0.bonus != nil } }
}

enum RoadCrossingGenerator {
    struct Params: Equatable {
        var trafficLanes: Int
        /// A safe row to rest on after every this many traffic lanes (0 for none).
        var safeEvery: Int
        var speed: ClosedRange<Double>
        var carLength: ClosedRange<Double>
        /// Guaranteed clear time beyond the hop at the player's column for every gap.
        var gapMargin: Double
        /// Random extra gap length in units.
        var extraGap: ClosedRange<Double>
        /// Chance the round has a bonus diamond riding in one lane.
        var bonusChance: Double
    }

    // MARK: - Tuning table (one row per difficulty tier)

    /// Per-tier settings. Edit here to tune.
    /// - lanes: traffic lanes (the start and goal rows, and the safe rows between, come on top);
    ///   long roads scroll, with the view following the player
    /// - safe: a safe row after every this many traffic lanes (0: none, so no resting on high tiers)
    /// - speed: car speed range in units/s (each lane picks one speed)
    /// - car: car length range in units
    /// - margin: guaranteed clear time beyond the hop at the player's column for every gap (s)
    /// - extra: random extra gap length on top of the minimum (units)
    /// - bonus: chance the round has a bonus diamond in one lane
    static func params(for tier: Tier) -> Params {
        //               lanes  safe  speed       car         margin  extra    bonus
        tier.pick(
            /* tier 1 */ Params(trafficLanes: 8, safeEvery: 4, speed: 1.54...2.97, carLength: 1.0...2.0,
                                gapMargin: 1.0, extraGap: 0...2.3, bonusChance: 0.5),
            /* tier 2 */ Params(trafficLanes: 10, safeEvery: 5, speed: 1.65...3.3, carLength: 1.0...2.2,
                                gapMargin: 0.9, extraGap: 0...2.15, bonusChance: 0.5),
            /* tier 3 */ Params(trafficLanes: 11, safeEvery: 6, speed: 1.87...3.63, carLength: 1.0...2.35,
                                gapMargin: 0.9, extraGap: 0...1.95, bonusChance: 0.5),
            /* tier 4 */ Params(trafficLanes: 13, safeEvery: 0, speed: 1.98...3.85, carLength: 1.0...2.5,
                                gapMargin: 0.85, extraGap: 0...2.4, bonusChance: 0.5),
            /* tier 5 */ Params(trafficLanes: 14, safeEvery: 0, speed: 2.2...4.18, carLength: 1.0...2.6,
                                gapMargin: 0.85, extraGap: 0...2.2, bonusChance: 0.5),
            /* tier 6 */ Params(trafficLanes: 14, safeEvery: 0, speed: 2.31...4.29, carLength: 1.0...2.7,
                                gapMargin: 0.85, extraGap: 0...2.5, bonusChance: 0.5)
        )
    }

    static func params(difficulty: Double) -> Params {
        params(for: Tier(difficulty: difficulty))
    }

    static let maxAttempts = 200

    /// With `bonuses` off (no time bank to pay into) no car is swapped for a bonus diamond.
    static func generate(difficulty: Double, rng: inout SeededRNG, bonuses: Bool = true) -> RoadCrossingPuzzle {
        let p = params(difficulty: difficulty)
        var lanes = makeLanes(p, rng: &rng)
        for attempt in 1...maxAttempts {
            let candidate = RoadCrossingPuzzle(lanes: lanes, attempts: attempt)
            let result = RoadCrossingBot.run(candidate, dt: 1.0 / 120)
            if result.won { return bonuses ? addingBonus(to: candidate, chance: p.bonusChance, rng: &rng) : candidate }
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

    /// Sometimes swaps one car for a bonus diamond (in a lane with at least two cars). The diamond
    /// only takes traffic away, but the puzzle is checked again so the guarantee still holds.
    private static func addingBonus(to puzzle: RoadCrossingPuzzle, chance: Double,
                                    rng: inout SeededRNG) -> RoadCrossingPuzzle {
        guard rng.chance(chance) else { return puzzle }
        let candidates = puzzle.lanes.indices.filter { puzzle.lanes[$0].cars.count >= 2 }
        guard !candidates.isEmpty else { return puzzle }
        let row = candidates[Int(rng.unit() * Double(candidates.count))]
        let lane = puzzle.lanes[row]
        let index = Int(rng.unit() * Double(lane.cars.count))
        let car = lane.cars[index]
        let width = RoadCrossingTuning.bonusWidth
        var start = (car.start + (car.length - width) / 2).truncatingRemainder(dividingBy: lane.period)
        if start < 0 { start += lane.period }
        var cars = lane.cars
        cars.remove(at: index)
        var lanes = puzzle.lanes
        lanes[row] = RoadCrossingLane(isSafe: false, speed: lane.speed, period: lane.period, cars: cars,
                                      bonus: RoadCrossingCar(start: start, length: width))
        let withBonus = RoadCrossingPuzzle(lanes: lanes, attempts: puzzle.attempts)
        return RoadCrossingBot.solve(withBonus, dt: 1.0 / 120) != nil ? withBonus : puzzle
    }

    private static func makeLanes(_ p: Params, rng: inout SeededRNG) -> [RoadCrossingLane] {
        var lanes: [RoadCrossingLane] = [.safe]
        var previousDirection: Double = rng.chance(0.5) ? 1 : -1
        for i in 0..<p.trafficLanes {
            if p.safeEvery > 0, i > 0, i.isMultiple(of: p.safeEvery) { lanes.append(.safe) }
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

/// "Waits for a gap" player that only ever hops forward: hops when the next row stays clear for the hop plus a reaction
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
            if shouldHop(model, reaction: reaction) { model.move(.forward) }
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
        guard !model.isMoving, model.row < model.puzzle.goalRow else { return false }
        let lanes = model.puzzle.lanes
        let t = model.time
        let x = model.playerX
        let need = RoadCrossingTuning.hopTime + reaction
        let target = model.row + 1
        guard !lanes[target].isBlocked(from: t, duration: need, x: x) else { return false }
        // About to be hit where we stand: go now.
        if lanes[model.row].isBlocked(from: t, duration: need, x: x) { return true }
        // Target is a safe row (or the goal): always fine.
        if lanes[target].isSafe || target == model.puzzle.goalRow || lanes[target + 1].isSafe { return true }
        // Look one lane further, like a person would: only commit if the lane after next
        // opens up while the target lane is still clear.
        var next = t + RoadCrossingTuning.hopTime + 0.1
        while next < t + lookahead {
            if lanes[target].isBlocked(from: t, duration: next - t, x: x) { return false }
            if !lanes[target + 1].isBlocked(from: next, duration: need, x: x) { return true }
            next += 0.05
        }
        return true  // the target lane stays clear for a long time
    }
}
