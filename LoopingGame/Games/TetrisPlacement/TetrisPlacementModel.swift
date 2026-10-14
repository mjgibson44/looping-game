import Foundation

/// Game state for Block Fit: the current piece sweeps across the top; Drop hard-drops it.
struct TetrisPlacementModel {
    enum Outcome: Equatable { case playing, won, lost }

    enum Phase: Equatable {
        /// Sweeping left/right in the spawn zone.
        case aiming
        /// Falling toward `targetY`; `y` is the current (fractional) row of the piece's bottom.
        case falling(y: Double, targetY: Int)
        case done
    }

    /// Rows per second during the hard-drop animation.
    static let fallSpeed = 80.0

    let puzzle: TetrisPuzzle
    private(set) var board: TetrisBoard
    private(set) var pieceIndex = 0
    /// Left column of the current piece.
    private(set) var x = 0
    private(set) var direction = 1
    private(set) var phase: Phase = .aiming
    private(set) var outcome: Outcome = .playing
    private(set) var linesCleared = 0
    private var stepTimer: Double = 0

    init(puzzle: TetrisPuzzle) {
        self.puzzle = puzzle
        board = puzzle.board
        spawn()
    }

    var current: TetrisShape? { pieceIndex < puzzle.pieces.count ? puzzle.pieces[pieceIndex] : nil }

    /// Pieces after the current one.
    var upcoming: ArraySlice<TetrisShape> { puzzle.pieces.dropFirst(pieceIndex + 1) }

    var spawnY: Int { TetrisPuzzle.height - (current?.height ?? 0) }

    /// Row the current piece would land on if dropped now.
    var ghostY: Int? {
        guard let current, phase == .aiming else { return nil }
        return board.landingY(current, x: x, fromY: spawnY)
    }

    /// Current (fractional) bottom row of the falling or aiming piece.
    var pieceY: Double {
        switch phase {
        case .falling(let y, _): y
        default: Double(spawnY)
        }
    }

    mutating func step(dt: Double) {
        guard outcome == .playing, let current else { return }
        switch phase {
        case .aiming:
            stepTimer += dt
            while stepTimer >= puzzle.stepInterval {
                stepTimer -= puzzle.stepInterval
                advance(width: current.width)
            }
        case .falling(let y, let targetY):
            let next = y - dt * Self.fallSpeed
            if next <= Double(targetY) {
                lock(at: targetY)
            } else {
                phase = .falling(y: next, targetY: targetY)
            }
        case .done:
            break
        }
    }

    /// Moves one column, bouncing off the walls.
    mutating func advance(width: Int) {
        let maxX = TetrisPuzzle.width - width
        guard maxX > 0 else { return }
        var next = x + direction
        if next < 0 || next > maxX {
            direction = -direction
            next = x + direction
        }
        x = next
    }

    /// Starts the hard drop. Returns false if ignored (already falling or game over).
    @discardableResult
    mutating func drop() -> Bool {
        guard outcome == .playing, phase == .aiming, let ghostY else { return false }
        phase = .falling(y: Double(spawnY), targetY: ghostY)
        return true
    }

    private mutating func lock(at y: Int) {
        guard let current else { return }
        board.place(current, x: x, y: y)
        linesCleared += board.clearFullRows().count
        if TetrisRules.overflows(board, dangerRow: TetrisPuzzle.dangerRow) {
            phase = .done
            outcome = .lost
            return
        }
        pieceIndex += 1
        if pieceIndex >= puzzle.pieces.count {
            phase = .done
            outcome = .won
            return
        }
        spawn()
    }

    private mutating func spawn() {
        guard let current else { return }
        let fromLeft = puzzle.startsFromLeft[pieceIndex % max(1, puzzle.startsFromLeft.count)]
        x = fromLeft ? 0 : TetrisPuzzle.width - current.width
        direction = fromLeft ? 1 : -1
        stepTimer = 0
        phase = .aiming
        if !board.fits(current, x: x, y: spawnY) {
            phase = .done
            outcome = .lost
        }
    }
}
