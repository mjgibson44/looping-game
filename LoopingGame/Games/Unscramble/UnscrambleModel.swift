import Foundation

/// Tapping a scrambled tile moves it into the first empty answer slot; tapping a placed tile sends
/// it back. When every slot is full the answer is checked: an accepted word wins. A wrong word is
/// shown for `wrongHold` seconds (input locked, the view shakes the row and takes a second off the
/// bank), then every tile goes back so the player can try again. The round is never lost outright:
/// the time bank is the limit.
struct UnscrambleModel: Equatable {
    enum Outcome: Equatable { case playing, won }

    /// Seconds a wrong answer stays up before the tiles go back. Driven by `step(dt:)`.
    static let wrongHold: Double = 0.5
    /// Seconds between a win and the round reporting. It counts against the bank.
    static let winHold: Double = 0.4
    /// Seconds taken off the bank for each wrong answer.
    static let wrongPenalty: Double = 1

    let puzzle: UnscramblePuzzle
    /// The tile id in each answer slot, left to right; nil for an empty slot.
    private(set) var slots: [Int?]
    private(set) var outcome: Outcome = .playing
    /// Wrong answers so far. The view takes `wrongPenalty` off the bank each time it grows.
    private(set) var wrongAttempts = 0
    /// Time left showing the last wrong answer; zero when not showing one.
    private(set) var wrongRemaining: Double = 0

    init(puzzle: UnscramblePuzzle) {
        self.puzzle = puzzle
        slots = Array(repeating: nil, count: puzzle.length)
    }

    var isShowingWrong: Bool { wrongRemaining > 0 }

    /// Whether the scrambled tile `tile` has been moved up into the answer.
    func isPlaced(_ tile: Int) -> Bool { slots.contains(tile) }

    /// The letters in the answer row so far (empty slots skipped).
    var answer: String { String(slots.compactMap { $0.map { puzzle.letters[$0] } }) }

    private var canEdit: Bool { outcome == .playing && !isShowingWrong }

    /// Moves a scrambled tile up into the first empty slot. Returns false if nothing happened.
    @discardableResult
    mutating func tapTile(_ tile: Int) -> Bool {
        guard canEdit, puzzle.letters.indices.contains(tile), !isPlaced(tile),
              let slot = slots.firstIndex(of: nil) else { return false }
        slots[slot] = tile
        if !slots.contains(nil) { check() }
        return true
    }

    /// Sends the tile in answer slot `slot` back to the scramble. Returns false if nothing happened.
    @discardableResult
    mutating func tapSlot(_ slot: Int) -> Bool {
        guard canEdit, slots.indices.contains(slot), slots[slot] != nil else { return false }
        slots[slot] = nil
        return true
    }

    mutating func step(dt: Double) {
        guard isShowingWrong else { return }
        wrongRemaining -= dt
        if wrongRemaining <= 0 {
            wrongRemaining = 0
            slots = Array(repeating: nil, count: puzzle.length)
        }
    }

    private mutating func check() {
        if puzzle.accepted.contains(answer) {
            outcome = .won
        } else {
            wrongAttempts += 1
            wrongRemaining = Self.wrongHold
        }
    }
}
