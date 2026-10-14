import Foundation

struct MemorySequencePuzzle: Equatable {
    static let length = 10

    let tokens: [PadToken]
    /// Seconds the whole sequence stays on screen before it's hidden.
    let studyDuration: Double
}

enum MemorySequenceGenerator {
    static let alphabet: [PadToken] = (0...9).map { PadToken.digit($0) } + PadSymbol.allCases.map { PadToken.symbol($0) }

    struct Parameters: Equatable {
        let studyDuration: Double
        /// Number of shape tokens in the sequence is in this range (the rest are digits).
        let symbolCount: ClosedRange<Int>
    }

    static func parameters(difficulty: Double) -> Parameters {
        Parameters(
            studyDuration: Double.lerp(6.5, 3.5, difficulty),
            symbolCount: 2...Int.lerp(3, 5, difficulty)
        )
    }

    static func generate(difficulty: Double, rng: inout SeededRNG) -> MemorySequencePuzzle {
        let params = parameters(difficulty: difficulty)
        let length = MemorySequencePuzzle.length
        let symbolCount = Int.random(in: params.symbolCount, using: &rng)
        let symbolSlots = Set(Array(0..<length).shuffled(using: &rng).prefix(symbolCount))

        var tokens: [PadToken] = []
        for index in 0..<length {
            var token: PadToken
            repeat {
                token = symbolSlots.contains(index)
                    ? .symbol(PadSymbol.allCases.randomElement(using: &rng)!)
                    : .digit(Int.random(in: 0...9, using: &rng))
                // Never three identical tokens in a row.
            } while tokens.count >= 2 && tokens[tokens.count - 1] == token && tokens[tokens.count - 2] == token
            tokens.append(token)
        }
        return MemorySequencePuzzle(tokens: tokens, studyDuration: params.studyDuration)
    }
}
