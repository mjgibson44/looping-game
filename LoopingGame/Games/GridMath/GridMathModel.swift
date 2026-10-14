import Foundation

/// Tap cells to toggle them. Wins the moment the selected cells sum to the target. Never loses
/// (the run clock is the pressure).
struct GridMathModel: Equatable {
    enum Outcome: Equatable { case playing, won }

    let puzzle: GridMathPuzzle
    private(set) var selected: Set<Int> = []
    private(set) var outcome: Outcome = .playing

    init(puzzle: GridMathPuzzle) {
        self.puzzle = puzzle
    }

    var selectedSum: Int { selected.reduce(0) { $0 + puzzle.values[$1] } }

    mutating func toggle(_ index: Int) {
        guard outcome == .playing, puzzle.values.indices.contains(index) else { return }
        if selected.contains(index) {
            selected.remove(index)
        } else {
            selected.insert(index)
        }
        if !selected.isEmpty, selectedSum == puzzle.target {
            outcome = .won
        }
    }
}
