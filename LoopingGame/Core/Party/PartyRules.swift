import Foundation

/// A player in a party: their Game Center player ID (or a bot's made-up one).
typealias PartyPlayerID = String

/// How a party match is scored.
enum PartyFormat: String, CaseIterable, Identifiable, Codable {
    /// Everyone keeps their own total.
    case freeForAll
    /// Two teams; each game adds each team's average to its total.
    case teams
    /// Multi-duel: teams of two with levels set by a warmup, best-of-three duels between teams,
    /// and health lost with each duel lost (`DuelsRules`).
    case duels
    /// Royale: rounds of games at one tier for everyone; the bottom of each round's table goes out
    /// and the last player in wins (`RoyaleRules`).
    case royale
    /// Royale in teams of two.
    case royaleDuos

    var id: String { rawValue }

    var title: String {
        switch self {
        case .freeForAll: "Everyone for themselves"
        case .teams: "Teams"
        case .duels: "Multi-duel"
        case .royale: "Royale"
        case .royaleDuos: "Royale duos"
        }
    }

    var shortTitle: String {
        switch self {
        case .freeForAll: "Free-for-all"
        case .teams: "Teams"
        case .duels: "Multi-duel"
        case .royale: "Royale"
        case .royaleDuos: "Royale duos"
        }
    }

    var symbol: String {
        switch self {
        case .freeForAll: "person.3.fill"
        case .teams: "flag.2.crossed.fill"
        case .duels: "bolt.heart.fill"
        case .royale: "crown.fill"
        case .royaleDuos: "person.2.fill"
        }
    }

    var isRoyale: Bool { self == .royale || self == .royaleDuos }
    /// Played in teams of two.
    var usesPairs: Bool { self == .duels || self == .royaleDuos }
    /// What happens next in the match depends on the results (who meets whom, who goes out), so
    /// the host closes each game with the results it has and every phone takes those
    /// (`PartyTable.seal`).
    var isSealed: Bool { self == .duels || isRoyale }
}

/// How many games a match has.
enum PartyLength: String, CaseIterable, Identifiable, Codable {
    case quick, standard, long

    var id: String { rawValue }

    var title: String {
        switch self {
        case .quick: "Quick"
        case .standard: "Standard"
        case .long: "Long"
        }
    }

    var games: Int {
        switch self {
        case .quick: 9
        case .standard: 15
        case .long: 21
        }
    }

    /// The tier climbs one step every this many games.
    var tierStep: Int {
        switch self {
        case .quick: 2
        case .standard: 3
        case .long: 4
        }
    }

    /// The tier the last games reach.
    var topTier: Tier {
        switch self {
        case .quick, .standard: .five
        case .long: .six
        }
    }
}

/// The two teams, named after the logo's two thumbs.
enum PartyTeam: String, CaseIterable, Identifiable, Codable {
    case left, right

    var id: String { rawValue }
    var other: PartyTeam { self == .left ? .right : .left }

    var title: String {
        switch self {
        case .left: "Team Left"
        case .right: "Team Right"
        }
    }
}

/// What the host picks in the lobby.
struct PartySettings: Hashable, Codable {
    var format = PartyFormat.freeForAll
    var length = PartyLength.standard
    /// Free-for-all only: every player has their own tier, starting from their solo best and moving
    /// up on a win and down on a loss. A tier only evens out the players: it never pays more points.
    var headStart = false

    /// Head start only applies to free-for-all.
    var usesHeadStart: Bool { format == .freeForAll && headStart }

    /// "Teams · 15 games", "Multi-duel · 100 health", "Royale · 3 a round".
    var title: String {
        if format == .duels { return "\(format.shortTitle) · \(DuelsRules.health(length)) health" }
        if format.isRoyale { return "\(format.shortTitle) · \(RoyaleRules.gamesPerRound(length)) a round" }
        return "\(format.shortTitle) · \(length.games) games"
    }

    /// The games to draw for a match.
    var plannedGames: Int {
        if format == .duels { return DuelsRules.maxGames }
        if format.isRoyale { return RoyaleRules.maxGames(length) }
        return length.games
    }
}

/// The rules of a party match. Everything here is a pure function, so every phone works out the same
/// answer from the same results.
enum PartyRules {
    /// Bump when the party messages change, so different builds never land in the same party.
    /// Version 3: over Game Center a party is a tree of two-player links (`PartyRouter`).
    /// Version 4: Head start's tiers no longer pay more points; every phone sends its own points,
    /// so a build that still paid more must not share a party with one that doesn't.
    static let protocolVersion = 4
    /// Game Center's limit for one real-time match.
    static let maxPlayers = 16
    /// Extra games a tied team match can go to, each at tier 6.
    static let suddenDeathGames = 3
    /// A game ends this long after the time a win must beat, so nobody stalls the party.
    static let capSlack: TimeInterval = 5

