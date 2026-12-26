import Foundation

/// A party over the relay (`Relay`): every phone holds one socket to the relay's room for the
/// party's code, and the relay passes on what each sends. The room is there as soon as a phone is
/// in it, so there is nothing to look for: a host is in at once, and a guest sees who else is.
///
/// A socket that drops is opened again by itself, at once and then every few seconds. Until it is
/// back this phone has nobody in reach and `status` is `.searching`, as for a phone cut off from a
/// party over Game Center, so the session says hello afresh. The relay tells the others that this
/// phone left and joined, and each phone sends a player who joins what they may have missed
/// (`PartySession.catchUp`).
final class RelayPartyConnection: PartyConnection {
    private static let pingEvery: TimeInterval = 3
    /// The relay answers every ping, so a socket that has been silent this long is dead.
    private static let silenceLimit: TimeInterval = 9
    /// How long a new socket gets to be let into the room.
    private static let joinLimit: TimeInterval = 10
    /// A guest who has been alone in the room this long is told so.
    private static let aloneAfter: TimeInterval = 5
    static let unreachable = "Can't reach the game server. Check your connection. Still trying."
    static let full = "This party is full."

    let code: String
    let localID: PartyPlayerID
    let localName: String
    private(set) var status = PartyLinkStatus.searching
    private(set) var peers: Set<PartyPlayerID> = []
    private(set) var trouble: String?
    var onMessage: ((PartyMessage, PartyPlayerID) -> Void)?
    var onPeersChanged: (() -> Void)?
    var onStatusChanged: (() -> Void)?

    private let url: URL?
    private var socket: RelaySocket?
    private var isStarted = false
    /// This phone is the host.
    private var isOpen = false
    /// The relay has let the socket into the room.
    private var isJoined = false
    private var isFull = false
    /// Sockets that failed in a row, and when the next one is opened.
    private var failures = 0
    private var retryAt: Date?
    private var openedAt = Date()
    private var joinedAt: Date?
    private var lastHeard = Date()
    private var lastPing = Date()
    /// Watches over the socket, twice a second.
    private var upkeep: Task<Void, Never>?
    /// TEMPORARY, see `PartyConnection.journal`.
    private(set) var journal: [String] = []

    init(code: String, localID: PartyPlayerID = Relay.localID, localName: String = Relay.localName,
         address: String = Relay.address) {
        self.code = code
        self.localID = localID
        self.localName = localName
        url = Relay.url("party", Relay.partyRoom(code), query: [("id", localID), ("b", AppBuild.number)],
                        address: address)
    }

    private var alone: String { "Nobody else is in party \(code) yet. Check the code with the host." }

    func note(_ line: String) {
        journal.append("\(LinkJournal.stamp()) \(line)")
        if journal.count > 40 { journal.removeFirst(journal.count - 40) }
    }

    var standing: String {
        var parts = ["build \(AppBuild.number)", "relay", isOpen ? "host" : "guest"]
        if isJoined {
            parts.append("in the room with \(peers.count) others")
        } else if socket != nil {
            parts.append("connecting")
        } else if let retryAt {
            parts.append("trying again in \(max(0, Int(retryAt.timeIntervalSinceNow.rounded(.up)))) s")
        } else {
            parts.append("not connected")
        }
        return parts.joined(separator: ", ")
    }

    // MARK: The socket

