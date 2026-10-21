import Foundation

/// The best score for each run mode.
enum HighScoreStore {
    /// The original mode keeps the key it had before there were modes.
    static func key(for mode: RunMode) -> String {
        mode == .standard ? "bestScore" : "bestScore.\(mode.key)"
    }

    static func best(for mode: RunMode) -> Int { UserDefaults.standard.integer(forKey: key(for: mode)) }

    /// Saves `score` if it beats the mode's best. Returns true when it's a new best.
    @discardableResult
    static func record(_ score: Int, mode: RunMode) -> Bool {
        guard score > best(for: mode) else { return false }
        UserDefaults.standard.set(score, forKey: key(for: mode))
        return true
    }
}
