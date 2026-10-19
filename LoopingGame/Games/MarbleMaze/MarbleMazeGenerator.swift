import Foundation

/// One tilt maze. Coordinates are abstract: one unit per cell, x runs 0...columns left to right
/// and y runs 0...rows **top to bottom**. Cell (column, row) spans x column...column+1 and
/// y row...row+1. The maze is perfect: exactly one route between any two cells.
struct MarbleMazePuzzle: Equatable {
    struct Cell: Hashable {
        let column: Int
        let row: Int

        var center: Point { Point(x: Double(column) + 0.5, y: Double(row) + 0.5) }
    }

    struct Point: Equatable {
        let x: Double
        let y: Double

        func distance(to other: Point) -> Double { hypot(x - other.x, y - other.y) }
    }

    /// A straight wall, thickened to `wallHalfWidth` on each side with round ends.
    struct Segment: Equatable {
        let a: Point
        let b: Point

        /// The point on the segment closest to `p`.
        func closest(to p: Point) -> Point {
            let dx = b.x - a.x, dy = b.y - a.y
            let length2 = dx * dx + dy * dy
            guard length2 > 0 else { return a }
            let t = min(max(((p.x - a.x) * dx + (p.y - a.y) * dy) / length2, 0), 1)
            return Point(x: a.x + dx * t, y: a.y + dy * t)
        }

        func distance(to p: Point) -> Double { closest(to: p).distance(to: p) }
    }

    let columns: Int
    let rows: Int
    /// Passage from (c, r) to (c + 1, r), indexed `r * columns + c`.
    let openEast: [Bool]
    /// Passage from (c, r) to (c, r + 1), indexed `r * columns + c`.
    let openSouth: [Bool]
    let start: Cell
    let goal: Cell
    /// The only route, from `start` to `goal` inclusive.
    let solution: [Cell]
    /// Holes on the route (pushed toward a wall or corner of a cell the marble must cross) and
    /// beside it (in the doorway of a side cell). The marble is lost when its centre comes within
    /// `captureRadius` of one.
    let holes: [Point]
    /// Extra width, beyond the marble's diameter, the generator guaranteed in every lane past the
    /// holes: a disc of radius `marbleRadius + laneMargin / 2` can roll from start to goal (and to
    /// the bonus) without touching a hole or a wall.
    let laneMargin: Double
    /// The optional "+N" coin in a dead end off the route.
    let bonus: Point?
    let bonusSeconds: Int

    static let wallHalfWidth = 0.05
    static let marbleRadius = 0.14
    static let holeRadius = 0.21
    /// The marble drops once its centre is over the hole, a little inside the rim.
    static var captureRadius: Double { holeRadius - 0.03 }
    /// The marble wins once its centre is inside this circle around the goal cell's centre.
    static let goalRadius = 0.24
    static let bonusRadius = 0.2
    /// The marble's centre stays this far from every wall's centre line.
    static var contactDistance: Double { marbleRadius + wallHalfWidth }

    var cellCount: Int { columns * rows }
    /// Moves along the route.
    var pathLength: Int { solution.count - 1 }

    func contains(_ cell: Cell) -> Bool {
        (0..<columns).contains(cell.column) && (0..<rows).contains(cell.row)
    }

    /// Whether the marble can roll straight from `a` to the neighbouring cell `b`.
    func isOpen(_ a: Cell, _ b: Cell) -> Bool {
        guard contains(a), contains(b) else { return false }
        let dc = b.column - a.column, dr = b.row - a.row
        switch (dc, dr) {
        case (1, 0): return openEast[a.row * columns + a.column]
        case (-1, 0): return openEast[b.row * columns + b.column]
        case (0, 1): return openSouth[a.row * columns + a.column]
        case (0, -1): return openSouth[b.row * columns + b.column]
        default: return false
        }
    }

