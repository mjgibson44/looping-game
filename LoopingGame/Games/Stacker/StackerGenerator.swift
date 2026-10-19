import Foundation

/// Everything needed to play one Stacker round. Rows are numbered from the bottom (row 0).
struct StackerPuzzle: Equatable {
    static let columns = 10
    static let rows = 10

    /// Scheduled block width per row (`rows` entries). The actual width is also capped by the
    /// previous overlap.
    let widthSchedule: [Int]
    /// Seconds per one-cell step on row 0.
    let baseStepInterval: Double
    /// Multiplier applied to the step interval for each row climbed (< 1, so it speeds up).
    let rowSpeedup: Double
    /// The step interval never drops below this.
    let minStepInterval: Double
    /// Whether the moving block on each row starts at the left edge (moving right) or the right edge.
    let startsFromLeft: [Bool]

    func stepInterval(row: Int) -> Double {
        max(minStepInterval, baseStepInterval * pow(rowSpeedup, Double(row)))
    }

    func scheduledWidth(row: Int) -> Int {
        widthSchedule[min(max(row, 0), widthSchedule.count - 1)]
    }
}

enum StackerGenerator {
    /// Per-tier tuning. Edit these to tune the game.
    struct Tuning: Equatable {
        /// Scheduled width for each of the 10 rows.
        let widthSchedule: [Int]
        /// Seconds per one-cell step on row 0.
        let baseStepInterval: Double
        /// Step interval multiplier per row climbed.
        let rowSpeedup: Double
    }

    /// ┌──────┬──────────────────────────────┬────────┬────────────┐
    /// │ Tier │ Width schedule (rows 0→9)    │ s/step │ per-row    │
    /// ├──────┼──────────────────────────────┼────────┼────────────┤
    /// │  1   │ 3,3,3,2,2,2,1,1,1,1          │ 0.21   │ ×0.965     │
    /// │  2   │ 3,3,2,2,2,1,1,1,1,1          │ 0.18   │ ×0.965     │
    /// │  3   │ 2,2,2,1,1,1,1,1,1,1          │ 0.16   │ ×0.963     │
    /// │  4   │ all 1                        │ 0.145  │ ×0.963     │
    /// │  5   │ all 1                        │ 0.13   │ ×0.96      │
    /// │  6   │ all 1                        │ 0.115  │ ×0.955     │
    /// └──────┴──────────────────────────────┴────────┴────────────┘
    static func tuning(for tier: Tier) -> Tuning {
        let ones = Array(repeating: 1, count: StackerPuzzle.rows)
        return tier.pick(
            Tuning(widthSchedule: [3, 3, 3, 2, 2, 2, 1, 1, 1, 1], baseStepInterval: 0.21, rowSpeedup: 0.965),
            Tuning(widthSchedule: [3, 3, 2, 2, 2, 1, 1, 1, 1, 1], baseStepInterval: 0.18, rowSpeedup: 0.965),
            Tuning(widthSchedule: [2, 2, 2, 1, 1, 1, 1, 1, 1, 1], baseStepInterval: 0.16, rowSpeedup: 0.963),
            Tuning(widthSchedule: ones, baseStepInterval: 0.145, rowSpeedup: 0.963),
            Tuning(widthSchedule: ones, baseStepInterval: 0.13, rowSpeedup: 0.96),
            Tuning(widthSchedule: ones, baseStepInterval: 0.115, rowSpeedup: 0.955)
        )
    }

    /// The step interval never drops below this (tier 6's top row is ~0.075s, so it rarely bites).
    static let minStepInterval = 0.065

    static func make(difficulty: Double, rng: inout SeededRNG) -> StackerPuzzle {
        let tuning = tuning(for: Tier(difficulty: difficulty))
        let starts = (0..<StackerPuzzle.rows).map { _ in rng.chance(0.5) }
        return StackerPuzzle(
            widthSchedule: tuning.widthSchedule,
            baseStepInterval: tuning.baseStepInterval,
            rowSpeedup: tuning.rowSpeedup,
            minStepInterval: minStepInterval,
            startsFromLeft: starts
        )
    }
}
