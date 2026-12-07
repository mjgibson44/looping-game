import Foundation

/// Someone in the party, as the lobby lists them.
struct PartyPlayer: Codable, Equatable, Identifiable {
    let id: PartyPlayerID
    var name: String
    /// Their solo skill (`PartySkill.rating`), for dealing teams and Head start.
    var rating: Int
    var team: PartyTeam
    /// Joining order: 0 for the player who made the party. The earliest joiner still here takes
    /// over as host when the host goes.
    let order: Int
    /// Multi-duel: the team of two they are on (0 is Team A).
    var pair = 0
}

/// The party as the host sees it: who is in, who the host is and what they picked. The host sends
/// it whenever it changes and every phone keeps the newest.
struct PartyRoster: Codable, Equatable {
    /// Goes up each time the host changes, so an old host's messages lose to the new host's.
    var epoch = 1
    /// Goes up with every change the host makes.
    var revision = 0
    var hostID: PartyPlayerID
    var players: [PartyPlayer]
    var settings = PartySettings()
    /// 1 for the party's first match, 2 for the next...
    var matchNumber = 0
    /// A match is on (from its intro to its results). Off in the lobby.
    var inMatch = false

    func player(_ id: PartyPlayerID) -> PartyPlayer? { players.first { $0.id == id } }
    func contains(_ id: PartyPlayerID) -> Bool { players.contains { $0.id == id } }

    /// Whether this roster replaces `old`: a later host wins, then the same host's later change.
    /// Two hosts claiming at once is settled by their IDs, the same way on every phone.
    func outranks(_ old: PartyRoster) -> Bool {
        if epoch != old.epoch { return epoch > old.epoch }
        if hostID != old.hostID { return hostID < old.hostID }
        return revision > old.revision
    }
}

/// One player's place in a match, fixed when it starts.
struct PartyLineupEntry: Codable, Equatable, Identifiable {
    let id: PartyPlayerID
    let team: PartyTeam
    /// Head start and Multi-duel: the tier they start at. 1 otherwise.
    let startTier: Int
    /// Multi-duel: their team of two.
    var pair = 0
}

/// Everything a phone needs to begin a match.
struct PartyStart: Codable, Equatable {
    let match: Int
    /// The games and their seeds are drawn from it (`PartyPlan`).
    let seed: UInt64
    let settings: PartySettings
    /// In joining order.
    let lineup: [PartyLineupEntry]
}

/// Where a match has got to. Every phone tracks it, so a new host can carry on from it.
enum PartyStage: Codable, Equatable {
    case lobby
    /// "Teams · 15 games", before the first game.
    case intro
    /// Game `index` is on: its countdown, then play.
    case game(Int)
    /// The scoreboard after game `index`.
    case board(Int)
    case results
}

/// A match in progress, for a player who joined or came back in the middle of it.
struct PartySync: Codable, Equatable {
    let start: PartyStart
    let stage: PartyStage
    let table: PartyTable
}

/// What a joining phone says about itself.
struct PartyHello: Codable, Equatable {
    let version: Int
    let name: String
    let rating: Int
}

/// Something a player asks the host to do for them.
enum PartyRequest: Codable, Equatable {
    case switchTeam
}

/// Everything the phones in a party send each other. Who sent a message comes from the connection.
enum PartyMessage: Codable, Equatable {
    /// A player, on connecting and until the roster lists them.
    case hello(PartyHello)
    /// Host: the party as it stands.
    case roster(PartyRoster)
    /// Host: still here. Sent every second, so a host that vanishes is noticed.
    case beat(epoch: Int)
    /// Host: a match starts.
    case start(PartyStart)
    /// Host: game `index` starts now (its countdown, then play).
    case game(match: Int, index: Int)
    /// A player, to everyone: how their game went.
    case result(match: Int, index: Int, result: PartyResult)
    /// Host: game `index` is over; show the scoreboard. In Multi-duel `sealed` holds the game's
    /// final results, which every phone takes in place of its own.
    case board(match: Int, index: Int, sealed: [PartyPlayerID: PartyResult]?)
    /// Host: the match is over; show the results.
    case finish(match: Int)
    /// Host, to one player: the match they have walked into.
    case sync(PartySync)
    /// A player: switched away from the app, or came back.
    case away(Bool)
    /// A player: left for good.
    case leave
    /// A player, to the host.
    case request(PartyRequest)
}
