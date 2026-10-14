import Foundation

/// Game state for Snake. Moves one cell per tick; swipes queue turns.
struct SnakeModel {
    enum Outcome: Equatable { case playing, won, lost }

    /// At most this many turns wait for upcoming ticks, so two quick swipes both register.
    static let maxQueuedTurns = 2

    let puzzle: SnakePuzzle
    /// Head first.
    private(set) var body: [SnakeCell]
    private(set) var heading: SnakeDirection
    private(set) var queuedTurns: [SnakeDirection] = []
    private(set) var items: [SnakeItem]
    private(set) var collected: [SnakeItemKind] = []
    private(set) var spawnedCount: Int
    private(set) var outcome: Outcome = .playing
    /// Cell the snake ran into, for drawing.
    private(set) var crashCell: SnakeCell?
    private var tickTimer: Double
    private var rng: SeededRNG

    init(puzzle: SnakePuzzle) {
        self.puzzle = puzzle
        body = puzzle.start
        heading = puzzle.startDirection
        items = puzzle.initialItems
        spawnedCount = puzzle.initialItems.count
        tickTimer = -puzzle.startDelay
        rng = SeededRNG(seed: puzzle.spawnSeed)
    }

    var head: SnakeCell { body[0] }
    var hasStarted: Bool { tickTimer >= 0 }

    /// Queues a turn. Ignores repeats and 180° reversals relative to the last queued heading.
    mutating func turn(_ direction: SnakeDirection) {
        guard outcome == .playing, queuedTurns.count < Self.maxQueuedTurns else { return }
        let last = queuedTurns.last ?? heading
        guard direction != last, direction != last.opposite else { return }
        queuedTurns.append(direction)
    }

    mutating func step(dt: Double) {
        guard outcome == .playing else { return }
        tickTimer += dt
        while tickTimer >= puzzle.tickInterval, outcome == .playing {
            tickTimer -= puzzle.tickInterval
            tick()
        }
    }

    /// Advances the snake one cell.
    mutating func tick() {
        guard outcome == .playing else { return }
        if !queuedTurns.isEmpty { heading = queuedTurns.removeFirst() }
        let next = head + heading

        guard SnakePuzzle.inBounds(next), !puzzle.obstacles.contains(next) else {
            crash(at: next)
            return
        }
        let eatenIndex = items.firstIndex { $0.cell == next }
        // The tail moves out of the way this tick unless the snake is growing.
        let blocking = eatenIndex == nil ? body.dropLast() : body[...]
        guard !blocking.contains(next) else {
            crash(at: next)
            return
        }

        body.insert(next, at: 0)
        guard let eatenIndex else {
            body.removeLast()
            return
        }
        collected.append(items.remove(at: eatenIndex).kind)
        if collected.count >= puzzle.itemsToCollect {
            outcome = .won
            return
        }
        if spawnedCount < puzzle.itemsToCollect {
            let occupied = Set(body).union(items.map(\.cell))
            if let item = SnakeGenerator.spawnItem(
                obstacles: puzzle.obstacles, occupied: occupied, head: head,
                previous: collected.last, rng: &rng
            ) {
                items.append(item)
                spawnedCount += 1
            }
        }
    }

    private mutating func crash(at cell: SnakeCell) {
        crashCell = cell
        outcome = .lost
    }
}
