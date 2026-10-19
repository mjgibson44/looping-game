import Foundation

/// Game state for Block Fit: the player moves the current piece left and right along the top;
/// Drop hard-drops it.
struct TetrisPlacementModel {
    enum Outcome: Equatable { case playing, won, lost }

    enum Phase: Equatable {
        /// Waiting above the well while the player moves it left and right.
        case aiming
        /// Falling toward `targetY`; `y` is the current (fractional) row of the piece's bottom.
        case falling(y: Double, targetY: Int)
        case done
    }

    /// Rows per second during the hard-drop animation.
    static let fallSpeed = 50.0
    let puzzle: TetrisPuzzle
    private(set) var board: TetrisBoard
    private(set) var pieceIndex = 0
    /// Left column of the current piece.
    private(set) var x = 0
    private(set) var phase: Phase = .aiming
    private(set) var outcome: Outcome = .playing
    private(set) var linesCleared = 0
    /// Every piece dealt so far: the carved puzzle pieces, then random ones.
    private(set) var pieces: [TetrisShape]
    private var extraRNG: SeededRNG
    init(puzzle: TetrisPuzzle) {
        self.puzzle = puzzle
        board = puzzle.board
        pieces = puzzle.pieces
        extraRNG = SeededRNG(seed: puzzle.extraPieceSeed)
        dealAhead()
        spawn()
    }

    var current: TetrisShape? { pieceIndex < pieces.count ? pieces[pieceIndex] : nil }

    /// The next few pieces after the current one.
    var upcoming: ArraySlice<TetrisShape> { pieces.dropFirst(pieceIndex + 1).prefix(puzzle.previewCount) }

    var spawnY: Int { TetrisPuzzle.height - (current?.height ?? 0) }

    /// Row the current piece would land on if dropped now.
    var landingY: Int? {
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
        guard outcome == .playing, current != nil else { return }
        switch phase {
        case .aiming:
            break  // the piece only moves when the player moves it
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

    /// Moves the waiting piece one column left (`-1`) or right (`1`). Ignored at a wall, while
    /// falling, or once the game is over. Returns whether it moved.
    @discardableResult
    mutating func move(_ dx: Int) -> Bool {
        guard outcome == .playing, phase == .aiming, let current else { return false }
        let next = x + dx
        guard (0...(TetrisPuzzle.width - current.width)).contains(next), board.fits(current, x: next, y: spawnY) else { return false }
        x = next
        return true
    }

    /// Starts the hard drop. Returns false if ignored (already falling or game over).
    @discardableResult
    mutating func drop() -> Bool {
        guard outcome == .playing, phase == .aiming else { return false }
        guard let landingY else { return false }
        phase = .falling(y: Double(spawnY), targetY: landingY)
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
        if linesCleared >= puzzle.requiredLines {
            phase = .done
            outcome = .won
            return
        }
        pieceIndex += 1
        dealAhead()
        spawn()
    }

    /// Keeps the queue stocked: once the carved pieces run out, random ones follow.
    private mutating func dealAhead() {
        while pieces.count < pieceIndex + 1 + puzzle.previewCount {
            var next = TetrisShape.all.randomElement(using: &extraRNG)!
            // Avoid dealing the same kind twice in a row.
            if let last = pieces.last, next.tile == last.tile {
                next = TetrisShape.all.randomElement(using: &extraRNG)!
            }
            pieces.append(next)
        }
    }

    private mutating func spawn() {
        guard let current else { return }
        // Each piece starts in the middle.
        x = (TetrisPuzzle.width - current.width) / 2
        phase = .aiming
        if !board.fits(current, x: x, y: spawnY) {
            phase = .done
            outcome = .lost
        }
    }
}
