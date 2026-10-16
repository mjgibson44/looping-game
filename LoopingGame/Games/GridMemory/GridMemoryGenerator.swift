import Foundation

/// A square grid with some tiles lit. Tiles are numbered row-major: `index = row * size + column`.
struct GridMemoryPuzzle: Equatable {
    /// Tiles per side.
    let size: Int
    /// The lit tiles, sorted ascending, all distinct and inside the grid.
    let lit: [Int]
    /// Seconds the lit tiles stay visible before they flip back over.
    let studyDuration: Double

    var cellCount: Int { size * size }

    func row(of index: Int) -> Int { index / size }
    func column(of index: Int) -> Int { index % size }
}

enum GridMemoryGenerator {
    /// The biggest grid any tier uses (the view is sized for this on an iPhone SE).
    static let maxSize = 5

    struct Settings: Equatable {
        /// Tiles per side.
        let size: Int
        /// Lit tiles to remember.
        let litCount: Int
        /// At most this many lit tiles share one row or one column, so the pattern is never a
        /// trivial full line.
        let maxPerLine: Int
        let studyDuration: Double
    }

    // MARK: - Tier table (tune here)
    //
    // | Tier | Grid | Lit | Max per row/column | Study time |
    // |------|------|-----|--------------------|------------|
    // | 1    | 4×4  | 4   | 2                  | 1.6s       |
    // | 2    | 4×4  | 5   | 2                  | 1.4s       |
    // | 3    | 5×5  | 7   | 3                  | 1.5s       |
    // | 4    | 5×5  | 9   | 3                  | 1.5s       |
    //
    // Study time starts once the tiles have flipped up (the first game loop step), so the run's
    // Ready beat never adds to it.
    static func settings(for tier: Tier) -> Settings {
        //                     size  lit  maxPerLine  study
        let row: (Int, Int, Int, Double) = tier.pick(
            /* tier 1 */       (4,   4,   2,          1.6),
            /* tier 2 */       (4,   5,   2,          1.4),
            /* tier 3 */       (5,   7,   3,          1.5),
            /* tier 4 */       (5,   9,   3,          1.5)
        )
        return Settings(size: row.0, litCount: row.1, maxPerLine: row.2, studyDuration: row.3)
    }

    static func settings(difficulty: Double) -> Settings {
        settings(for: Tier(difficulty: difficulty))
    }

    /// Picks the lit tiles one at a time from the tiles whose row and column still have room.
    /// With the table above this can never run out of options: even at the last pick, full rows
    /// and columns block at most 16 of 25 (or 12 of 16) tiles.
    static func make(difficulty: Double, rng: inout SeededRNG) -> GridMemoryPuzzle {
        let settings = settings(difficulty: difficulty)
        let size = settings.size
        var rowCounts = Array(repeating: 0, count: size)
        var columnCounts = Array(repeating: 0, count: size)
        var lit: [Int] = []

        for _ in 0..<settings.litCount {
            let open = (0..<(size * size)).filter { index in
                !lit.contains(index)
                    && rowCounts[index / size] < settings.maxPerLine
                    && columnCounts[index % size] < settings.maxPerLine
            }
            guard !open.isEmpty else { break }
            let pick = open[Int.random(in: 0..<open.count, using: &rng)]
            lit.append(pick)
            rowCounts[pick / size] += 1
            columnCounts[pick % size] += 1
        }

        return GridMemoryPuzzle(size: size, lit: lit.sorted(), studyDuration: settings.studyDuration)
    }
}