    func neighbors(of cell: Cell) -> [Cell] {
        [(1, 0), (-1, 0), (0, 1), (0, -1)]
            .map { Cell(column: cell.column + $0.0, row: cell.row + $0.1) }
            .filter { isOpen(cell, $0) }
    }

    /// The cell a point lies in, clamped to the board.
    func cell(at p: Point) -> Cell {
        Cell(column: min(max(Int(p.x.rounded(.down)), 0), columns - 1),
             row: min(max(Int(p.y.rounded(.down)), 0), rows - 1))
    }

    /// Every wall, with runs along one grid line merged into a single segment.
    var walls: [Segment] {
        var result: [Segment] = []
        // Horizontal grid lines y = r.
        for r in 0...rows {
            var runStart: Int?
            for c in 0...columns {
                let solid = c < columns && (r == 0 || r == rows || !openSouth[(r - 1) * columns + c])
                if solid, runStart == nil { runStart = c }
                if !solid, let s = runStart {
                    result.append(Segment(a: Point(x: Double(s), y: Double(r)), b: Point(x: Double(c), y: Double(r))))
                    runStart = nil
                }
            }
        }
        // Vertical grid lines x = c.
        for c in 0...columns {
            var runStart: Int?
            for r in 0...rows {
                let solid = r < rows && (c == 0 || c == columns || !openEast[r * columns + c - 1])
                if solid, runStart == nil { runStart = r }
                if !solid, let s = runStart {
                    result.append(Segment(a: Point(x: Double(c), y: Double(s)), b: Point(x: Double(c), y: Double(r))))
                    runStart = nil
                }
            }
        }
        return result
    }

    /// Shortest distance from `p` to the route drawn through the cell centres.
    func distanceToSolution(_ p: Point) -> Double {
        guard solution.count > 1 else { return solution.first.map { $0.center.distance(to: p) } ?? .infinity }
        return zip(solution, solution.dropFirst())
            .map { Segment(a: $0.0.center, b: $0.1.center).distance(to: p) }
            .min() ?? .infinity
    }
}


enum MarbleMazeGenerator {
    typealias Cell = MarbleMazePuzzle.Cell
    typealias Point = MarbleMazePuzzle.Point

    struct Settings: Equatable {
        let columns: Int
        let rows: Int
        /// Moves from start to goal along the only route.
        let pathLength: ClosedRange<Int>
        /// Holes inside cells on the route, pushed toward a wall or a corner.
        let routeHoles: Int
        /// Holes in the doorway of side cells, which catch a marble that overshoots a junction.
        let sideHoles: Int
        /// Width beyond the marble's diameter left in every lane past the holes.
        let laneMargin: Double
        /// How far a side hole sits from its cell's centre toward the route (0...0.5).
        let sideOffset: Double
    }

    /// Seconds the bonus coin is worth.
    static let bonusSeconds = 3
    /// The bonus coin's dead end is at most this many moves off the route.
    static let maxBonusDetour = 2
    /// A route hole's centre is at most this far from its cell's centre line, so a marble rolling
    /// straight down the middle drops in.
    static var maxPush: Double { MarbleMazePuzzle.captureRadius - 0.03 }
    /// How far a route hole can slide along its corridor from the cell's centre.
    static let maxSlide = 0.15
    /// Free margin a side hole's capture circle keeps from the route through the cell centres.
    static let sideClearance = 0.3
    /// Gap between the rims of any two holes.
    static let holeGap = 0.04
    static let maxAttempts = 400

    // MARK: - Tuning table (one row per difficulty tier)

