import Foundation
import GameKit
import os

/// The state of this phone's line to the party.
enum PartyLinkStatus: Equatable {
    /// Looking for the party: at first, or again after every line to it went. A session that was
    /// in the party says hello afresh once it is `connected` again.
    case searching
    case connected
    /// The line dropped. `reconnect()` looks for the party again.
    case failed
}

/// This phone's line to everyone else in the party. Every phone can reach every other. (Over Game
/// Center that is by passing messages along, see `PartyRouter`, which the session need not know.)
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
    /// While this phone is cut off from the party: the player its last line went to.
    var lastLink: PartyPlayerID? { get }
    /// TEMPORARY (builds 137 on, until party joining is proven on phones): what the connection
    /// has done lately, a line each with the time of day, and how it stands right now. Shown on
    /// the waiting screen and in the lobby so a screenshot says where joining stops.
    var journal: [String] { get }
    var standing: String { get }
    /// Adds a line to the journal.
    func note(_ line: String)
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
    var lastLink: PartyPlayerID? { nil }
    var journal: [String] { [] }
    var standing: String { "" }
    func note(_ line: String) {}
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

    private(set) var lastLink: PartyPlayerID?

    /// Tests: this phone is cut off from the party and looks for it again by itself, as a party
    /// over Game Center does when its line to the host's phone goes. `relink()` finds the party.
    func unlink(lost: PartyPlayerID?) {
        hub.remove(self)
        lastLink = lost
        status = .searching
        onStatusChanged?()
    }

    func relink() {
        lastLink = nil
        start()
    }

    /// Tests: this phone's line to the relay drops, as `RelayPartyConnection` reports it: it looks
    /// for the party again by itself and has nobody in reach until `relink()`.
    func cut() {
        hub.remove(self)
        status = .searching
        onStatusChanged?()
        onPeersChanged?()
    }
}

// MARK: - Game Center

private let partyLog = Logger(subsystem: "com.mgibson.loopinggame", category: "party")

/// A party over Game Center, as a tree of two-player matches (see `PartyRouter`).
///
/// Game Center pairs two phones that ask for a match of exactly two in about 6 seconds, but takes
/// about 40 over a match with room for sixteen (measured between two phones with build 132), so a
/// party is never one big match. The party's code picks a player group (`PartyCode.group`), and in
/// it the phone taking players in (the host) asks in one role and a phone looking for the party in
/// the other; Game Center only pairs a host with a guest. Each pairing is one link. The host asks
/// again after every pairing, so players arrive one at a time and can come back after a drop.
///
/// A phone with no links that is not taking players in looks for the party, however it came to be
/// alone: `status` goes back to `.searching` and the session says hello afresh once a link is up.
///
/// Nothing here waits on Game Center for ever. A request that has found nobody is made again every
/// `searchRefresh` (and when the app comes back to the front), because Game Center can let go of a
/// request without saying so. A link that has been silent for `linkTimeout` is taken for dead:
/// every link carries a line a second. And what Game Center refuses is kept in `trouble` for the
/// waiting screens, not swallowed.
///
/// Game Center takes one request at a time from a phone, and a request made while it still counts
/// an earlier one as out comes back "the match request is invalid" (error 13, seen on a player's
/// phone on 2026-12-14). So no request follows a cancel by less than `cancelGap`, whichever
/// connection cancelled, and a refused request is taken back before the next is made.
final class GameKitPartyConnection: PartyConnection {
    /// How long a request that has found nobody stands before it is made again.
    private static let searchRefresh: Duration = .seconds(45)
    /// How long Game Center gets to take a request back before the next is made.
    private static let cancelGap: TimeInterval = 1.5
    /// A refusal Game Center gets over by itself is not shown before this many in a row.
    private static let quietFailures = 2
    /// When the last request was taken back, by any connection: the matchmaker is one for the app.
    private static var quietUntil = Date.distantPast
    /// How long the player Game Center matched gets to connect before the match is given up.
    private static let connectLimit: TimeInterval = 15
    /// A link that has carried nothing for this long is dead. Shorter than the session's wait for
    /// a silent host (`PartyConfig.overGameCenter`), so a phone cut off from the host looks for
    /// the party again before it thinks of taking the party over.
    private static let linkTimeout: TimeInterval = 4
    /// How long the host leaves a new link alone before it asks Game Center for the next player.
    /// The two-phone test of build 132 asked for a second match 6 seconds after the first had
    /// connected, and the first held; a second request the moment the first match connects is
    /// not proven to leave it standing.
    private static let nextPlayerGap: TimeInterval = 6
    /// Links that failed while they were being set up, in a row. On current iOS Game Center's
    /// own connection often fails 2 or 3 seconds after a match is made when a phone is on Wi-Fi
    /// ("group session invalidated, connectionError"), and works on mobile data; the app cannot
    /// choose another connection, so after two in a row it says what has helped.
    private var linkTroubles = 0
    private static let troubleLimit = 2
    /// A link that has lived this long is past the point where they fail.
    private static let provenAfter: TimeInterval = 5
    static let wifiHint = "Game Center keeps dropping the connection. If you're on Wi-Fi, try turning Wi-Fi off and using mobile data."
    private static let hostRole: UInt32 = 0xFFFF_0000
    private static let guestRole: UInt32 = 0x0000_FFFF

