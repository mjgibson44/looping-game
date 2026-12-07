import Foundation
import GameKit

/// The state of this phone's line to the party.
enum PartyLinkStatus: Equatable {
    /// Looking for the party (or waiting for anyone else to turn up).
    case searching
    case connected
    /// The line dropped. `reconnect()` looks for the party again.
    case failed
}

/// This phone's line to everyone else in the party. Every phone can reach every other, so a
/// message to "everyone" does not pass through the host.
protocol PartyConnection: AnyObject {
    var localID: PartyPlayerID { get }
    var localName: String { get }
    var status: PartyLinkStatus { get }
    /// The other players connected right now.
    var peers: Set<PartyPlayerID> { get }
    /// A message and who sent it.
    var onMessage: ((PartyMessage, PartyPlayerID) -> Void)? { get set }
    var onPeersChanged: (() -> Void)? { get set }
    var onStatusChanged: (() -> Void)? { get set }
    /// Starts looking for the party. Call once the handlers are set.
    func start()
    /// Sends to one player, or to everyone else when `player` is nil.
    func send(_ message: PartyMessage, to player: PartyPlayerID?)
    /// Host: keep letting players in.
    func setOpen(_ open: Bool)
    /// Drops the line and looks for the party again.
    func reconnect()
    func disconnect()
}

extension PartyConnection {
    func send(_ message: PartyMessage) { send(message, to: nil) }
}

// MARK: - In memory

/// A party in memory: every connection joined to it reaches every other. Tests deliver messages
/// when they choose with `deliver()`; the debug bots deliver as they go.
final class LoopbackPartyHub {
    private(set) var members: [LoopbackPartyConnection] = []
    /// Deliver each message as it is sent (bots), not when `deliver()` is called (tests).
    var deliversAsSent = false
    private var queue: [(from: PartyPlayerID, to: PartyPlayerID?, message: PartyMessage)] = []
    private var isDelivering = false

    func connection(id: PartyPlayerID, name: String) -> LoopbackPartyConnection {
        LoopbackPartyConnection(hub: self, id: id, name: name)
    }

    fileprivate func add(_ member: LoopbackPartyConnection) {
        guard !members.contains(where: { $0 === member }) else { return }
        members.append(member)
        members.forEach { $0.onPeersChanged?() }
    }

    fileprivate func remove(_ member: LoopbackPartyConnection) {
        guard members.contains(where: { $0 === member }) else { return }
        members.removeAll { $0 === member }
        members.forEach { $0.onPeersChanged?() }
    }

    fileprivate func post(_ message: PartyMessage, from: PartyPlayerID, to: PartyPlayerID?) {
        queue.append((from, to, message))
        if deliversAsSent { deliver() }
    }

    /// Delivers everything sent so far, and whatever that makes the players send, until all is quiet.
    func deliver() {
        guard !isDelivering else { return }
        isDelivering = true
        defer { isDelivering = false }
        while !queue.isEmpty {
            let next = queue.removeFirst()
            for member in members where member.localID != next.from && (next.to == nil || next.to == member.localID) {
                member.onMessage?(next.message, next.from)
            }
        }
    }
}

final class LoopbackPartyConnection: PartyConnection {
    let localID: PartyPlayerID
    let localName: String
    private(set) var status = PartyLinkStatus.searching
    var onMessage: ((PartyMessage, PartyPlayerID) -> Void)?
    var onPeersChanged: (() -> Void)?
    var onStatusChanged: (() -> Void)?
    private(set) var isOpen = false
    private unowned let hub: LoopbackPartyHub

    fileprivate init(hub: LoopbackPartyHub, id: PartyPlayerID, name: String) {
        self.hub = hub
        localID = id
        localName = name
    }

    private var isJoined: Bool { hub.members.contains { $0 === self } }

    var peers: Set<PartyPlayerID> {
        isJoined ? Set(hub.members.filter { $0 !== self }.map(\.localID)) : []
    }

    func start() {
        status = .connected
        hub.add(self)
        onStatusChanged?()
    }

    func send(_ message: PartyMessage, to player: PartyPlayerID?) {
        guard isJoined else { return }
        hub.post(message, from: localID, to: player)
    }

    func setOpen(_ open: Bool) { isOpen = open }

    func reconnect() { start() }

    func disconnect() {
        hub.remove(self)
        status = .searching
    }

    /// Tests: the line fails, as it does when Game Center drops a phone.
    func drop() {
        hub.remove(self)
        status = .failed
        onStatusChanged?()
    }
}

// MARK: - Game Center

