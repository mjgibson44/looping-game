import Foundation

/// How a run is lost.
enum RunStyle: String, CaseIterable, Identifiable, Codable {
    /// The time bank: wins add time, losses cost it, and the run ends when it runs out.
    case timed
    /// No clock. Every loss costs one of three lives; a long enough streak wins one back.
    case lives

    var id: String { rawValue }

    var title: String {
        switch self {
        case .timed: "Timed"
        case .lives: "Lives"
        }
    }

    var symbol: String {
        switch self {
        case .timed: "timer"
        case .lives: "heart.fill"
        }
    }
}

/// The tier a run starts at.
enum RunDifficulty: String, CaseIterable, Identifiable, Codable {
    case classic, expert

    var id: String { rawValue }

    var title: String {
        switch self {
        case .classic: "Classic"
        case .expert: "Expert"
        }
    }

    var startTier: Tier {
        switch self {
        case .classic: .one
        case .expert: .four
        }
    }
}

/// The settings picked before a run. Each mode has its own best score and leaderboard.
struct RunMode: Hashable, Codable, Identifiable {
    var style = RunStyle.timed
    var difficulty = RunDifficulty.classic

    /// Classic Timed: the original game.
    static let standard = RunMode()

    /// The four modes, in the order the Play menu lists them.
    static let all: [RunMode] = RunDifficulty.allCases.flatMap { difficulty in
        RunStyle.allCases.map { RunMode(style: $0, difficulty: difficulty) }
    }

    var id: String { key }

    /// "Classic Timed". Also the leaderboard's name in App Store Connect.
    var title: String { "\(difficulty.title) \(style.title)" }

    /// "all.timed.classic", for storage keys and leaderboard IDs. The "all." is left from when runs
    /// could be limited to a pack of games, so the bests and leaderboards from then carry over.
    var key: String { "all.\(style.rawValue).\(difficulty.rawValue)" }

    /// The rules this mode's games play by.
    var rules: MiniGameRules {
        switch style {
        case .timed: MiniGameRules(expert: difficulty == .expert)
        case .lives: MiniGameRules(bonuses: false, hardcore: difficulty == .expert, expert: difficulty == .expert)
        }
    }

    init(style: RunStyle = .timed, difficulty: RunDifficulty = .classic) {
        self.style = style
        self.difficulty = difficulty
    }

    /// A saved style from a newer build (or the retired Infinite style) may be unknown; it falls back
    /// rather than failing (which would lose the whole run log).
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        style = (try? container.decodeIfPresent(RunStyle.self, forKey: .style)) ?? .timed
        difficulty = (try? container.decodeIfPresent(RunDifficulty.self, forKey: .difficulty)) ?? .classic
    }
}

/// Remembers the last settings picked, so Play starts with them.
enum RunModeStore {
    private static let key = "runMode"

    static var last: RunMode {
        get {
            guard let data = UserDefaults.standard.data(forKey: key),
                  let mode = try? JSONDecoder().decode(RunMode.self, from: data) else { return .standard }
            return mode
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) { UserDefaults.standard.set(data, forKey: key) }
        }
    }
}
