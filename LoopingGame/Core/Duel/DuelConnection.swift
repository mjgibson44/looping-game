import Foundation
import GameKit

/// The line to the other player. Messages that arrive before `onMessage` is set are held for it.
protocol DuelConnection: AnyObject {
    var opponentName: String { get }
    var localSide: DuelSide { get }
    var onMessage: ((DuelMessage) -> Void)? { get set }
    /// Called once if the other player drops out (or leaves).
    var onDisconnect: (() -> Void)? { get set }
    func send(_ message: DuelMessage)
    func disconnect()
}

/// Holds messages until a handler is set, and reports a disconnect even if it came first.
class BufferedDuelConnection: DuelConnection {
    let opponentName: String
    let localSide: DuelSide
    private var buffer: [DuelMessage] = []
    private(set) var isDisconnected = false

    var onMessage: ((DuelMessage) -> Void)? {
        didSet {
            guard let onMessage else { return }
            let held = buffer
            buffer = []
            held.forEach(onMessage)
        }
    }

    var onDisconnect: (() -> Void)? {
        didSet { if isDisconnected { onDisconnect?() } }
    }

    init(opponentName: String, localSide: DuelSide) {
        self.opponentName = opponentName
        self.localSide = localSide
    }

    func send(_ message: DuelMessage) {}
    func disconnect() {}

    func receive(_ message: DuelMessage) {
        if let onMessage { onMessage(message) } else { buffer.append(message) }
    }

    func remoteDisconnected() {
        guard !isDisconnected else { return }
        isDisconnected = true
        onDisconnect?()
    }
}

// MARK: - Game Center

/// A real-time Game Center match with one other player.
final class GameKitDuelConnection: BufferedDuelConnection {
    private let match: GKMatch
    private let delegateProxy = Proxy()

    /// The match must already have its opponent (see `DuelMatchmaker`).
    init?(match: GKMatch) {
        guard let opponent = match.players.first else { return nil }
        self.match = match
        let me = GKLocalPlayer.local.gamePlayerID
        super.init(opponentName: opponent.displayName, localSide: me < opponent.gamePlayerID ? .host : .guest)
        delegateProxy.owner = self
        match.delegate = delegateProxy
        // TEMPORARY, like every `LinkJournal` line in this file: see LinkCheck.swift.
        LinkJournal.duel.note("linked to \(opponent.displayName) as \(localSide == .host ? "host" : "guest")")
    }

    override func send(_ message: DuelMessage) {
        guard let data = try? JSONEncoder().encode(message) else { return }
        try? match.sendData(toAllPlayers: data, with: .reliable)
    }

    override func disconnect() {
        LinkJournal.duel.note("closed by this phone, link lived \(lived) s")
        match.delegate = nil
        match.disconnect()
    }

    private let linkedAt = Date()
    private var heard = false
    private var lived: Int { Int(Date().timeIntervalSince(linkedAt)) }

    private func heardData() {
        guard !heard else { return }
        heard = true
        LinkJournal.duel.note("first data over the link")
    }

    private func dropped(_ what: String) {
        LinkJournal.duel.note("\(what), link lived \(lived) s")
        remoteDisconnected()
    }

    /// GameKit calls the delegate off the main actor; this hops back with only Sendable values.
    private final class Proxy: NSObject, GKMatchDelegate, @unchecked Sendable {
        weak var owner: GameKitDuelConnection?

        nonisolated func match(_ match: GKMatch, didReceive data: Data, fromRemotePlayer player: GKPlayer) {
            Task { @MainActor in
                self.owner?.heardData()
                guard let message = try? JSONDecoder().decode(DuelMessage.self, from: data) else {
                    LinkJournal.duel.note("data that could not be read")
                    return
                }
                self.owner?.receive(message)
            }
        }

        nonisolated func match(_ match: GKMatch, player: GKPlayer, didChange state: GKPlayerConnectionState) {
            guard state == .disconnected else {
                Task { @MainActor in LinkJournal.duel.note(state == .connected ? "player connected" : "player state unknown") }
                return
            }
            Task { @MainActor in self.owner?.dropped("player disconnected") }
        }

        nonisolated func match(_ match: GKMatch, didFailWithError error: (any Error)?) {
            let what = "match failed: " + (error.map(LinkJournal.short) ?? "no error given")
            let full = error.map(LinkJournal.full) ?? []
            Task { @MainActor in
                LinkJournal.keep(full)
                self.owner?.dropped(what)
            }
        }
    }
}

