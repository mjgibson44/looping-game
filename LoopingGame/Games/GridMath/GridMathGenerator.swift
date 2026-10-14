import Foundation

/// A 3×3 grid of signed values and a target. At least one subset of 2+ cells sums to the target.
struct GridMathPuzzle: Equatable {
    static let cellCount = 9

    /// Row-major, 9 values. Never 0.
    let values: [Int]
    /// Never 0, and never equal to a single cell's value (so every answer needs 2+ taps).
    let target: Int
    /// The subset the generator built the target from. Any other subset with the same sum also wins.
    let solution: Set<Int>
}

enum GridMathGenerator {
    struct Parameters: Equatable {
        /// Cell magnitudes are 1...maxMagnitude.
        let maxMagnitude: Int
        /// Chance that a cell is negative.
        let negativeChance: Double
        /// Solution subsets have 2...maxSolutionSize cells.
        let maxSolutionSize: Int
    }

    static func parameters(difficulty: Double) -> Parameters {
        Parameters(
            maxMagnitude: Int.lerp(5, 9, difficulty),
            negativeChance: Double.lerp(0.25, 0.5, difficulty),
            maxSolutionSize: Int.lerp(3, 5, difficulty)
        )
    }

    static func generate(difficulty: Double, rng: inout SeededRNG) -> GridMathPuzzle {
        let params = parameters(difficulty: difficulty)
        while true {
            let values = (0..<GridMathPuzzle.cellCount).map { _ in
                let magnitude = Int.random(in: 1...params.maxMagnitude, using: &rng)
                return rng.chance(params.negativeChance) ? -magnitude : magnitude
            }
            let size = Int.random(in: 2...params.maxSolutionSize, using: &rng)
            let solution = Set(Array(0..<GridMathPuzzle.cellCount).shuffled(using: &rng).prefix(size))
            let target = solution.reduce(0) { $0 + values[$1] }
            guard target != 0, !values.contains(target) else { continue }
            return GridMathPuzzle(values: values, target: target, solution: solution)
        }
    }
}
