import Foundation

/// Three concentric rings, each an index into `SpotDifferencePalette`. The three colours are always distinct
/// so every ring is visible and swaps/reversals always produce a different combo.
struct SpotDifferenceCombo: Hashable {
    var outer: Int
    var middle: Int
    var inner: Int

    var rings: [Int] { [outer, middle, inner] }

    init(outer: Int, middle: Int, inner: Int) {
        self.outer = outer
        self.middle = middle
        self.inner = inner
    }

    init(_ rings: [Int]) {
        self.init(outer: rings[0], middle: rings[1], inner: rings[2])
    }

    var hasDistinctColors: Bool { outer != middle && middle != inner && outer != inner }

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
    static let columns = 8
    static let rows = 8

    let target: SpotDifferenceCombo
    /// Row-major, `columns * rows` cells. Exactly one equals `target`.
    let cells: [SpotDifferenceCombo]
    let targetIndex: Int
    /// The palette indices in play this round (subset of the full palette).
    let colors: [Int]
}

enum SpotDifferenceGenerator {
    /// Size of the full palette the view knows how to draw.
    static let paletteSize = 6

    struct Parameters {
        /// How many palette colours are used this round (4...6).
        let colorCount: Int
        /// Relative weights for picking each decoy kind.
        let oneRingWeight: Double
        let permutationWeight: Double
        let otherWeight: Double

        init(difficulty d: Double) {
            colorCount = Int.lerp(4, 6, d)
            oneRingWeight = Double.lerp(0.25, 0.6, d)
            permutationWeight = Double.lerp(0.35, 0.3, d)
            otherWeight = Double.lerp(0.4, 0.1, d)
        }
    }

    static func make(difficulty: Double, rng: inout SeededRNG) -> SpotDifferencePuzzle {
        let params = Parameters(difficulty: difficulty)
        let colors = Array(Array(0..<paletteSize).shuffled(using: &rng).prefix(params.colorCount))

        let picked = Array(colors.shuffled(using: &rng).prefix(3))
        let target = SpotDifferenceCombo(picked)

        // Every distinct-colour combo from the round's colours, bucketed by how close it is to the target.
        var oneRing: [SpotDifferenceCombo] = []
        var permutations: [SpotDifferenceCombo] = []
        var others: [SpotDifferenceCombo] = []
        for a in colors {
            for b in colors {
                for c in colors {
                    let combo = SpotDifferenceCombo(outer: a, middle: b, inner: c)
                    guard combo.hasDistinctColors, combo != target else { continue }
                    if combo.isPermutation(of: target) {
                        permutations.append(combo)
                    } else if combo.distance(to: target) == 1 {
                        oneRing.append(combo)
                    } else {
                        others.append(combo)
                    }
                }
            }
        }

        let buckets: [(weight: Double, combos: [SpotDifferenceCombo])] = [
            (params.oneRingWeight, oneRing),
            (params.permutationWeight, permutations),
            (params.otherWeight, others),
        ].filter { !$0.combos.isEmpty }
        let totalWeight = buckets.reduce(0) { $0 + $1.weight }

        let count = SpotDifferencePuzzle.columns * SpotDifferencePuzzle.rows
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

        return SpotDifferencePuzzle(target: target, cells: cells, targetIndex: targetIndex, colors: colors)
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
