import Foundation

enum HighScoreStore {
    private static let key = "bestScore"

    static var best: Int { UserDefaults.standard.integer(forKey: key) }

    /// Saves `score` if it beats the best. Returns true when it's a new best.
    @discardableResult
    static func record(_ score: Int) -> Bool {
        guard score > best else { return false }
        UserDefaults.standard.set(score, forKey: key)
        return true
    }
}
