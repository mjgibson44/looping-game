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
    static let fallSpeed = 50.0
    /// A drop this soon after a sweep step uses the column before the step: one 60 Hz frame,
    /// so a tap that arrives before the new column could have reached the screen still lands
    /// where the player saw it. Any longer and a tap on a piece that is visibly in its new column
    /// drops it back in the old one.
    static let dropGraceWindow = 1.0 / 60.0
    /// Extra sweep steps the piece waits at a wall before bouncing back, so the edge
    /// columns are as easy to hit as the ones in the middle.
    static let wallPauseSteps = 1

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
    /// Every piece dealt so far: the carved puzzle pieces, then random ones.
    private(set) var pieces: [TetrisShape]
    private var extraRNG: SeededRNG
    /// Column before the most recent sweep step, and how long ago that step happened.
    private var previousX: Int?
    private var timeSinceAdvance: Double = .infinity
    /// Sweep steps left to wait at the wall before bouncing.
    private var wallPause = 0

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

    /// Pieces dropped so far, counting the one that ended the game.
    var piecesUsed: Int { outcome == .playing ? pieceIndex : pieceIndex + 1 }

    /// Points duel quality. A win scores pieces used against the carved solution (matching it, or
    /// beating it, is full marks); a loss scores the share of the required lines cleared.
    var quality: Double {
        switch outcome {
        case .playing: 0
        case .won: Self.winQuality(piecesUsed: piecesUsed, solutionLength: puzzle.solutionLength)
        case .lost: Self.lossQuality(linesCleared: linesCleared, requiredLines: puzzle.requiredLines)
        }
    }

    static func winQuality(piecesUsed: Int, solutionLength: Int) -> Double {
        min(1, Double(max(1, solutionLength)) / Double(max(1, piecesUsed)))
    }

    static func lossQuality(linesCleared: Int, requiredLines: Int) -> Double {
        guard requiredLines > 0 else { return 0 }
        return min(1, max(0, Double(linesCleared) / Double(requiredLines)))
    }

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
        guard outcome == .playing, let current else { return }
        switch phase {
        case .aiming:
            timeSinceAdvance += dt
            stepTimer += dt
            while stepTimer >= puzzle.stepInterval {
                stepTimer -= puzzle.stepInterval
                // A long frame can run past the move: count the leftover as time since it happened.
                if advance(width: current.width) { timeSinceAdvance = stepTimer }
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

    /// Moves one column, pausing at the walls and then bouncing off them. Returns whether it moved.
    @discardableResult
    mutating func advance(width: Int) -> Bool {
        let maxX = TetrisPuzzle.width - width
        guard maxX > 0 else { return false }
        if wallPause > 0 {
            wallPause -= 1
            return false
        }
        var next = x + direction
        if next < 0 || next > maxX {
            direction = -direction
            next = x + direction
        }
        let reachesWall = next == 0 || next == maxX
        // A tap just as the piece reaches a wall is aimed at the wall: it's about to stay there,
        // so don't pull the drop back a column the way the touch-latency grace normally does.
        previousX = reachesWall ? nil : x
        timeSinceAdvance = 0
        wallPause = reachesWall ? Self.wallPauseSteps : 0
        x = next
        return true
    }

    /// Starts the hard drop. Returns false if ignored (already falling or game over).
    @discardableResult
    mutating func drop() -> Bool {
        guard outcome == .playing, phase == .aiming else { return false }
        if let previousX, timeSinceAdvance < Self.dropGraceWindow {
            x = previousX
        }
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
        let fromLeft = puzzle.startsFromLeft[pieceIndex % max(1, puzzle.startsFromLeft.count)]
        x = fromLeft ? 0 : TetrisPuzzle.width - current.width
        direction = fromLeft ? 1 : -1
        stepTimer = 0
        wallPause = 0
        previousX = nil
        timeSinceAdvance = .infinity
        phase = .aiming
        if !board.fits(current, x: x, y: spawnY) {
            phase = .done
            outcome = .lost
        }
    }
}