    /// Per-tier settings. Edit here to tune. Higher tiers have bigger mazes, more holes and
    /// narrower lanes past them.
    static func settings(for tier: Tier) -> Settings {
        //               grid                path        route side  lane margin  side offset
        tier.pick(
            /* tier 1 */ Settings(columns: 3, rows: 4, pathLength: 4...5, routeHoles: 2, sideHoles: 0, laneMargin: 0.09, sideOffset: 0),
            /* tier 2 */ Settings(columns: 4, rows: 5, pathLength: 6...7, routeHoles: 3, sideHoles: 0, laneMargin: 0.08, sideOffset: 0),
            /* tier 3 */ Settings(columns: 4, rows: 6, pathLength: 7...8, routeHoles: 4, sideHoles: 0, laneMargin: 0.07, sideOffset: 0),
            /* tier 4 */ Settings(columns: 5, rows: 6, pathLength: 8...9, routeHoles: 4, sideHoles: 1, laneMargin: 0.06, sideOffset: 0.3),
            /* tier 5 */ Settings(columns: 5, rows: 7, pathLength: 9...10, routeHoles: 5, sideHoles: 1, laneMargin: 0.05, sideOffset: 0.35),
            /* tier 6 */ Settings(columns: 6, rows: 7, pathLength: 10...11, routeHoles: 6, sideHoles: 2, laneMargin: 0.04, sideOffset: 0.4)
        )
    }

    static func settings(difficulty: Double) -> Settings {
        settings(for: Tier(difficulty: difficulty))
    }

    /// The narrowest a route hole may sit from its cell's centre line so the lane on the far side
    /// is at least the marble's diameter plus `margin` wide.
    static func minPush(margin: Double) -> Double {
        // Lane = (1/2 − wall) − (holeRadius − push), the hole's far rim to the opposite wall.
        2 * MarbleMazePuzzle.marbleRadius + margin + MarbleMazePuzzle.holeRadius - (0.5 - MarbleMazePuzzle.wallHalfWidth)
    }

    static func make(difficulty: Double, rng: inout SeededRNG) -> MarbleMazePuzzle {
        let settings = settings(difficulty: difficulty)
        var fallback: MarbleMazePuzzle?
        for _ in 0..<maxAttempts {
            let (east, south) = carve(columns: settings.columns, rows: settings.rows, rng: &rng)
            let maze = MarbleMazePuzzle(
                columns: settings.columns, rows: settings.rows, openEast: east, openSouth: south,
                start: .init(column: 0, row: 0), goal: .init(column: 0, row: 0), solution: [],
                holes: [], laneMargin: settings.laneMargin, bonus: nil, bonusSeconds: bonusSeconds
            )
            let start = Cell(
                column: Int.random(in: 0..<settings.columns, using: &rng),
                row: Int.random(in: 0..<settings.rows, using: &rng)
            )
            let parent = tree(maze, from: start)
            let goals = allCells(maze).filter { settings.pathLength.contains(route(to: $0, parent: parent).count - 1) }
            guard let goal = goals.randomElement(using: &rng) else { continue }
            let solution = route(to: goal, parent: parent)
            let routed = MarbleMazePuzzle(
                columns: maze.columns, rows: maze.rows, openEast: east, openSouth: south,
                start: start, goal: goal, solution: solution,
                holes: [], laneMargin: settings.laneMargin, bonus: nil, bonusSeconds: bonusSeconds
            )
            let detour = placeBonus(routed, rng: &rng)
            let bonus = detour.last?.center
            let lanes = LaneGrid(puzzle: routed, cells: Set(solution + detour), margin: settings.laneMargin)
            let targets = [goal.center] + (bonus.map { [$0] } ?? [])
            var holes = placeRouteHoles(routed, lanes: lanes, targets: targets, settings: settings, rng: &rng)
            guard holes.count == settings.routeHoles else { continue }
            holes += placeSideHoles(
                routed, existing: holes, avoiding: Set(detour), lanes: lanes, targets: targets,
                settings: settings, rng: &rng
            )
            let puzzle = MarbleMazePuzzle(
                columns: maze.columns, rows: maze.rows, openEast: east, openSouth: south,
                start: start, goal: goal, solution: solution,
                holes: holes, laneMargin: settings.laneMargin, bonus: bonus, bonusSeconds: bonusSeconds
            )
            if fallback == nil { fallback = puzzle }
            if holes.count == settings.routeHoles + settings.sideHoles { return puzzle }
        }
        // Practically unreachable (tests check many seeds).
        return fallback!
    }

