import Foundation
import GameKit
import os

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
    /// What is in the way of finding the party, in words for the player, or nil when nothing is.
    /// The search carries on regardless. A change is reported through `onStatusChanged`.
    var trouble: String? { get }
    /// The party has been found and this phone is still connecting to the players in it.
    var isConnecting: Bool { get }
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
    /// The app is back in front: makes sure a search that was under way is still live.
    func refresh()
    func disconnect()
}

extension PartyConnection {
    func send(_ message: PartyMessage) { send(message, to: nil) }
    var trouble: String? { nil }
    var isConnecting: Bool { false }
    func refresh() {}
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

private let partyLog = Logger(subsystem: "com.mgibson.loopinggame", category: "party")

/// A party over Game Center. The party's code picks a player group (`PartyCode.group`) and Game
/// Center only matches players in the same group, so everyone who types the code lands in one
/// real-time match. The host keeps asking for more players, which is what lets people arrive one at
/// a time and come back after a drop.
///
/// Nothing here waits on Game Center for ever. A request that has found nobody is made again every
/// `searchRefresh` (and when the app comes back to the front), because Game Center can let go of a
/// request without saying so. A match whose players never connect, or that everyone has left, is
/// given up for a fresh search. And what Game Center refuses is kept in `trouble` for the waiting
/// screens, not swallowed.
final class GameKitPartyConnection: PartyConnection {
    /// How long a request that has found nobody stands before it is made again.
    private static let searchRefresh: Duration = .seconds(45)
    /// How long the players Game Center matched get to connect before the match is given up.
    private static let connectLimit = 20
    /// How long a host's match can stand with everyone gone before it is given up.
    private static let emptyLimit = 6

    let code: String
    let localID: PartyPlayerID
    let localName: String
    private(set) var status = PartyLinkStatus.searching
    private(set) var peers: Set<PartyPlayerID> = []
    private(set) var trouble: String?
    private(set) var isConnecting = false
    var onMessage: ((PartyMessage, PartyPlayerID) -> Void)?
    var onPeersChanged: (() -> Void)?
    var onStatusChanged: (() -> Void)?

    private var match: GKMatch?
    private var players: [PartyPlayerID: GKPlayer] = [:]
    /// The request to Game Center that is out.
    private var search: Task<Void, Never>?
    /// Makes the request again: after `searchRefresh`, or after a pause when it failed.
    private var timer: Task<Void, Never>?
    /// Watches over the match that was found.
    private var upkeep: Task<Void, Never>?
    /// The host's standing request for more players.
    private var adding: Task<Void, Never>?
    private var isOpen = false
    /// Goes up with every `start` and `close`, so whatever belongs to an old line is thrown away.
    private var generation = 0
    /// Goes up with every request, so an old request's answer is thrown away.
    private var attempt = 0
    /// Requests that failed in a row.
    private var failures = 0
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
        // Never more than this device's Game Center allows, or it refuses the whole request.
        request.maxPlayers = max(2, min(PartyRules.maxPlayers, GKMatchRequest.maxPlayersAllowedForMatch(of: .peerToPeer)))
        request.playerGroup = PartyCode.group(for: code)
        return request
    }

    func start() {
        generation += 1
        failures = 0
        status = .searching
        isConnecting = false
        onStatusChanged?()
        ask()
    }

    /// Asks Game Center for the party. A request that is still out is dropped for this one.
    private func ask() {
        attempt += 1
        let attempt = attempt
        let code = code
        search?.cancel()
        timer?.cancel()
        partyLog.info("party \(code, privacy: .public): asking Game Center (request \(attempt))")
        search = Task { [weak self] in
            do {
                let match = try await GKMatchmaker.shared().findMatch(for: Self.request(code: code))
                guard let self, attempt == self.attempt, !Task.isCancelled else {
                    match.disconnect()
                    return
                }
                self.adopt(match)
            } catch {
                guard let self, attempt == self.attempt, !Task.isCancelled else { return }
                self.searchFailed(error)
            }
        }
        timer = Task { [weak self] in
            try? await Task.sleep(for: Self.searchRefresh)
            guard !Task.isCancelled, let self, attempt == self.attempt, self.match == nil else { return }
            partyLog.info("party \(code, privacy: .public): nobody yet, asking again")
            GKMatchmaker.shared().cancel()
            self.ask()
        }
    }

