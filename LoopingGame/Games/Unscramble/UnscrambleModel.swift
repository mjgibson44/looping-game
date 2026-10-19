import Foundation

/// Tapping a scrambled tile moves it into the next answer slot. Every tap must continue the word
/// (or an accepted anagram): a letter out of sequence is placed in red and loses the round at once.
/// Filling every slot can only spell an accepted word, so it wins.
struct UnscrambleModel: Equatable {
    enum Outcome: Equatable { case playing, won, lost }

    /// Seconds between the end of the round and reporting it. It counts against the bank.
    static let winHold: Double = 0.4
    static let loseHold: Double = 0.7

    let puzzle: UnscramblePuzzle
    /// The tile id in each answer slot, left to right; nil for an empty slot.
    private(set) var slots: [Int?]
    private(set) var outcome: Outcome = .playing
    /// The answer slot holding the letter that lost the round, if one did.
    private(set) var wrongSlot: Int?

    init(puzzle: UnscramblePuzzle) {
        self.puzzle = puzzle
        slots = Array(repeating: nil, count: puzzle.length)
    }

    /// Whether the scrambled tile `tile` has been moved up into the answer.
    func isPlaced(_ tile: Int) -> Bool { slots.contains(tile) }

    /// The letters in the answer row so far (empty slots skipped).
    var answer: String { String(slots.compactMap { $0.map { puzzle.letters[$0] } }) }

    /// Moves a scrambled tile up into the next slot. A letter that no accepted word continues with
    /// loses the round. Returns false if nothing happened.
    @discardableResult
    mutating func tapTile(_ tile: Int) -> Bool {
        guard outcome == .playing, puzzle.letters.indices.contains(tile), !isPlaced(tile),
              let slot = slots.firstIndex(of: nil) else { return false }
        let attempt = answer + String(puzzle.letters[tile])
        slots[slot] = tile
        if !puzzle.accepted.contains(where: { $0.hasPrefix(attempt) }) {
            wrongSlot = slot
            outcome = .lost
        } else if !slots.contains(nil) {
            outcome = .won
        }
        return true
    }
}
