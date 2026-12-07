import Foundation

/// The rules of Multi-duel, a party format: teams of two, a warmup that sets every player's level,
/// then rounds in which each team plays a best of three against another team and the loser takes
/// damage. The last team with health left wins.
enum DuelsRules {
    static let teamSize = 2
    /// Games before the match proper. Each player moves up a tier on a win and down one on a loss,
    /// and plays the whole match at the tier they end on: a handicap, so a level is as hard for a
    /// strong player as for a new one.
    static let warmupGames = 6
    /// A duel is the best of this many games.
    static let gamesPerRound = 3
    static let gamesToWin = 2
    /// Damage for losing a duel 2–1, and for losing it without taking a game.
    static let narrowDamage = 10
    static let sweepDamage = 15
    /// A match stops here even if two teams never finish each other off; the most health wins.
    static let maxRounds = 40
    /// Games to draw for a match: the warmup and every game of every round.
    static let maxGames = warmupGames + maxRounds * gamesPerRound

    /// The health every team starts with. The lobby's length setting picks it.
    static func health(_ length: PartyLength) -> Int {
        switch length {
        case .quick: 60
        case .standard: 100
        case .long: 150
        }
    }

    /// The most teams a full party makes.
    static var maxTeams: Int { PartyRules.maxPlayers / teamSize }

    /// "Team A", "Team B"...
    static func teamName(_ team: Int) -> String {
        let letters = Array("ABCDEFGHJKLMNPQRSTUVWXYZ")
        return "Team \(letters[max(0, team) % letters.count])"
    }

    /// Deals players into teams of two: the strongest with the weakest, the second strongest with
    /// the second weakest, and so on. With an odd number the player in the middle is alone.
    static func dealPairs(_ players: [(id: PartyPlayerID, rating: Int)]) -> [PartyPlayerID: Int] {
        let ranked = players.sorted { $0.rating != $1.rating ? $0.rating > $1.rating : $0.id < $1.id }
        var pairs: [PartyPlayerID: Int] = [:]
        for (index, player) in ranked.enumerated() {
            pairs[player.id] = min(index, ranked.count - 1 - index)
        }
        return pairs
    }

    /// The team a newcomer joins: the first with a place free, else a new one.
    static func pairToJoin(_ pairs: [Int]) -> Int {
        for team in 0..<maxTeams where pairs.filter({ $0 == team }).count < teamSize { return team }
        return 0
    }

    /// The team a player moves to when they ask to switch: the next one after theirs with a place
    /// free, going round. One empty team is always on offer, so a player can start a new team.
    /// `others` is everyone else's team.
    static func nextPair(after current: Int, pairs others: [Int]) -> Int {
        var options = Set(others).filter { team in others.filter { $0 == team }.count < teamSize }
        if let empty = (0..<maxTeams).first(where: { !others.contains($0) }) { options.insert(empty) }
        options.remove(current)
        let sorted = options.sorted()
        return sorted.first { $0 > current } ?? sorted.first ?? current
    }

    /// Whether these players' teams can start a match: at least two teams, every one of them full.
    static func canStart(pairs: [Int]) -> Bool {
        let teams = Set(pairs)
        return teams.count >= 2 && teams.allSatisfy { team in pairs.filter { $0 == team }.count == teamSize }
    }
}

/// A Multi-duel match as it stands. It is worked out from the match's start and the results of the
/// games that are over (`replay`), the same way on every phone, so nothing but those results has to
/// be agreed on.
struct DuelsState: Equatable {
    struct Team: Equatable, Identifiable {
        let id: Int
        /// In joining order.
        let members: [PartyPlayerID]
        var health: Int
        /// The round that knocked it out; nil while it is still in.
        var outIn: Int?
        /// Rounds it has sat out because the teams didn't pair off evenly.
        var byes = 0

        var isAlive: Bool { outIn == nil }
        var name: String { DuelsRules.teamName(id) }
    }

    /// Two teams' best of three in one round.
    struct Duel: Equatable, Identifiable {
        let a: Int
        let b: Int
        var winsA = 0
        var winsB = 0
        /// Points scored over the duel, which settle one that ends level.
        var pointsA = 0
        var pointsB = 0
        var played = 0

        var id: Int { a }

        var isDecided: Bool {
            winsA >= DuelsRules.gamesToWin || winsB >= DuelsRules.gamesToWin || played >= DuelsRules.gamesPerRound
        }

