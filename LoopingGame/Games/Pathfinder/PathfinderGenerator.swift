import Foundation

/// One grid. Cells are (column, row) with row 0 at the top. The player starts on the bottom row
/// (near the middle from tier 4) and steers with moves relative to the way they face: turn left and step, step forward, or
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
    /// Where the player starts.
    enum Start: Equatable {
        /// On the bottom row, with the flag on the top row.
        case bottom
        /// Near the middle of the board, facing any way, with the flag on the edge: there are routes
        /// off in several directions and the player has to pick one quickly.
        case middle
    }

    /// How many ways to the flag fit in the move limit.
    enum Routes: Equatable {
        /// No rule beyond a route existing.
        case any
        /// At least two of the three first moves still reach the flag within the limit.
        case several
        /// Exactly one route fits the limit (no slack and a single shortest route), and another first
        /// move also leads to the flag but needs a few moves too many, so it looks just as good.
        case onlyOne
    }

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
        /// Which way the player can start facing. From the bottom row, sideways swaps how left and right
        /// feel from the first move; never down, since that faces the edge, and getting back up means
        /// doubling back, which reads as a trap. A middle start faces any way.
        let startHeadings: [PathfinderHeading]
        var start: Start = .bottom
        var routes: Routes = .any
    }

    static let maxAttempts = 1500

    /// A middle start's flag is at least this many cells away (across plus down).
    static let minGoalDistance = 5

    /// In `Routes.onlyOne`, the decoy route is at most this many moves over the limit.
    static let decoyExtra = 4

    // MARK: - Tuning table (one row per difficulty tier)

    /// Per-tier settings. Edit here to tune. Tiers 1 to 3 climb from the bottom row to the top; from
    /// tier 4 the player starts in the middle with a choice of ways, and at tier 6 only one fits.
    static func settings(for tier: Tier) -> Settings {
        let any = PathfinderHeading.allCases
        //               grid   rocks  slack  turns  start facing
        return tier.pick(
            /* tier 1 */ Settings(columns: 5, rows: 6, rockDensity: 0.18, slack: 4, minTurns: 2, startHeadings: [.up]),
            /* tier 2 */ Settings(columns: 6, rows: 7, rockDensity: 0.22, slack: 2, minTurns: 3, startHeadings: [.up]),
            /* tier 3 */ Settings(columns: 6, rows: 8, rockDensity: 0.25, slack: 2, minTurns: 4, startHeadings: [.left, .right]),
            /* tier 4 */ Settings(columns: 7, rows: 8, rockDensity: 0.28, slack: 2, minTurns: 4, startHeadings: any,
                                  start: .middle, routes: .several),
            /* tier 5 */ Settings(columns: 7, rows: 9, rockDensity: 0.3, slack: 2, minTurns: 5, startHeadings: any,
                                  start: .middle, routes: .several),
            /* tier 6 */ Settings(columns: 8, rows: 9, rockDensity: 0.32, slack: 0, minTurns: 5, startHeadings: any,
                                  start: .middle, routes: .onlyOne)
        )
    }

    static func settings(difficulty: Double) -> Settings {
        settings(for: Tier(difficulty: difficulty))
    }

    static func make(difficulty: Double, rng: inout SeededRNG) -> PathfinderPuzzle {
        typealias Cell = PathfinderPuzzle.Cell
        let settings = settings(difficulty: difficulty)
        let columns = settings.columns, rows = settings.rows
        for _ in 0..<maxAttempts {
            let start: Cell, goal: Cell
            switch settings.start {
            case .bottom:
                start = Cell(column: Int.random(in: 0..<columns, using: &rng), row: rows - 1)
                goal = Cell(column: Int.random(in: 0..<columns, using: &rng), row: 0)
            case .middle:
                start = Cell(column: Int.random(in: (columns - 1) / 2...columns / 2, using: &rng),
                             row: Int.random(in: (rows - 1) / 2...rows / 2, using: &rng))
                let goals = edgeCells(columns: columns, rows: rows).filter { distance($0, start) >= minGoalDistance }
                goal = goals.randomElement(using: &rng) ?? Cell(column: 0, row: 0)
            }
            let heading = settings.startHeadings.randomElement(using: &rng) ?? .up
            var blocked = (0..<(columns * rows)).map { _ in rng.chance(settings.rockDensity) }
            blocked[start.row * columns + start.column] = false
            blocked[goal.row * columns + goal.column] = false
            let candidate = PathfinderPuzzle(
                columns: columns, rows: rows, blocked: blocked, start: start, startHeading: heading, goal: goal,
                shortest: 0, moveLimit: 0
            )
            // Keep only grids the solver can finish, with enough turns. From the bottom row the shortest
            // route must never head back down: a route that doubles back makes the start look like a dead end.
            guard let route = solve(candidate), turns(in: route) >= settings.minTurns,
                  settings.start == .middle || !headsDown(route, from: heading) else { continue }
            let puzzle = PathfinderPuzzle(
                columns: columns, rows: rows, blocked: blocked, start: start, startHeading: heading, goal: goal,
                shortest: route.count, moveLimit: route.count + settings.slack
            )
            guard hasRoutes(puzzle, settings.routes) else { continue }
            return puzzle
        }
        // Practically unreachable (tests check many seeds): an open grid, straight up.
        let start = PathfinderPuzzle.Cell(column: columns / 2, row: rows - 1)
        return PathfinderPuzzle(
            columns: columns, rows: rows, blocked: Array(repeating: false, count: columns * rows),
            start: start, startHeading: .up, goal: .init(column: columns / 2, row: 0),
            shortest: rows - 1, moveLimit: rows - 1 + settings.slack
        )
    }

    /// Whether the puzzle's routes match the rule.
    static func hasRoutes(_ puzzle: PathfinderPuzzle, _ routes: Routes) -> Bool {
        switch routes {
        case .any:
            return true
        case .several:
            return firstMoveRouteLengths(puzzle).filter { ($0 ?? .max) <= puzzle.moveLimit }.count >= 2
        case .onlyOne:
            let lengths = firstMoveRouteLengths(puzzle).compactMap { $0 }
            return puzzle.moveLimit == puzzle.shortest && shortestRouteCount(puzzle) == 1
                && lengths.filter { $0 <= puzzle.moveLimit }.count == 1
                && lengths.contains { $0 > puzzle.moveLimit && $0 <= puzzle.moveLimit + decoyExtra }
        }
    }

    /// For each first move (left, forward, right), the fewest moves to the flag that start with it, or
    /// nil when it crashes or can't reach the flag.
    static func firstMoveRouteLengths(_ puzzle: PathfinderPuzzle) -> [Int?] {
        PathfinderMove.allCases.map { move in
            let heading = puzzle.startHeading.applying(move)
            let cell = puzzle.start.moved(heading)
            guard !puzzle.isBlocked(cell) else { return nil }
            return solve(puzzle, from: cell, facing: heading).map { $0.count + 1 }
        }
    }

    /// How many different shortest routes reach the flag, counting no higher than 2.
    static func shortestRouteCount(_ puzzle: PathfinderPuzzle) -> Int {
        struct State: Hashable {
            let cell: PathfinderPuzzle.Cell
            let heading: PathfinderHeading
        }
        let first = State(cell: puzzle.start, heading: puzzle.startHeading)
        var distance: [State: Int] = [first: 0]
        var count: [State: Int] = [first: 1]
        var queue = [first]
        var head = 0
        var goalDistance = Int.max
        var routes = 0
        while head < queue.count {
            let state = queue[head]
            head += 1
            let d = distance[state]!
            if d > goalDistance { break }
            if state.cell == puzzle.goal {
                goalDistance = d
                routes = min(2, routes + count[state]!)
                continue
            }
            for move in PathfinderMove.allCases {
                let heading = state.heading.applying(move)
                let cell = state.cell.moved(heading)
                guard !puzzle.isBlocked(cell) else { continue }
                let next = State(cell: cell, heading: heading)
                if let known = distance[next] {
                    if known == d + 1 { count[next] = min(2, count[next]! + count[state]!) }
                } else {
                    distance[next] = d + 1
                    count[next] = count[state]!
                    queue.append(next)
                }
            }
        }
        return routes
    }

    private static func edgeCells(columns: Int, rows: Int) -> [PathfinderPuzzle.Cell] {
        (0..<rows).flatMap { row in (0..<columns).map { PathfinderPuzzle.Cell(column: $0, row: row) } }
            .filter { $0.row == 0 || $0.row == rows - 1 || $0.column == 0 || $0.column == columns - 1 }
    }

    private static func distance(_ a: PathfinderPuzzle.Cell, _ b: PathfinderPuzzle.Cell) -> Int {
        abs(a.column - b.column) + abs(a.row - b.row)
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
