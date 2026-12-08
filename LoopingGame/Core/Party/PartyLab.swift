import Foundation
import GameKit
import Observation
import UIKit

// TEMPORARY: a test of which match requests Game Center pairs between two phones, reached from the
// Multiplayer menu. Duel's request (exactly 2 players) pairs and Party's (2 to 16) never did, and
// only two real phones on different accounts can show which request shapes work. Take this file,
// `PartyLabView` and the menu row out again before the app goes to App Review.

/// One request shape the test tries.
struct PartyLabVariant: Identifiable {
    let id: Int
    let title: String
    let min: Int
    let max: Int
    let group: Int
    /// The two phones ask in different roles (`playerAttributes`), as a host and a guest would.
    var roles = false
    /// Once paired, ask for a second match while the first stays up.
    var second = false
    /// How long the variant's slot is.
    var seconds = 40
}

/// Runs the variants one after another, each in its own slot of the wall clock, so two phones that
/// were started at different moments still try the same variant at the same time. Every variant
/// has its own player group, so a request left over from one slot can't pair in another.
@Observable
final class PartyLab {
    enum Role: String, CaseIterable {
        case a = "A"
        case b = "B"
    }

    static let variants: [PartyLabVariant] = [
        PartyLabVariant(id: 1, title: "2 players, a group like Duel's", min: 2, max: 2, group: 4901),
        PartyLabVariant(id: 2, title: "2 players, a group like Party's", min: 2, max: 2, group: 13_000_002),
        PartyLabVariant(id: 3, title: "2 to 3 players", min: 2, max: 3, group: 4903),
        PartyLabVariant(id: 4, title: "2 to 4 players", min: 2, max: 4, group: 4904),
        PartyLabVariant(id: 5, title: "2 to 8 players", min: 2, max: 8, group: 4905),
        PartyLabVariant(id: 6, title: "2 to 16 players", min: 2, max: 16, group: 4906),
        PartyLabVariant(id: 7, title: "2 to 16, a group like Party's", min: 2, max: 16, group: 13_000_007),
        PartyLabVariant(id: 8, title: "2 players, host and guest roles", min: 2, max: 2, group: 4908, roles: true),
        PartyLabVariant(id: 9, title: "2 players, then a second match", min: 2, max: 2, group: 4909, second: true, seconds: 60),
        PartyLabVariant(id: 10, title: "2 to 16, a long wait", min: 2, max: 16, group: 4910, seconds: 100),
    ]

    /// The seconds one pass over every variant takes.
    static var cycle: Int { variants.reduce(0) { $0 + $1.seconds } }

    var role = Role.a
    private(set) var isRunning = false
    /// What each try at a variant came to, oldest first.
    private(set) var results: [Int: [String]] = [:]
    /// The variant being tried now.
    private(set) var current: Int?
    private(set) var status = "Not running"

    private var loop: Task<Void, Never>?
    private var matches: [GKMatch] = []
    fileprivate var heard: Set<ObjectIdentifier> = []
    private var found: GKMatch?
    private var askError: String?
    /// Goes up with every request and every clean-up, so a late answer is thrown away.
    private var askID = 0
    private let proxy = Proxy()

    private enum Pairing {
        case paired(GKMatch, String)
        case failed(String)

        var words: String {
            switch self {
            case .paired(_, let words), .failed(let words): words
            }
        }
    }

