import Foundation

/// Tap cells to toggle them. Wins the moment the selected cells sum to the target. Loses the moment
/// a tap leaves a selection that no longer fits inside any winning subset: the sum passes the
/// target, or no mix of the cells left can make up the difference. Deselecting never loses (a
/// subset of a selection that fits a winning subset still fits it).
struct GridMathModel: Equatable {
    enum Outcome: Equatable { case playing, won, lost }

    let puzzle: GridMathPuzzle
    private(set) var selected: Set<Int> = []
    /// The tap that lost the round.
    private(set) var wrongCell: Int?
    private(set) var outcome: Outcome = .playing

    init(puzzle: GridMathPuzzle) {
        self.puzzle = puzzle
    }

    var selectedSum: Int { selected.reduce(0) { $0 + puzzle.values[$1] } }

    mutating func toggle(_ index: Int) {
        guard outcome == .playing, puzzle.values.indices.contains(index) else { return }
        if selected.contains(index) {
            selected.remove(index)
            return
        }
        selected.insert(index)
        if selectedSum == puzzle.target {
            outcome = .won
        } else if !puzzle.canComplete(selected) {
            wrongCell = index
            outcome = .lost
        }
    }
}

extension GridMathPuzzle {
    /// True when adding some of the unselected cells to `selection` reaches the target exactly,
    /// so the selection is still part of at least one answer. The empty selection asks whether the
    /// puzzle has an answer at all (the target is positive, so the empty subset never counts).
    ///
    /// Every cell is positive, so a sum past the target can never come back down. Otherwise it's a
    /// subset-sum over the unselected cells, bounded by the gap left: at most cells × target steps.
    func canComplete(_ selection: Set<Int>) -> Bool {
        let gap = target - selection.reduce(0) { $0 + values[$1] }
        guard gap > 0 else { return gap == 0 }
        // reachable[s]: some subset of the cells seen so far adds up to s.
        var reachable = [Bool](repeating: false, count: gap + 1)
        reachable[0] = true
        for cell in 0..<cellCount where !selection.contains(cell) && values[cell] <= gap {
            for s in stride(from: gap, through: values[cell], by: -1) where reachable[s - values[cell]] {
                reachable[s] = true
            }
            if reachable[gap] { return true }
        }
        return reachable[gap]
    }
}
