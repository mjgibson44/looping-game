import Foundation

/// Board cell. Row 0 is the top (screen coordinates).
struct SnakeCell: Hashable {
    var x: Int
    var y: Int

    static func + (cell: SnakeCell, direction: SnakeDirection) -> SnakeCell {
        let d = direction.delta
        return SnakeCell(x: cell.x + d.x, y: cell.y + d.y)
    }

    var neighbors: [SnakeCell] { SnakeDirection.allCases.map { self + $0 } }
}

enum SnakeDirection: CaseIterable, Equatable {
    case up, down, left, right

    var delta: (x: Int, y: Int) {
        switch self {
        case .up: (0, -1)
        case .down: (0, 1)
        case .left: (-1, 0)
        case .right: (1, 0)
        }
    }

    var opposite: SnakeDirection {
        switch self {
        case .up: .down
        case .down: .up
        case .left: .right
        case .right: .left
        }
    }
}

/// Cosmetic item kinds; each has its own symbol and colour in the view.
enum SnakeItemKind: CaseIterable, Equatable {
    case apple, star, diamond, heart
}

struct SnakeItem: Equatable {
    let cell: SnakeCell
    let kind: SnakeItemKind
}

struct SnakePuzzle: Equatable {
    static let size = 20
    static let startLength = 4
    /// Free cells required straight ahead of the head at the start.
    static let startRunway = 9

    let obstacles: Set<SnakeCell>
    /// Starting body, head first.
    let start: [SnakeCell]
    let startDirection: SnakeDirection
    /// Items needed to win.
    let itemsToCollect: Int
    /// Items on the board at once (while more remain to spawn).
    let concurrentItems: Int
    let initialItems: [SnakeItem]
    /// Seconds per snake move.
    let tickInterval: Double
    /// Pause before the first move.
    let startDelay: Double
    /// Seeds the deterministic spawning of later items.
    let spawnSeed: UInt64

    static func inBounds(_ cell: SnakeCell) -> Bool {
        cell.x >= 0 && cell.x < size && cell.y >= 0 && cell.y < size
    }
}

enum SnakeGenerator {
    /// Difficulty mapping:
    /// - items to collect: 4 (d=0) → 7 (d=1)
    /// - tick: 0.15s (d=0) → 0.08s (d=1) per move (about the same board-crossing speed as a 12×12 grid at 0.24s → 0.13s)
    /// - obstacle pieces: 5 → 9 (each 1–3 cells)
    /// - items on board at once: 2 below d=0.5, then 1
    static func make(difficulty: Double, rng: inout SeededRNG) -> SnakePuzzle {
        let itemsToCollect = Int.lerp(4, 7, difficulty)
        let concurrent = difficulty < 0.5 ? 2 : 1
        let obstacleCount = Int.lerp(5, 9, difficulty)

        var obstacles: Set<SnakeCell> = []
        var start: (body: [SnakeCell], direction: SnakeDirection)?
        for _ in 0..<200 {
            obstacles = placeObstacles(count: obstacleCount, rng: &rng)
            guard isOpenLayout(obstacles) else { continue }
            start = chooseStart(obstacles: obstacles, rng: &rng)
            if start != nil { break }
        }
        if start == nil {
            // Practically unreachable: an empty board always has a valid start.
            obstacles = []
            start = chooseStart(obstacles: obstacles, rng: &rng)
        }
        let body = start!.body

        var items: [SnakeItem] = []
        for _ in 0..<min(concurrent, itemsToCollect) {
            let occupied = Set(body).union(items.map(\.cell))
            if let item = spawnItem(obstacles: obstacles, occupied: occupied, head: body[0], previous: items.last?.kind, rng: &rng) {
                items.append(item)
            }
        }

        return SnakePuzzle(
            obstacles: obstacles,
            start: body,
            startDirection: start!.direction,
            itemsToCollect: itemsToCollect,
            concurrentItems: concurrent,
            initialItems: items,
            tickInterval: Double.lerp(0.15, 0.08, difficulty),
            startDelay: 0.8,
            spawnSeed: rng.next()
        )
    }

    // MARK: - Obstacles

    /// Straight bars of 1–3 cells and 3-cell L shapes. No U shapes, so no pockets.
    private static let obstacleShapes: [[(Int, Int)]] = [
        [(0, 0)],
        [(0, 0), (1, 0)],
        [(0, 0), (0, 1)],
        [(0, 0), (1, 0), (2, 0)],
        [(0, 0), (0, 1), (0, 2)],
        [(0, 0), (1, 0), (0, 1)],
        [(0, 0), (1, 0), (1, 1)],
        [(0, 0), (0, 1), (1, 1)],
        [(1, 0), (0, 1), (1, 1)],
    ]

