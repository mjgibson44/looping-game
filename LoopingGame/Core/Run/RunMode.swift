import Foundation

/// Which games a run draws from.
enum GamePack: String, CaseIterable, Identifiable, Codable {
    case all, puzzle, agility

    var id: String { rawValue }

    /// The two packs every game belongs to one of (All holds both).
    static let groups: [GamePack] = [.puzzle, .agility]

    var title: String {
        switch self {
        case .all: "All"
        case .puzzle: "Puzzle"
        case .agility: "Agility"
        }
    }

    var symbol: String {
        switch self {
        case .all: "square.grid.2x2.fill"
        case .puzzle: "puzzlepiece.fill"
        case .agility: "hare.fill"
        }
    }

    var games: [MiniGameID] {
        switch self {
        case .all: MiniGameID.allCases
        case .puzzle, .agility: MiniGameID.allCases.filter { $0.pack == self }
        }
    }
}

extension MiniGameID {
    /// Agility games test timing and reflexes; puzzles test thinking and memory.
    var pack: GamePack {
        switch self {
        case .ledges, .baseball, .targetPractice, .spaceshipDefense, .ski, .beatTap, .bricks, .jumper,
             .iceColdBeer, .islandGolf, .roadCrossing, .flutter, .stacker:
            .agility
        case .cubeCount, .memorySequence, .gridMath, .pictureSelect, .tetrisPlacement, .spotDifference,
             .numberOrder, .sandwich, .pathfinder, .piano, .flashCount, .gridMemory, .unscramble, .echo:
            .puzzle
        }
    }
}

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

/// The settings picked before a run. Each combination has its own best score and leaderboard.
struct RunMode: Hashable, Codable {
    var pack = GamePack.all
    var style = RunStyle.timed
    var difficulty = RunDifficulty.classic

    /// All, Timed, Classic: the original game.
    static let standard = RunMode()

    static let all: [RunMode] = GamePack.allCases.flatMap { pack in
        RunStyle.allCases.flatMap { style in
            RunDifficulty.allCases.map { RunMode(pack: pack, style: style, difficulty: $0) }
        }
    }

    /// "All Timed Classic". Also the leaderboard's name in App Store Connect.
    var title: String { "\(pack.title) \(style.title) \(difficulty.title)" }

    /// "all.timed.classic", for storage keys and leaderboard IDs.
    var key: String { "\(pack.rawValue).\(style.rawValue).\(difficulty.rawValue)" }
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