/// TEMPORARY, see LinkCheck.swift: writes down what a match does between Game Center pairing the
/// players and the other player connecting, when nothing else is listening to it.
private final class DuelMatchWatcher: NSObject, GKMatchDelegate, @unchecked Sendable {
    /// The match failed, or its player left, before the duel had the link.
    var failed = false

    nonisolated func match(_ match: GKMatch, player: GKPlayer, didChange state: GKPlayerConnectionState) {
        let what = state == .connected ? "player connected" : state == .disconnected ? "player disconnected" : "player state unknown"
        let gone = state == .disconnected
        Task { @MainActor in
            if gone { self.failed = true }
            LinkJournal.duel.note(what)
        }
    }

    nonisolated func match(_ match: GKMatch, didFailWithError error: (any Error)?) {
        let what = "match failed: " + (error.map(LinkJournal.short) ?? "no error given")
        let full = error.map(LinkJournal.full) ?? []
        Task { @MainActor in
            self.failed = true
            LinkJournal.keep(full)
            LinkJournal.duel.note(what)
        }
    }
}

/// Finds an opponent who picked the same duel settings.
enum DuelMatchmaker {
    enum Failure: LocalizedError {
        case signedOut
        case noOpponent

        var errorDescription: String? {
            switch self {
            case .signedOut: "Sign in to Game Center to duel."
            case .noOpponent: "Couldn't connect to the other player. If you're on Wi-Fi, try turning Wi-Fi off and using mobile data."
            }
        }
    }

    /// How many matches a search tries. On current iOS Game Center's own connection often fails
    /// 2 or 3 seconds after a match is made when a phone is on Wi-Fi, and the next try often holds.
    static let attempts = 4
    /// How long after the match is made a link has to hold before the duel starts on it: the
    /// failure comes within about 3 seconds of the match, and the two phones hear of the match
    /// up to 3 seconds apart.
    private static let settleTime: TimeInterval = 6

    /// `onRetry` hears the number of each try after the first.
    static func findOpponent(_ settings: DuelSettings, onRetry: (Int) -> Void = { _ in }) async throws -> GameKitDuelConnection {
        guard GKLocalPlayer.local.isAuthenticated else { throw Failure.signedOut }
        let journal = LinkJournal.duel
        for attempt in 1...attempts {
            if attempt > 1 {
                onRetry(attempt)
                // Game Center gets a moment between a match closed and the next request.
                try await Task.sleep(for: .milliseconds(1500))
            }
            let request = GKMatchRequest()
            request.minPlayers = 2
            request.maxPlayers = 2
            request.playerGroup = settings.playerGroup
            journal.note("build \(AppBuild.number): ask #\(attempt), group \(settings.playerGroup)")
            let match: GKMatch
            do {
                match = try await GKMatchmaker.shared().findMatch(for: request)
            } catch {
                journal.note("request failed: \(LinkJournal.short(error))")
                throw error
            }
            let matchedAt = Date()
            journal.note("matched: \(match.players.count) connected, \(match.expectedPlayerCount) expected")
            let watcher = DuelMatchWatcher()
            match.delegate = watcher
            // Usually the opponent is connected by now; give them a few seconds if not.
            do {
                for _ in 0..<50 where match.players.isEmpty && !watcher.failed {
                    try await Task.sleep(for: .milliseconds(200))
                }
            } catch {
                journal.note("given up while the matched player was connecting")
                match.delegate = nil
                match.disconnect()
                throw error
            }
            // The match holds its delegate weakly; the watcher has to live until here.
            let failed = withExtendedLifetime(watcher) { watcher.failed }
            guard !failed, let connection = GameKitDuelConnection(match: match) else {
                journal.note(failed ? "the match failed before the player connected" : "matched player never connected in 10 s")
                match.delegate = nil
                match.disconnect()
                continue
            }
            // The connection holds what arrives until the duel takes it, so nothing is lost
            // while the link proves itself.
            do {
                while !connection.isDisconnected, Date().timeIntervalSince(matchedAt) < settleTime {
                    try await Task.sleep(for: .milliseconds(200))
                }
            } catch {
                connection.disconnect()
                throw error
            }
            if connection.isDisconnected {
                journal.note("the link dropped before the duel began")
                connection.disconnect()
                continue
            }
            return connection
        }
        journal.note("gave up after \(attempts) tries")
        throw Failure.noOpponent
    }

