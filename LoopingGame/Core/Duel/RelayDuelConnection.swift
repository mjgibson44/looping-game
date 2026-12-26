import Foundation

/// A duel over the relay (`Relay`): the socket that asked for an opponent carries the duel once
/// the relay has paired it. If either phone's socket goes, the relay tells the other and the duel
/// is over, as it is when a Game Center match drops.
final class RelayDuelConnection: BufferedDuelConnection {
    fileprivate static let pingEvery: TimeInterval = 3
    /// The relay answers every ping, so a socket that has been silent this long is dead.
    fileprivate static let silenceLimit: TimeInterval = 9

    private let socket: RelaySocket
    private var isOver = false
    private var lastHeard = Date()
    private var upkeep: Task<Void, Never>?
    private let pairedAt = Date()

    /// `socket` has just been paired (see `RelayDuelMatchmaker`).
    fileprivate init(socket: RelaySocket, opponentName: String, side: DuelSide) {
        self.socket = socket
        super.init(opponentName: opponentName, localSide: side)
        socket.onText = { [weak self] text in self?.heard(text) }
        socket.onClose = { [weak self] why in self?.ended("connection lost: \(why)") }
        upkeep = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(RelayDuelConnection.pingEvery))
                guard !Task.isCancelled, let self else { return }
                self.keep()
            }
        }
    }

    override func send(_ message: DuelMessage) {
        guard !isOver, let body = try? JSONEncoder().encode(message), let frame = Relay.frame(body: body) else { return }
        socket.send(frame)
    }

    override func disconnect() {
        guard !isOver else { return }
        isOver = true
        // TEMPORARY, like every `LinkJournal` line in this file: see LinkCheck.swift.
        LinkJournal.duel.note("closed by this phone after \(lived) s")
        upkeep?.cancel()
        socket.close()
    }

    private var lived: Int { Int(Date().timeIntervalSince(pairedAt)) }

    private func keep() {
        guard !isOver else { return }
        if Date().timeIntervalSince(lastHeard) > RelayDuelConnection.silenceLimit {
            ended("the relay went silent")
        } else {
            socket.send(Relay.ping)
        }
    }

    private func heard(_ text: String) {
        lastHeard = Date()
        guard let frame = RelayFrame(text) else { return }
        switch frame.t {
        case "msg":
            guard let body = frame.d,
                  let message = try? JSONDecoder().decode(DuelMessage.self, from: Data(body.utf8)) else {
                LinkJournal.duel.note("a message that could not be read")
                return
            }
            receive(message)
        case "leave":
            ended("the other player's connection went")
        default:
            break
        }
    }

    private func ended(_ why: String) {
        guard !isOver else { return }
        isOver = true
        LinkJournal.duel.note("\(why), after \(lived) s")
        upkeep?.cancel()
        socket.close()
        remoteDisconnected()
    }
}

/// One socket asking the relay for an opponent, until it is paired or drops.
private final class RelayDuelSearch {
    private(set) var connection: RelayDuelConnection?
    /// Why the socket went before it was paired.
    private(set) var failure: String?
    /// The relay answered: this phone is waiting in its group.
    private(set) var isWaiting = false
    private var socket: RelaySocket?
    private var lastHeard = Date()
    private var upkeep: Task<Void, Never>?

    init(url: URL) {
        let socket = RelaySocket(url: url)
        self.socket = socket
        socket.onText = { [weak self] text in self?.heard(text) }
        socket.onClose = { [weak self] why in self?.fail(why) }
        socket.open()
        upkeep = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(RelayDuelConnection.pingEvery))
                guard !Task.isCancelled, let self else { return }
                self.keep()
            }
        }
    }

    /// Gives the search up. A socket that was paired already is the connection's to close.
    func close() {
        upkeep?.cancel()
        socket?.close()
        socket = nil
    }

    private func keep() {
        guard let socket else { return }
        if Date().timeIntervalSince(lastHeard) > RelayDuelConnection.silenceLimit {
            fail(isWaiting ? "the relay went silent" : "no answer from the relay")
        } else if isWaiting {
            socket.send(Relay.ping)
        }
    }

    private func heard(_ text: String) {
        lastHeard = Date()
        guard let frame = RelayFrame(text) else { return }
        switch frame.t {
        case "waiting":
            isWaiting = true
            LinkJournal.duel.note("waiting for an opponent")
        case "paired":
            guard let socket, let peer = frame.peer else { return }
            let side: DuelSide = frame.side == "host" ? .host : .guest
            LinkJournal.duel.note("paired with \(peer.name) as \(side.rawValue)")
            // From here the socket is the duel's: its next frame goes to the connection.
            upkeep?.cancel()
            self.socket = nil
            connection = RelayDuelConnection(socket: socket, opponentName: peer.name, side: side)
        default:
            break
        }
    }

    private func fail(_ why: String) {
        guard failure == nil, connection == nil else { return }
        failure = why
        close()
    }
}

/// Finds an opponent through the relay: the first two players who ask in the same group (the
/// same format and difficulty, `DuelSettings.playerGroup`) are paired.
enum RelayDuelMatchmaker {
    enum Failure: LocalizedError {
        case unreachable

        var errorDescription: String? {
            "Can't reach the game server. Check your connection."
        }
    }

    /// How many sockets in a row may fail before reaching the relay.
    private static let attempts = 4
    /// The search that is on, for `cancel()`.
    private static var search: RelayDuelSearch?

    /// `group` is the players to choose from; by default everyone who picked the same settings.
    static func findOpponent(_ settings: DuelSettings, group: String? = nil, id: String = Relay.localID,
                             name: String = Relay.localName,
                             address: String = Relay.address) async throws -> RelayDuelConnection {
        let journal = LinkJournal.duel
        guard let url = Relay.url("duel", group ?? String(settings.playerGroup), query: [
            ("id", id), ("name", name), ("b", AppBuild.number),
        ], address: address) else { throw Failure.unreachable }
        var failures = 0
        while true {
            journal.note("build \(AppBuild.number): asking the relay, group \(settings.playerGroup)")
            let search = RelayDuelSearch(url: url)
            Self.search = search
            do {
                while search.connection == nil, search.failure == nil {
                    try await Task.sleep(for: .milliseconds(100))
                }
            } catch {
                journal.note("search given up")
                search.close()
                throw error
            }
            if let connection = search.connection {
                Self.search = nil
                return connection
            }
            journal.note("search dropped: \(search.failure ?? "no reason")")
            // A search that had reached the relay and lost it later starts the count again.
            failures = search.isWaiting ? 1 : failures + 1
            guard failures < attempts else {
                Self.search = nil
                throw Failure.unreachable
            }
            try await Task.sleep(for: .seconds(1))
        }
    }

    static func cancel() {
        search?.close()
        search = nil
    }
}
