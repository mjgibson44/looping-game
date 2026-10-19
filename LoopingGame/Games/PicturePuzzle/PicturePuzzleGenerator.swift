import Foundation

/// One round: a picture cut into a grid and shuffled. Positions and pieces are row-major tile
/// indices; piece `i` belongs at position `i`.
struct PicturePuzzleBoard: Equatable {
    /// Index into `PictureCatalog.scenes`.
    let sceneIndex: Int
    /// Drawn flipped left to right, for variety.
    let mirrored: Bool
    let columns: Int
    let rows: Int
    /// `start[position]` is the piece shown there at the start.
    let start: [Int]
    /// Fewest swaps that put every piece in place.
    let minSwaps: Int
    /// Whether a small copy of the finished picture is shown.
    let showsReference: Bool

    var scene: PictureScene { PictureCatalog.scenes[sceneIndex] }
    var tileCount: Int { columns * rows }
}

enum PicturePuzzleGenerator {
    struct Settings: Equatable {
        let columns: Int
        let rows: Int
        /// The fewest swaps needed to solve the shuffle.
        let swaps: ClosedRange<Int>
        let showsReference: Bool
    }

    /// Rough pace of a competent player, used to check every tier fits inside the reward.
    static let secondsPerSwap = 1.2
    /// Time to take in the picture before the first swap.
    static let lookTime = 2.5

    // MARK: - Tuning table (one row per difficulty tier)

    /// Per-tier settings. Edit here to tune.
    static func settings(for tier: Tier) -> Settings {
        //               grid      swaps   reference picture
        tier.pick(
            /* tier 1 */ Settings(columns: 3, rows: 2, swaps: 2...3, showsReference: true),
            /* tier 2 */ Settings(columns: 3, rows: 3, swaps: 3...4, showsReference: true),
            /* tier 3 */ Settings(columns: 3, rows: 3, swaps: 4...5, showsReference: false),
            /* tier 4 */ Settings(columns: 4, rows: 3, swaps: 5...6, showsReference: false),
            /* tier 5 */ Settings(columns: 4, rows: 4, swaps: 5...6, showsReference: false),
            /* tier 6 */ Settings(columns: 4, rows: 4, swaps: 6...7, showsReference: false)
        )
    }

    static func settings(difficulty: Double) -> Settings {
        settings(for: Tier(difficulty: difficulty))
    }

    /// The slowest expected win at a tier: look at the picture, then make the most swaps it can need.
    static func expectedWinTime(_ settings: Settings) -> Double {
        lookTime + secondsPerSwap * Double(settings.swaps.upperBound)
    }

    static func make(difficulty: Double, rng: inout SeededRNG) -> PicturePuzzleBoard {
        let settings = settings(difficulty: difficulty)
        let sceneIndex = Int.random(in: 0..<PictureCatalog.scenes.count, using: &rng)
        let mirrored = rng.chance(0.5)
        let count = settings.columns * settings.rows
        let swaps = Int.random(in: settings.swaps, using: &rng)
        let start = scramble(count: count, swaps: swaps, rng: &rng)
        return PicturePuzzleBoard(
            sceneIndex: sceneIndex, mirrored: mirrored, columns: settings.columns, rows: settings.rows,
            start: start, minSwaps: minSwaps(start), showsReference: settings.showsReference
        )
    }

    /// A shuffle of `count` pieces that takes exactly `swaps` swaps to undo.
    ///
    /// Undoing a shuffle takes (pieces − cycles) swaps, and swapping two pieces from different
    /// cycles merges them, adding one. So starting solved and making `swaps` such swaps lands
    /// exactly on the target.
    static func scramble(count: Int, swaps: Int, rng: inout SeededRNG) -> [Int] {
        var pieces = Array(0..<count)
        let target = min(max(swaps, 1), count - 1)
        while minSwaps(pieces) < target {
            let cycle = cycleIDs(pieces)
            let a = Int.random(in: 0..<count, using: &rng)
            let others = (0..<count).filter { cycle[$0] != cycle[a] }
            guard let b = others.randomElement(using: &rng) else { continue }
            pieces.swapAt(a, b)
        }
        return pieces
    }

    /// Fewest swaps that sort `pieces` (where piece `i` belongs at position `i`): pieces − cycles.
    static func minSwaps(_ pieces: [Int]) -> Int {
        pieces.count - Set(cycleIDs(pieces)).count
    }

    /// For each position, an id shared by every position in the same cycle.
    static func cycleIDs(_ pieces: [Int]) -> [Int] {
        var ids = Array(repeating: -1, count: pieces.count)
        for start in pieces.indices where ids[start] < 0 {
            var position = start
            while ids[position] < 0 {
                ids[position] = start
                position = pieces[position]
            }
        }
        return ids
    }
}