    static func cancel() {
        LinkJournal.duel.note("search cancelled by this phone")
        GKMatchmaker.shared().cancel()
    }
}

// MARK: - Testing

/// Two connections wired to each other in memory. Messages wait in a queue until `deliver()`, so a
/// test controls when they arrive.
final class LoopbackDuelConnection: BufferedDuelConnection {
    weak var peer: LoopbackDuelConnection?
    private var outbox: [DuelMessage] = []

    static func pair() -> (host: LoopbackDuelConnection, guest: LoopbackDuelConnection) {
        let host = LoopbackDuelConnection(opponentName: "Guest", localSide: .host)
        let guest = LoopbackDuelConnection(opponentName: "Host", localSide: .guest)
        host.peer = guest
        guest.peer = host
        return (host, guest)
    }

    override func send(_ message: DuelMessage) { outbox.append(message) }

    override func disconnect() { peer?.remoteDisconnected() }

    /// Delivers everything sent so far in both directions, until neither side has more to say.
    func deliver() {
        while !outbox.isEmpty || !(peer?.outbox.isEmpty ?? true) {
            let mine = outbox
            outbox = []
            mine.forEach { peer?.receive($0) }
            let theirs = peer?.outbox ?? []
            peer?.outbox = []
            theirs.forEach(receive)
        }
    }
}

#if DEBUG
/// A pretend opponent for trying duels on one device: the local player is the host and the bot
/// plays as the guest, scoring and losing at random.
final class BotDuelConnection: BufferedDuelConnection {
    private var rng = SeededRNG(seed: UInt64.random(in: .min ... .max))
    private var settings = DuelSettings()
    private var task: Task<Void, Never>?

    init() {
        super.init(opponentName: "Bot", localSide: .host)
    }

    override func send(_ message: DuelMessage) {
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(150))
            self.handle(message)
        }
    }

    override func disconnect() { task?.cancel() }

    private func reply(_ message: DuelMessage) { receive(message) }

    private func handle(_ message: DuelMessage) {
        switch message {
        case .hello(let version, let settings):
            self.settings = settings
            reply(.hello(version: version, settings: settings))
        case .start:
            if settings.format == .tugOfWar { playTug() }
        case .round(let index, let attempt, let games, _):
            playPoints(index: index, attempt: attempt, games: games)
        case .roundResult, .tugState(_, _, .some):
            task?.cancel()
        case .rematch:
            Task { @MainActor in
                try? await Task.sleep(for: .seconds(1))
                self.reply(.rematch)
            }
        case .leave:
            task?.cancel()
        default:
            break
        }
    }

    private func pause(_ range: ClosedRange<Double>) async throws {
        try await Task.sleep(for: .seconds(Double.lerp(range.lowerBound, range.upperBound, rng.unit())))
    }

    private func playPoints(index: Int, attempt: Int, games: [MiniGameID]) {
        task?.cancel()
        task = Task { @MainActor in
            var total = 0
            var time = 0.0
            for (played, game) in games.enumerated() {
                reply(.nowPlaying(game))
                let seconds = Double.lerp(4, 11, rng.unit())
                do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
                time += seconds
                total += rng.chance(0.8) ? 50 + Int(rng.next() % 46) : Int(rng.next() % 20)
                reply(.roundScore(index: index, attempt: attempt, entry: DuelEntry(score: total, seconds: time, games: played + 1)))
            }
            reply(.roundDone(index: index, attempt: attempt, entry: DuelEntry(score: total, seconds: time, games: games.count)))
        }
    }

    private func playTug() {
        task?.cancel()
        let games = MiniGameID.allCases
        task = Task { @MainActor in
            var elapsed = 0.0
            while !Task.isCancelled {
                let game = MiniGameRegistry.descriptor(for: games[Int(rng.next() % UInt64(games.count))])
                reply(.nowPlaying(game.id))
                let seconds = Double.lerp(5, 14, rng.unit())
                do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
                elapsed += seconds
                let tier = TugRules.tier(start: settings.difficulty.startTier, elapsed: elapsed)
                let result: MiniGameResult = rng.chance(0.7) ? .success : .failure
                let event = TugEvent(by: .guest, seconds: TugRules.seconds(for: result, game: game, tier: tier),
                                     game: game.id, won: result == .success)
                reply(.tugPush(event))
            }
        }
    }
}
#endif