    // MARK: - Maze

    /// Recursive backtracker (iterative depth-first search): a perfect maze over the grid.
    static func carve(columns: Int, rows: Int, rng: inout SeededRNG) -> (east: [Bool], south: [Bool]) {
        var east = [Bool](repeating: false, count: columns * rows)
        var south = [Bool](repeating: false, count: columns * rows)
        var visited = [Bool](repeating: false, count: columns * rows)
        let first = Int.random(in: 0..<(columns * rows), using: &rng)
        var stack = [first]
        visited[first] = true
        while let index = stack.last {
            let c = index % columns, r = index / columns
            var options: [(Int, Int)] = []
            if c + 1 < columns, !visited[index + 1] { options.append((1, 0)) }
            if c > 0, !visited[index - 1] { options.append((-1, 0)) }
            if r + 1 < rows, !visited[index + columns] { options.append((0, 1)) }
            if r > 0, !visited[index - columns] { options.append((0, -1)) }
            guard let (dc, dr) = options.randomElement(using: &rng) else {
                stack.removeLast()
                continue
            }
            let next = (r + dr) * columns + (c + dc)
            switch (dc, dr) {
            case (1, 0): east[index] = true
            case (-1, 0): east[next] = true
            case (0, 1): south[index] = true
            default: south[next] = true
            }
            visited[next] = true
            stack.append(next)
        }
        return (east, south)
    }

    static func allCells(_ maze: MarbleMazePuzzle) -> [Cell] {
        (0..<maze.rows).flatMap { r in (0..<maze.columns).map { Cell(column: $0, row: r) } }
    }

    /// Breadth-first tree from `root`: each reachable cell's parent (the root maps to itself).
    static func tree(_ maze: MarbleMazePuzzle, from root: Cell) -> [Cell: Cell] {
        var parent = [root: root]
        var queue = [root]
        var head = 0
        while head < queue.count {
            let cell = queue[head]
            head += 1
            for next in maze.neighbors(of: cell) where parent[next] == nil {
                parent[next] = cell
                queue.append(next)
            }
        }
        return parent
    }

    /// The route from the tree's root to `cell`, root first.
    static func route(to cell: Cell, parent: [Cell: Cell]) -> [Cell] {
        guard parent[cell] != nil else { return [] }
        var cells = [cell]
        while let p = parent[cells.last!], p != cells.last! { cells.append(p) }
        return cells.reversed()
    }

    // MARK: - Bonus and holes

    /// Picks a dead end a short detour off the route. Returns the detour's cells from the first
    /// cell off the route to the dead end (the coin sits in the last one), or [] when there's none.
    static func placeBonus(_ puzzle: MarbleMazePuzzle, rng: inout SeededRNG) -> [Cell] {
        let onRoute = Set(puzzle.solution)
        var options: [[Cell]] = []
        for cell in allCells(puzzle) where !onRoute.contains(cell) && puzzle.neighbors(of: cell).count == 1 {
            // Walk back toward the route.
            var detour = [cell]
            var previous: Cell?
            var current = cell
            while detour.count <= maxBonusDetour {
                guard let next = puzzle.neighbors(of: current).first(where: { $0 != previous }) else { break }
                if onRoute.contains(next) {
                    options.append(detour.reversed())
                    break
                }
                // A fork before the route: the coin would be too far in.
                guard puzzle.neighbors(of: next).count == 2 else { break }
                previous = current
                current = next
                detour.append(next)
            }
        }
        return options.randomElement(using: &rng) ?? []
    }