    private enum Role {
        case host, guest
    }

    let code: String
    let localID: PartyPlayerID
    let localName: String
    private(set) var status = PartyLinkStatus.searching
    private(set) var trouble: String?
    private(set) var isConnecting = false
    private(set) var lastLink: PartyPlayerID?
    var onMessage: ((PartyMessage, PartyPlayerID) -> Void)?
    var onPeersChanged: (() -> Void)?
    var onStatusChanged: (() -> Void)?

    private var router: PartyRouter
    /// The match of two behind each link, by the player at its other end.
    private var links: [PartyPlayerID: GKMatch] = [:]
    private var linkIDs: [ObjectIdentifier: PartyPlayerID] = [:]
    /// When each link last carried anything.
    private var lastHeard: [PartyPlayerID: Date] = [:]
    /// A match Game Center has made whose other player has not connected yet.
    private var pending: GKMatch?
    private var isOpen = false
    private var isStarted = false
    /// The role of the request that is out, if one is.
    private var asking: Role?
    private var search: Task<Void, Never>?
    /// Makes the request again after `searchRefresh`.
    private var timer: Task<Void, Never>?
    /// Watches over the links, twice a second.
    private var upkeep: Task<Void, Never>?
    /// Goes up with every request and every cancel, so an old request's answer is thrown away.
    private var attempt = 0
    /// Requests that failed in a row, and when the next may go out.
    private var failures = 0
    private var holdUntil = Date.distantPast
    private let delegateProxy = Proxy()
    /// TEMPORARY, see `PartyConnection.journal`.
    private(set) var journal: [String] = []
    private var lastNote = ""
    private var lastNoteCount = 0
    private var asks = 0
    private var askedAt: Date?
    private var heardFrom: Set<PartyPlayerID> = []
    private var sendTrouble = ""
    private var linkedAt: [PartyPlayerID: Date] = [:]

    init(code: String) {
        self.code = code
        localID = GKLocalPlayer.local.gamePlayerID
        localName = GKLocalPlayer.local.displayName
        router = PartyRouter(me: localID)
        delegateProxy.owner = self
    }

    private static let clock: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    func note(_ line: String) {
        partyLog.info("party \(self.code, privacy: .public): \(line, privacy: .public)")
        let stamp = Self.clock.string(from: Date())
        if line == lastNote, !journal.isEmpty {
            lastNoteCount += 1
            journal[journal.count - 1] = "\(stamp) \(line) x\(lastNoteCount)"
        } else {
            lastNote = line
            lastNoteCount = 1
            journal.append("\(stamp) \(line)")
            if journal.count > 40 { journal.removeFirst(journal.count - 40) }
        }
    }

    var standing: String {
        var parts = ["build \(AppBuild.number)", isOpen ? "host" : "guest", "\(links.count) links"]
        if pending != nil {
            parts.append("connecting")
        } else if let asking, let askedAt {
            parts.append("asking as \(asking == .host ? "host" : "guest") \(Int(Date().timeIntervalSince(askedAt))) s")
        } else if wanted != nil {
            parts.append("about to ask")
        } else {
            parts.append("not asking")
        }
        return parts.joined(separator: ", ")
    }

    var peers: Set<PartyPlayerID> { router.peers }

    // MARK: Asking Game Center

