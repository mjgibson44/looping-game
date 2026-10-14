import Foundation

/// Type a count on the pad and confirm. Correct wins, anything else loses.
struct CubeCountModel: Equatable {
    enum Outcome: Equatable { case playing, won, lost }

    static let maxDigits = 2

    let puzzle: CubeCountPuzzle
    private(set) var entry: [PadToken] = []
    private(set) var outcome: Outcome = .playing

    init(puzzle: CubeCountPuzzle) {
        self.puzzle = puzzle
    }

    var enteredValue: Int? {
        guard !entry.isEmpty else { return nil }
        return entry.reduce(0) { value, token in
            if case .digit(let d) = token { return value * 10 + d }
            return value
        }
    }

    mutating func press(_ token: PadToken) {
        guard outcome == .playing, case .digit = token, entry.count < Self.maxDigits else { return }
        // A leading zero would never be part of a valid count.
        if entry.isEmpty, token == .digit(0) { return }
        entry.append(token)
    }

    mutating func delete() {
        guard outcome == .playing, !entry.isEmpty else { return }
        entry.removeLast()
    }

    mutating func confirm() {
        guard outcome == .playing, let value = enteredValue else { return }
        outcome = value == puzzle.count ? .won : .lost
    }
}
