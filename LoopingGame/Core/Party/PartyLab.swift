#if DEBUG
import Foundation
import GameKit

/// Debug: asks Game Center for a match with a request spelled out on the command line and prints
/// what happens, to find out which requests Game Center pairs between two phones.
///
/// `-gcLab <min>,<max>,<group>[,<attributes in hex>]`, for example `-gcLab 2,16,12000001` or
/// `-gcLab 2,2,4001,FFFF0000`. The request goes out as soon as the player is signed in. Every line
/// goes to stderr, starts with "GCLAB" and gives the seconds since the request went out.
enum PartyLab {
    private struct Spec {
        var min: Int
        var max: Int
        var group: Int
        var attributes: UInt32
    }

    private static var didStart = false
    private static var match: GKMatch?
    private static let proxy = Proxy()

    private static var spec: Spec? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-gcLab"), index + 1 < arguments.count else { return nil }
        let parts = arguments[index + 1].split(separator: ",").map(String.init)
        guard parts.count >= 3, let min = Int(parts[0]), let max = Int(parts[1]), let group = Int(parts[2]) else { return nil }
        let attributes = parts.count > 3 ? UInt32(parts[3], radix: 16) ?? 0 : 0
        return Spec(min: min, max: max, group: group, attributes: attributes)
    }

    static var isAsked: Bool { spec != nil }

    /// Call once the player is signed in to Game Center.
    static func runIfAsked() {
        guard let spec, !didStart else { return }
        didStart = true
        Task { await run(spec) }
    }

    private static func run(_ spec: Spec) async {
        let clock = LabClock()
        proxy.clock = clock
        let local = GKLocalPlayer.local
        clock.log("signed in \(local.isAuthenticated), multiplayer restricted \(local.isMultiplayerGamingRestricted), "
                  + "underage \(local.isUnderage), limits: peer to peer \(GKMatchRequest.maxPlayersAllowedForMatch(of: .peerToPeer)), "
                  + "hosted \(GKMatchRequest.maxPlayersAllowedForMatch(of: .hosted))")
        let request = GKMatchRequest()
        request.minPlayers = spec.min
        request.maxPlayers = spec.max
        request.playerGroup = spec.group
        request.playerAttributes = spec.attributes
        clock.log("ASK min \(spec.min) max \(spec.max) group \(spec.group) attributes \(String(spec.attributes, radix: 16))")
        let waiting = Task {
            var seconds = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(10))
                seconds += 10
                if !Task.isCancelled { clock.log("still asking after \(seconds) s") }
            }
        }
        do {
            let match = try await GKMatchmaker.shared().findMatch(for: request)
            waiting.cancel()
            self.match = match
            match.delegate = proxy
            clock.log("MATCH connected \(match.players.count), expected \(match.expectedPlayerCount)")
            var greeted = false
            var last = (-1, -1)
            for _ in 0..<600 {
                let now = (match.players.count, match.expectedPlayerCount)
                if now != last {
                    clock.log("players connected \(now.0), expected \(now.1)")
                    last = now
                }
                if !greeted, !match.players.isEmpty {
                    greeted = true
                    do {
                        try match.sendData(toAllPlayers: Data("hello".utf8), with: .reliable)
                        clock.log("SENT hello")
                    } catch {
                        clock.log("SEND FAILED \(error)")
                    }
                }
                try? await Task.sleep(for: .seconds(1))
            }
        } catch {
            waiting.cancel()
            clock.log("ERROR \(error)")
        }
    }

    private final class LabClock: @unchecked Sendable {
        private let start = Date()

        nonisolated func log(_ text: String) {
            let line = String(format: "GCLAB %6.1f ", Date().timeIntervalSince(start)) + text + "\n"
            FileHandle.standardError.write(Data(line.utf8))
        }
    }

    /// GameKit calls the delegate off the main actor; these only print.
    private final class Proxy: NSObject, GKMatchDelegate, @unchecked Sendable {
        nonisolated(unsafe) var clock: LabClock?

        nonisolated func match(_ match: GKMatch, didReceive data: Data, fromRemotePlayer player: GKPlayer) {
            clock?.log("RECEIVED \(data.count) bytes: \(String(decoding: data, as: UTF8.self))")
        }

        nonisolated func match(_ match: GKMatch, player: GKPlayer, didChange state: GKPlayerConnectionState) {
            clock?.log("player changed to state \(state.rawValue) (1 connected, 2 disconnected)")
        }

        nonisolated func match(_ match: GKMatch, didFailWithError error: (any Error)?) {
            clock?.log("MATCH FAILED \(String(describing: error))")
        }
    }
}
#endif
