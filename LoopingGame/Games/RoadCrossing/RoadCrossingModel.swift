import Foundation

enum RoadCrossingMove: Equatable {
    case forward, back, left, right

    var rows: Int {
        switch self {
        case .forward: 1
        case .back: -1
        case .left, .right: 0
        }
    }

    var columns: Int {
        switch self {
        case .left: -1
        case .right: 1
        case .forward, .back: 0
        }
    }
}

/// Road crossing with hops forward, back and sideways between cells. Deterministic for a given
/// sequence of `step(dt:)` and moves.
struct RoadCrossingModel {
    enum Outcome: Equatable {
        case playing, won, lost
    }

    let puzzle: RoadCrossingPuzzle
    private(set) var time: Double = 0
    /// The cell the player is in or hopping to. During a hop this is already the target cell.
    private(set) var row = 0
    private(set) var column = RoadCrossingTuning.startColumn
    /// The hop in progress, if any.
    private(set) var currentMove: RoadCrossingMove?
    private(set) var moveStartTime: Double?
    /// Moves tapped while already hopping; each starts the moment the previous one lands.
    private(set) var queuedMoves: [RoadCrossingMove] = []
    private(set) var outcome: Outcome = .playing
    /// Set the moment the player touches the bonus diamond. It is then gone.
    private(set) var bonusCollected = false

    init(puzzle: RoadCrossingPuzzle) {
        self.puzzle = puzzle
    }

    var isMoving: Bool { moveStartTime != nil }

    /// 0...1 progress of the current hop (1 when standing still).
    var hopProgress: Double {
        guard let start = moveStartTime else { return 1 }
        return min(1, max(0, (time - start) / RoadCrossingTuning.hopTime))
    }

    /// The cell being left by the current hop (the current cell when standing still).
    private var fromRow: Int { row - (currentMove?.rows ?? 0) }
    private var fromColumn: Int { column - (currentMove?.columns ?? 0) }

    /// For the first half of a hop the player still counts as being in the cell being left,
    /// then in the cell being entered. Matches where the player is drawn.
    private var inFirstHalf: Bool { isMoving && hopProgress < 0.5 }

    /// The lane that can hit the player.
    var collisionRow: Int { inFirstHalf ? fromRow : row }

    /// The player's x for collisions (a cell centre).
    var playerX: Double {
        RoadCrossingTuning.x(ofColumn: inFirstHalf ? fromColumn : column)
    }

    private var eased: Double {
        let p = hopProgress
        return p * p * (3 - 2 * p)
    }

    /// Continuous position for drawing.
    var visualRow: Double { Double(fromRow) + Double(row - fromRow) * eased }
    var visualX: Double {
        RoadCrossingTuning.x(ofColumn: fromColumn) + Double(column - fromColumn) * eased
    }

    static let maxQueuedMoves = 10

    /// Forward hop (kept for the bot and tests).
    mutating func hop() { move(.forward) }

    /// Hops one cell. Moves off the board (below the start row or past the side columns) are ignored.
    mutating func move(_ move: RoadCrossingMove) {
        guard outcome == .playing else { return }
        // Where the player will be once the queue has played out.
        let landing = queuedMoves.reduce((row, column)) { ($0.0 + $1.rows, $0.1 + $1.columns) }
        let target = (landing.0 + move.rows, landing.1 + move.columns)
        guard (0...puzzle.goalRow).contains(target.0),
              (0..<RoadCrossingTuning.columns).contains(target.1) else { return }
        if isMoving {
            if queuedMoves.count < Self.maxQueuedMoves { queuedMoves.append(move) }
            return
        }
        start(move)
    }

    private mutating func start(_ move: RoadCrossingMove) {
        row += move.rows
        column += move.columns
        currentMove = move
        moveStartTime = time
    }

    mutating func step(dt: Double) {
        guard outcome == .playing else { return }
        time += dt
        if let start = moveStartTime, time - start >= RoadCrossingTuning.hopTime {
            moveStartTime = nil
            currentMove = nil
            if row == puzzle.goalRow {
                outcome = .won
                return
            }
            if !queuedMoves.isEmpty {
                self.start(queuedMoves.removeFirst())
            }
        }
        let lane = puzzle.lanes[collisionRow]
        if lane.isBlocked(at: time, x: playerX) {
            outcome = .lost
            return
        }
        if !bonusCollected, lane.touchesBonus(at: time, x: playerX) {
            bonusCollected = true
        }
    }
}
