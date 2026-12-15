import Foundation

/// The best score of each game's High score practice.
enum PracticeBestStore {
    static func key(for game: MiniGameID) -> String { "practiceBest.\(game.rawValue)" }

    static func best(for game: MiniGameID) -> Int { UserDefaults.standard.integer(forKey: key(for: game)) }

    /// Saves `score` if it beats the game's best. Returns true when it's a new best.
    @discardableResult
    static func record(_ score: Int, for game: MiniGameID) -> Bool {
        guard score > best(for: game) else { return false }
        UserDefaults.standard.set(score, forKey: key(for: game))
        return true
    }
}
