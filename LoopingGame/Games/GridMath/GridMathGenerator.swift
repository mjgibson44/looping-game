import Foundation

/// A square grid of positive values and a target. At least one subset of cells sums to the target.
struct GridMathPuzzle: Equatable {
    /// Cells per row and column (3 or 4).
    let size: Int
    /// Row-major, size × size values. Always positive.
    let values: [Int]
    /// Never equal to a single cell's value (so every answer needs 2+ taps).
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
        /// Cell values (decoys aside).
        let values: ClosedRange<Int>
        /// Number of cells in the built solution.
        let solutionSizes: ClosedRange<Int>
        /// The target always lands in this range.
        let targetRange: ClosedRange<Int>
        /// Near-miss decoys: cells just under the target (target − 1 down to target − (smallest value − 1)).
        /// They look like a great start, but what's left to add is smaller than any cell, so they're never
        /// part of an answer and tapping one loses.
        let nearMisses: Int
    }

    // MARK: - Tier table (tune here)
    //
    // Every cell is positive, so a selection that passes the target can never come back down.
    // | Tier | Grid | Cell values | Answer uses | Target | Near-miss decoys |
    // |------|------|-------------|-------------|--------|------------------|
    // | 1    | 3×3  | 1–9         | 3 cells     | 10–20  | 0                |
    // | 2    | 3×3  | 2–12        | 3 cells     | 15–28  | 1                |
    // | 3    | 3×3  | 3–15        | 3–4 cells   | 20–36  | 1                |
    // | 4    | 4×4  | 3–18        | 3–4 cells   | 24–44  | 2                |
    // | 5    | 4×4  | 4–22        | 3–5 cells   | 30–52  | 2                |
    // | 6    | 4×4  | 5–25        | 4–5 cells   | 36–60  | 3                |
    //
    // Every tier must stay constructible: for each solution size k, k × values must overlap the
    // target range (the fallback relies on it). Player-paced: a quick player finds an answer in
    // about 4–6s, inside the 8s reward. One tap that can't be part of an answer loses.
    static func parameters(difficulty: Double) -> Parameters {
        let tier = Tier(difficulty: difficulty)
        return Parameters(
            gridSize: tier.pick(3, 3, 3, 4, 4, 4),
            values: tier.pick(1...9, 2...12, 3...15, 3...18, 4...22, 5...25),
            solutionSizes: tier.pick(3...3, 3...3, 3...4, 3...4, 3...5, 4...5),
            targetRange: tier.pick(10...20, 15...28, 20...36, 24...44, 30...52, 36...60),
            nearMisses: tier.pick(0, 1, 1, 2, 2, 3)
        )
    }

    static let maxAttempts = 2000

    /// Rolls a full grid and a solution subset, retrying until the subset's sum lands in the target
    /// range and no single cell equals it. Then turns a few cells outside the solution into near misses.
    static func generate(difficulty: Double, rng: inout SeededRNG) -> GridMathPuzzle {
        let params = parameters(difficulty: difficulty)
        let cellCount = params.gridSize * params.gridSize
        for _ in 0..<maxAttempts {
            let values = (0..<cellCount).map { _ in Int.random(in: params.values, using: &rng) }
            let size = Int.random(in: params.solutionSizes, using: &rng)
            let solution = Set(Array(0..<cellCount).shuffled(using: &rng).prefix(size))
            let target = solution.reduce(0) { $0 + values[$1] }
            guard params.targetRange.contains(target), !values.contains(target) else { continue }
            return withNearMisses(GridMathPuzzle(size: params.gridSize, values: values, target: target, solution: solution), params, rng: &rng)
        }
        return withNearMisses(fallback(params, rng: &rng), params, rng: &rng)
    }

    /// Replaces up to `nearMisses` cells outside the solution with values a little under the target.
    /// The gap left (1 ... smallest value − 1) is smaller than every other cell, and a near miss plus
    /// any other cell overshoots, so no answer can use one.
    private static func withNearMisses(_ puzzle: GridMathPuzzle, _ params: Parameters, rng: inout SeededRNG) -> GridMathPuzzle {
        let maxGap = params.values.lowerBound - 1
        guard params.nearMisses > 0, maxGap >= 1 else { return puzzle }
        var values = puzzle.values
        let spare = (0..<puzzle.cellCount).filter { !puzzle.solution.contains($0) }.shuffled(using: &rng)
        for cell in spare.prefix(params.nearMisses) {
            values[cell] = puzzle.target - Int.random(in: 1...maxGap, using: &rng)
        }
        return GridMathPuzzle(size: puzzle.size, values: values, target: puzzle.target, solution: puzzle.solution)
    }

    /// Practically never reached. Builds the solution from parts that add up to a chosen target,
    /// then fills the rest at random (avoiding the target value).
    private static func fallback(_ params: Parameters, rng: inout SeededRNG) -> GridMathPuzzle {
        let cellCount = params.gridSize * params.gridSize
        let lo = params.values.lowerBound, hi = params.values.upperBound
        let size = params.solutionSizes.first { k in
            k * lo <= params.targetRange.upperBound && k * hi >= params.targetRange.lowerBound
        } ?? params.solutionSizes.lowerBound
        let target = Int.random(
            in: max(params.targetRange.lowerBound, size * lo)...min(params.targetRange.upperBound, size * hi),
            using: &rng
        )
        // Spread the target over `size` parts within the value range.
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
            repeat { values[cell] = Int.random(in: params.values, using: &rng) } while values[cell] == target
        }
        // A solution part can only equal the target when size is 1, which no tier allows.
        return GridMathPuzzle(size: params.gridSize, values: values, target: target, solution: Set(cells.prefix(size)))
    }
}