    var facts: String {
        let local = GKLocalPlayer.local
        func word(_ flag: Bool) -> String { flag ? "yes" : "no" }
        return "Signed in: \(word(local.isAuthenticated)). Multiplayer restricted: \(word(local.isMultiplayerGamingRestricted)). "
            + "Underage: \(word(local.isUnderage)). Player limits: \(GKMatchRequest.maxPlayersAllowedForMatch(of: .peerToPeer)) "
            + "and \(GKMatchRequest.maxPlayersAllowedForMatch(of: .hosted))."
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        UIApplication.shared.isIdleTimerDisabled = true
        proxy.owner = self
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.nextSlot()
            }
        }
    }

    func stop() {
        guard isRunning else { return }
        loop?.cancel()
        loop = nil
        cleanUp()
        isRunning = false
        current = nil
        status = "Stopped"
        UIApplication.shared.isIdleTimerDisabled = false
    }

    private static var now: TimeInterval { Date().timeIntervalSince1970 }

    private static func pause() async {
        try? await Task.sleep(for: .milliseconds(250))
    }

    private static func seconds(_ interval: TimeInterval) -> String {
        String(format: "%.1f s", interval)
    }

    /// Waits for the next slot to start, tries its variant, and holds what it found until the slot
    /// is nearly over, so the other phone has the same time with it.
    private func nextSlot() async {
        let cycle = Double(Self.cycle)
        let cycleStart = (Self.now / cycle).rounded(.down) * cycle
        // The first slot that started no more than a second ago, or is still to come.
        var start = cycleStart + cycle
        var variant = Self.variants[0]
        var offset = 0.0
        for candidate in Self.variants {
            if cycleStart + offset >= Self.now - 1 {
                start = cycleStart + offset
                variant = candidate
                break
            }
            offset += Double(candidate.seconds)
        }
        current = nil
        while Self.now < start + 1.5, !Task.isCancelled {
            status = "Next: \(variant.title), in \(Int((start + 1.5 - Self.now).rounded(.up))) s"
            await Self.pause()
        }
        guard !Task.isCancelled else { return }
        current = variant.id
        let deadline = start + Double(variant.seconds) - 8
        let words = await attempt(variant, deadline: deadline)
        guard !Task.isCancelled else { return }
        results[variant.id, default: []].append(words)
        while Self.now < deadline, !Task.isCancelled {
            status = "\(variant.title): done, holding for \(Int((deadline - Self.now).rounded(.up))) s"
            await Self.pause()
        }
        cleanUp()
        current = nil
    }

    private func attempt(_ variant: PartyLabVariant, deadline: TimeInterval) async -> String {
        let first = await pair(variant, group: variant.group, deadline: deadline)
        guard variant.second, case .paired(let match, let words) = first else { return first.words }
        let second = await pair(variant, group: variant.group + 50, deadline: deadline)
        return "First: \(words). Second: \(second.words). First still connected: \(match.players.isEmpty ? "no" : "yes")."
    }

    private func pair(_ variant: PartyLabVariant, group: Int, deadline: TimeInterval) async -> Pairing {
        let request = GKMatchRequest()
        request.minPlayers = variant.min
        request.maxPlayers = variant.max
        request.playerGroup = group
        if variant.roles { request.playerAttributes = role == .a ? 0xFFFF_0000 : 0x0000_FFFF }
        askID += 1
        let id = askID
        found = nil
        askError = nil
        let began = Self.now
        Task { [weak self] in
            do {
                let match = try await GKMatchmaker.shared().findMatch(for: request)
                guard let self, self.askID == id, self.isRunning else {
                    match.disconnect()
                    return
                }
                match.delegate = self.proxy
                self.matches.append(match)
                self.found = match
            } catch {
                guard let self, self.askID == id else { return }
                let error = error as NSError
                self.askError = "\(error.localizedDescription) (\(error.domain) \(error.code))"
            }
        }
        var matchedAfter: TimeInterval?
        while Self.now < deadline, !Task.isCancelled {
            let waited = Self.now - began
            if let askError { return .failed("Error after \(Self.seconds(waited)): \(askError)") }
            if let match = found {
                if matchedAfter == nil { matchedAfter = waited }
                if !match.players.isEmpty {
                    let words = await greet(match, matchedAfter: matchedAfter ?? waited, connectedAfter: waited, deadline: deadline)
                    return .paired(match, words)
                }
            }
            status = "\(variant.title): asking, \(Int((deadline - Self.now).rounded(.up))) s left"
            await Self.pause()
        }
        // An answer that comes now is dropped.
        askID += 1
        GKMatchmaker.shared().cancel()
        if let matchedAfter {
            return .failed("Match after \(Self.seconds(matchedAfter)), but nobody connected (\(found?.expectedPlayerCount ?? 0) expected)")
        }
        return .failed("No match in \(Self.seconds(Self.now - began))")
    }

    /// Says hello once a second for a few seconds and reports whether the other phone's hello came.
    private func greet(_ match: GKMatch, matchedAfter: TimeInterval, connectedAfter: TimeInterval,
                       deadline: TimeInterval) async -> String {
        let key = ObjectIdentifier(match)
        var sent = false
        let until = min(deadline, Self.now + 6)
        while Self.now < until, !Task.isCancelled {
            if (try? match.sendData(toAllPlayers: Data("hello".utf8), with: .reliable)) != nil { sent = true }
            try? await Task.sleep(for: .seconds(1))
        }
        let message = heard.contains(key) ? "message received" : (sent ? "no message came back" : "could not send")
        return "Paired in \(Self.seconds(matchedAfter)), connected in \(Self.seconds(connectedAfter)), \(message) "
            + "(\(match.players.count) connected, \(match.expectedPlayerCount) more expected)"
    }

    private func cleanUp() {
        askID += 1
        GKMatchmaker.shared().cancel()
        for match in matches {
            match.delegate = nil
            match.disconnect()
        }
        matches = []
        found = nil
        askError = nil
        heard = []
    }

    /// GameKit calls the delegate off the main actor; this hops back with only Sendable values.
    private final class Proxy: NSObject, GKMatchDelegate, @unchecked Sendable {
        weak var owner: PartyLab?

        nonisolated func match(_ match: GKMatch, didReceive data: Data, fromRemotePlayer player: GKPlayer) {
            let key = ObjectIdentifier(match)
            Task { @MainActor in self.owner?.heard.insert(key) }
        }

        nonisolated func match(_ match: GKMatch, player: GKPlayer, didChange state: GKPlayerConnectionState) {}

        nonisolated func match(_ match: GKMatch, didFailWithError error: (any Error)?) {}
    }
}
