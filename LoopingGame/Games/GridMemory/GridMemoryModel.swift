import Foundation

/// Study phase: the lit tiles are face up for `studyDuration`, driven by `step(dt:)`, or until the
/// player calls `startEarly()`. The clock starts on the first step, so nothing is shown while the
/// game loop is paused.
/// Recall phase: every tile is face down and the player taps the lit ones in any order. Each
/// correct tap turns that tile back up; a wrong tap (a decoy or a tile that was never shown) loses
/// at once. Wins when every lit tile is found.
struct GridMemoryModel: Equatable {
    enum Phase: Equatable { case studying, recall }
    enum Outcome: Equatable { case playing, won, lost }

    /// What a tap did, so the view can pick its feedback.
    enum TapResult: Equatable {
        /// Not accepted: still studying, the round is over, or the index is off the grid.
        case ignored
        /// A lit tile, found for the first time.
        case found
        /// A lit tile that was already found. Harmless.
        case repeated
        /// A tile that was never lit. The round is lost.
        case wrong
    }

    /// How a tile should be drawn.
    enum TileState: Equatable {
        /// Face down.
        case hidden
        /// Face up during the study phase.
        case lit
        /// A decoy, face up in the other colour during the study phase.
        case decoy
        /// Found by the player.
        case found
        /// The tap that lost the round.
        case wrong
        /// A lit tile the player hadn't found when the round was lost.
        case missed
    }

    let puzzle: GridMemoryPuzzle
    private let litSet: Set<Int>
    private let decoySet: Set<Int>
    private(set) var elapsed: Double = 0
    private(set) var phase: Phase = .studying
    private(set) var found: Set<Int> = []
    private(set) var wrongTile: Int?
    private(set) var outcome: Outcome = .playing

    /// The study phase lasts until `startEarly()` (Puzzle Precision), with no time limit.
    let untimedStudy: Bool

    init(puzzle: GridMemoryPuzzle, untimedStudy: Bool = false) {
        self.puzzle = puzzle
        self.untimedStudy = untimedStudy
        litSet = Set(puzzle.lit)
        decoySet = Set(puzzle.decoys)
    }

    /// Decoys in another colour are part of this round.
    var hasDecoys: Bool { !puzzle.decoys.isEmpty }

    /// The lit tiles are face up: studying, and the clock has started.
    var isPatternVisible: Bool { phase == .studying && elapsed > 0 }

    /// 1 when the tiles first appear, falling to 0 when they flip over.
    var studyRemainingFraction: Double {
        guard phase == .studying else { return 0 }
        return max(0, 1 - elapsed / puzzle.studyDuration)
    }

    /// Lit tiles not found yet.
    var remainingCount: Int { puzzle.lit.count - found.count }

    mutating func step(dt: Double) {
        guard phase == .studying else { return }
        elapsed += dt
        if !untimedStudy, elapsed >= puzzle.studyDuration { phase = .recall }
    }

    /// The player is ready before the study time runs out: flip the tiles over and start recall.
    /// Only once the tiles have been shown, so the Ready beat can't be skipped past.
    mutating func startEarly() {
        guard isPatternVisible else { return }
        phase = .recall
    }

    @discardableResult
    mutating func tap(_ index: Int) -> TapResult {
        guard phase == .recall, outcome == .playing, (0..<puzzle.cellCount).contains(index) else { return .ignored }
        if found.contains(index) { return .repeated }
        if litSet.contains(index) {
            found.insert(index)
            if found.count == puzzle.lit.count { outcome = .won }
            return .found
        }
        wrongTile = index
        outcome = .lost
        return .wrong
    }

    func state(of index: Int) -> TileState {
        if index == wrongTile { return .wrong }
        if found.contains(index) { return .found }
        if decoySet.contains(index) { return isPatternVisible ? .decoy : .hidden }
        guard litSet.contains(index) else { return .hidden }
        if isPatternVisible { return .lit }
        if outcome == .lost { return .missed }
        return .hidden
    }
}
