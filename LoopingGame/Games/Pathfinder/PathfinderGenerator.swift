import Foundation

/// One grid. Cells are (column, row) with row 0 at the top. The player starts on the bottom row
/// and steers with moves relative to the way they face: turn left and step, step forward, or
/// turn right and step.
struct PathfinderPuzzle: Equatable {
    struct Cell: Hashable {
        let column: Int
        let row: Int

        func moved(_ heading: PathfinderHeading) -> Cell {
            let d = heading.delta
            return Cell(column: column + d.column, row: row + d.row)
        }
    }

    let columns: Int
    let rows: Int
    /// Rocks, indexed `row * columns + column`.
    let blocked: [Bool]
    let start: Cell
    let startHeading: PathfinderHeading
    let goal: Cell
    /// Fewest moves that reach the goal.
    let shortest: Int
    /// Moves allowed before the round is lost.
    let moveLimit: Int

    func contains(_ cell: Cell) -> Bool {
        (0..<columns).contains(cell.column) && (0..<rows).contains(cell.row)
    }

    func isBlocked(_ cell: Cell) -> Bool {
        !contains(cell) || blocked[cell.row * columns + cell.column]
    }
}

enum PathfinderHeading: Int, CaseIterable, Hashable {
    case up, right, down, left

    var delta: (column: Int, row: Int) {
        switch self {
        case .up: (column: 0, row: -1)
        case .right: (column: 1, row: 0)
        case .down: (column: 0, row: 1)
        case .left: (column: -1, row: 0)
        }
    }

    var turnedLeft: PathfinderHeading { PathfinderHeading(rawValue: (rawValue + 3) % 4)! }
    var turnedRight: PathfinderHeading { PathfinderHeading(rawValue: (rawValue + 1) % 4)! }

    func applying(_ move: PathfinderMove) -> PathfinderHeading {
        switch move {
        case .left: turnedLeft
        case .forward: self
        case .right: turnedRight
        }
    }
}

enum PathfinderMove: CaseIterable, Hashable {
    case left, forward, right
}

enum PathfinderGenerator {
    struct Settings: Equatable {
        let columns: Int
        let rows: Int
        /// Share of cells that are rocks.
        let rockDensity: Double
        /// Spare moves on top of the shortest route. Keep it even: every route to the flag has the
        /// same odd-or-even length (each move steps one cell, like a bishop's colour on a chessboard),
        /// so an odd slack hides a move that can never be used.
        let slack: Int
        /// The shortest route found turns at least this many times.
        let minTurns: Int
        /// Which way the player can start facing. Sideways swaps how left and right feel from the
        /// first move. Never down: on the bottom row that faces the edge, and getting back up means
        /// doubling back, which reads as a trap.
        let startHeadings: [PathfinderHeading]
    }

    static let maxAttempts = 600

    // MARK: - Tuning table (one row per difficulty tier)

    /// Per-tier settings. Edit here to tune.
    static func settings(for tier: Tier) -> Settings {
        //               grid   rocks  slack  turns  start facing
        tier.pick(
            /* tier 1 */ Settings(columns: 5, rows: 6, rockDensity: 0.18, slack: 4, minTurns: 2, startHeadings: [.up]),
            /* tier 2 */ Settings(columns: 6, rows: 7, rockDensity: 0.22, slack: 2, minTurns: 3, startHeadings: [.up]),
            /* tier 3 */ Settings(columns: 6, rows: 8, rockDensity: 0.25, slack: 2, minTurns: 4, startHeadings: [.left, .right]),
            /* tier 4 */ Settings(columns: 7, rows: 8, rockDensity: 0.28, slack: 2, minTurns: 5, startHeadings: [.left, .right]),
            /* tier 5 */ Settings(columns: 7, rows: 9, rockDensity: 0.3, slack: 2, minTurns: 6, startHeadings: [.left, .right]),
            /* tier 6 */ Settings(columns: 8, rows: 9, rockDensity: 0.32, slack: 2, minTurns: 7, startHeadings: [.left, .right])
        )
    }