/// A party over Game Center. The party's code picks a player group (`PartyCode.group`) and Game
/// Center only matches players in the same group, so everyone who types the code lands in one
/// real-time match. The host keeps asking for more players, which is what lets people arrive one at
/// a time and come back after a drop.
final class GameKitPartyConnection: PartyConnection {
    let code: String
    let localID: PartyPlayerID
    let localName: String
    private(set) var status = PartyLinkStatus.searching
    private(set) var peers: Set<PartyPlayerID> = []
    var onMessage: ((PartyMessage, PartyPlayerID) -> Void)?
    var onPeersChanged: (() -> Void)?
    var onStatusChanged: (() -> Void)?

    private var match: GKMatch?
    private var players: [PartyPlayerID: GKPlayer] = [:]
    private var search: Task<Void, Never>?
    private var isOpen = false
    /// Goes up with every new search, so an old search's result is thrown away.
    private var generation = 0
    private let delegateProxy = Proxy()

    init(code: String) {
        self.code = code
        localID = GKLocalPlayer.local.gamePlayerID
        localName = GKLocalPlayer.local.displayName
        delegateProxy.owner = self
    }

    private static func request(code: String) -> GKMatchRequest {
        let request = GKMatchRequest()
        request.minPlayers = 2
        request.maxPlayers = PartyRules.maxPlayers
        request.playerGroup = PartyCode.group(for: code)
        return request
    }

    func start() {
        generation += 1
        let generation = generation
        let code = code
        status = .searching
        onStatusChanged?()
        search = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    let match = try await GKMatchmaker.shared().findMatch(for: Self.request(code: code))
                    guard let self, generation == self.generation, !Task.isCancelled else {
                        match.disconnect()
                        return
                    }
                    self.adopt(match)
                    await self.keepOpen(match, generation: generation)
                    return
                } catch {
                    // Nobody else yet, or the search timed out: look again.
                    if Task.isCancelled { return }
                    try? await Task.sleep(for: .seconds(2))
                }
            }
        }
    }

    private func adopt(_ match: GKMatch) {
        self.match = match
        match.delegate = delegateProxy
        status = .connected
        refreshPeers()
        onStatusChanged?()
    }

    /// While the party is open and has room, keeps asking Game Center for more players.
    private func keepOpen(_ match: GKMatch, generation: Int) async {
        let code = code
        while !Task.isCancelled, generation == self.generation {
            if isOpen, match.players.count + 1 < PartyRules.maxPlayers {
                try? await GKMatchmaker.shared().addPlayers(to: match, matchRequest: Self.request(code: code))
            }
            try? await Task.sleep(for: .seconds(1))
        }
    }

    fileprivate func refreshPeers() {
        guard let match else { return }
        players = Dictionary(match.players.map { ($0.gamePlayerID, $0) }, uniquingKeysWith: { first, _ in first })
        let now = Set(players.keys)
        guard now != peers else { return }
        peers = now
        onPeersChanged?()
    }

    fileprivate func receive(_ message: PartyMessage, from player: PartyPlayerID) {
        onMessage?(message, player)
    }

    fileprivate func failed() {
        guard status != .failed else { return }
        status = .failed
        onStatusChanged?()
    }

    func send(_ message: PartyMessage, to player: PartyPlayerID?) {
        guard let match, let data = try? JSONEncoder().encode(message) else { return }
        if let player {
            guard let recipient = players[player] else { return }
            try? match.send(data, to: [recipient], dataMode: .reliable)
        } else {
            try? match.sendData(toAllPlayers: data, with: .reliable)
        }
    }

    func setOpen(_ open: Bool) { isOpen = open }

    func reconnect() {
        close()
        start()
    }

    func disconnect() {
        close()
        status = .searching
    }

    private func close() {
        generation += 1
        search?.cancel()
        search = nil
        GKMatchmaker.shared().cancel()
        match?.delegate = nil
        match?.disconnect()
        match = nil
        players = [:]
        peers = []
    }

    /// GameKit calls the delegate off the main actor; this hops back with only Sendable values.
    private final class Proxy: NSObject, GKMatchDelegate, @unchecked Sendable {
        weak var owner: GameKitPartyConnection?

        nonisolated func match(_ match: GKMatch, didReceive data: Data, fromRemotePlayer player: GKPlayer) {
            let sender = player.gamePlayerID
            Task { @MainActor in
                guard let message = try? JSONDecoder().decode(PartyMessage.self, from: data) else { return }
                self.owner?.receive(message, from: sender)
            }
        }

        nonisolated func match(_ match: GKMatch, player: GKPlayer, didChange state: GKPlayerConnectionState) {
            Task { @MainActor in self.owner?.refreshPeers() }
        }

        nonisolated func match(_ match: GKMatch, didFailWithError error: (any Error)?) {
            Task { @MainActor in self.owner?.failed() }
        }
    }
}
