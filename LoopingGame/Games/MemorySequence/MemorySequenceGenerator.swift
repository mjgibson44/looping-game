import Foundation

struct MemorySequencePuzzle: Equatable {
    static let length = 10

    let tokens: [PadToken]
    /// Seconds the whole sequence stays on screen before it's hidden.
    let studyDuration: Double
}

enum MemorySequenceGenerator {
    static let alphabet: [PadToken] = (0...9).map { PadToken.digit($0) } + PadSymbol.allCases.map { PadToken.symbol($0) }

    /// Digits come in groups of at most this many, separated by a single shape.
    static let maxGroup = 4

    struct Parameters: Equatable {
        let studyDuration: Double
    }

    static func parameters(difficulty: Double) -> Parameters {
        Parameters(studyDuration: Double.lerp(6.5, 3.5, difficulty))
    }

    /// Ten tokens shaped like `4821▲539▲17`: 3–4 groups of 1–4 digits separated by one shape,
    /// the same shape throughout. Shapes never start or end the sequence.
    static func generate(difficulty: Double, rng: inout SeededRNG) -> MemorySequencePuzzle {
        let params = parameters(difficulty: difficulty)
        let length = MemorySequencePuzzle.length
        let groupCount = rng.chance(0.5) ? 3 : 4
        let digitCount = length - (groupCount - 1)

        // Random group sizes in 1...maxGroup that add up to `digitCount`.
        var sizes = Array(repeating: 1, count: groupCount)
        var remaining = digitCount - groupCount
        while remaining > 0 {
            let index = Int.random(in: 0..<groupCount, using: &rng)
            if sizes[index] < maxGroup {
                sizes[index] += 1
                remaining -= 1
            }
        }

        let separator = PadToken.symbol(PadSymbol.allCases.randomElement(using: &rng)!)
        var tokens: [PadToken] = []
        for (groupIndex, size) in sizes.enumerated() {
            if groupIndex > 0 { tokens.append(separator) }
            for _ in 0..<size {
                var digit: PadToken
                repeat {
                    digit = .digit(Int.random(in: 0...9, using: &rng))
                    // Never three identical digits in a row.
                } while tokens.count >= 2 && tokens[tokens.count - 1] == digit && tokens[tokens.count - 2] == digit
                tokens.append(digit)
            }
        }
        return MemorySequencePuzzle(tokens: tokens, studyDuration: params.studyDuration)
    }
}
