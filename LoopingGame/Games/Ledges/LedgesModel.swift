import Foundation

/// You ride the column you're on and move it up and down a level at a time. When its edge
/// reaches you it must be level with the next column; then you step across, that column becomes
/// yours to move, and the one behind stays where you left it. Wins once the last edge is crossed.
/// At a fork your height picks the lane; the dead-end lane ends in a wall.
struct LedgesModel: Equatable {
    enum Outcome: Equatable { case playing, won, lost }

    let puzzle: LedgesPuzzle
    private(set) var time: Double = 0
    /// The column you're standing on.
    private(set) var column = 0
    /// Your column's height.
    private(set) var level: Int
    /// Heights the columns behind you were left at.
    private(set) var leftHeights: [Int] = []
    /// The edge you crashed into, if you did.
    private(set) var crashedEdge: Int?
    /// Whether you took the dead-end lane at the fork.
    private(set) var onDeadEnd = false
    private(set) var outcome: Outcome = .playing
    /// For drawing the slide: the level before the last move, and when it happened.
    private(set) var previousLevel: Int
    private(set) var movedAt: Double = -1

    init(puzzle: LedgesPuzzle) {
        self.puzzle = puzzle
        level = puzzle.heights[0]
        previousLevel = level
    }

    var lastColumn: Int { puzzle.heights.count - 1 }

    /// Edges crossed so far.
    var edgesCrossed: Int { column }

    /// Moves your column up (`1`) or down (`-1`) a level. Returns whether it moved.
    @discardableResult
    mutating func move(_ direction: Int) -> Bool {
        guard outcome == .playing, column < lastColumn else { return false }
        let next = level + direction
        guard puzzle.levelRange(of: column, dead: onDeadEnd).contains(next) else { return false }
        previousLevel = level
        movedAt = time
        level = next
        return true
    }

    mutating func step(dt: Double) {
        guard outcome == .playing else { return }
        time += dt
        while column < lastColumn, time >= puzzle.edgeTime(after: column) {
            let next = column + 1
            var dead = onDeadEnd
            if let fork = puzzle.fork, next == fork.column, level == fork.deadHeight { dead = true }
            guard level == height(of: next, dead: dead) else {
                crashedEdge = column
                outcome = .lost
                return
            }
            onDeadEnd = dead
            leftHeights.append(level)
            column += 1
            previousLevel = level
        }
        if column == lastColumn, time >= puzzle.finishTime { outcome = .won }
    }

    /// The fixed height of column `index` in a lane, or nil for the dead-end lane's wall.
    private func height(of index: Int, dead: Bool) -> Int? {
        guard dead, let fork = puzzle.fork else { return puzzle.heights[index] }
        return index == fork.column ? fork.deadHeight : nil
    }

    /// The height to draw for column `index` (in the dead-end lane with `dead`): yours slides to its
    /// new level, the ones behind stay where you left them, the ones ahead are fixed.
    func drawnHeight(of index: Int, dead: Bool = false) -> Double {
        let fixed = Double(height(of: index, dead: dead) ?? 0)
        let ridden = puzzle.fork?.contains(index) == true ? onDeadEnd : false
        guard dead == ridden else { return fixed }
        if index < column { return Double(leftHeights[index]) }
        guard index == column else { return fixed }
        let t = min(1, max(0, (time - movedAt) / LedgesTuning.moveTime))
        return Double(previousLevel) + Double(level - previousLevel) * t
    }
}
