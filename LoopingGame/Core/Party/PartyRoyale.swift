import Foundation

/// The rules of Royale, a party format: everyone plays the same games at the same tier in rounds,
/// and after each round the bottom of the round's table goes out. The last one in wins. Royale
/// duos plays it in teams of two.
enum RoyaleRules {
    /// Players who go out after a round, and in duos, teams.
    static let soloCut = 2
    static let duosCut = 1

    /// The lobby's length setting picks how many games a round has.
    static func gamesPerRound(_ length: PartyLength) -> Int {
        switch length {
        case .quick: 2
        case .standard: 3
        case .long: 4
        }
    }

    /// The tier everyone plays a round at: tier 1 for the first round and a tier harder each round.
    static func tier(round: Int) -> Tier {
        Tier(rawValue: min(max(round, Tier.one.rawValue), Tier.six.rawValue)) ?? .six
    }

    /// How many go out after a round with `alive` still in: the usual cut, but always leaving a winner.
    static func cut(alive: Int, isDuos: Bool) -> Int {
        max(0, min(isDuos ? duosCut : soloCut, alive - 1))
    }

    /// Rounds a match of this many players (or teams) takes.
    static func rounds(entries: Int, isDuos: Bool) -> Int {
        var alive = entries
        var rounds = 0
        while alive > 1 {
            alive -= cut(alive: alive, isDuos: isDuos)
            rounds += 1
        }
        return rounds
    }

    /// Games to draw for a match: enough for the most rounds a full party can take.
    static func maxGames(_ length: PartyLength) -> Int {
        max(rounds(entries: PartyRules.maxPlayers, isDuos: false), rounds(entries: DuelsRules.maxTeams, isDuos: true))
            * gamesPerRound(length)
    }
}

/// A Royale match as it stands. Like `DuelsState` it is worked out from the match's start and the
/// results of the games that are over, the same way on every phone.
struct RoyaleState: Equatable {
    /// A player, or in duos a team of two.
    struct Entry: Equatable, Identifiable {
        let id: Int
        /// In joining order.
        let members: [PartyPlayerID]
        /// Points in the round being played. Once out, the points of its last round.
        var roundPoints = 0
        var totalPoints = 0
        /// Play time over the match, which settles a tie on points.
        var centiseconds = 0
        /// The round that put it out; nil while it is still in.
        var outIn: Int?

        var isAlive: Bool { outIn == nil }
    }

    /// One line of a finished round's table.
    struct Line: Equatable, Identifiable {
        /// The entry.
        let id: Int
        let points: Int
        let isOut: Bool
    }

    let isDuos: Bool
    let gamesPerRound: Int
    private(set) var entries: [Entry]
    /// 1 for the first round.
    private(set) var round = 1
    /// Games of the round that are over.
    private(set) var gamesInRound = 0
    /// The last game played ended its round: that round's table, best first.
    private(set) var lastRound: [Line] = []
    private(set) var roundJustEnded = false
    private(set) var isOver = false

    init(start: PartyStart) {
        isDuos = start.settings.format == .royaleDuos
        gamesPerRound = RoyaleRules.gamesPerRound(start.settings.length)
        if isDuos {
            let ids = Set(start.lineup.map(\.pair)).sorted()
            entries = ids.map { id in Entry(id: id, members: start.lineup.filter { $0.pair == id }.map(\.id)) }
        } else {
            entries = start.lineup.enumerated().map { Entry(id: $0.offset, members: [$0.element.id]) }
        }
    }

    /// The match after its first `games` games.
    static func replay(start: PartyStart, table: PartyTable, games: Int) -> RoyaleState {
        var state = RoyaleState(start: start)
        for index in 0..<max(0, games) { state.apply(table.results(game: index)) }
        return state
    }

    var alive: [Entry] { entries.filter(\.isAlive) }
    var tier: Tier { RoyaleRules.tier(round: round) }
    /// How many go out when the round being played ends.
    var cut: Int { RoyaleRules.cut(alive: alive.count, isDuos: isDuos) }

    func entry(_ id: Int) -> Entry? { entries.first { $0.id == id } }
    func entry(of player: PartyPlayerID) -> Entry? { entries.first { $0.members.contains(player) } }

    /// Whether a player plays the next game: everyone who is still in.
    func plays(_ player: PartyPlayerID) -> Bool {
        !isOver && (entry(of: player)?.isAlive ?? false)
    }

    /// Better first: the round's points, then the match's, then the quicker.
    private static func isAhead(_ a: Entry, _ b: Entry) -> Bool {
        if a.roundPoints != b.roundPoints { return a.roundPoints > b.roundPoints }
        if a.totalPoints != b.totalPoints { return a.totalPoints > b.totalPoints }
        if a.centiseconds != b.centiseconds { return a.centiseconds < b.centiseconds }
        return a.id < b.id
    }

    /// Everyone in finishing order: those still in by the round so far, then those out, the last
    /// to go first.
    var ranking: [Entry] {
        entries.sorted { a, b in
            if a.isAlive != b.isAlive { return a.isAlive }
            let outA = a.outIn ?? 0, outB = b.outIn ?? 0
            if outA != outB { return outA > outB }
            return Self.isAhead(a, b)
        }
    }

    var winner: Entry? { isOver ? ranking.first : nil }

    /// Takes in one finished game. A player with no result scored nothing.
    mutating func apply(_ results: [PartyPlayerID: PartyResult]) {
        guard !isOver else { return }
        roundJustEnded = false
        lastRound = []
        for index in entries.indices where entries[index].isAlive {
            for member in entries[index].members {
                guard let result = results[member] else { continue }
                entries[index].roundPoints += result.points
                entries[index].totalPoints += result.points
                entries[index].centiseconds += result.centiseconds
            }
        }
        gamesInRound += 1
        if gamesInRound >= gamesPerRound { endRound() }
    }

    private mutating func endRound() {
        let table = alive.sorted(by: Self.isAhead)
        let out = Set(table.suffix(RoyaleRules.cut(alive: table.count, isDuos: isDuos)).map(\.id))
        lastRound = table.map { Line(id: $0.id, points: $0.roundPoints, isOut: out.contains($0.id)) }
        roundJustEnded = true
        for index in entries.indices where out.contains(entries[index].id) { entries[index].outIn = round }
        if alive.count <= 1 {
            isOver = true
            return
        }
        round += 1
        gamesInRound = 0
        for index in entries.indices where entries[index].isAlive { entries[index].roundPoints = 0 }
    }
}