    /// Where a hole may go in route cell `index`: pushed off the centre line toward one wall
    /// (a straight cell) or toward the outer or inner corner (a turn), far enough that a lane at
    /// least `laneMargin` wider than the marble is left, and near enough that the middle drops.
    static func routeHoleOptions(
        _ puzzle: MarbleMazePuzzle, index: Int, settings: Settings, rng: inout SeededRNG
    ) -> [Point] {
        let cell = puzzle.solution[index]
        let before = puzzle.solution[index - 1], after = puzzle.solution[index + 1]
        let inX = Double(before.column - cell.column), inY = Double(before.row - cell.row)
        let outX = Double(after.column - cell.column), outY = Double(after.row - cell.row)
        let center = cell.center
        let low = minPush(margin: settings.laneMargin) + 0.005
        let push = Double.lerp(low, max(low, maxPush), rng.unit())
        var options: [Point]
        if inX == -outX, inY == -outY {
            // Straight: slide along the corridor, push across it.
            let slide = (rng.unit() * 2 - 1) * maxSlide
            let acrossX = outY, acrossY = outX
            options = [1.0, -1.0].map { side in
                Point(x: center.x + outX * slide + acrossX * push * side, y: center.y + outY * slide + acrossY * push * side)
            }
        } else {
            // Turn: toward the outer corner (between the walls) or the inner one (between the doors).
            let diagonal = push / 2.0.squareRoot()
            options = [-1.0, 1.0].map { side in
                Point(x: center.x + (inX + outX) * diagonal * side, y: center.y + (inY + outY) * diagonal * side)
            }
        }
        options.shuffle(using: &rng)
        return options
    }

    static func placeRouteHoles(
        _ puzzle: MarbleMazePuzzle, lanes: LaneGrid, targets: [Point], settings: Settings, rng: inout SeededRNG
    ) -> [Point] {
        // Never in the start or the goal cell.
        var indices = Array(1..<(puzzle.solution.count - 1))
        indices.shuffle(using: &rng)
        var holes: [Point] = []
        for index in indices where holes.count < settings.routeHoles {
            for hole in routeHoleOptions(puzzle, index: index, settings: settings, rng: &rng) {
                guard spaced(hole, from: holes) else { continue }
                if lanes.connects(puzzle.start.center, to: targets, holes: holes + [hole]) {
                    holes.append(hole)
                    break
                }
            }
        }
        return holes
    }

    /// Drops holes in side cells that open onto the route, nudged toward the doorway, keeping
    /// clear of the route, the goal and the bonus detour.
    static func placeSideHoles(
        _ puzzle: MarbleMazePuzzle, existing: [Point], avoiding: Set<Cell>, lanes: LaneGrid, targets: [Point],
        settings: Settings, rng: inout SeededRNG
    ) -> [Point] {
        guard settings.sideHoles > 0 else { return [] }
        let onRoute = Set(puzzle.solution)
        var candidates: [(side: Cell, route: Cell)] = []
        // Not beside the start, so the first push is never a trap.
        for cell in puzzle.solution.dropFirst() {
            for side in puzzle.neighbors(of: cell) where !onRoute.contains(side) && !avoiding.contains(side) {
                candidates.append((side, cell))
            }
        }
        candidates.shuffle(using: &rng)
        var holes: [Point] = []
        let keepOut = MarbleMazePuzzle.captureRadius + sideClearance
        for (side, cell) in candidates where holes.count < settings.sideHoles {
            let from = side.center, toward = cell.center
            let hole = Point(
                x: from.x + (toward.x - from.x) * settings.sideOffset,
                y: from.y + (toward.y - from.y) * settings.sideOffset
            )
            guard puzzle.distanceToSolution(hole) >= keepOut, spaced(hole, from: existing + holes),
                  lanes.connects(puzzle.start.center, to: targets, holes: existing + holes + [hole]) else { continue }
            holes.append(hole)
        }
        return holes
    }

    static func spaced(_ hole: Point, from holes: [Point]) -> Bool {
        holes.allSatisfy { $0.distance(to: hole) >= 2 * MarbleMazePuzzle.holeRadius + holeGap }
    }
}