    /// Game Center turned the request down, or gave up on it: says why and asks again after a pause.
    private func searchFailed(_ error: any Error) {
        let cancelled = (error as? GKError)?.code == .cancelled
        partyLog.error("party \(self.code, privacy: .public): request failed: \(String(describing: error), privacy: .public)")
        if !cancelled {
            failures += 1
            setTrouble(Self.words(for: error))
        }
        let attempt = attempt
        let pause = cancelled ? 1 : min(2 * failures, 10)
        timer?.cancel()
        timer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(pause))
            guard !Task.isCancelled, let self, attempt == self.attempt, self.match == nil,
                  self.status == .searching else { return }
            self.ask()
        }
    }

    /// Game Center's error in words for the player.
    private static func words(for error: any Error) -> String {
        guard let error = error as? GKError else { return error.localizedDescription }
        switch error.code {
        case .notAuthenticated:
            return "Sign in to Game Center to play a party."
        case .parentalControlsBlocked:
            return "Multiplayer is switched off for this Game Center account."
        case .gameUnrecognized:
            return "Game Center doesn't know this version of the app."
        case .communicationsFailure:
            return "Can't reach Game Center. Check the connection."
        default:
            return "\(error.localizedDescription) (Game Center error \(error.code.rawValue))"
        }
    }

    private func setTrouble(_ words: String?) {
        guard words != trouble else { return }
        trouble = words
        onStatusChanged?()
    }

    private func adopt(_ match: GKMatch) {
        timer?.cancel()
        timer = nil
        search = nil
        self.match = match
        match.delegate = delegateProxy
        failures = 0
        trouble = nil
        status = .connected
        isConnecting = match.players.isEmpty
        partyLog.info("party \(self.code, privacy: .public): matched, \(match.players.count) connected, \(match.expectedPlayerCount) expected")
        refreshPeers()
        onStatusChanged?()
        let generation = generation
        upkeep?.cancel()
        upkeep = Task { [weak self] in await self?.keep(match, generation: generation) }
    }

    /// Watches over the match once a second: who is in it, whether it is worth keeping, and, for a
    /// host with room, the request for more players.
    private func keep(_ match: GKMatch, generation: Int) async {
        var everJoined = !match.players.isEmpty
        var emptySeconds = 0
        while !Task.isCancelled, generation == self.generation, self.match === match, status == .connected {
            refreshPeers()
            if match.players.isEmpty {
                emptySeconds += 1
                // Players who never connect are no party. Nor, for a host, is a match everyone has
                // left: nobody new can find it. A guest left alone waits to be made the host.
                if everJoined ? (isOpen && emptySeconds >= Self.emptyLimit) : emptySeconds >= Self.connectLimit {
                    partyLog.info("party \(self.code, privacy: .public): match is empty, searching again")
                    searchAgain()
                    return
                }
            } else {
                everJoined = true
                emptySeconds = 0
            }
            if isOpen, match.players.count + 1 < PartyRules.maxPlayers { invite(to: match) }
            try? await Task.sleep(for: .seconds(1))
        }
    }

    /// Host: asks Game Center for more players for the match, one request at a time.
    private func invite(to match: GKMatch) {
        guard adding == nil else { return }
        let code = code
        adding = Task { [weak self] in
            do {
                try await GKMatchmaker.shared().addPlayers(to: match, matchRequest: Self.request(code: code))
                try? await Task.sleep(for: .seconds(1))
            } catch {
                // Refused, or nobody new: ask again after a pause, not in a tight loop.
                try? await Task.sleep(for: .seconds(5))
            }
            if let self, self.match === match { self.adding = nil }
        }
    }

    /// Gives up the match and looks for the party afresh.
    private func searchAgain() {
        let hadPeers = !peers.isEmpty
        dropMatch()
        status = .searching
        isConnecting = false
        if hadPeers { onPeersChanged?() }
        onStatusChanged?()
        ask()
    }

    fileprivate func refreshPeers() {
        guard let match else { return }
        players = Dictionary(match.players.map { ($0.gamePlayerID, $0) }, uniquingKeysWith: { first, _ in first })
        let now = Set(players.keys)
        if isConnecting, !now.isEmpty {
            isConnecting = false
            onStatusChanged?()
        }
        guard now != peers else { return }
        peers = now
        partyLog.info("party \(self.code, privacy: .public): \(now.count) connected")
        onPeersChanged?()
    }

    fileprivate func receive(_ message: PartyMessage, from player: PartyPlayerID) {
        onMessage?(message, player)
    }

    fileprivate func failed() {
        guard status != .failed else { return }
        partyLog.error("party \(self.code, privacy: .public): the match failed")
        status = .failed
        isConnecting = false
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

    func refresh() {
        guard status != .failed else { return }
        if match == nil {
            // The request may not have outlived the time in the background: make it again.
            GKMatchmaker.shared().cancel()
            ask()
        } else {
            refreshPeers()
        }
    }

    func disconnect() {
        close()
        status = .searching
    }

    private func close() {
        generation += 1
        attempt += 1
        search?.cancel()
        search = nil
        timer?.cancel()
        timer = nil
        GKMatchmaker.shared().cancel()
        dropMatch()
        isConnecting = false
        trouble = nil
    }

    private func dropMatch() {
        upkeep?.cancel()
        upkeep = nil
        adding?.cancel()
        adding = nil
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