    static func settings(difficulty: Double) -> Settings {
        settings(for: Tier(difficulty: difficulty))
    }

    static func make(difficulty: Double, rng: inout SeededRNG) -> PathfinderPuzzle {
        let settings = settings(difficulty: difficulty)
        let columns = settings.columns, rows = settings.rows
        for _ in 0..<maxAttempts {
            let start = PathfinderPuzzle.Cell(column: Int.random(in: 0..<columns, using: &rng), row: rows - 1)
            let goal = PathfinderPuzzle.Cell(column: Int.random(in: 0..<columns, using: &rng), row: 0)
            let heading = settings.startHeadings.randomElement(using: &rng) ?? .up
            var blocked = (0..<(columns * rows)).map { _ in rng.chance(settings.rockDensity) }
            blocked[start.row * columns + start.column] = false
            blocked[goal.row * columns + goal.column] = false
            let candidate = PathfinderPuzzle(
                columns: columns, rows: rows, blocked: blocked, start: start, startHeading: heading, goal: goal,
                shortest: 0, moveLimit: 0
            )
            // Keep only grids the solver can finish, with enough turns, and whose shortest route never
            // heads back down: a route that doubles back makes the start look like a dead end.
            guard let route = solve(candidate), turns(in: route) >= settings.minTurns,
                  !headsDown(route, from: heading) else { continue }
            return PathfinderPuzzle(
                columns: columns, rows: rows, blocked: blocked, start: start, startHeading: heading, goal: goal,
                shortest: route.count, moveLimit: route.count + settings.slack
            )
        }
        // Practically unreachable (tests check many seeds): an open grid, straight up.
        let start = PathfinderPuzzle.Cell(column: columns / 2, row: rows - 1)
        return PathfinderPuzzle(
            columns: columns, rows: rows, blocked: Array(repeating: false, count: columns * rows),
            start: start, startHeading: .up, goal: .init(column: columns / 2, row: 0),
            shortest: rows - 1, moveLimit: rows - 1 + settings.slack
        )
    }

    /// A shortest move list from the start to the goal, or nil when it can't be reached.
    static func solve(_ puzzle: PathfinderPuzzle) -> [PathfinderMove]? {
        solve(puzzle, from: puzzle.start, facing: puzzle.startHeading)
    }

    /// A shortest move list from `cell`, facing `heading`, to the goal, or nil when it can't be reached.
    /// Breadth-first over (cell, heading), since the same cell can be entered facing different ways.
    static func solve(_ puzzle: PathfinderPuzzle, from cell: PathfinderPuzzle.Cell,
                      facing heading: PathfinderHeading) -> [PathfinderMove]? {
        struct State: Hashable {
            let cell: PathfinderPuzzle.Cell
            let heading: PathfinderHeading
        }
        let first = State(cell: cell, heading: heading)
        var parent: [State: (from: State, move: PathfinderMove)] = [:]
        var seen: Set<State> = [first]
        var queue = [first]
        var head = 0
        while head < queue.count {
            let state = queue[head]
            head += 1
            if state.cell == puzzle.goal {
                var moves: [PathfinderMove] = []
                var current = state
                while let step = parent[current] {
                    moves.append(step.move)
                    current = step.from
                }
                return moves.reversed()
            }
            for move in PathfinderMove.allCases {
                let heading = state.heading.applying(move)
                let cell = state.cell.moved(heading)
                guard !puzzle.isBlocked(cell) else { continue }
                let next = State(cell: cell, heading: heading)
                guard !seen.contains(next) else { continue }
                seen.insert(next)
                parent[next] = (from: state, move: move)
                queue.append(next)
            }
        }
        return nil
    }

    /// Whether following `moves` from `heading` ever steps down the board, away from the flag's row.
    static func headsDown(_ moves: [PathfinderMove], from heading: PathfinderHeading) -> Bool {
        var heading = heading
        for move in moves {
            heading = heading.applying(move)
            if heading == .down { return true }
        }
        return false
    }

    static func turns(in moves: [PathfinderMove]) -> Int {
        moves.filter { $0 != .forward }.count
    }
}
