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
    /// Seconds awarded for stacking every row without trimming a single cell.
    static let perfectBonus = 3.0
    /// Infinite: empty rows kept above the moving block once the tower nears the top of the board.
    static let infiniteHeadroom = 3
    /// Infinite: the block's width at the start. It stays this wide until a drop overhangs.
    static let infiniteWidth = 3

    let puzzle: StackerPuzzle
    /// Expert (Timed or Lives) and Infinite: the block doesn't bounce back, so carrying it past the far
    /// edge loses.
    let hardcore: Bool
    /// Infinite: the block starts `infiniteWidth` cells wide and only narrows when a drop trims it, the
    /// tower never ends and the pace follows `InfiniteRamp`.
    let infinite: Bool
    /// Placed segments, index = row.
    private(set) var placed: [Segment] = []
    /// Continuous travel of the moving block in cells, between 0 and `columns - width`. It's only
    /// used for timing: the block is drawn, and drops, at the nearest whole cell (`current`).
    private(set) var position: Double
    /// Width of the moving block.
    private(set) var width: Int
    /// +1 moving right, −1 moving left.
    private(set) var direction: Int
    private(set) var trimmed: [TrimmedCell] = []
    private(set) var outcome: Outcome = .playing
    /// True until a drop trims a cell. A win that is still perfect earns `perfectBonus`.
    private(set) var isPerfect = true
    /// Hardcore: the round was lost by carrying the block off the far edge.
    private(set) var ranOff = false
    /// Play time stepped while playing, for the Infinite pace.
    private(set) var elapsed: Double = 0
    /// Kept / dropped width of each drop that landed, in row order (the Points duel's measure).
    private(set) var keptShares: [Double] = []

    init(puzzle: StackerPuzzle, rules: MiniGameRules = .standard) {
        self.puzzle = puzzle
        hardcore = rules.hardcore || rules.expert || rules.infinite
        infinite = rules.infinite
        let spawn = Self.spawn(row: 0, width: infinite ? Self.infiniteWidth : puzzle.scheduledWidth(row: 0), puzzle: puzzle)
        position = Double(spawn.segment.left)
        width = spawn.segment.width
        direction = spawn.direction
    }

    /// Row the moving block is on.
    var row: Int { placed.count }

    /// Infinite: rows stacked so far.
    var score: Int { placed.count }

    /// The lowest row on screen; the board shows `StackerPuzzle.rows` rows from here. Infinite scrolls
    /// up once the tower nears the top, so the moving block stays `infiniteHeadroom` rows below it.
    var visibleBottom: Int {
        guard infinite else { return 0 }
        return max(0, row - (StackerPuzzle.rows - 1 - Self.infiniteHeadroom))
    }

    /// Seconds per one-cell step right now. Infinite uses the base interval of the tier at the current
    /// play time, with no per-row speedup, so tier 6's base pace is as fast as it gets.
    var stepInterval: Double {
        if infinite {
            return StackerGenerator.tuning(for: InfiniteRamp.tier(at: elapsed)).baseStepInterval
        }
        return puzzle.stepInterval(row: row)
    }

    private var maxLeft: Double { Double(StackerPuzzle.columns - width) }

    /// The cells the block occupies on screen, which is exactly what a drop right now would lock.
    /// It jumps one cell per step interval (spending one interval on each edge cell too).
    var current: Segment {
        Segment(left: Int(position.rounded()), width: width)
    }

    /// The perfect-run bonus this round earned: `perfectBonus` once it's won without a trim, else 0.
    var earnedBonus: Double { outcome == .won && isPerfect ? Self.perfectBonus : 0 }

    /// Points duel quality (`MiniGameContext.score`): on a win the average share of each drop kept
    /// (1 for a stack with nothing trimmed); otherwise the share of the rows stacked.
    var quality: Double {
        guard outcome == .won else { return min(1, Double(placed.count) / Double(StackerPuzzle.rows)) }
        guard !keptShares.isEmpty else { return 1 }
        return keptShares.reduce(0, +) / Double(keptShares.count)
    }

    /// True while anything still needs per-frame updates (movement or trimmed cells fading).
    var isAnimating: Bool { outcome == .playing || !trimmed.isEmpty }

    mutating func step(dt: Double) {
        if !trimmed.isEmpty {
            for index in trimmed.indices { trimmed[index].age += dt }
            trimmed.removeAll { $0.age >= Self.trimLifetime }
        }
        guard outcome == .playing else { return }
        let cells = dt / stepInterval
        elapsed += dt
        move(by: cells)
    }

    /// Advances the block's travel by `cells` along its direction, bouncing off the edges (or, in
    /// hardcore, running off the far one).
    mutating func move(by cells: Double) {
        guard maxLeft > 0, outcome == .playing else { return }
        position += Double(direction) * cells
        if hardcore {
            // The edge cell is drawn while the travel is within half a cell of it, so past that the
            // block has had its full step on the last cell.
            if position > maxLeft + 0.5 || position < -0.5 { runOff() }
            return
        }
        while position < 0 || position > maxLeft {
            if position > maxLeft {
                position = 2 * maxLeft - position
                direction = -1
            } else {
                position = -position
                direction = 1
            }
        }
    }

    /// Hardcore: the block went past the far edge without being dropped, so it falls away and loses.
    private mutating func runOff() {
        let edge = Segment(left: direction > 0 ? Int(maxLeft) : 0, width: width)
        position = Double(edge.left)
        for column in edge.left...edge.right {
            trimmed.append(TrimmedCell(column: column, row: row, age: 0))
        }
        isPerfect = false
        ranOff = true
        outcome = .lost
    }

    /// Locks the moving block where it's drawn, trimming any overhang.
    @discardableResult
    mutating func drop() -> DropResult? {
        guard outcome == .playing else { return nil }
        let row = self.row
        let dropped = current
        var kept = dropped
        if let below = placed.last {
            let left = max(dropped.left, below.left)
            let right = min(dropped.right, below.right)
            kept = Segment(left: left, width: max(0, right - left + 1))
        }

        for column in dropped.left...dropped.right where kept.width == 0 || !kept.contains(column) {
            trimmed.append(TrimmedCell(column: column, row: row, age: 0))
        }
        let result = DropResult(kept: kept.width, trimmed: dropped.width - kept.width)
        if result.trimmed > 0 { isPerfect = false }

        guard kept.width > 0 else {
            outcome = .lost
            return result
        }
        keptShares.append(Double(kept.width) / Double(dropped.width))
        placed.append(kept)
        if !infinite, placed.count == StackerPuzzle.rows {
            outcome = .won
            return result
        }

        let nextWidth = infinite ? kept.width : min(puzzle.scheduledWidth(row: placed.count), kept.width)
        let spawn = Self.spawn(row: placed.count, width: nextWidth, puzzle: puzzle)
        position = Double(spawn.segment.left)
        width = spawn.segment.width
        direction = spawn.direction
        return result
    }

    private static func spawn(row: Int, width: Int, puzzle: StackerPuzzle) -> (segment: Segment, direction: Int) {
        let fromLeft = puzzle.startsFromLeft[row % puzzle.startsFromLeft.count]
        let left = fromLeft ? 0 : StackerPuzzle.columns - width
        return (Segment(left: left, width: width), fromLeft ? 1 : -1)
    }
}
