import Foundation

struct MemorySequencePuzzle: Equatable {
    let tokens: [PadToken]
    /// Seconds the whole sequence stays on screen before it's hidden.
    let studyDuration: Double

    /// Number of tokens to memorize (varies by tier).
    var length: Int { tokens.count }
}

enum MemorySequenceGenerator {
    /// The one shape used as a separator. The pad shows a single key for it.
    static let separator = PadSymbol.triangle
    static let alphabet: [PadToken] = (0...9).map { PadToken.digit($0) } + [.symbol(separator)]

    /// Digits come in groups of at most this many, separated by a single shape.
    static let maxGroup = 4
    /// Longest sequence any tier produces (the view is sized for this on an iPhone SE).
    static let maxLength = 12

    struct Parameters: Equatable {
        /// Total tokens, digits and shapes.
        let length: Int
        let studyDuration: Double
    }

    // MARK: - Tier table (tune here)
    //
    // | Tier | Tokens | Study time |
    // |------|--------|------------|
    // | 1    | 7      | 5.5s       |
    // | 2    | 8      | 5.5s       |
    // | 3    | 9      | 5.0s       |
    // | 4    | 10     | 5.0s       |
    // | 5    | 11     | 5.0s       |
    // | 6    | 12     | 4.5s       |
    //
    // The full study time plus typing every token at a steady 0.4s each stays under the 10s reward
    // at every tier (the longest is tier 5: 5.0s + 4.4s). "Start typing" cuts the study time short.
    static func parameters(difficulty: Double) -> Parameters {
        let tier = Tier(difficulty: difficulty)
        return Parameters(
            length: tier.pick(7, 8, 9, 10, 11, 12),
            studyDuration: tier.pick(5.5, 5.5, 5.0, 5.0, 5.0, 4.5)
        )
    }

    /// Group counts that fit `length` tokens: each group has 1...maxGroup digits, and there is at
    /// least one separator. Picks the smallest two valid counts (e.g. 3–4 groups for 10 tokens), so
    /// groups stay around 2–3 digits long.
    static func groupCounts(length: Int) -> ClosedRange<Int> {
        // g groups use g - 1 separators, leaving length - g + 1 digits, which must be in g...maxGroup * g.
        let fewest = max(2, Int((Double(length + 1) / Double(maxGroup + 1)).rounded(.up)))
        let most = (length + 1) / 2
        return fewest...min(most, fewest + 1)
    }

    /// Sequences shaped like `4821▲539▲17`: groups of 1–4 digits separated by single shapes.
    /// Shapes never start or end the sequence and never sit next to each other.
    static func generate(difficulty: Double, rng: inout SeededRNG) -> MemorySequencePuzzle {
        let params = parameters(difficulty: difficulty)
        let length = params.length
        let counts = groupCounts(length: length)
        let groupCount = Int.random(in: counts, using: &rng)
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

        var tokens: [PadToken] = []
        for (groupIndex, size) in sizes.enumerated() {
            if groupIndex > 0 { tokens.append(.symbol(separator)) }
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
