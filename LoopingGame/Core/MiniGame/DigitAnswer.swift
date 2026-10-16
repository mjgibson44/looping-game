import Foundation

/// A number typed one digit at a time against a known answer. Each digit is checked as it's typed:
/// a wrong digit fails straight away, and the last right digit completes the answer, so there's
/// no Confirm key.
enum DigitAnswer {
    enum Verdict: Equatable {
        /// Every digit so far is right, but there are more to type.
        case partial
        case correct
        case wrong
    }

    static func check(_ entry: [PadToken], against answer: Int) -> Verdict {
        let expected = Array(String(answer))
        guard entry.count <= expected.count else { return .wrong }
        for (token, character) in zip(entry, expected) {
            guard case .digit(let digit) = token, String(digit) == String(character) else { return .wrong }
        }
        return entry.count == expected.count ? .correct : .partial
    }
}