        /// The team that took it, once decided; nil for a dead heat.
        var winner: Int? {
            guard isDecided else { return nil }
            if winsA != winsB { return winsA > winsB ? a : b }
            if pointsA != pointsB { return pointsA > pointsB ? a : b }
            return nil
        }

        func has(_ team: Int) -> Bool { team == a || team == b }
        func wins(_ team: Int) -> Int { team == a ? winsA : winsB }
        func opponent(of team: Int) -> Int { team == a ? b : a }
    }

    /// How one game of a duel went, for the reveal after it.
    struct Outcome: Equatable, Identifiable {
        let a: Int
        let b: Int
        /// The players who beat the level.
        let beat: Set<PartyPlayerID>
        /// The team that took the game; nil when it was level on players and on points.
        let winner: Int?

        var id: Int { a }
        func has(_ team: Int) -> Bool { team == a || team == b }
    }

    /// The damage a finished duel did.
    struct Blow: Equatable, Identifiable {
        let winner: Int
        let loser: Int
        let winnerGames: Int
        let loserGames: Int
        let damage: Int
        let knockedOut: Bool

        var id: Int { loser }
    }

    private(set) var teams: [Team]
    /// Each player's tier: during the warmup the one their next game is at, after it their handicap.
    private(set) var tiers: [PartyPlayerID: Int]
    private(set) var warmupPlayed = 0
    /// 1 for the first round; 0 during the warmup.
    private(set) var round = 0
    /// The round's duels. After a round ends these are already the next round's.
    private(set) var duels: [Duel] = []
    /// The team sitting the round out.
    private(set) var bye: Int?
    /// The last game played: each duel's part of it.
    private(set) var lastOutcomes: [Outcome] = []
    /// The last game played ended its round: the duels as they finished and the damage done.
    private(set) var finishedDuels: [Duel] = []
    private(set) var blows: [Blow] = []
    private(set) var roundJustEnded = false
    /// The last game played was the last of the warmup.
    private(set) var warmupJustEnded = false
    private(set) var isOver = false
    private var lastOpponent: [Int: Int] = [:]
    private let seed: UInt64

    init(start: PartyStart) {
        seed = start.seed
        let health = DuelsRules.health(start.settings.length)
        let ids = Set(start.lineup.map(\.pair)).sorted()
        teams = ids.map { id in
            Team(id: id, members: start.lineup.filter { $0.pair == id }.map(\.id), health: health)
        }
        tiers = Dictionary(start.lineup.map { ($0.id, $0.startTier) }, uniquingKeysWith: { first, _ in first })
    }

    /// The match after its first `games` games.
    static func replay(start: PartyStart, table: PartyTable, games: Int) -> DuelsState {
        var state = DuelsState(start: start)
        for index in 0..<max(0, games) { state.apply(table.results(game: index)) }
        return state
    }

    var inWarmup: Bool { warmupPlayed < DuelsRules.warmupGames }
    var alive: [Team] { teams.filter(\.isAlive) }

    func team(_ id: Int) -> Team? { teams.first { $0.id == id } }
    func team(of player: PartyPlayerID) -> Team? { teams.first { $0.members.contains(player) } }
    func tier(of player: PartyPlayerID) -> Tier { Tier(rawValue: tiers[player] ?? 1) ?? .one }

    /// The duel a team is in this round, if it has one.
    func duel(of team: Int) -> Duel? { duels.first { $0.has(team) } }

    /// Whether a player plays the next game: everyone in the warmup, then the players of teams
    /// whose duel isn't settled yet.
    func plays(_ player: PartyPlayerID) -> Bool {
        guard !isOver, let team = team(of: player) else { return false }
        if inWarmup { return true }
        guard let duel = duel(of: team.id) else { return false }
        return !duel.isDecided
    }

    /// Which game of the round is next (1, 2 or 3).
    var gameInRound: Int { (duels.filter { !$0.isDecided }.map(\.played).max() ?? 0) + 1 }

    /// The teams in finishing order: most health first, then whoever lasted longest.
    var ranking: [Team] {
        teams.sorted { a, b in
            if a.isAlive != b.isAlive { return a.isAlive }
            if a.isAlive { return a.health != b.health ? a.health > b.health : a.id < b.id }
            let outA = a.outIn ?? 0, outB = b.outIn ?? 0
            return outA != outB ? outA > outB : a.id < b.id
        }
    }

    var winner: Team? { isOver ? ranking.first : nil }

    // MARK: Playing a game