    func start() {
        isStarted = true
        failures = 0
        isFull = false
        note("start as \(isOpen ? "host" : "guest"), room \(Relay.partyRoom(code))")
        open()
        upkeep?.cancel()
        upkeep = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled, let self else { return }
                self.keep()
            }
        }
    }

    private func open() {
        socket?.close()
        socket = nil
        retryAt = nil
        guard let url else {
            note("no address for the relay")
            setTrouble(Self.unreachable)
            return
        }
        let socket = RelaySocket(url: url)
        self.socket = socket
        openedAt = Date()
        lastHeard = openedAt
        lastPing = openedAt
        // An old socket's last words are not this one's.
        socket.onText = { [weak self, weak socket] text in
            guard let self, let socket, self.socket === socket else { return }
            self.heard(text)
        }
        socket.onClose = { [weak self, weak socket] why in
            guard let self, let socket, self.socket === socket else { return }
            self.lost(why)
        }
        socket.open()
    }

    /// Twice a second: opens the next socket when its time has come, gives up on one that has
    /// gone quiet, and pings the relay so that both ends know the line is alive.
    private func keep() {
        guard isStarted else { return }
        let now = Date()
        guard socket != nil else {
            if let retryAt, now >= retryAt { open() }
            return
        }
        guard isJoined else {
            if now.timeIntervalSince(openedAt) > Self.joinLimit { lost("no answer in \(Int(Self.joinLimit)) s") }
            return
        }
        if now.timeIntervalSince(lastHeard) > Self.silenceLimit {
            lost("silent for \(Int(Self.silenceLimit)) s")
            return
        }
        if now.timeIntervalSince(lastPing) >= Self.pingEvery {
            lastPing = now
            socket?.send(Relay.ping)
        }
        // A guest alone in the room has most likely typed the code of another party.
        if !isOpen, peers.isEmpty, trouble == nil, let joinedAt, now.timeIntervalSince(joinedAt) > Self.aloneAfter {
            setTrouble(alone)
        }
    }

    private func heard(_ text: String) {
        lastHeard = Date()
        guard let frame = RelayFrame(text) else {
            note("a frame that could not be read")
            return
        }
        switch frame.t {
        case "welcome":
            let others = Set(frame.peers ?? []).subtracting([localID])
            isJoined = true
            isFull = false
            failures = 0
            joinedAt = Date()
            note("in the room with \(others.count) others")
            setTrouble(nil)
            setStatus(.connected)
            setPeers(others)
        case "join":
            guard let id = frame.id, id != localID else { return }
            note("a player joined, \(peers.union([id]).count) others here")
            if trouble == alone { setTrouble(nil) }
            setPeers(peers.union([id]))
        case "leave":
            guard let id = frame.id else { return }
            note("a player left, \(peers.subtracting([id]).count) others here")
            setPeers(peers.subtracting([id]))
        case "msg":
            guard let sender = frame.from, let body = frame.d,
                  let message = try? JSONDecoder().decode(PartyMessage.self, from: Data(body.utf8)) else {
                note("a message that could not be read")
                return
            }
            onMessage?(message, sender)
        case "full":
            isFull = true
            note("the room is full")
            setTrouble(Self.full)
        default:
            break
        }
    }

    /// The socket has gone, or is given up: nobody is in reach until the next one is in the room.
    private func lost(_ why: String) {
        socket?.close()
        socket = nil
        let wasJoined = isJoined
        isJoined = false
        joinedAt = nil
        note(wasJoined ? "connection lost: \(why)" : "could not connect: \(why)")
        guard isStarted else { return }
        failures += 1
        // Again at once the first time, then a little later each time. A full room is asked less.
        retryAt = Date().addingTimeInterval(isFull ? 5 : min(0.5 * pow(2, Double(failures - 1)), 5))
        if failures >= 2, !isFull { setTrouble(Self.unreachable) }
        setStatus(.searching)
        setPeers([])
    }

    private func setStatus(_ new: PartyLinkStatus) {
        guard new != status else { return }
        status = new
        onStatusChanged?()
    }

    private func setPeers(_ new: Set<PartyPlayerID>) {
        guard new != peers else { return }
        peers = new
        onPeersChanged?()
    }

    private func setTrouble(_ words: String?) {
        guard words != trouble else { return }
        trouble = words
        onStatusChanged?()
    }

    // MARK: PartyConnection

    func send(_ message: PartyMessage, to player: PartyPlayerID?) {
        guard isJoined, let socket, let body = try? JSONEncoder().encode(message),
              let frame = Relay.frame(body: body, to: player) else { return }
        socket.send(frame)
    }

    func setOpen(_ open: Bool) {
        guard open != isOpen else { return }
        isOpen = open
        if open, trouble == alone { setTrouble(nil) }
    }

    func reconnect() {
        close()
        setStatus(.searching)
        setPeers([])
        start()
    }

    func refresh() {
        guard isStarted else { return }
        // The relay drops a phone that stops answering, which a phone in the background does.
        if socket == nil || (isJoined && Date().timeIntervalSince(lastHeard) > Self.silenceLimit) {
            note("app back in front, connecting again")
            if socket != nil { lost("silent while the app was away") }
            open()
        }
    }

    func disconnect() {
        close()
        status = .searching
        peers = []
    }

    private func close() {
        if isStarted { note("closed") }
        isStarted = false
        upkeep?.cancel()
        upkeep = nil
        socket?.close()
        socket = nil
        isJoined = false
        joinedAt = nil
        retryAt = nil
        trouble = nil
    }
}