    /// The games a party draws from: the ones a Points duel can score.
    static var pool: [MiniGameID] { PointsScoring.games }

    /// The tier every player plays game `index` at (without Head start). Sudden death is tier 6.
    static func scheduleTier(index: Int, length: PartyLength) -> Tier {
        guard index < length.games else { return .six }
        let raw = min(1 + max(0, index) / length.tierStep, length.topTier.rawValue)
        return Tier(rawValue: raw) ?? .one
    }

    /// The last third of a match counts double, so a side that is behind can still catch up.
    static func lateMultiplier(index: Int, length: PartyLength) -> Int {
        index >= length.games - length.games / 3 ? 2 : 1
    }

    /// Head start: where a player starts, from the highest tier they have reached solo.
    static func startTier(soloTier: Tier) -> Tier {
        soloTier.pick(.one, .one, .two, .two, .three, .three)
    }

    /// Head start: a win moves a player up a tier, a loss down one.
    static func moved(_ tier: Tier, won: Bool) -> Tier {
        Tier(rawValue: min(max(tier.rawValue + (won ? 1 : -1), Tier.one.rawValue), Tier.six.rawValue)) ?? tier
    }

    /// Seconds a game may run before it counts as a loss.
    static func timeLimit(game: MiniGameDescriptor, tier: Tier) -> TimeInterval {
        tier.reward(game.reward) + capSlack
    }

    /// The longest any player's cap for a game can be (tier 1 pays the full reward).
    static func longestLimit(game: MiniGameDescriptor) -> TimeInterval {
        timeLimit(game: game, tier: .one)
    }

    /// What a game adds to a player's total: its 0...100 score, doubled late in the match. The tier
    /// it was played at never changes the points: Head start's tiers are there to even players out,
    /// so a harder tier must not pay more.
    static func points(base: Int, index: Int, settings: PartySettings) -> Int {
        // A duel is won by players getting through, and a Royale round is everyone at one tier, so
        // their points are just the game's score.
        guard !settings.format.isSealed else { return base }
        return base * lateMultiplier(index: index, length: settings.length)
    }

    /// The rows a scoreboard with little room shows, as places counted from 0: everyone when they
    /// fit, otherwise the top three, the player and the players either side of them.
    static func boardRows(count: Int, mine: Int?, limit: Int = 7) -> [Int] {
        guard count > limit else { return Array(0..<max(0, count)) }
        var rows = Set(0..<3)
        if let mine {
            for place in (mine - 1)...(mine + 1) where place >= 0 && place < count { rows.insert(place) }
        }
        return rows.sorted()
    }

    // MARK: Teams

    /// Deals players into two teams of mixed skill: strongest first, in a snake (L R R L L R R L...).
    static func dealTeams(_ players: [(id: PartyPlayerID, rating: Int)]) -> [PartyPlayerID: PartyTeam] {
        let ranked = players.sorted { $0.rating != $1.rating ? $0.rating > $1.rating : $0.id < $1.id }
        var teams: [PartyPlayerID: PartyTeam] = [:]
        for (index, player) in ranked.enumerated() {
            teams[player.id] = index % 4 == 0 || index % 4 == 3 ? .left : .right
        }
        return teams
    }

    /// The team a newcomer joins: the smaller one, then the one with less skill on it.
    static func teamToJoin(_ players: [PartyPlayer]) -> PartyTeam {
        let left = players.filter { $0.team == .left }
        let right = players.filter { $0.team == .right }
        if left.count != right.count { return left.count < right.count ? .left : .right }
        let leftSkill = left.reduce(0) { $0 + $1.rating }
        let rightSkill = right.reduce(0) { $0 + $1.rating }
        return rightSkill < leftSkill ? .right : .left
    }
}

/// A party's code: four letters the host reads out. No I or O, which read as 1 and 0.
enum PartyCode {
    static let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ")
    static let length = 4

    static func random() -> String {
        String((0..<length).map { _ in alphabet[Int.random(in: 0..<alphabet.count)] })
    }

    /// The code in `text` (any case, spaces ignored), or nil if it isn't one.
    static func normalized(_ text: String) -> String? {
        let letters = text.uppercased().filter { !$0.isWhitespace }
        guard letters.count == length, letters.allSatisfy({ alphabet.contains($0) }) else { return nil }
        return letters
    }

