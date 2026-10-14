import Foundation

/// Everything needed to play one Stacker round. Rows are numbered from the bottom (row 0).
struct StackerPuzzle: Equatable {
    static let columns = 10
    static let rows = 10
    /// Scheduled block width per row. The actual width is also capped by the previous overlap.
    static let widthSchedule = [3, 3, 3, 2, 2, 2, 1, 1, 1, 1]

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

    static func scheduledWidth(row: Int) -> Int {
        widthSchedule[min(max(row, 0), widthSchedule.count - 1)]
    }
}

enum StackerGenerator {
    /// Difficulty mapping:
    /// - base step interval: 0.18s (d=0) → 0.11s (d=1)
    /// - per-row speedup: ×0.97 (d=0) → ×0.95 (d=1)
    /// - floor: 0.065s
    static func make(difficulty: Double, rng: inout SeededRNG) -> StackerPuzzle {
        let starts = (0..<StackerPuzzle.rows).map { _ in rng.chance(0.5) }
        return StackerPuzzle(
            baseStepInterval: Double.lerp(0.18, 0.11, difficulty),
            rowSpeedup: Double.lerp(0.97, 0.95, difficulty),
            minStepInterval: 0.065,
            startsFromLeft: starts
        )
    }
}
