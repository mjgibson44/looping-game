import Foundation

/// How the player got into a party.
enum PartyLaunch: Equatable {
    case host(code: String)
    case join(code: String)
    /// Debug builds: host a party of this many bots on this phone.
    case bots(Int)
}

/// The party this phone is in: its session and, in debug builds, the bots that fill it. Made once
/// when the player picks Host or Join, so a view that is built twice never joins twice.
final class PartyRoom {
    let session: PartySession
    /// A real party is remembered so it can be rejoined after the app was closed.
    private let isReal: Bool
    #if DEBUG
    private let bots: PartyBots?
    #endif

    init(_ launch: PartyLaunch) {
        #if DEBUG
        if case .bots(let count) = launch {
            let bots = PartyBots(count: count, code: "BOTS")
            session = PartySession(connection: bots.localConnection(name: "You"), role: .host, code: "BOTS")
            self.bots = bots
            isReal = false
            return
        }
        bots = nil
        #endif
        let code: String
        let role: PartySession.Role
        switch launch {
        case .host(let hosted):
            code = hosted
            role = .host
        case .join(let joined):
            code = joined
            role = .guest
        case .bots:
            code = PartyCode.random()
            role = .host
        }
        if Relay.isOn {
            session = PartySession(connection: RelayPartyConnection(code: code), role: role, code: code,
                                   config: .overRelay)
        } else {
            session = PartySession(connection: GameKitPartyConnection(code: code), role: role, code: code,
                                   config: .overGameCenter)
        }
        isReal = true
    }

    /// The party screen is up.
    func open() {
        session.startClock()
        if isReal { PartyStore.remember(session.code) }
        #if DEBUG
        bots?.start()
        #endif
    }

    /// The player left for good.
    func close() {
        session.leave()
        #if DEBUG
        bots?.stop()
        #endif
    }
}
