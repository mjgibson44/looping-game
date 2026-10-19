import Foundation

/// One word to unscramble. `letters` are the tiles in their scrambled order; a tile's index is its id.
struct UnscramblePuzzle: Equatable {
    let word: String
    let letters: [Character]
    /// Every listed word that uses exactly these letters (the word itself included). Any of them wins.
    let accepted: Set<String>

    var length: Int { letters.count }
    var scrambled: String { String(letters) }
}

enum UnscrambleGenerator {
    struct Settings: Equatable {
        let length: Int
        let bands: [UnscrambleWords.Band]
    }

    // MARK: - Tuning table (one row per difficulty tier)

    /// Per-tier settings. Edit here to tune.
    static func settings(for tier: Tier) -> Settings {
        //               letters  word bands
        tier.pick(
            /* tier 1 */ Settings(length: 4, bands: [.core, .extra]),
            /* tier 2 */ Settings(length: 5, bands: [.core]),
            /* tier 3 */ Settings(length: 5, bands: [.core, .extra]),
            /* tier 4 */ Settings(length: 6, bands: [.core, .extra]),
            /* tier 5 */ Settings(length: 7, bands: [.core]),
            /* tier 6 */ Settings(length: 7, bands: [.core, .extra])
        )
    }

    static func settings(difficulty: Double) -> Settings {
        settings(for: Tier(difficulty: difficulty))
    }

    static func pool(for settings: Settings) -> [String] {
        settings.bands.flatMap { UnscrambleWords.words(length: settings.length, band: $0) }
    }

    static func make(difficulty: Double, rng: inout SeededRNG) -> UnscramblePuzzle {
        let pool = pool(for: settings(difficulty: difficulty))
        let word = pool[Int.random(in: 0..<pool.count, using: &rng)]
        return make(word: word, rng: &rng)
    }

    /// Scrambles `word`, trying shuffles until one gives nothing away (see `isFairScramble`).
    static func make(word: String, rng: inout SeededRNG) -> UnscramblePuzzle {
        let accepted = UnscrambleWords.anagrams(of: word)
        let original = Array(word)
        var letters = original
        for _ in 0..<500 {
            letters = shuffled(original, rng: &rng)
            if isFairScramble(letters, accepted: accepted) { break }
        }
        if !isFairScramble(letters, accepted: accepted) {
            // Unreachable for the listed words; a rotation at least never reads as the answer.
            letters = Array(original.dropFirst()) + [original[0]]
        }
        return UnscramblePuzzle(word: word, letters: letters, accepted: accepted)
    }

    /// A scramble is fair when it isn't an accepted word, starts differently from every accepted word
    /// (so the first two letters are never both right), ends differently too, and leaves at most a
    /// third of the letters in their right place.
    static func isFairScramble(_ letters: [Character], accepted: Set<String>) -> Bool {
        guard !accepted.contains(String(letters)) else { return false }
        for answer in accepted {
            let target = Array(answer)
            if commonPrefix(letters, target) > 1 { return false }
            if letters.last == target.last { return false }
            let inPlace = zip(letters, target).filter { $0 == $1 }.count
            if inPlace > letters.count / 3 { return false }
        }
        return true
    }

    static func commonPrefix(_ a: [Character], _ b: [Character]) -> Int {
        zip(a, b).prefix { $0 == $1 }.count
    }

    /// Fisher–Yates with the seeded generator.
    private static func shuffled(_ letters: [Character], rng: inout SeededRNG) -> [Character] {
        var result = letters
        for i in stride(from: result.count - 1, to: 0, by: -1) {
            result.swapAt(i, Int.random(in: 0...i, using: &rng))
        }
        return result
    }
}