/// Positions a "fat" marble's centre can take: a grid over a set of cells, keeping the marble,
/// widened by half the lane margin, clear of every wall. `connects` and `path` then also keep
/// it clear of the holes, so a path means every lane past them is at least the marble's
/// diameter plus the margin wide.
struct LaneGrid {
    typealias Cell = MarbleMazePuzzle.Cell
    typealias Point = MarbleMazePuzzle.Point

    static let perCell = 40
    static var spacing: Double { 1 / Double(perCell) }

    let width: Int
    let height: Int
    /// The fat marble's radius.
    let radius: Double
    /// Inside one of the cells and clear of the walls.
    private let open: [Bool]

    init(puzzle: MarbleMazePuzzle, cells: Set<Cell>, margin: Double) {
        let n = Self.perCell
        width = puzzle.columns * n + 1
        height = puzzle.rows * n + 1
        radius = MarbleMazePuzzle.marbleRadius + margin / 2
        let keep = MarbleMazePuzzle.wallHalfWidth + radius
        let walls = puzzle.walls
        var open = [Bool](repeating: false, count: width * height)
        for cell in cells {
            let center = cell.center
            let nearby = walls.filter { $0.distance(to: center) < 0.75 + keep }
            for j in 0...n {
                for i in 0...n {
                    let x = cell.column * n + i, y = cell.row * n + j
                    let p = Point(x: Double(x) * Self.spacing, y: Double(y) * Self.spacing)
                    open[y * width + x] = nearby.allSatisfy { $0.distance(to: p) >= keep }
                }
            }
        }
        self.open = open
    }

    private func node(_ p: Point) -> Int {
        let x = min(max(Int((p.x / Self.spacing).rounded()), 0), width - 1)
        let y = min(max(Int((p.y / Self.spacing).rounded()), 0), height - 1)
        return y * width + x
    }

    private func point(_ index: Int) -> Point {
        Point(x: Double(index % width) * Self.spacing, y: Double(index / width) * Self.spacing)
    }

    /// Breadth-first search from `from`, avoiding the holes. Returns each reached node's parent.
    private func search(from: Point, holes: [Point]) -> [Int] {
        var free = open
        let keep = MarbleMazePuzzle.holeRadius + radius
        let reach = Int((keep / Self.spacing).rounded(.up))
        for hole in holes {
            let center = node(hole)
            let cx = center % width, cy = center / width
            for y in max(0, cy - reach)...min(height - 1, cy + reach) {
                for x in max(0, cx - reach)...min(width - 1, cx + reach) where free[y * width + x] {
                    if point(y * width + x).distance(to: hole) < keep { free[y * width + x] = false }
                }
            }
        }
        var parent = [Int](repeating: -1, count: width * height)
        let first = node(from)
        guard free[first] else { return parent }
        parent[first] = first
        var queue = [first]
        var head = 0
        while head < queue.count {
            let index = queue[head]
            head += 1
            let x = index % width, y = index / width
            for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                let nx = x + dx, ny = y + dy
                guard nx >= 0, nx < width, ny >= 0, ny < height else { continue }
                let next = ny * width + nx
                guard free[next], parent[next] == -1 else { continue }
                parent[next] = index
                queue.append(next)
            }
        }
        return parent
    }

    /// Whether the fat marble can roll from `from` to every target past the holes.
    func connects(_ from: Point, to targets: [Point], holes: [Point]) -> Bool {
        let parent = search(from: from, holes: holes)
        return targets.allSatisfy { parent[node($0)] != -1 }
    }

    /// A shortest grid path from `from` to `to` past the holes, or nil when there's none.
    func path(from: Point, to: Point, holes: [Point]) -> [Point]? {
        let parent = search(from: from, holes: holes)
        var index = node(to)
        guard parent[index] != -1 else { return nil }
        var nodes = [index]
        while parent[index] != index {
            index = parent[index]
            nodes.append(index)
        }
        return nodes.reversed().map(point)
    }
}
