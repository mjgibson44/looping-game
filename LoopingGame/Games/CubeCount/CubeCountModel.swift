import Foundation

/// Type the count on the pad. Each digit is checked as it's typed (`DigitAnswer`): a wrong digit
/// loses, and the last right digit wins.
struct CubeCountModel: Equatable {
    enum Outcome: Equatable { case playing, won, lost }

    let puzzle: CubeCountPuzzle
    private(set) var entry: [PadToken] = []
    private(set) var outcome: Outcome = .playing

    init(puzzle: CubeCountPuzzle) {
        self.puzzle = puzzle
    }

    mutating func press(_ token: PadToken) {
        guard outcome == .playing, case .digit = token else { return }
        entry.append(token)
        switch DigitAnswer.check(entry, against: puzzle.count) {
        case .partial: break
        case .correct: outcome = .won
        case .wrong: outcome = .lost
        }
    }
}
