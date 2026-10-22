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
    /// One game that never ends in a win: it gets harder over time until the first loss.
    case infinite

    var id: String { rawValue }

    var title: String {
        switch self {
        case .timed: "Timed"
        case .lives: "Lives"
        case .infinite: "Infinite"
        }
    }

    var symbol: String {
        switch self {
        case .timed: "timer"
        case .lives: "heart.fill"
        case .infinite: "infinity"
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
/// Infinite has no pack or difficulty: it's one game, so each game has its own Infinite best.
struct RunMode: Hashable, Codable {
    var pack = GamePack.all
    var style = RunStyle.timed
    var difficulty = RunDifficulty.classic
    /// Infinite: the game played. Nil in the other styles.
    var game: MiniGameID?

    /// All, Timed, Classic: the original game.
    static let standard = RunMode()

    static func infinite(_ game: MiniGameID) -> RunMode { RunMode(style: .infinite, game: game) }

    static let all: [RunMode] = GamePack.allCases.flatMap { pack in
        [RunStyle.timed, .lives].flatMap { style in
            RunDifficulty.allCases.map { RunMode(pack: pack, style: style, difficulty: $0) }
        }
    } + MiniGameID.infiniteGames.map { RunMode.infinite($0) }

    /// The Infinite game, or Stacker if none was picked.
    var infiniteGame: MiniGameID { game ?? MiniGameID.infiniteGames[0] }

    /// The Infinite game as a non-optional value, for pickers.
    var infiniteGameSelection: MiniGameID {
        get { infiniteGame }
        set { game = newValue }
    }

    /// The mode as played: Infinite drops the pack and difficulty, the other styles drop the game.
    /// The setup screen keeps every choice so switching style doesn't forget them.
    var normalized: RunMode {
        style == .infinite ? .infinite(infiniteGame) : RunMode(pack: pack, style: style, difficulty: difficulty)
    }

    /// "All Timed Classic", or "Infinite Stacker". Also the leaderboard's name in App Store Connect.
    var title: String {
        style == .infinite
            ? "Infinite \(MiniGameRegistry.descriptor(for: infiniteGame).title)"
            : "\(pack.title) \(style.title) \(difficulty.title)"
    }

    /// "all.timed.classic" or "infinite.stacker", for storage keys and leaderboard IDs.
    var key: String {
        style == .infinite ? "infinite.\(infiniteGame.rawValue)" : "\(pack.rawValue).\(style.rawValue).\(difficulty.rawValue)"
    }

    /// The rules this mode's games play by.
    var rules: MiniGameRules {
        switch style {
        case .timed: MiniGameRules(expert: difficulty == .expert)
        case .lives: MiniGameRules(bonuses: false, hardcore: difficulty == .expert, expert: difficulty == .expert)
        case .infinite: MiniGameRules(bonuses: false, infinite: true)
        }
    }

    init(pack: GamePack = .all, style: RunStyle = .timed, difficulty: RunDifficulty = .classic, game: MiniGameID? = nil) {
        self.pack = pack
        self.style = style
        self.difficulty = difficulty
        self.game = game
    }

    /// Modes saved before Infinite have no game, and a saved style or game from a newer build may be
    /// unknown; both fall back rather than failing (which would lose the whole run log).
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        pack = (try? container.decodeIfPresent(GamePack.self, forKey: .pack)) ?? .all
        style = (try? container.decodeIfPresent(RunStyle.self, forKey: .style)) ?? .timed
        difficulty = (try? container.decodeIfPresent(RunDifficulty.self, forKey: .difficulty)) ?? .classic
        game = try? container.decodeIfPresent(MiniGameID.self, forKey: .game)
    }
}

/// Remembers the last settings picked, so Play starts with them. Holds every choice made on the
/// setup screen; use `normalized` for the mode actually played.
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
