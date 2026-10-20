import Foundation

/// Every finished run's score, for the home screen graph. Keeps the most recent `limit` runs plus
/// running totals of all of them.
struct RunLog: Codable, Equatable {
    struct Entry: Codable, Equatable {
        let score: Int
        let games: Int
        let date: Date
    }

    static let limit = 100

    /// The most recent runs, oldest first.
    private(set) var recent: [Entry] = []
    private(set) var totalRuns = 0
    private(set) var totalGames = 0

    mutating func record(_ entry: Entry) {
        recent.append(entry)
        if recent.count > Self.limit { recent.removeFirst(recent.count - Self.limit) }
        totalRuns += 1
        totalGames += entry.games
    }
}

enum RunLogStore {
    private static let key = "runLog"

    static func load() -> RunLog {
        guard let data = UserDefaults.standard.data(forKey: key),
              let log = try? JSONDecoder().decode(RunLog.self, from: data) else { return RunLog() }
        return log
    }

    static func record(score: Int, games: Int, date: Date = .now) {
        var log = load()
        log.record(.init(score: score, games: games, date: date))
        if let data = try? JSONEncoder().encode(log) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

/// One-off resets of saved data when the game changes enough that old numbers no longer compare.
enum StatsMigration {
    private static let versionKey = "statsVersion"
    /// Version 2: six tiers and retuned games, so every stat starts again.
    /// Version 3: a capped bank, sooner tiers and tier-scaled rewards and losses make runs much
    /// shorter, so old scores no longer compare.
    static let current = 3

    static func run() {
        let defaults = UserDefaults.standard
        guard defaults.integer(forKey: versionKey) < current else { return }
        for key in ["gameStats", "bestScore", "runLog", "rotation.played", "rotation.last"] {
            defaults.removeObject(forKey: key)
        }
        defaults.set(current, forKey: versionKey)
    }
}
