import Foundation

/// Every finished run's score, for the home screen graph. Keeps the most recent `limit` runs plus
/// running totals of all of them.
struct RunLog: Codable, Equatable {
    struct Entry: Codable, Equatable {
        let score: Int
        let games: Int
        let date: Date
        /// Nil for runs logged before there were modes, which were all the standard mode.
        var mode: RunMode? = nil

        var runMode: RunMode { mode ?? .standard }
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

extension RunLog {
    /// Runs from the retired Infinite style, and from the retired Puzzle and Agility packs, are
    /// dropped rather than read back as Timed or all-games runs (`RunMode` falls back to Timed for a
    /// style it doesn't know, and ignores the pack).
    init(from decoder: Decoder) throws {
        struct ModeProbe: Decodable {
            struct Mode: Decodable {
                let style: String?
                let pack: String?
            }
            let mode: Mode?

            var isRetired: Bool { mode?.style == "infinite" || (mode?.pack ?? "all") != "all" }
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let entries = try container.decode([Entry].self, forKey: .recent)
        let probes = try container.decode([ModeProbe].self, forKey: .recent)
        recent = zip(entries, probes).filter { !$0.1.isRetired }.map(\.0)
        totalRuns = try container.decode(Int.self, forKey: .totalRuns)
        totalGames = try container.decode(Int.self, forKey: .totalGames)
    }
}

enum RunLogStore {
    private static let key = "runLog"

    static func load() -> RunLog {
        guard let data = UserDefaults.standard.data(forKey: key),
              let log = try? JSONDecoder().decode(RunLog.self, from: data) else { return RunLog() }
        return log
    }

    static func record(score: Int, games: Int, mode: RunMode, date: Date = .now) {
        var log = load()
        log.record(.init(score: score, games: games, date: date, mode: mode))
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
        let bestScores = RunMode.all.map(HighScoreStore.key(for:))
        for key in ["gameStats", "runLog", "rotation.played", "rotation.last"] + bestScores {
            defaults.removeObject(forKey: key)
        }
        defaults.set(current, forKey: versionKey)
    }
}
