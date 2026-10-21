import Foundation

/// Turn-based: every move turns (or not) and steps one cell. Stepping into a rock or off the grid
/// loses, as does running out of moves before reaching the goal. Reaching the goal in the fewest
/// possible moves (par) earns a bonus.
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
    /// Whether par (the fewest possible moves) can still be made from here.
    private(set) var canMakePar = true

    /// Seconds awarded for reaching the goal in par.
    static let parBonus: TimeInterval = 2

    init(puzzle: PathfinderPuzzle) {
        self.puzzle = puzzle
        cell = puzzle.start
        heading = puzzle.startHeading
        trail = [puzzle.start]
    }

    var movesLeft: Int { puzzle.moveLimit - moves }

    /// Won in exactly the fewest possible moves.
    var madePar: Bool { outcome == .won && moves == puzzle.shortest }

    /// Points duel quality (the moves half; the duel adds speed). A win in par is 1, falling
    /// linearly to 0 at the move limit; a loss is 0.
    var quality: Double {
        guard outcome == .won else { return 0 }
        return Self.movesQuality(moves: moves, shortest: puzzle.shortest, moveLimit: puzzle.moveLimit)
    }

    static func movesQuality(moves: Int, shortest: Int, moveLimit: Int) -> Double {
        let quality = 1 - Double(moves - shortest) / Double(max(1, moveLimit - shortest))
        return min(1, max(0, quality))
    }

    mutating func move(_ move: PathfinderMove) {
        guard outcome == .playing else { return }
        heading = heading.applying(move)
        let next = cell.moved(heading)
        moves += 1
        if puzzle.isBlocked(next) {
            canMakePar = false
            crashCell = next
            loss = .crashed
            outcome = .lost
            return
        }
        cell = next
        trail.append(next)
        if canMakePar {
            // Still on a shortest route only if the rest of the way is exactly what par leaves.
            let rest = PathfinderGenerator.solve(puzzle, from: cell, facing: heading)?.count
            canMakePar = rest.map { moves + $0 == puzzle.shortest } ?? false
        }
        if cell == puzzle.goal {
            outcome = .won
        } else if movesLeft == 0 {
            canMakePar = false
            loss = .outOfMoves
            outcome = .lost
        }
    }
}
