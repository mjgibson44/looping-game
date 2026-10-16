import Foundation

/// Turn-based: every move turns (or not) and steps one cell. Stepping into a rock or off the grid
/// loses, as does running out of moves before reaching the goal.
struct PathfinderModel: Equatable {
    enum Outcome: Equatable { case playing, won, lost }
    enum Loss: Equatable { case crashed, outOfMoves }

    typealias Cell = PathfinderPuzzle.Cell

    let puzzle: PathfinderPuzzle
    private(set) var cell: Cell
    private(set) var heading: PathfinderHeading
    /// Cells visited so far, starting with the start cell.
    private(set) var trail: [Cell]
    private(set) var moves = 0
    /// The rock (or off-grid cell) the player ran into.
    private(set) var crashCell: Cell?
    private(set) var outcome: Outcome = .playing
    private(set) var loss: Loss?

    init(puzzle: PathfinderPuzzle) {
        self.puzzle = puzzle
        cell = puzzle.start
        heading = puzzle.startHeading
        trail = [puzzle.start]
    }

    var movesLeft: Int { puzzle.moveLimit - moves }

    mutating func move(_ move: PathfinderMove) {
        guard outcome == .playing else { return }
        heading = heading.applying(move)
        let next = cell.moved(heading)
        moves += 1
        if puzzle.isBlocked(next) {
            crashCell = next
            loss = .crashed
            outcome = .lost
            return
        }
        cell = next
        trail.append(next)
        if cell == puzzle.goal {
            outcome = .won
        } else if movesLeft == 0 {
            loss = .outOfMoves
            outcome = .lost
        }
    }
}
