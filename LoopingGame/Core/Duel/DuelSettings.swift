import Foundation

/// How a duel is won.
enum DuelFormat: String, CaseIterable, Identifiable, Codable {
    /// Best of 5. Each round is the same 5 games for both players, each scored up to 100 by how well
    /// it was played (`PointsScoring`); the higher total wins it.
    case points
    /// One shared bank split between the players. Your wins pull time off their side onto yours,
    /// your losses give some back, and the player whose side empties loses.
    case tugOfWar

    var id: String { rawValue }

    var title: String {
        switch self {
        case .points: "Points"
        case .tugOfWar: "Tug of War"
        }
    }

    var symbol: String {
        switch self {
        case .points: "star.circle.fill"
        case .tugOfWar: "arrow.left.and.right"
        }
    }

    var summary: String {
        switch self {
        case .points: "Best of 5. Each round is 5 games, the same for both of you, scored up to 100 by how well you play them."
        case .tugOfWar: "Play games back to back. Every win takes time off your opponent's side; empty it to win."
        }
    }
}

/// The settings picked before looking for an opponent. Players are only matched with someone who
/// picked the same ones.
struct DuelSettings: Hashable, Codable {
    var format = DuelFormat.points
    /// The games played.
    var pack = GamePack.all
    /// The tier it starts at.
    var difficulty = RunDifficulty.classic

    /// Bump when the duel messages change, so different builds never get matched.
    static let protocolVersion = 3

    /// Game Center only matches players in the same group.
    var playerGroup: Int {
        let format = DuelFormat.allCases.firstIndex(of: format)!
        let pack = GamePack.allCases.firstIndex(of: pack)!
        let difficulty = RunDifficulty.allCases.firstIndex(of: difficulty)!
        return Self.protocolVersion * 1000 + format * 100 + pack * 10 + difficulty + 1
    }

    var title: String {
        "\(format.title) · \(pack.title) \(difficulty.title)"
    }

    init(format: DuelFormat = .points, pack: GamePack = .all, difficulty: RunDifficulty = .classic) {
        self.format = format
        self.pack = pack
        self.difficulty = difficulty
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        format = (try? container.decodeIfPresent(DuelFormat.self, forKey: .format)) ?? .points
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