    func start() {
        isStarted = true
        failures = 0
        linkTroubles = 0
        holdUntil = .distantPast
        // A request left out by an earlier search (a Duel given up, a party just left) would make
        // Game Center refuse this one.
        Self.takeBack()
        note("start as \(isOpen ? "host" : "guest"), group \(PartyCode.group(for: code))")
        settle()
        upkeep?.cancel()
        upkeep = Task { [weak self] in
            var ticks = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled, let self else { return }
                ticks += 1
                self.keep(everySecond: ticks.isMultiple(of: 2))
            }
        }
    }

    /// The request this phone should have out: for a guest while it takes players in and has room,
    /// for a host while it has no link to the party.
    private var wanted: Role? {
        guard isStarted else { return nil }
        if isOpen { return router.peers.count + 1 < PartyRules.maxPlayers ? .host : nil }
        return links.isEmpty ? .guest : nil
    }

    /// Brings the status and the request that is out into line with how things stand now.
    private func settle() {
        let now: PartyLinkStatus = isStarted && (isOpen || !links.isEmpty) ? .connected : .searching
        if now != status {
            status = now
            onStatusChanged?()
        }
        // A matched player is connecting: what to ask next is decided once that is settled.
        guard pending == nil else { return }
        let wanted = wanted
        guard asking != wanted else { return }
        if asking != nil {
            // A request nobody needs any more is left alone: whoever it finds is still in the
            // party. One in the wrong role is taken back.
            guard wanted != nil else { return }
            note("role changed, request taken back")
            cancelSearch()
        }
        if let wanted, Date() >= max(holdUntil, Self.quietUntil) { ask(wanted) }
    }

    private func ask(_ role: Role) {
        attempt += 1
        let attempt = attempt
        let code = code
        asking = role
        asks += 1
        askedAt = Date()
        note("ask as \(role == .host ? "host" : "guest") #\(asks)")
        let request = GKMatchRequest()
        request.minPlayers = 2
        request.maxPlayers = 2
        request.playerGroup = PartyCode.group(for: code)
        request.playerAttributes = role == .host ? Self.hostRole : Self.guestRole
        partyLog.info("party \(code, privacy: .public): asking as \(role == .host ? "host" : "guest", privacy: .public) (request \(attempt))")
        search?.cancel()
        timer?.cancel()
        search = Task { [weak self] in
            do {
                let match = try await GKMatchmaker.shared().findMatch(for: request)
                guard let self, attempt == self.attempt else {
                    self?.note("a match came for a request taken back, dropped")
                    match.disconnect()
                    return
                }
                await self.connect(match)
            } catch {
                guard let self else { return }
                guard attempt == self.attempt else {
                    self.note("old request ended: \(Self.short(error))")
                    return
                }
                self.searchFailed(error)
            }
        }
        timer = Task { [weak self] in
            try? await Task.sleep(for: Self.searchRefresh)
            guard !Task.isCancelled, let self, attempt == self.attempt, self.pending == nil else { return }
            self.note("nobody in 45 s, request taken back")
            self.cancelSearch()
            self.settle()
        }
    }

    /// Takes back the request that is out. Matches already made are not touched.
    private func cancelSearch() {
        attempt += 1
        search?.cancel()
        search = nil
        timer?.cancel()
        timer = nil
        if asking != nil { Self.takeBack() }
        asking = nil
    }

    /// Takes back whatever request Game Center has from this phone, and keeps the next one off
    /// until it has had time to.
    private static func takeBack() {
        GKMatchmaker.shared().cancel()
        quietUntil = Date().addingTimeInterval(cancelGap)
    }

    /// Game Center made a match: waits for the other player to connect, then it is a link.
    private func connect(_ match: GKMatch) async {
        timer?.cancel()
        timer = nil
        pending = match
        match.delegate = delegateProxy
        failures = 0
        if linkTroubles < Self.troubleLimit { trouble = nil }
        isConnecting = true
        onStatusChanged?()
        note("matched, \(match.players.count) connected, \(match.expectedPlayerCount) expected")
        var waited = 0.0
        while pending === match, match.players.isEmpty, waited < Self.connectLimit {
            try? await Task.sleep(for: .milliseconds(200))
            waited += 0.2
        }
        // Linked already (its first message came), or the line was closed.
        guard pending === match else { return }
        if match.players.isEmpty {
            giveUp(match, why: "matched player never connected in 15 s")
        } else {
            adopt(match)
        }
    }

    /// The pending match came to nothing: it is closed and the next request goes out.
    private func giveUp(_ match: GKMatch, why: String) {
        note(why)
        pending = nil
        asking = nil
        isConnecting = false
        match.delegate = nil
        match.disconnect()
        linkTroubled()
        onStatusChanged?()
        settle()
    }

    private func linkTroubled() {
        linkTroubles += 1
        if linkTroubles >= Self.troubleLimit { setTrouble(Self.wifiHint) }
    }

    /// The pending match's player is connected: it is a link now.
    private func adopt(_ match: GKMatch) {
        guard let player = match.players.first else { return }
        let id = player.gamePlayerID
        pending = nil
        asking = nil
        isConnecting = false
        if let old = links[id], old !== match {
            // The same player again: their old line is dead.
            linkIDs[ObjectIdentifier(old)] = nil
            old.delegate = nil
            old.disconnect()
        }
        links[id] = match
        linkIDs[ObjectIdentifier(match)] = id
        lastHeard[id] = Date()
        lastLink = nil
        linkedAt[id] = Date()
        note("linked to \(player.displayName), \(links.count) links")
        // The host leaves the new link alone for a moment before it asks for the next player.
        if isOpen { holdUntil = max(holdUntil, Date().addingTimeInterval(Self.nextPlayerGap)) }
        route { $0.linkUp(id) }
        onStatusChanged?()
        settle()
    }

    private func drop(_ id: PartyPlayerID, why: String) {
        guard let match = links.removeValue(forKey: id) else { return }
        let lived = linkedAt[id].map { Int(Date().timeIntervalSince($0)) } ?? 0
        linkedAt[id] = nil
        note("link gone (\(why)) after \(lived) s, \(links.count) left")
        if Double(lived) < Self.provenAfter { linkTroubled() }
        heardFrom.remove(id)
        linkIDs[ObjectIdentifier(match)] = nil
        lastHeard[id] = nil
        match.delegate = nil
        match.disconnect()
        if links.isEmpty { lastLink = id }
        route { $0.linkDown(id) }
        settle()
    }

    /// Game Center turned the request down, or gave up on it: says why and asks again after a pause.
    private func searchFailed(_ error: any Error) {
        let cancelled = (error as? GKError)?.code == .cancelled
        note("request failed: \(Self.short(error))")
        asking = nil
        search = nil
        timer?.cancel()
        timer = nil
        if !cancelled {
            failures += 1
            // Game Center may still count a request as out, which is what "invalid" has meant:
            // taken back, so the next one starts clean.
            Self.takeBack()
            let passes = (error as? GKError)?.code == .matchRequestInvalid
            if !passes || failures > Self.quietFailures { setTrouble(Self.words(for: error)) }
        }
        // `keep` asks again once the pause is over.
        holdUntil = Date().addingTimeInterval(cancelled ? 1 : Double(min(2 * failures, 10)))
    }

    /// An error in a few words for the journal.
    private static func short(_ error: any Error) -> String {
        let error = error as NSError
        return "\(error.domain.replacingOccurrences(of: "ErrorDomain", with: "")) \(error.code) \(error.localizedDescription.prefix(60))"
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
        case .matchRequestInvalid:
            return "Game Center keeps turning the search down. Still trying. (Game Center error 13, build \(AppBuild.number))"
        default:
            return "\(error.localizedDescription) (Game Center error \(error.code.rawValue), build \(AppBuild.number))"
        }
    }

    private func setTrouble(_ words: String?) {
        guard words != trouble else { return }
        trouble = words
        onStatusChanged?()
    }

    // MARK: Links

    /// Twice a second: drops the links that have died, and makes sure the right request is out.
    /// Once a second: a line down every link, so the other end knows this one is alive.
    private func keep(everySecond: Bool) {
        let now = Date()
        for (id, match) in links {
            if match.players.isEmpty {
                drop(id, why: "disconnected")
            } else if let heard = lastHeard[id], now.timeIntervalSince(heard) > Self.linkTimeout {
                drop(id, why: "silent")
            }
        }
        if everySecond { route { $0.repeatReach() } }
        settle()
    }

    /// Runs a change to the routing: sends what it says to send, and hands over what is for this phone.
    private func route(_ change: (inout PartyRouter) -> [PartyRouter.Output]) {
        let before = router.peers
        let outputs = change(&router)
        for case .send(let wire, let neighbour) in outputs {
            guard let match = links[neighbour], let data = try? JSONEncoder().encode(wire) else { continue }
            do {
                try match.sendData(toAllPlayers: data, with: .reliable)
            } catch {
                let words = "send failed: \(Self.short(error))"
                if words != sendTrouble {
                    sendTrouble = words
                    note(words)
                }
            }
        }
        if router.peers != before {
            note("\(router.peers.count) others in reach")
            onPeersChanged?()
        }
        for case .deliver(let message, let sender) in outputs {
            onMessage?(message, sender)
        }
    }

    fileprivate func received(_ data: Data, over key: ObjectIdentifier) {
        if let pending, ObjectIdentifier(pending) == key, !pending.players.isEmpty { adopt(pending) }
        guard let id = linkIDs[key] else {
            note("data on a match that is not a link")
            return
        }
        lastHeard[id] = Date()
        if heardFrom.insert(id).inserted { note("first data over the link") }
        if linkTroubles > 0, let since = linkedAt[id], Date().timeIntervalSince(since) >= Self.provenAfter {
            linkTroubles = 0
            if trouble == Self.wifiHint { setTrouble(nil) }
        }
        guard let wire = try? JSONDecoder().decode(PartyWire.self, from: data) else {
            note("data that could not be read")
            return
        }
        route { $0.receive(wire, from: id) }
    }

    /// A player of the match connected or disconnected, or the match failed.
    fileprivate func changed(_ key: ObjectIdentifier, what: String) {
        note(what)
        if let pending, ObjectIdentifier(pending) == key {
            if !pending.players.isEmpty {
                adopt(pending)
            } else if what.hasPrefix("match failed") {
                // No use waiting out the 15 seconds for a match that has said it failed.
                giveUp(pending, why: "the match failed before the player connected, asking again")
            }
        } else if let id = linkIDs[key], links[id]?.players.isEmpty == true {
            drop(id, why: "disconnected")
        }
    }

    func send(_ message: PartyMessage, to player: PartyPlayerID?) {
        route { $0.send(message, to: player) }
    }

    func setOpen(_ open: Bool) {
        guard open != isOpen else { return }
        isOpen = open
        if isStarted { note(open ? "now taking players in" : "no longer taking players in") }
        settle()
    }

    func reconnect() {
        close()
        start()
    }

    func refresh() {
        guard isStarted else { return }
        // Time in the background outlasts links and requests alike.
        keep(everySecond: false)
        if asking != nil, pending == nil {
            note("app back in front, request taken back")
            cancelSearch()
            settle()
        }
    }

    func disconnect() {
        close()
        status = .searching
    }

    private func close() {
        if isStarted { note("closed") }
        isStarted = false
        heardFrom = []
        cancelSearch()
        upkeep?.cancel()
        upkeep = nil
        if let pending {
            pending.delegate = nil
            pending.disconnect()
        }
        pending = nil
        for match in links.values {
            match.delegate = nil
            match.disconnect()
        }
        links = [:]
        linkIDs = [:]
        lastHeard = [:]
        lastLink = nil
        router = PartyRouter(me: localID)
        isConnecting = false
        trouble = nil
    }

    /// GameKit calls the delegate off the main actor; this hops back with only Sendable values.
    private final class Proxy: NSObject, GKMatchDelegate, @unchecked Sendable {
        weak var owner: GameKitPartyConnection?

        nonisolated func match(_ match: GKMatch, didReceive data: Data, fromRemotePlayer player: GKPlayer) {
            let key = ObjectIdentifier(match)
            Task { @MainActor in self.owner?.received(data, over: key) }
        }

        nonisolated func match(_ match: GKMatch, player: GKPlayer, didChange state: GKPlayerConnectionState) {
            let key = ObjectIdentifier(match)
            let what = state == .connected ? "player connected" : state == .disconnected ? "player disconnected" : "player state unknown"
            Task { @MainActor in self.owner?.changed(key, what: what) }
        }

        nonisolated func match(_ match: GKMatch, didFailWithError error: (any Error)?) {
            let key = ObjectIdentifier(match)
            let what = "match failed: " + (error.map {
                let error = $0 as NSError
                return "\(error.domain.replacingOccurrences(of: "ErrorDomain", with: "")) \(error.code) \(error.localizedDescription.prefix(50))"
            } ?? "no error given")
            let full = error.map(LinkJournal.full) ?? []
            Task { @MainActor in
                LinkJournal.keep(full)
                self.owner?.changed(key, what: what)
            }
        }
    }
}
