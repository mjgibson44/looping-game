import Foundation

/// Per-game results from real runs (not Practice).
struct GameStats: Codable, Equatable {
    var wins = 0
    var losses = 0
    /// The run's clock hit zero while this game was on screen.
    var timeouts = 0
    /// Total seconds spent in games that ended in a win or loss (timeouts excluded).
    var finishedSeconds: Double = 0

    var plays: Int { wins + losses + timeouts }
    var winRate: Double? { plays > 0 ? Double(wins) / Double(plays) : nil }
    var averageSeconds: Double? {
        let finished = wins + losses
        return finished > 0 ? finishedSeconds / Double(finished) : nil
    }

    enum Outcome { case win, loss, timeout }

    /// Several games' results added together, as if they were one game.
    static func total(_ all: some Sequence<GameStats>) -> GameStats {
        all.reduce(into: GameStats()) { total, stats in
            total.wins += stats.wins
            total.losses += stats.losses
            total.timeouts += stats.timeouts
            total.finishedSeconds += stats.finishedSeconds
        }
    }

    mutating func record(_ outcome: Outcome, seconds: Double) {
        switch outcome {
        case .win:
            wins += 1
            finishedSeconds += seconds
        case .loss:
            losses += 1
            finishedSeconds += seconds
        case .timeout:
            timeouts += 1
        }
    }
}

enum GameStatsStore {
    private static let key = "gameStats"

    static func all() -> [MiniGameID: GameStats] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([String: GameStats].self, from: data) else { return [:] }
        var result: [MiniGameID: GameStats] = [:]
        for (raw, stats) in decoded {
            if let id = MiniGameID(rawValue: raw) { result[id] = stats }
        }
        return result
    }

    static func record(_ id: MiniGameID, outcome: GameStats.Outcome, seconds: Double) {
        var stats = all()
        stats[id, default: GameStats()].record(outcome, seconds: seconds)
        let encoded = Dictionary(uniqueKeysWithValues: stats.map { ($0.key.rawValue, $0.value) })
        if let data = try? JSONEncoder().encode(encoded) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}