    /// Obstacles stay off the outer ring and never touch each other, even diagonally. That keeps
    /// every free cell connected with at least two open neighbours (no dead ends to trap the snake).
    private static func placeObstacles(count: Int, rng: inout SeededRNG) -> Set<SnakeCell> {
        var cells: Set<SnakeCell> = []
        let size = SnakePuzzle.size
        for _ in 0..<count {
            for _ in 0..<40 {
                let shape = obstacleShapes[Int(rng.next() % UInt64(obstacleShapes.count))]
                let ox = 1 + Int(rng.next() % UInt64(size - 2))
                let oy = 1 + Int(rng.next() % UInt64(size - 2))
                let placed = shape.map { SnakeCell(x: ox + $0.0, y: oy + $0.1) }
                let insideRing = placed.allSatisfy { $0.x >= 1 && $0.x <= size - 2 && $0.y >= 1 && $0.y <= size - 2 }
                let separated = placed.allSatisfy { cell in
                    !cells.contains { abs($0.x - cell.x) <= 1 && abs($0.y - cell.y) <= 1 }
                }
                if insideRing && separated {
                    cells.formUnion(placed)
                    break
                }
            }
        }
        return cells
    }

    /// All free cells form one region and none is a dead end.
    static func isOpenLayout(_ obstacles: Set<SnakeCell>) -> Bool {
        let free = allCells.filter { !obstacles.contains($0) }
        guard let first = free.first else { return false }
        let reached = reachable(from: first, obstacles: obstacles)
        guard reached.count == free.count else { return false }
        return free.allSatisfy { cell in
            cell.neighbors.filter { SnakePuzzle.inBounds($0) && !obstacles.contains($0) }.count >= 2
        }
    }

    static let allCells: [SnakeCell] = (0..<SnakePuzzle.size).flatMap { y in
        (0..<SnakePuzzle.size).map { SnakeCell(x: $0, y: y) }
    }

    /// BFS over in-bounds, non-obstacle cells.
    static func reachable(from origin: SnakeCell, obstacles: Set<SnakeCell>) -> Set<SnakeCell> {
        var seen: Set<SnakeCell> = [origin]
        var frontier = [origin]
        while let cell = frontier.popLast() {
            for next in cell.neighbors where SnakePuzzle.inBounds(next) && !obstacles.contains(next) && !seen.contains(next) {
                seen.insert(next)
                frontier.append(next)
            }
        }
        return seen
    }

    // MARK: - Start

    private static func chooseStart(obstacles: Set<SnakeCell>, rng: inout SeededRNG) -> (body: [SnakeCell], direction: SnakeDirection)? {
        var options: [([SnakeCell], SnakeDirection)] = []
        // Keep the start away from the outer two rings so the first moves aren't cramped.
        for y in 2..<(SnakePuzzle.size - 2) {
            for x in 2..<(SnakePuzzle.size - 2) {
                for direction in SnakeDirection.allCases {
                    let head = SnakeCell(x: x, y: y)
                    var body = [head]
                    for _ in 1..<SnakePuzzle.startLength { body.append(body.last! + direction.opposite) }
                    var ahead: [SnakeCell] = []
                    var cursor = head
                    for _ in 0..<SnakePuzzle.startRunway {
                        cursor = cursor + direction
                        ahead.append(cursor)
                    }
                    let clear = (body + ahead).allSatisfy { SnakePuzzle.inBounds($0) && !obstacles.contains($0) }
                    if clear { options.append((body, direction)) }
                }
            }
        }
        guard !options.isEmpty else { return nil }
        return options[Int(rng.next() % UInt64(options.count))]
    }

    // MARK: - Items

    /// Picks a free, reachable cell for a new item, preferring cells at least 5 steps from the head.
    static func spawnItem(
        obstacles: Set<SnakeCell>,
        occupied: Set<SnakeCell>,
        head: SnakeCell,
        previous: SnakeItemKind?,
        rng: inout SeededRNG
    ) -> SnakeItem? {
        let reached = reachable(from: head, obstacles: obstacles)
        let free = allCells.filter { reached.contains($0) && !occupied.contains($0) && $0 != head }
        let far = free.filter { abs($0.x - head.x) + abs($0.y - head.y) >= 5 }
        let pool = far.isEmpty ? free : far
        guard !pool.isEmpty else { return nil }
        let cell = pool[Int(rng.next() % UInt64(pool.count))]
        var kinds = SnakeItemKind.allCases
        if let previous { kinds.removeAll { $0 == previous } }
        let kind = kinds[Int(rng.next() % UInt64(kinds.count))]
        return SnakeItem(cell: cell, kind: kind)
    }
}
