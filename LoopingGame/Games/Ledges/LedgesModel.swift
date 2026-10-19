import Foundation

/// You ride the column you're on and move it up and down a level at a time. When its edge
/// reaches you it must be level with the next column; then you step across, that column becomes
/// yours to move, and the one behind stays where you left it. Wins once the last edge is crossed.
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
        guard (0..<puzzle.levels).contains(next) else { return false }
        previousLevel = level
        movedAt = time
        level = next
        return true
    }

    mutating func step(dt: Double) {
        guard outcome == .playing else { return }
        time += dt
        while column < lastColumn, time >= puzzle.edgeTime(after: column) {
            guard level == puzzle.heights[column + 1] else {
                crashedEdge = column
                outcome = .lost
                return
            }
            leftHeights.append(level)
            column += 1
            previousLevel = level
        }
        if column == lastColumn, time >= puzzle.finishTime { outcome = .won }
    }

    /// The height to draw for column `index`: yours slides to its new level, the ones behind
    /// stay where you left them, the ones ahead are fixed.
    func drawnHeight(of index: Int) -> Double {
        if index < column { return Double(leftHeights[index]) }
        guard index == column else { return Double(puzzle.heights[index]) }
        let t = min(1, max(0, (time - movedAt) / LedgesTuning.moveTime))
        return Double(previousLevel) + Double(level - previousLevel) * t
    }
}
