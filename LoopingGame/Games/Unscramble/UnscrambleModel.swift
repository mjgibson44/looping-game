import Foundation

/// Tapping a scrambled tile moves it into the next answer slot. Every tap must continue the word
/// (or an accepted anagram): a letter out of sequence is placed in red and loses the round at once.
/// Filling every slot can only spell an accepted word, so it wins. After a loss the view calls
/// `revealAnswer()` so the player sees the word before the round ends.
struct UnscrambleModel: Equatable {
    enum Outcome: Equatable { case playing, won, lost }

    /// Seconds between the end of the round and reporting it. It counts against the bank.
    static let winHold: Double = 0.4
    static let loseHold: Double = 2.0
    /// Seconds after a loss before the tiles move to spell the answer (the wrong letter shakes first).
    static let revealDelay: Double = 0.5

    let puzzle: UnscramblePuzzle
    /// The tile id in each answer slot, left to right; nil for an empty slot.
    private(set) var slots: [Int?]
    private(set) var outcome: Outcome = .playing
    /// The answer slot holding the letter that lost the round, if one did.
    private(set) var wrongSlot: Int?
    /// True once a lost round shows the answer in the slots.
    private(set) var isRevealed = false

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

    /// The accepted word that continues the letters placed before the wrong one, preferring the
    /// generated word. Nil until the round is lost.
    var solution: String? {
        guard outcome == .lost, let wrongSlot else { return nil }
        let prefix = String(slots[..<wrongSlot].compactMap { $0.map { puzzle.letters[$0] } })
        if puzzle.word.hasPrefix(prefix) { return puzzle.word }
        return puzzle.accepted.sorted().first { $0.hasPrefix(prefix) } ?? puzzle.word
    }

    /// After a loss, moves every tile into the slot that spells `solution`. The correct letters
    /// already placed stay where they are.
    mutating func revealAnswer() {
        guard outcome == .lost, !isRevealed, let wrongSlot, let solution else { return }
        let word = Array(solution)
        var answer: [Int?] = Array(slots[..<wrongSlot]) + Array(repeating: nil, count: puzzle.length - wrongSlot)
        var free = puzzle.letters.indices.filter { !answer.contains($0) }
        for slot in wrongSlot..<puzzle.length {
            guard let index = free.firstIndex(where: { puzzle.letters[$0] == word[slot] }) else { return }
            answer[slot] = free.remove(at: index)
        }
        slots = answer
        isRevealed = true
    }
}
