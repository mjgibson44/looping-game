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

    /// Time at which the edge after column `index` reaches you.
    func edgeTime(after index: Int) -> Double { LedgesTuning.leadIn + Double(index) * columnTime }

    /// When the last edge has been crossed and the round is won.
    var finishTime: Double { edgeTime(after: heights.count - 2) + LedgesTuning.finishTail }
}

enum LedgesTuning {
    /// Seconds on the first column before its edge arrives.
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
    }

    // MARK: - Tuning table (one row per difficulty tier)

    /// Per-tier settings. Edit here to tune. Every round ends within the reward minus 3 seconds.
    static func settings(for tier: Tier) -> Settings {
        //               levels  columns  seconds/column  max step  same
        tier.pick(
            /* tier 1 */ Settings(levels: 5, columns: 9, columnTime: 0.6, maxStep: 2, sameChance: 0.15),
            /* tier 2 */ Settings(levels: 5, columns: 10, columnTime: 0.56, maxStep: 2, sameChance: 0.15),
            /* tier 3 */ Settings(levels: 5, columns: 10, columnTime: 0.53, maxStep: 2, sameChance: 0.12),
            /* tier 4 */ Settings(levels: 6, columns: 11, columnTime: 0.5, maxStep: 2, sameChance: 0.12),
            /* tier 5 */ Settings(levels: 6, columns: 12, columnTime: 0.47, maxStep: 2, sameChance: 0.1),
            /* tier 6 */ Settings(levels: 6, columns: 13, columnTime: 0.44, maxStep: 2, sameChance: 0.08)
        )
    }

    static func settings(difficulty: Double) -> Settings {
        settings(for: Tier(difficulty: difficulty))
    }

    static func make(difficulty: Double, rng: inout SeededRNG) -> LedgesPuzzle {
        let s = settings(difficulty: difficulty)
        // A level lead-up, then the course proper.
        var heights = Array(repeating: Int.random(in: 1..<(s.levels - 1), using: &rng), count: LedgesTuning.freeEdges + 1)
        for index in heights.count..<(s.columns + LedgesTuning.freeEdges) {
            let previous = heights[index - 1]
            // The first edge after the lead-up always needs a move, so standing still never wins.
            if index > LedgesTuning.freeEdges + 1, rng.chance(s.sameChance) {
                heights.append(previous)
                continue
            }
            let options = (1...s.maxStep).flatMap { [previous - $0, previous + $0] }.filter { (0..<s.levels).contains($0) }
            heights.append(options[Int(rng.next() % UInt64(options.count))])
        }
        return LedgesPuzzle(heights: heights, levels: s.levels, columnTime: s.columnTime)
    }
}