    /// The Game Center player group for a code. Game Center only matches players in the same group,
    /// so the code is the party. Clear of the Duel groups, and different for each protocol version.
    static func group(for code: String) -> Int {
        var index = 0
        for letter in code {
            index = index * alphabet.count + (alphabet.firstIndex(of: letter) ?? 0)
        }
        return 10_000_000 + PartyRules.protocolVersion * 1_000_000 + index
    }
}

/// How good a player is solo, for dealing teams and for Head start.
enum PartySkill {
    /// A score that compares across the four solo modes: an Expert run starts at tier 4, so its
    /// score counts from tier 4's threshold.
    static func rating(bests: [RunMode: Int]) -> Int {
        bests.map { mode, best in best > 0 ? best + (Tier.thresholds[mode.difficulty.startTier] ?? 0) : 0 }.max() ?? 0
    }

    /// This device's player.
    static var localRating: Int {
        rating(bests: Dictionary(uniqueKeysWithValues: RunMode.all.map { ($0, HighScoreStore.best(for: $0)) }))
    }

    /// The highest tier a player with this rating has reached solo.
    static func tier(rating: Int) -> Tier { Tier.forScore(rating) }
}

// MARK: - Results

/// How one player did in one game.
struct PartyResult: Codable, Equatable {
    /// 0...100, by `PointsScoring`.
    let base: Int
    /// What it adds to the player's total: `base` times the multipliers.
    let points: Int
    /// Play time, in hundredths of a second.
    let centiseconds: Int
    let won: Bool
    /// The tier it was played at.
    let tier: Int

    var seconds: TimeInterval { TimeInterval(centiseconds) / 100 }
}

/// A player's place in a free-for-all.
struct PartyStanding: Equatable, Identifiable {
    let id: PartyPlayerID
    let total: Int
    let centiseconds: Int
    /// 1 for first. Players level on points and time share a rank.
    let rank: Int
}

/// Every result of a match. Each phone keeps its own copy and fills it from what the players send,
/// so the standings never depend on one phone.
struct PartyTable: Codable, Equatable {
    /// By game index, then by player.
    private(set) var games: [Int: [PartyPlayerID: PartyResult]] = [:]
    /// Games whose results are final (Multi-duel): the host closed them with the results it had,
    /// and a result that turns up later no longer counts. Who meets whom next depends on these
    /// games, so every phone must hold exactly the same results for them.
    private(set) var sealed: Set<Int> = []

    /// Records a result. A game's first result for a player stands; a repeat is ignored, and so is
    /// anything for a sealed game.
    @discardableResult
    mutating func record(_ result: PartyResult, player: PartyPlayerID, game: Int) -> Bool {
        guard !sealed.contains(game), games[game]?[player] == nil else { return false }
        games[game, default: [:]][player] = result
        return true
    }

    /// Closes a game with the host's results for it, replacing whatever this phone had.
    mutating func seal(game: Int, results: [PartyPlayerID: PartyResult]) {
        guard !sealed.contains(game) else { return }
        games[game] = results
        sealed.insert(game)
    }

    /// How many games from the first on are sealed without a gap.
    var sealedCount: Int {
        var count = 0
        while sealed.contains(count) { count += 1 }
        return count
    }

    /// Takes in every result of `other` that this table lacks, and the games it has sealed.
    mutating func merge(_ other: PartyTable) {
        for game in other.sealed.sorted() { seal(game: game, results: other.games[game] ?? [:]) }
        for (game, results) in other.games {
            for (player, result) in results { record(result, player: player, game: game) }
        }
    }

    func result(player: PartyPlayerID, game: Int) -> PartyResult? { games[game]?[player] }
    func results(game: Int) -> [PartyPlayerID: PartyResult] { games[game] ?? [:] }

    /// The player's results in the order the games were played.
    func results(of player: PartyPlayerID) -> [(game: Int, result: PartyResult)] {
        games.keys.sorted().compactMap { game in games[game]?[player].map { (game, $0) } }
    }

    func total(_ player: PartyPlayerID) -> Int { results(of: player).reduce(0) { $0 + $1.result.points } }
    func centiseconds(_ player: PartyPlayerID) -> Int { results(of: player).reduce(0) { $0 + $1.result.centiseconds } }
    func wins(_ player: PartyPlayerID) -> Int { results(of: player).filter(\.result.won).count }

