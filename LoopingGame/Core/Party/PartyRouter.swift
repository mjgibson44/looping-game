import Foundation

/// What travels over one link between two phones of a party.
enum PartyWire: Codable, Equatable {
    /// A party message on its way from one player to another, or to everyone when `to` is nil.
    case message(from: PartyPlayerID, to: PartyPlayerID?, PartyMessage)
    /// The players that can be reached through the sender, the sender among them. Sent again every
    /// second, so it also says "this link is alive".
    case reach([PartyPlayerID])
}

/// Passes a party's messages along its links.
///
/// Over Game Center a party is not one match that every phone is in: Game Center pairs two phones
/// in seconds but takes most of a minute over a match with room for sixteen. So every link is a
/// match of two, and the party is a tree of them: as a rule every guest is linked to the host. A
/// phone that hears a message for someone else passes it on, which makes the tree look, to the
/// session, like a party where every phone reaches every other.
///
/// A link is only ever made between a phone with no links (a guest looking for the party) and a
/// phone that is taking players in, so the links never form a loop and a message passed on never
/// comes back.
struct PartyRouter {
    enum Output: Equatable {
        /// Send this over the link to that neighbour.
        case send(PartyWire, to: PartyPlayerID)
        /// A message for this phone, and who it is from.
        case deliver(PartyMessage, from: PartyPlayerID)
    }

    let me: PartyPlayerID
    /// For each neighbour (a phone this one has a link to), the players reached through it.
    private(set) var reach: [PartyPlayerID: Set<PartyPlayerID>] = [:]
    /// What each neighbour was last told can be reached through this phone.
    private var told: [PartyPlayerID: Set<PartyPlayerID>] = [:]

    init(me: PartyPlayerID) {
        self.me = me
    }

    var neighbours: Set<PartyPlayerID> { Set(reach.keys) }

    /// Everyone else in the party this phone can reach.
    var peers: Set<PartyPlayerID> {
        reach.values.reduce(into: Set<PartyPlayerID>()) { $0.formUnion($1) }.subtracting([me])
    }

    /// A link to `neighbour` is up.
    mutating func linkUp(_ neighbour: PartyPlayerID) -> [Output] {
        reach[neighbour] = [neighbour]
        told[neighbour] = nil
        return announce()
    }

    /// The link to `neighbour` is gone, and with it everyone who was reached through it.
    mutating func linkDown(_ neighbour: PartyPlayerID) -> [Output] {
        guard reach[neighbour] != nil else { return [] }
        reach[neighbour] = nil
        told[neighbour] = nil
        return announce()
    }

    /// Something came over the link from `neighbour`.
    mutating func receive(_ wire: PartyWire, from neighbour: PartyPlayerID) -> [Output] {
        guard reach[neighbour] != nil else { return [] }
        switch wire {
        case .reach(let players):
            let now = Set(players).union([neighbour]).subtracting([me])
            guard now != reach[neighbour] else { return [] }
            reach[neighbour] = now
            return announce()
        case .message(let from, let to, let message):
            guard from != me else { return [] }
            guard let to else {
                // For everyone: this phone, and on down every other link.
                return neighbours.filter { $0 != neighbour }.sorted().map { .send(wire, to: $0) }
                    + [.deliver(message, from: from)]
            }
            if to == me { return [.deliver(message, from: from)] }
            guard let next = link(towards: to), next != neighbour else { return [] }
            return [.send(wire, to: next)]
        }
    }

    /// This phone's own message, to one player or to everyone else.
    func send(_ message: PartyMessage, to player: PartyPlayerID?) -> [Output] {
        let wire = PartyWire.message(from: me, to: player, message)
        guard let player else { return neighbours.sorted().map { .send(wire, to: $0) } }
        guard let next = link(towards: player) else { return [] }
        return [.send(wire, to: next)]
    }

    /// Tells every neighbour again who is reached through this phone, changed or not.
    mutating func repeatReach() -> [Output] {
        told = [:]
        return announce()
    }

    private func link(towards player: PartyPlayerID) -> PartyPlayerID? {
        reach.filter { $0.value.contains(player) }.keys.sorted().first
    }

    /// Tells each neighbour who is reached through this phone, if that has changed for it.
    private mutating func announce() -> [Output] {
        var outputs: [Output] = []
        for neighbour in neighbours.sorted() {
            var through: Set<PartyPlayerID> = [me]
            for (other, players) in reach where other != neighbour { through.formUnion(players) }
            through.remove(neighbour)
            guard told[neighbour] != through else { continue }
            told[neighbour] = through
            outputs.append(.send(.reach(through.sorted()), to: neighbour))
        }
        return outputs
    }
}
