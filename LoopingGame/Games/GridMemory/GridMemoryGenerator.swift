import Foundation

/// A square grid with some tiles lit. Tiles are numbered row-major: `index = row * size + column`.
struct GridMemoryPuzzle: Equatable {
    /// Tiles per side.
    let size: Int
    /// The lit tiles, sorted ascending, all distinct and inside the grid.
    let lit: [Int]
    /// Decoy tiles shown in a second colour while studying, to be ignored. Sorted, distinct and
    /// never lit. Empty below tier 3.
    var decoys: [Int] = []
    /// Seconds the lit tiles stay visible before they flip back over.
    let studyDuration: Double

    var cellCount: Int { size * size }

    func row(of index: Int) -> Int { index / size }
    func column(of index: Int) -> Int { index % size }
}

enum GridMemoryGenerator {
    /// The biggest grid any tier uses (the view is sized for this on an iPhone SE).
    static let maxSize = 6

    struct Settings: Equatable {
        /// Tiles per side.
        let size: Int
        /// Lit tiles to remember.
        let litCount: Int
        /// Decoy tiles in the other colour, shown with the lit ones.
        let decoyCount: Int
        /// At most this many lit tiles share one row or one column, so the pattern is never a
        /// trivial full line.
        let maxPerLine: Int
        let studyDuration: Double
    }

    // MARK: - Tier table (tune here)
    //
    // Tier 1 is the old tier 3. From tier 3, decoys in a second colour join the lit tiles and the
    // player taps only the lit (blue) ones.
    // | Tier | Grid | Lit | Decoys | Max per row/column | Study time |
    // |------|------|-----|--------|--------------------|------------|
    // | 1    | 5×5  | 7   | 0      | 3                  | 1.5s       |
    // | 2    | 5×5  | 8   | 0      | 3                  | 1.6s       |
    // | 3    | 5×5  | 7   | 3      | 3                  | 1.8s       |
    // | 4    | 5×5  | 8   | 4      | 3                  | 1.9s       |
    // | 5    | 6×6  | 9   | 4      | 3                  | 2.0s       |
    // | 6    | 6×6  | 10  | 5      | 3                  | 2.0s       |
    //
    // Study time starts once the tiles have flipped up (the first game loop step), so the run's
    // Ready beat never adds to it. The longest round (2s, then 10 taps) fits well inside the 9s reward.
    static func settings(for tier: Tier) -> Settings {
        //                     size  lit  decoys  maxPerLine  study
        let row: (Int, Int, Int, Int, Double) = tier.pick(
            /* tier 1 */       (5,   7,   0,      3,          1.5),
            /* tier 2 */       (5,   8,   0,      3,          1.6),
            /* tier 3 */       (5,   7,   3,      3,          1.8),
            /* tier 4 */       (5,   8,   4,      3,          1.9),
            /* tier 5 */       (6,   9,   4,      3,          2.0),
            /* tier 6 */       (6,   10,  5,      3,          2.0)
        )
        return Settings(size: row.0, litCount: row.1, decoyCount: row.2, maxPerLine: row.3, studyDuration: row.4)
    }

    static func settings(difficulty: Double) -> Settings {
        settings(for: Tier(difficulty: difficulty))
    }

    /// Picks the lit tiles one at a time from the tiles whose row and column still have room.
    /// With the table above this can never run out of options: even at the last pick, full rows
    /// and columns block at most 16 of 25 (or 27 of 36) tiles. Decoys then go on any unlit tiles.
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

        let unlit = (0..<(size * size)).filter { !lit.contains($0) }.shuffled(using: &rng)
        let decoys = Array(unlit.prefix(settings.decoyCount))
        return GridMemoryPuzzle(size: size, lit: lit.sorted(), decoys: decoys.sorted(), studyDuration: settings.studyDuration)
    }
}
