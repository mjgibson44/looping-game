import Foundation

/// How a duel is won.
enum DuelFormat: String, CaseIterable, Identifiable, Codable {
    /// Best of 5 rounds. Each round both players play the same Infinite game with the same seed;
    /// whoever scores more wins it.
    case showdown
    /// Best of 5. Each round is the same 5 games for both players, each scored up to 100 by how well
    /// it was played (`PointsScoring`); the higher total wins it.
    case points
    /// One shared bank split between the players. Your wins pull time off their side onto yours,
    /// your losses give some back, and the player whose side empties loses.
    case tugOfWar

    var id: String { rawValue }

    var title: String {
        switch self {
        case .showdown: "Showdown"
        case .points: "Points"
        case .tugOfWar: "Tug of War"
        }
    }

    var symbol: String {
        switch self {
        case .showdown: "infinity"
        case .points: "star.circle.fill"
        case .tugOfWar: "arrow.left.and.right"
        }
    }

    var summary: String {
        switch self {
        case .showdown: "Best of 5. Each round is one Infinite game, the same for both of you. Outlast your opponent."
        case .points: "Best of 5. Each round is 5 games, the same for both of you, scored up to 100 by how well you play them."
        case .tugOfWar: "Play games back to back. Every win takes time off your opponent's side; empty it to win."
        }
    }
}

/// The settings picked before looking for an opponent. Players are only matched with someone who
/// picked the same ones.
struct DuelSettings: Hashable, Codable {
    var format = DuelFormat.showdown
    /// Points and Tug of War: the games played. Showdown always plays the Infinite games.
    var pack = GamePack.all
    /// Points and Tug of War: the tier it starts at.
    var difficulty = RunDifficulty.classic

    /// Bump when the duel messages change, so different builds never get matched.
    static let protocolVersion = 2

    /// Showdown ignores the pack and difficulty, so they don't split its players.
    var normalized: DuelSettings {
        format == .showdown ? DuelSettings(format: .showdown) : self
    }

    /// Game Center only matches players in the same group.
    var playerGroup: Int {
        let settings = normalized
        let format = DuelFormat.allCases.firstIndex(of: settings.format)!
        let pack = GamePack.allCases.firstIndex(of: settings.pack)!
        let difficulty = RunDifficulty.allCases.firstIndex(of: settings.difficulty)!
        return Self.protocolVersion * 1000 + format * 100 + pack * 10 + difficulty + 1
    }

    var title: String {
        format == .showdown ? "Showdown" : "\(format.title) · \(pack.title) \(difficulty.title)"
    }

    init(format: DuelFormat = .showdown, pack: GamePack = .all, difficulty: RunDifficulty = .classic) {
        self.format = format
        self.pack = pack
        self.difficulty = difficulty
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        format = (try? container.decodeIfPresent(DuelFormat.self, forKey: .format)) ?? .showdown
        pack = (try? container.decodeIfPresent(GamePack.self, forKey: .pack)) ?? .all
        difficulty = (try? container.decodeIfPresent(RunDifficulty.self, forKey: .difficulty)) ?? .classic
    }
}

/// Remembers the last duel settings picked.
enum DuelSettingsStore {
    private static let key = "duelSettings"

    static var last: DuelSettings {
        get {
            guard let data = UserDefaults.standard.data(forKey: key),
                  let settings = try? JSONDecoder().decode(DuelSettings.self, from: data) else { return DuelSettings() }
            return settings
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) { UserDefaults.standard.set(data, forKey: key) }
        }
    }
}
