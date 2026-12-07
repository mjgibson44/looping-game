import Foundation

/// A row of columns scrolling past. You ride on the column you're on and move it up and down;
/// at each edge it has to be level with the next column.
struct LedgesPuzzle: Equatable {
    /// Each column's height, in levels (0 is the lowest). You start on column 0.
    let heights: [Int]
    /// Heights run 0..<levels.
    let levels: Int
    /// Seconds between edges: how long each column takes to scroll past.
    let columnTime: Double
    /// Seconds on the first column before its edge arrives.
    var leadIn: Double = LedgesTuning.leadIn
    /// Where the course splits in two, if it does (from tier 4).
    var fork: LedgesFork?

    /// Time at which the edge after column `index` reaches you.
    func edgeTime(after index: Int) -> Double { leadIn + Double(index) * columnTime }

    /// When the last edge has been crossed and the round is won.
    var finishTime: Double { edgeTime(after: heights.count - 2) + LedgesTuning.finishTail }

    /// The levels column `index` can be moved through: all of them, or one lane's at a fork.
    /// `dead` picks the dead-end lane.
    func levelRange(of index: Int, dead: Bool = false) -> ClosedRange<Int> {
        guard let fork, fork.contains(index) else { return 0...(levels - 1) }
        return fork.isUpper(dead: dead) ? fork.upperBottom...(levels - 1) : 0...fork.lowerTop
    }
}

/// A split in the course: from `column` it runs in two lanes, one low and one high, with a gap
/// between them. Your height at the edge into `column` picks the lane. The route in `heights` is
/// the lane that goes on; the other has one column (`deadHeight`) and then a wall.
struct LedgesFork: Equatable {
    /// The first column after the split.
    let column: Int
    /// The dead-end lane's one column.
    let deadHeight: Int
    let deadIsUpper: Bool
    /// The low lane runs 0...lowerTop, the high lane upperBottom...levels-1.
    let lowerTop: Int
    let upperBottom: Int

    /// Where the dead-end lane's wall stands. The lane that goes on stays in its lane up to here.
    var wallColumn: Int { column + 1 }

    func contains(_ index: Int) -> Bool { (column...wallColumn).contains(index) }

    /// Whether a lane is the high one.
    func isUpper(dead: Bool) -> Bool { dead == deadIsUpper }
}

enum LedgesTuning {
    /// Seconds on the first column before its edge arrives (from tier 3; the first tiers give longer
    /// to get oriented, see `LedgesGenerator.Settings.leadIn`).
    static let leadIn = 0.5
    /// Edges at the start where the next column is already level, so there's a moment to get ready.
    static let freeEdges = 2
    /// Seconds after stepping onto the last column before the round is won.
    static let finishTail = 0.3
    /// Seconds the platform takes to slide to a new level (drawing only).
    static let moveTime = 0.08
}

enum LedgesGenerator {
    struct Settings: Equatable {
        let levels: Int
        /// Columns after the free lead-up (the course has `freeEdges` more).
        let columns: Int
        let columnTime: Double
        /// Largest change in height from one column to the next.
        let maxStep: Int
        /// Chance the next column is the same height (leave it where it is).
        let sameChance: Double
        /// Seconds on the first column before its edge arrives.
        var leadIn: Double = LedgesTuning.leadIn
        /// Whether the course splits once, with one lane hitting a dead end.
        var fork = false
    }

    // MARK: - Tuning table (one row per difficulty tier)

    /// Per-tier settings. Edit here to tune. Every round ends within the reward minus 3 seconds.
    /// The first two tiers start with a longer ride on the first column, so there's time to see what's
    /// coming, and scroll a little slower. From tier 4 the course splits once, in its second half.
    static func settings(for tier: Tier) -> Settings {
        //               levels  columns  seconds/column  max step  same
        tier.pick(
            /* tier 1 */ Settings(levels: 5, columns: 8, columnTime: 0.66, maxStep: 2, sameChance: 0.15, leadIn: 1.3),
            /* tier 2 */ Settings(levels: 5, columns: 9, columnTime: 0.58, maxStep: 2, sameChance: 0.15, leadIn: 1.0),
            /* tier 3 */ Settings(levels: 5, columns: 10, columnTime: 0.53, maxStep: 2, sameChance: 0.12),
            /* tier 4 */ Settings(levels: 6, columns: 11, columnTime: 0.5, maxStep: 2, sameChance: 0.12, fork: true),
            /* tier 5 */ Settings(levels: 6, columns: 12, columnTime: 0.47, maxStep: 2, sameChance: 0.1, fork: true),
            /* tier 6 */ Settings(levels: 6, columns: 13, columnTime: 0.44, maxStep: 2, sameChance: 0.08, fork: true)
        )
    }

    static func settings(difficulty: Double) -> Settings {
        settings(for: Tier(difficulty: difficulty))
    }

    static func make(difficulty: Double, rng: inout SeededRNG) -> LedgesPuzzle {
        let s = settings(difficulty: difficulty)
        let count = s.columns + LedgesTuning.freeEdges
        // A fork goes in the second half, with a normal column on either side of it: one before it, at
        // a height between the lanes, and at least one after the lanes join again, which starts at a
        // height in the lane that goes on.
        var forkColumn: Int?
        var deadIsUpper = false
        if s.fork {
            let first = max(LedgesTuning.freeEdges + 3, count / 2)
            forkColumn = Int.random(in: first...(count - 3), using: &rng)
            deadIsUpper = rng.chance(0.5)
        }
        let lowerTop = s.levels / 2 - 2, upperBottom = s.levels / 2 + 1
        /// The levels the route's column `index` must sit in.
        func range(_ index: Int) -> ClosedRange<Int> {
            guard let forkColumn else { return 0...(s.levels - 1) }
            if index == forkColumn - 1 { return (lowerTop + 1)...(upperBottom - 1) }
            // The lane's two columns, and the first one after it: you reach that from inside the lane.
            if (forkColumn...(forkColumn + 2)).contains(index) {
                return deadIsUpper ? 0...lowerTop : upperBottom...(s.levels - 1)
            }
            return 0...(s.levels - 1)
        }
        func steps(from previous: Int, into range: ClosedRange<Int>) -> [Int] {
            (1...s.maxStep).flatMap { [previous - $0, previous + $0] }.filter { range.contains($0) }
        }

        // A level lead-up, then the course proper.
        var heights = Array(repeating: Int.random(in: 1..<(s.levels - 1), using: &rng), count: LedgesTuning.freeEdges + 1)
        for index in heights.count..<count {
            let previous = heights[index - 1]
            let allowed = range(index)
            // The first edge after the lead-up always needs a move, so standing still never wins.
            if index > LedgesTuning.freeEdges + 1, allowed.contains(previous), rng.chance(s.sameChance) {
                heights.append(previous)
                continue
            }
            let options = steps(from: previous, into: allowed)
            heights.append(options[Int(rng.next() % UInt64(options.count))])
        }
        var fork: LedgesFork?
        if let forkColumn {
            let deadRange = deadIsUpper ? upperBottom...(s.levels - 1) : 0...lowerTop
            let options = steps(from: heights[forkColumn - 1], into: deadRange)
            fork = LedgesFork(column: forkColumn, deadHeight: options[Int(rng.next() % UInt64(options.count))],
                              deadIsUpper: deadIsUpper, lowerTop: lowerTop, upperBottom: upperBottom)
        }
        return LedgesPuzzle(heights: heights, levels: s.levels, columnTime: s.columnTime, leadIn: s.leadIn, fork: fork)
    }
}