    /// Takes in one finished game. A player with no result didn't beat the level.
    mutating func apply(_ results: [PartyPlayerID: PartyResult]) {
        guard !isOver else { return }
        lastOutcomes = []
        finishedDuels = []
        blows = []
        roundJustEnded = false
        warmupJustEnded = false

        if inWarmup {
            for (player, result) in results where tiers[player] != nil {
                tiers[player] = PartyRules.moved(tier(of: player), won: result.won).rawValue
            }
            warmupPlayed += 1
            if !inWarmup {
                warmupJustEnded = true
                startRound()
            }
            return
        }

        for index in duels.indices where !duels[index].isDecided {
            let duel = duels[index]
            let sideA = team(duel.a)?.members ?? []
            let sideB = team(duel.b)?.members ?? []
            let beatA = sideA.filter { results[$0]?.won == true }
            let beatB = sideB.filter { results[$0]?.won == true }
            let pointsA = sideA.reduce(0) { $0 + (results[$1]?.base ?? 0) }
            let pointsB = sideB.reduce(0) { $0 + (results[$1]?.base ?? 0) }
            // More players through wins the game; level on players, the better played game does.
            var winner: Int?
            if beatA.count != beatB.count {
                winner = beatA.count > beatB.count ? duel.a : duel.b
            } else if pointsA != pointsB {
                winner = pointsA > pointsB ? duel.a : duel.b
            }
            duels[index].played += 1
            duels[index].pointsA += pointsA
            duels[index].pointsB += pointsB
            if winner == duel.a { duels[index].winsA += 1 }
            if winner == duel.b { duels[index].winsB += 1 }
            lastOutcomes.append(Outcome(a: duel.a, b: duel.b, beat: Set(beatA + beatB), winner: winner))
        }
        if duels.allSatisfy(\.isDecided) { endRound() }
    }

    private mutating func endRound() {
        finishedDuels = duels
        roundJustEnded = true
        for duel in duels {
            lastOpponent[duel.a] = duel.b
            lastOpponent[duel.b] = duel.a
            guard let winner = duel.winner, let index = teams.firstIndex(where: { $0.id == duel.opponent(of: winner) })
            else { continue }
            let loser = teams[index].id
            let damage = duel.wins(loser) == 0 ? DuelsRules.sweepDamage : DuelsRules.narrowDamage
            teams[index].health = max(0, teams[index].health - damage)
            if teams[index].health == 0 { teams[index].outIn = round }
            blows.append(Blow(winner: winner, loser: loser, winnerGames: duel.wins(winner),
                              loserGames: duel.wins(loser), damage: damage, knockedOut: teams[index].health == 0))
        }
        if alive.count <= 1 || round >= DuelsRules.maxRounds {
            isOver = true
            duels = []
            bye = nil
        } else {
            startRound()
        }
    }

    /// Pairs off the teams still in, at random but the same on every phone. With an odd number the
    /// team that has sat out least sits this one out. A team doesn't meet the team it has just
    /// played while there is another way to pair them.
    private mutating func startRound() {
        round += 1
        var rng = SeededRNG(seed: seed ^ (UInt64(round) &* 0x9E37_79B9_7F4A_7C15))
        var best: (order: [Int], bye: Int?, repeats: Int)?
        for _ in 0..<30 {
            var order = alive.map(\.id)
            // Fisher–Yates with the seeded generator.
            for index in stride(from: order.count - 1, to: 0, by: -1) {
                order.swapAt(index, Int(rng.next() % UInt64(index + 1)))
            }
            var sitsOut: Int?
            if order.count % 2 == 1 {
                let fewest = order.compactMap { team($0)?.byes }.min() ?? 0
                sitsOut = order.first { team($0)?.byes == fewest }
                order.removeAll { $0 == sitsOut }
            }
            var repeats = 0
            for index in stride(from: 0, to: order.count - 1, by: 2) where lastOpponent[order[index]] == order[index + 1] {
                repeats += 1
            }
            if best == nil || repeats < (best?.repeats ?? .max) { best = (order, sitsOut, repeats) }
            if repeats == 0 { break }
        }
        let order = best?.order ?? []
        bye = best?.bye
        if let bye, let index = teams.firstIndex(where: { $0.id == bye }) { teams[index].byes += 1 }
        duels = stride(from: 0, to: order.count - 1, by: 2).map { Duel(a: order[$0], b: order[$0 + 1]) }
    }
}
