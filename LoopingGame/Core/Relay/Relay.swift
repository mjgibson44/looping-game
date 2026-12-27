import Foundation
import GameKit

/// The relay that carries Party and Duel between phones: a small server of our own (`relay/` in
/// this repository, on Cloudflare Workers) that every phone reaches over a WebSocket, and that
/// passes on what each one sends. Game Center's own connection between two phones fails on some Wi-Fi networks (see
/// docs/PARTY_MODE.md), where a secure connection to a server goes wherever the web does. Game
/// Center still says who the player is and keeps the leaderboards.
enum Relay {
    /// Off puts Party and Duel back on Game Center's own connection, which fails on some Wi-Fi
    /// networks (see docs/PARTY_MODE.md). Its code can go once the relay has run for a while.
    static let isOn = true

    /// Where the relay runs: the Worker `two-thumbs-up-relay` on Cloudflare (see relay/README.md).
    private static let home = "wss://two-thumbs-up-relay.mjgibson44.workers.dev"

    static var address: String {
        #if DEBUG
        // `-relay ws://192.168.1.20:8787` plays over a relay started on a Mac (see relay/README.md).
        if let other = UserDefaults.standard.string(forKey: "relay"), !other.isEmpty { return other }
        #endif
        return home
    }

    /// This phone's player, as Game Center knows them.
    static var localID: String { GKLocalPlayer.local.gamePlayerID }
    static var localName: String { GKLocalPlayer.local.displayName }

    /// The relay's room for a party. Builds that speak different party protocols never meet.
    static func partyRoom(_ code: String) -> String { "p\(PartyRules.protocolVersion)-\(code)" }

    /// Spelled exactly as the relay expects (`PING` in relay/src/protocol.js): Cloudflare answers
    /// these itself, without waking the room, and the relay takes them as the sign a phone is there.
    static let ping = #"{"t":"ping"}"#

    private static let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    /// `kind` is "party" or "duel" and `place` the room or group; see relay/src/index.js.
    static func url(_ kind: String, _ place: String, query: [(name: String, value: String)],
                    address: String = Relay.address) -> URL? {
        let pairs = query.map { "\($0.name)=\($0.value.addingPercentEncoding(withAllowedCharacters: unreserved) ?? "")" }
        return URL(string: "\(address)/v1/\(kind)/\(place)?\(pairs.joined(separator: "&"))")
    }

    private struct Outgoing: Encodable {
        let to: String?
        let d: String
    }

    /// A message for the relay to pass on, to one player or to everyone else. `body` is the
    /// message's own JSON, which travels as a string so the relay never has to read it.
    static func frame(body: Data, to player: String? = nil) -> String? {
        guard let text = String(data: body, encoding: .utf8),
              let data = try? JSONEncoder().encode(Outgoing(to: player, d: text)) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

/// A frame from the relay (the protocol is at the top of relay/src/index.js).
struct RelayFrame: Decodable {
    struct Peer: Decodable {
        let id: String
        let name: String
    }

    /// "welcome", "join", "leave", "full", "waiting", "paired", "msg" or "pong".
    let t: String
    /// welcome: the other players in the room.
    var peers: [String]?
    /// join and leave: the player.
    var id: String?
    /// msg, in a party: who sent it.
    var from: String?
    /// msg: the message's own JSON.
    var d: String?
    /// paired: "host" or "guest".
    var side: String?
    /// paired: the opponent.
    var peer: Peer?

    init?(_ text: String) {
        guard let frame = try? JSONDecoder().decode(RelayFrame.self, from: Data(text.utf8)) else { return nil }
        self = frame
    }
}
