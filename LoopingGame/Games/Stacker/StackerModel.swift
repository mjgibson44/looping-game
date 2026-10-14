import Foundation

/// Game state for Stacker. Plain value logic so it can be simulated in tests.
struct StackerModel {
    enum Outcome: Equatable { case playing, won, lost }

    /// A horizontal run of cells on one row.
    struct Segment: Equatable {
        var left: Int
        var width: Int
        var right: Int { left + width - 1 }

        func contains(_ column: Int) -> Bool { column >= left && column <= right }
    }

    /// A cell cut off by a misaligned drop. Kept briefly so the view can animate it falling away.
    struct TrimmedCell: Equatable {
        let column: Int
        let row: Int
        var age: Double
    }

    /// Result of a single drop, for haptics and tests.
    struct DropResult: Equatable {
        let kept: Int
        let trimmed: Int
    }

    static let trimLifetime = 0.5

    let puzzle: StackerPuzzle
    /// Placed segments, index = row.
    private(set) var placed: [Segment] = []
    /// The moving block on row `placed.count`. Meaningless once the game is over.
    private(set) var current: Segment
    /// +1 moving right, −1 moving left.
    private(set) var direction: Int
    private(set) var trimmed: [TrimmedCell] = []
    private(set) var outcome: Outcome = .playing
    private var stepTimer: Double = 0

    init(puzzle: StackerPuzzle) {
        self.puzzle = puzzle
        let spawn = Self.spawn(row: 0, width: StackerPuzzle.scheduledWidth(row: 0), puzzle: puzzle)
        current = spawn.segment
        direction = spawn.direction
    }

    /// Row the moving block is on.
    var row: Int { placed.count }

    /// True while anything still needs per-frame updates (movement or trimmed cells fading).
    var isAnimating: Bool { outcome == .playing || !trimmed.isEmpty }

    mutating func step(dt: Double) {
        if !trimmed.isEmpty {
            for index in trimmed.indices { trimmed[index].age += dt }
            trimmed.removeAll { $0.age >= Self.trimLifetime }
        }
        guard outcome == .playing else { return }
        stepTimer += dt
        let interval = puzzle.stepInterval(row: row)
        while stepTimer >= interval {
            stepTimer -= interval
            advance()
        }
    }

    /// Moves the block one cell, bouncing off the edges.
    mutating func advance() {
        let maxLeft = StackerPuzzle.columns - current.width
        guard maxLeft > 0 else { return }
        var next = current.left + direction
        if next < 0 || next > maxLeft {
            direction = -direction
            next = current.left + direction
        }
        current.left = next
    }

    /// Locks the moving block in place, trimming any overhang.
    @discardableResult
    mutating func drop() -> DropResult? {
        guard outcome == .playing else { return nil }
        let row = self.row
        var kept = current
        if let below = placed.last {
            let left = max(current.left, below.left)
            let right = min(current.right, below.right)
            kept = Segment(left: left, width: max(0, right - left + 1))
        }

        for column in current.left...current.right where kept.width == 0 || !kept.contains(column) {
            trimmed.append(TrimmedCell(column: column, row: row, age: 0))
        }
        let result = DropResult(kept: kept.width, trimmed: current.width - kept.width)

        guard kept.width > 0 else {
            outcome = .lost
            return result
        }
        placed.append(kept)
        if placed.count == StackerPuzzle.rows {
            outcome = .won
            return result
        }

        let width = min(StackerPuzzle.scheduledWidth(row: placed.count), kept.width)
        let spawn = Self.spawn(row: placed.count, width: width, puzzle: puzzle)
        current = spawn.segment
        direction = spawn.direction
        stepTimer = 0
        return result
    }

    private static func spawn(row: Int, width: Int, puzzle: StackerPuzzle) -> (segment: Segment, direction: Int) {
        let fromLeft = puzzle.startsFromLeft[row % puzzle.startsFromLeft.count]
        let left = fromLeft ? 0 : StackerPuzzle.columns - width
        return (Segment(left: left, width: width), fromLeft ? 1 : -1)
    }
}