    /// Free-for-all: the most points first, then the least play time. `players` is in joining order,
    /// which settles what is left.
    func standings(of players: [PartyPlayerID]) -> [PartyStanding] {
        let rows = players.map { (id: $0, total: total($0), time: centiseconds($0)) }
        let sorted = rows.enumerated().sorted { a, b in
            if a.element.total != b.element.total { return a.element.total > b.element.total }
            if a.element.time != b.element.time { return a.element.time < b.element.time }
            return a.offset < b.offset
        }.map(\.element)
        var standings: [PartyStanding] = []
        for (index, row) in sorted.enumerated() {
            var rank = index + 1
            if let previous = standings.last, previous.total == row.total, previous.centiseconds == row.time {
                rank = previous.rank
            }
            standings.append(PartyStanding(id: row.id, total: row.total, centiseconds: row.time, rank: rank))
        }
        return standings
    }

    /// Teams: the average of the members who played the game, so a missing player costs nothing and
    /// an uneven split is fair.
    func teamScore(game: Int, members: [PartyPlayerID]) -> Int {
        let points = members.compactMap { games[game]?[$0]?.points }
        guard !points.isEmpty else { return 0 }
        return Int((Double(points.reduce(0, +)) / Double(points.count)).rounded())
    }

    func teamTotal(members: [PartyPlayerID]) -> Int {
        games.keys.reduce(0) { $0 + teamScore(game: $1, members: members) }
    }

    /// Teams: the members' average play time, for a match still level after sudden death.
    func teamCentiseconds(members: [PartyPlayerID]) -> Int {
        guard !members.isEmpty else { return 0 }
        return members.reduce(0) { $0 + centiseconds($1) } / members.count
    }
}

/// Something to brag about on the results screen, whoever won.
struct PartyAward: Equatable, Identifiable {
    enum Kind: String, CaseIterable {
        case mostPoints, fastestWin, bestGame

        var title: String {
            switch self {
            case .mostPoints: "Most points"
            case .fastestWin: "Fastest win"
            case .bestGame: "Best game"
            }
        }

        var symbol: String {
            switch self {
            case .mostPoints: "star.fill"
            case .fastestWin: "bolt.fill"
            case .bestGame: "rosette"
            }
        }
    }

    let kind: Kind
    let player: PartyPlayerID
    /// "Slalom · 3.2s".
    let detail: String

    var id: String { kind.rawValue }

    /// The awards for a finished match. `players` is in joining order; `games` is the match's plan.
    static func all(table: PartyTable, players: [PartyPlayerID], games: [MiniGameID]) -> [PartyAward] {
        var awards: [PartyAward] = []
        if let top = table.standings(of: players).first, top.total > 0 {
            awards.append(PartyAward(kind: .mostPoints, player: top.id, detail: "\(top.total) points"))
        }
        var fastest: (player: PartyPlayerID, game: Int, result: PartyResult)?
        var best: (player: PartyPlayerID, game: Int, result: PartyResult)?
        for player in players {
            for (game, result) in table.results(of: player) {
                if result.won, result.centiseconds < (fastest?.result.centiseconds ?? .max) {
                    fastest = (player, game, result)
                }
                if result.base > (best?.result.base ?? 0) {
                    best = (player, game, result)
                }
            }
        }
        func title(_ game: Int) -> String {
            games.indices.contains(game) ? MiniGameRegistry.descriptor(for: games[game]).title : "Game \(game + 1)"
        }
        if let fastest {
            awards.append(PartyAward(kind: .fastestWin, player: fastest.player,
                                     detail: "\(title(fastest.game)) · \(String(format: "%.1fs", fastest.result.seconds))"))
        }
        if let best {
            awards.append(PartyAward(kind: .bestGame, player: best.player,
                                     detail: "\(title(best.game)) · \(best.result.base) of 100"))
        }
        return awards
    }
}

// MARK: - Plan

/// A match's games and their seeds, drawn from the match's seed. Every phone draws the same plan, so
/// the host only has to say when each game starts.
struct PartyPlan: Equatable {
    let games: [MiniGameID]
    let seeds: [UInt64]

    /// `count` games plus the sudden death spares. No game repeats.
    init(seed: UInt64, count: Int) {
        var rng = SeededRNG(seed: seed)
        var selector = GameSelector(pool: PartyRules.pool)
        var games: [MiniGameID] = []
        var seeds: [UInt64] = []
        for _ in 0..<(count + PartyRules.suddenDeathGames) {
            games.append(selector.next(using: &rng))
            seeds.append(rng.next())
        }
        self.games = games
        self.seeds = seeds
    }
}
