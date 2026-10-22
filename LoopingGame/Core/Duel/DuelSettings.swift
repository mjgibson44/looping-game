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
}

/// The settings picked before looking for an opponent. Players are only matched with someone who
/// picked the same ones.
struct DuelSettings: Hashable, Codable {
    var format = DuelFormat.points
    /// The tier it starts at.
    var difficulty = RunDifficulty.classic

    /// Bump when the duel messages or settings change, so different builds never get matched.
    /// Version 4: packs are gone.
    static let protocolVersion = 4

    /// Game Center only matches players in the same group.
    var playerGroup: Int {
        let format = DuelFormat.allCases.firstIndex(of: format)!
        let difficulty = RunDifficulty.allCases.firstIndex(of: difficulty)!
        return Self.protocolVersion * 1000 + format * 10 + difficulty + 1
    }

    /// Every format at every difficulty, in the order the Duel menu lists them.
    static let all: [DuelSettings] = DuelFormat.allCases.flatMap { format in
        RunDifficulty.allCases.map { DuelSettings(format: format, difficulty: $0) }
    }

    /// "Tug of War Expert".
    var title: String {
        "\(format.title) \(difficulty.title)"
    }

    init(format: DuelFormat = .points, difficulty: RunDifficulty = .classic) {
        self.format = format
        self.difficulty = difficulty
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        format = (try? container.decodeIfPresent(DuelFormat.self, forKey: .format)) ?? .points
        difficulty = (try? container.decodeIfPresent(RunDifficulty.self, forKey: .difficulty)) ?? .classic
    }
}
