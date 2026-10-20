import Foundation

/// Concentric rings, outermost first, each an index into `SpotDifferencePalette`. The colours are always
/// distinct within a combo so every ring is visible and swaps/reversals always produce a different combo.
struct SpotDifferenceCombo: Hashable {
    var rings: [Int]

    init(_ rings: [Int]) {
        self.rings = rings
    }

    var hasDistinctColors: Bool { Set(rings).count == rings.count }

    /// Number of ring positions that differ.
    func distance(to other: SpotDifferenceCombo) -> Int {
        zip(rings, other.rings).filter { $0 != $1 }.count
    }

    /// Same set of colours in a different order (a swap or a reversal).
    func isPermutation(of other: SpotDifferenceCombo) -> Bool {
        self != other && Set(rings) == Set(other.rings)
    }
}

struct SpotDifferencePuzzle {
    let columns: Int
    let rows: Int
    let target: SpotDifferenceCombo
    /// Row-major, `columns * rows` cells. Exactly one equals `target`.
    let cells: [SpotDifferenceCombo]
    let targetIndex: Int
    /// The palette indices in play this round (subset of the full palette).
    let colors: [Int]
}

enum SpotDifferenceGenerator {
    /// Size of the full palette the view knows how to draw.
    static let paletteSize = 4
    /// The widest and tallest grids any tier uses (the view is sized for these on an iPhone SE).
    static let maxColumns = 8
    static let maxRows = 9

    struct Parameters: Equatable {
        let columns: Int
        let rows: Int
        /// How many palette colours are used this round.
        let colorCount: Int
        /// Concentric rings per cell (all distinct colours, so at most `colorCount`).
        let ringCount: Int
        /// Relative weights for picking each decoy kind.
        let oneRingWeight: Double
        let permutationWeight: Double
        let otherWeight: Double

        init(
            columns: Int, rows: Int, colorCount: Int, ringCount: Int,
            oneRingWeight: Double, permutationWeight: Double, otherWeight: Double
        ) {
            self.columns = columns
            self.rows = rows
            self.colorCount = colorCount
            self.ringCount = ringCount
            self.oneRingWeight = oneRingWeight
            self.permutationWeight = permutationWeight
            self.otherWeight = otherWeight
        }

        init(difficulty: Double) {
            self = SpotDifferenceGenerator.parameters(for: Tier(difficulty: difficulty))
        }
    }

    // MARK: - Tuning table (one row per difficulty tier)

    /// Per-tier settings. Edit here to tune.
    /// - grid: columns × rows, growing from 25 cells to 72
    /// - colours: palette colours in play (max `paletteSize`)
    /// - rings: rings per cell
    /// - oneRing / permutation / other: relative decoy weights. "One ring" decoys differ from the target in a
    ///   single ring (the hardest to spot), "permutation" decoys reorder the target's colours, "other" is the rest.
    ///   With as many rings as colours (tiers 1, 5 and 6) every decoy is a permutation.
    ///
    /// Player-paced: scanning the biggest grid takes a quick player about 6s, inside the 8s reward.
    static func parameters(for tier: Tier) -> Parameters {
        //                        grid    colours  rings  oneRing  permutation  other
        let row: (Int, Int, Int, Int, Double, Double, Double) = tier.pick(
            /* tier 1 */          (5, 5,  3,       3,     0.40,    0.30,        0.30),
            /* tier 2 */          (6, 6,  4,       3,     0.50,    0.30,        0.20),
            /* tier 3 */          (7, 7,  4,       3,     0.60,    0.30,        0.10),
            /* tier 4 */          (8, 8,  4,       3,     0.65,    0.30,        0.05),
            /* tier 5 */          (8, 8,  4,       4,     0.60,    0.30,        0.10),
            /* tier 6 */          (8, 9,  4,       4,     0.60,    0.30,        0.10)
        )
        return Parameters(
            columns: row.0, rows: row.1, colorCount: row.2, ringCount: row.3,
            oneRingWeight: row.4, permutationWeight: row.5, otherWeight: row.6
        )
    }

    /// Every ordered selection of `length` distinct values from `values`.
    static func arrangements(of values: [Int], length: Int) -> [[Int]] {
        guard length > 0 else { return [[]] }
        var result: [[Int]] = []
        for (index, value) in values.enumerated() {
            var rest = values
            rest.remove(at: index)
            for tail in arrangements(of: rest, length: length - 1) {
                result.append([value] + tail)
            }
        }
        return result
    }

    static func make(difficulty: Double, rng: inout SeededRNG) -> SpotDifferencePuzzle {
        let params = Parameters(difficulty: difficulty)
        let colors = Array(Array(0..<paletteSize).shuffled(using: &rng).prefix(params.colorCount))

        let ringCount = min(params.ringCount, colors.count)
        let picked = Array(colors.shuffled(using: &rng).prefix(ringCount))
        let target = SpotDifferenceCombo(picked)

        // Every distinct-colour combo from the round's colours, bucketed by how close it is to the target.
        var oneRing: [SpotDifferenceCombo] = []
        var permutations: [SpotDifferenceCombo] = []
        var others: [SpotDifferenceCombo] = []
        for rings in arrangements(of: colors, length: ringCount) {
            let combo = SpotDifferenceCombo(rings)
            guard combo != target else { continue }
            if combo.isPermutation(of: target) {
                permutations.append(combo)
            } else if combo.distance(to: target) == 1 {
                oneRing.append(combo)
            } else {
                others.append(combo)
            }
        }

        let buckets: [(weight: Double, combos: [SpotDifferenceCombo])] = [
            (params.oneRingWeight, oneRing),
            (params.permutationWeight, permutations),
            (params.otherWeight, others),
        ].filter { !$0.combos.isEmpty }
        let totalWeight = buckets.reduce(0) { $0 + $1.weight }

        let count = params.columns * params.rows
        let targetIndex = Int.random(in: 0..<count, using: &rng)
        var cells: [SpotDifferenceCombo] = []
        cells.reserveCapacity(count)
        for index in 0..<count {
            if index == targetIndex {
                cells.append(target)
                continue
            }
            var roll = rng.unit() * totalWeight
            var bucket = buckets[buckets.count - 1].combos
            for candidate in buckets {
                if roll < candidate.weight {
                    bucket = candidate.combos
                    break
                }
                roll -= candidate.weight
            }
            cells.append(bucket[Int.random(in: 0..<bucket.count, using: &rng)])
        }

        return SpotDifferencePuzzle(
            columns: params.columns, rows: params.rows, target: target, cells: cells, targetIndex: targetIndex, colors: colors
        )
    }
}

struct SpotDifferenceModel {
    enum Outcome: Equatable { case playing, won, lost }

    let puzzle: SpotDifferencePuzzle
    private(set) var outcome: Outcome = .playing
    private(set) var tappedIndex: Int?

    init(puzzle: SpotDifferencePuzzle) {
        self.puzzle = puzzle
    }

    mutating func tap(_ index: Int) {
        guard outcome == .playing, puzzle.cells.indices.contains(index) else { return }
        tappedIndex = index
        outcome = puzzle.cells[index] == puzzle.target ? .won : .lost
    }
}
