import Testing
import Foundation
@testable import LoopingGame

struct RelayTests {
    /// What the relay does with a frame from a phone: it reads the outer JSON and passes `d` on.
    private func relayed(_ frame: String, from sender: String) throws -> String {
        let outer = try #require(try JSONSerialization.jsonObject(with: Data(frame.utf8)) as? [String: Any])
        let body = try #require(outer["d"] as? String)
        let out = try JSONSerialization.data(withJSONObject: ["t": "msg", "from": sender, "d": body])
        return String(decoding: out, as: UTF8.self)
    }

    @Test func aPartyMessageComesOutOfTheRelayAsItWentIn() throws {
        // A seed past what JavaScript's numbers hold, and a name that needs escaping.
        let start = PartyStart(match: 3, seed: .max, settings: PartySettings(), lineup: [
            PartyLineupEntry(id: "A:_1", team: .left, startTier: 2),
        ])
        let messages: [PartyMessage] = [
            .start(start),
            .hello(PartyHello(version: PartyRules.protocolVersion, name: "Zoë \"Z\" 👍\\", rating: 12)),
            .beat(epoch: 4),
        ]
        for message in messages {
            let frame = try #require(Relay.frame(body: try JSONEncoder().encode(message)))
            let back = try #require(RelayFrame(try relayed(frame, from: "A:_1")))
            #expect(back.t == "msg" && back.from == "A:_1")
            let body = try #require(back.d)
            #expect(try JSONDecoder().decode(PartyMessage.self, from: Data(body.utf8)) == message)
        }
    }

    @Test func aFrameNamesItsPlayerOnlyWhenItIsForOne() throws {
        let toAll = try #require(Relay.frame(body: Data("{}".utf8)))
        let toOne = try #require(Relay.frame(body: Data("{}".utf8), to: "A:_2"))
        let all = try #require(try JSONSerialization.jsonObject(with: Data(toAll.utf8)) as? [String: Any])
        let one = try #require(try JSONSerialization.jsonObject(with: Data(toOne.utf8)) as? [String: Any])
        #expect(all["to"] == nil && all["d"] as? String == "{}")
        #expect(one["to"] as? String == "A:_2")
    }

    @Test func theAddressCarriesAnyNameSafely() throws {
        let url = try #require(Relay.url("duel", "4001", query: [("id", "A:_x+y"), ("name", "Tom & Zoë=1 #2")],
                                         address: "wss://relay.example"))
        #expect(url.absoluteString
            == "wss://relay.example/v1/duel/4001?id=A%3A_x%2By&name=Tom%20%26%20Zo%C3%AB%3D1%20%232")
        #expect(Relay.partyRoom("ABCD") == "p\(PartyRules.protocolVersion)-ABCD")
    }

    @Test func theRelaysFramesAreRead() throws {
        let welcome = try #require(RelayFrame(#"{"t":"welcome","peers":["a","b"]}"#))
        #expect(welcome.t == "welcome" && welcome.peers == ["a", "b"])
        let paired = try #require(RelayFrame(#"{"t":"paired","side":"guest","peer":{"id":"a","name":"Ann"}}"#))
        #expect(paired.side == "guest" && paired.peer?.id == "a" && paired.peer?.name == "Ann")
        #expect(RelayFrame("not json") == nil)
        #expect(RelayFrame(#"{"peers":[]}"#) == nil, "a frame says what it is")
    }
}

/// Plays over a real relay, when one is named. On the Mac: `npm run dev` in relay/, then run the
/// tests with `TEST_RUNNER_RELAY=ws://127.0.0.1:8787` in xcodebuild's environment (or give the
/// deployed relay's address).
@Suite(.enabled(if: ProcessInfo.processInfo.environment["RELAY"] != nil), .serialized)
struct RelayLiveTests {
    private let address = ProcessInfo.processInfo.environment["RELAY"] ?? ""

    private func wait(_ seconds: Double = 6, until condition: () -> Bool) async -> Bool {
        var waited = 0.0
        while !condition(), waited < seconds {
            try? await Task.sleep(for: .milliseconds(50))
            waited += 0.05
        }
        return condition()
    }

    @Test func twoPhonesInAPartyRoomHearEachOther() async {
        let code = PartyCode.random()
        let ann = RelayPartyConnection(code: code, localID: "test-ann", localName: "Ann", address: address)
        let bob = RelayPartyConnection(code: code, localID: "test-bob", localName: "Bob", address: address)
        var heard: [(PartyMessage, PartyPlayerID)] = []
        bob.onMessage = { heard.append(($0, $1)) }
        ann.setOpen(true)
        ann.start()
        bob.start()
        #expect(await wait { ann.peers == ["test-bob"] && bob.peers == ["test-ann"] })
        #expect(ann.status == .connected && bob.status == .connected)

        ann.send(.beat(epoch: 7))
        ann.send(.leave, to: "test-bob")
        ann.send(.away(true), to: "someone-else")
        #expect(await wait { heard.count == 2 })
        #expect(heard.map { $0.0 } == [.beat(epoch: 7), .leave])
        #expect(heard.allSatisfy { $0.1 == "test-ann" })

        // A phone whose line is opened again is back in the room, and the other saw it go and come.
        var changes = 0
        ann.onPeersChanged = { changes += 1 }
        bob.reconnect()
        #expect(await wait { changes >= 2 && ann.peers == ["test-bob"] && bob.peers == ["test-ann"] })

        ann.disconnect()
        #expect(await wait { bob.peers.isEmpty })
        bob.disconnect()
    }

    @Test func twoPhonesAskingForADuelArePaired() async throws {
        let group = "test-\(Int.random(in: 100_000...999_999))"
        async let first = RelayDuelMatchmaker.findOpponent(DuelSettings(), group: group, id: "test-ann",
                                                           name: "Ann & Co", address: address)
        try await Task.sleep(for: .milliseconds(500))
        let bob = try await RelayDuelMatchmaker.findOpponent(DuelSettings(), group: group, id: "test-bob",
                                                             name: "Bob", address: address)
        let ann = try await first
        #expect(ann.localSide == .host && bob.localSide == .guest)
        #expect(ann.opponentName == "Bob" && bob.opponentName == "Ann & Co")

        var heard: [DuelMessage] = []
        var dropped = false
        bob.onMessage = { heard.append($0) }
        bob.onDisconnect = { dropped = true }
        ann.send(.rematch)
        ann.send(.leave)
        #expect(await wait { heard.count == 2 })
        ann.disconnect()
        #expect(await wait { dropped })
        bob.disconnect()
    }
}
