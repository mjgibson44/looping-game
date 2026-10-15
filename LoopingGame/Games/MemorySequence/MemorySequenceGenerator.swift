import Foundation

struct MemorySequencePuzzle: Equatable {
    let tokens: [PadToken]
    /// Seconds the whole sequence stays on screen before it's hidden.
    let studyDuration: Double

    /// Number of tokens to memorize (varies by tier).
    var length: Int { tokens.count }
}

enum MemorySequenceGenerator {
    static let alphabet: [PadToken] = (0...9).map { PadToken.digit($0) } + PadSymbol.allCases.map { PadToken.symbol($0) }

    /// Digits come in groups of at most this many, separated by a single shape.
    static let maxGroup = 4
    /// Longest sequence any tier produces (the view is sized for this on an iPhone SE).
    static let maxLength = 12

    struct Parameters: Equatable {
        /// Total tokens, digits and shapes.
        let length: Int
        /// Distinct shapes used as separators. With 2, both appear at least once.
        let shapeKinds: Int
        let studyDuration: Double
    }

    // MARK: - Tier table (tune here)
    //
    // | Tier | Tokens | Shape kinds | Study time |
    // |------|--------|-------------|------------|
    // | 1    | 8      | 1           | 5.5s       |
    // | 2    | 10     | 1           | 5.0s       |
    // | 3    | 10     | 2           | 4.5s       |
    // | 4    | 12     | 2           | 4.0s       |
    static func parameters(difficulty: Double) -> Parameters {
        let tier = Tier(difficulty: difficulty)
        return Parameters(
            length: tier.pick(8, 10, 10, 12),
            shapeKinds: tier.pick(1, 1, 2, 2),
            studyDuration: tier.pick(5.5, 5.0, 4.5, 4.0)
        )
    }

    /// Group counts that fit `length` tokens: each group has 1...maxGroup digits, and there must be at
    /// least one separator per shape kind. Picks the smallest two valid counts (e.g. 3–4 groups for 10
    /// tokens), so groups stay around 2–3 digits long.
    static func groupCounts(length: Int, shapeKinds: Int) -> ClosedRange<Int> {
        // g groups use g - 1 separators, leaving length - g + 1 digits, which must be in g...maxGroup * g.
        let fewest = max(shapeKinds + 1, Int((Double(length + 1) / Double(maxGroup + 1)).rounded(.up)))
        let most = (length + 1) / 2
        return fewest...min(most, fewest + 1)
    }

    /// Sequences shaped like `4821▲539●17`: groups of 1–4 digits separated by single shapes.
    /// Shapes never start or end the sequence and never sit next to each other.
    static func generate(difficulty: Double, rng: inout SeededRNG) -> MemorySequencePuzzle {
        let params = parameters(difficulty: difficulty)
        let length = params.length
        let counts = groupCounts(length: length, shapeKinds: params.shapeKinds)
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

        // Separators: `shapeKinds` distinct shapes, each used at least once, in random order.
        let kinds = Array(PadSymbol.allCases.shuffled(using: &rng).prefix(params.shapeKinds))
        var separators = kinds
        while separators.count < groupCount - 1 {
            separators.append(kinds.randomElement(using: &rng)!)
        }
        separators.shuffle(using: &rng)

        var tokens: [PadToken] = []
        for (groupIndex, size) in sizes.enumerated() {
            if groupIndex > 0 { tokens.append(.symbol(separators[groupIndex - 1])) }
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
