import Foundation

/// A square grid of signed values and a positive target. At least one subset of cells sums to the target.
struct GridMathPuzzle: Equatable {
    /// Cells per row and column (3 or 4).
    let size: Int
    /// Row-major, size × size values. Never 0.
    let values: [Int]
    /// Always positive, and never equal to a single cell's value (so every answer needs 2+ taps).
    let target: Int
    /// The subset the generator built the target from. Any other subset with the same sum also wins.
    let solution: Set<Int>

    var cellCount: Int { size * size }

    init(size: Int = 3, values: [Int], target: Int, solution: Set<Int>) {
        precondition(values.count == size * size)
        self.size = size
        self.values = values
        self.target = target
        self.solution = solution
    }
}

enum GridMathGenerator {
    struct Parameters: Equatable {
        /// The grid is gridSize × gridSize.
        let gridSize: Int
        /// Cell magnitudes (before the sign is applied).
        let magnitudes: ClosedRange<Int>
        /// Share of the grid's cells that are negative (rounded stochastically to a whole count per grid).
        let negativeChance: Double
        /// Number of cells in the built solution.
        let solutionSizes: ClosedRange<Int>
        /// The target always lands in this range.
        let targetRange: ClosedRange<Int>
    }

    // MARK: - Tier table (tune here)
    //
    // | Tier | Grid | Cell values | Answer uses | Target  | Negative cells |
    // |------|------|-------------|-------------|---------|----------------|
    // | 1    | 3×3  | ±2–9        | 3 cells     | 12–22   | 30%            |
    // | 2    | 3×3  | ±3–12       | 3–4 cells   | 18–30   | 35%            |
    // | 3    | 3×3  | ±5–15       | 3–4 cells   | 25–40   | 40%            |
    // | 4    | 4×4  | ±6–18       | 3–5 cells   | 32–50   | 40%            |
    //
    // Every tier must stay constructible: for each solution size k, k × magnitudes must overlap the
    // target range (the fallback relies on it).
    static func parameters(difficulty: Double) -> Parameters {
        let tier = Tier(difficulty: difficulty)
        return Parameters(
            gridSize: tier.pick(3, 3, 3, 4),
            magnitudes: tier.pick(2...9, 3...12, 5...15, 6...18),
            negativeChance: tier.pick(0.3, 0.35, 0.4, 0.4),
            solutionSizes: tier.pick(3...3, 3...4, 3...4, 3...5),
            targetRange: tier.pick(12...22, 18...30, 25...40, 32...50)
        )
    }

    static let maxAttempts = 2000

    /// Rolls a full grid and a solution subset, retrying until the subset's sum lands in the target
    /// range and no single cell equals it. Each grid gets a fixed number of negative cells, so the
    /// visible share matches the table even though the in-range filter favours positive answers.
    static func generate(difficulty: Double, rng: inout SeededRNG) -> GridMathPuzzle {
        let params = parameters(difficulty: difficulty)
        let cellCount = params.gridSize * params.gridSize
        for _ in 0..<maxAttempts {
            let exact = params.negativeChance * Double(cellCount)
            let negativeCount = Int(exact) + (rng.chance(exact - exact.rounded(.down)) ? 1 : 0)
            let negatives = Set(Array(0..<cellCount).shuffled(using: &rng).prefix(negativeCount))
            let values = (0..<cellCount).map { cell in
                let magnitude = Int.random(in: params.magnitudes, using: &rng)
                return negatives.contains(cell) ? -magnitude : magnitude
            }
            let size = Int.random(in: params.solutionSizes, using: &rng)
            let solution = Set(Array(0..<cellCount).shuffled(using: &rng).prefix(size))
            let target = solution.reduce(0) { $0 + values[$1] }
            guard params.targetRange.contains(target), !values.contains(target) else { continue }
            return GridMathPuzzle(size: params.gridSize, values: values, target: target, solution: solution)
        }
        return fallback(params, rng: &rng)
    }

    private static func randomCell(_ params: Parameters, rng: inout SeededRNG) -> Int {
        let magnitude = Int.random(in: params.magnitudes, using: &rng)
        return rng.chance(params.negativeChance) ? -magnitude : magnitude
    }

    /// Practically never reached. Builds the solution from positive cells that add up to a chosen
    /// target, then fills the rest at random (avoiding the target value).
    private static func fallback(_ params: Parameters, rng: inout SeededRNG) -> GridMathPuzzle {
        let cellCount = params.gridSize * params.gridSize
        let lo = params.magnitudes.lowerBound, hi = params.magnitudes.upperBound
        let size = params.solutionSizes.first { k in
            k * lo <= params.targetRange.upperBound && k * hi >= params.targetRange.lowerBound
        } ?? params.solutionSizes.lowerBound
        let target = Int.random(
            in: max(params.targetRange.lowerBound, size * lo)...min(params.targetRange.upperBound, size * hi),
            using: &rng
        )
        // Spread the target over `size` parts within the magnitude range.
        var parts = Array(repeating: lo, count: size)
        var remaining = target - size * lo
        while remaining > 0 {
            let i = Int.random(in: 0..<size, using: &rng)
            if parts[i] < hi { parts[i] += 1; remaining -= 1 }
        }
        let cells = Array(0..<cellCount).shuffled(using: &rng)
        var values = Array(repeating: 0, count: cellCount)
        for (cell, part) in zip(cells, parts) { values[cell] = part }
        for cell in cells.dropFirst(size) {
            repeat { values[cell] = randomCell(params, rng: &rng) } while values[cell] == target
        }
        // A solution part can only equal the target when size is 1, which no tier allows.
        return GridMathPuzzle(size: params.gridSize, values: values, target: target, solution: Set(cells.prefix(size)))
    }
}
