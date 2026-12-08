import Foundation
import Testing
@testable import LoopingGame

/// Phones joined by two-player links, in memory: whatever a router says to send is handed straight
/// to the router at the other end.
private final class Web {
    private(set) var routers: [PartyPlayerID: PartyRouter] = [:]
    private(set) var inbox: [PartyPlayerID: [String]] = [:]
    private var queue: [(PartyPlayerID, PartyRouter.Output)] = []

    init(_ players: PartyPlayerID...) {
        for player in players { routers[player] = PartyRouter(me: player) }
    }

    func link(_ a: PartyPlayerID, _ b: PartyPlayerID) {
        push(a, routers[a]!.linkUp(b))
        push(b, routers[b]!.linkUp(a))
        drain()
    }

    func cut(_ a: PartyPlayerID, _ b: PartyPlayerID) {
        push(a, routers[a]!.linkDown(b))
        push(b, routers[b]!.linkDown(a))
        drain()
    }

    /// `from` says hello, with `name` as the name in it, to one player or to everyone.
    func say(_ name: String, from: PartyPlayerID, to: PartyPlayerID? = nil) {
        let message = PartyMessage.hello(PartyHello(version: 1, name: name, rating: 0))
        push(from, routers[from]!.send(message, to: to))
        drain()
    }

    func peers(_ player: PartyPlayerID) -> [PartyPlayerID] { routers[player]!.peers.sorted() }

    /// What `player` has been handed: "name from sender".
    func heard(_ player: PartyPlayerID) -> [String] { inbox[player] ?? [] }

    private func push(_ node: PartyPlayerID, _ outputs: [PartyRouter.Output]) {
        queue += outputs.map { (node, $0) }
    }

    /// Carries everything out in the order it was said, as a link does.
    private func drain() {
        while !queue.isEmpty {
            let (node, output) = queue.removeFirst()
            switch output {
            case .send(let wire, let neighbour):
                // A link that is cut carries nothing.
                guard routers[neighbour]!.neighbours.contains(node) else { continue }
                push(neighbour, routers[neighbour]!.receive(wire, from: node))
            case .deliver(let message, let sender):
                if case .hello(let hello) = message { inbox[node, default: []].append("\(hello.name) from \(sender)") }
            }
        }
    }
}

struct PartyRouterTests {
    @Test func everyGuestOfAHostReachesEveryOther() {
        let web = Web("host", "a", "b", "c")
        for guest in ["a", "b", "c"] { web.link("host", guest) }
        #expect(web.peers("host") == ["a", "b", "c"])
        #expect(web.peers("a") == ["b", "c", "host"])
        #expect(web.peers("c") == ["a", "b", "host"])

        web.say("all", from: "a")
        #expect(web.heard("host") == ["all from a"])
        #expect(web.heard("b") == ["all from a"])
        #expect(web.heard("c") == ["all from a"])
        #expect(web.heard("a").isEmpty, "not back to the sender")

        web.say("one", from: "a", to: "c")
        #expect(web.heard("c") == ["all from a", "one from a"])
        #expect(web.heard("b") == ["all from a"], "the host passes it to c alone")
        #expect(web.heard("host") == ["all from a"])
    }

    @Test func messagesArePassedDownATree() {
        // d found the party through a, which was taking players in while it was the host's guest.
        let web = Web("host", "a", "b", "d")
        web.link("host", "a")
        web.link("host", "b")
        web.link("a", "d")
        #expect(web.peers("d") == ["a", "b", "host"])
        #expect(web.peers("b") == ["a", "d", "host"])

        web.say("all", from: "d")
        for player in ["host", "a", "b"] { #expect(web.heard(player) == ["all from d"]) }
        web.say("one", from: "b", to: "d")
        #expect(web.heard("d") == ["one from b"])
        #expect(web.heard("a") == ["all from d"], "a passes it on and keeps none of it")
    }

    @Test func aLinkThatGoesTakesEveryoneBehindItAlong() {
        let web = Web("host", "a", "b", "d")
        web.link("host", "a")
        web.link("host", "b")
        web.link("a", "d")
        web.cut("host", "a")
        #expect(web.peers("host") == ["b"])
        #expect(web.peers("b") == ["host"])
        #expect(web.peers("a") == ["d"])
        #expect(web.peers("d") == ["a"])
        web.say("lost", from: "b", to: "d")
        #expect(web.heard("d").isEmpty)

        // a finds the host again, and d comes with it.
        web.link("host", "a")
        #expect(web.peers("b") == ["a", "d", "host"])
        #expect(web.peers("d") == ["a", "b", "host"])
    }

    @Test func aPhoneAloneReachesNobody() {
        var router = PartyRouter(me: "a")
        #expect(router.peers.isEmpty)
        #expect(router.send(.leave, to: nil).isEmpty)
        #expect(router.send(.leave, to: "b").isEmpty)
        #expect(router.receive(.reach(["b"]), from: "b").isEmpty, "nothing from a phone it has no link to")
        #expect(router.repeatReach().isEmpty)
    }

    @Test func reachIsToldOnceAndAgainOnlyWhenAsked() {
        var router = PartyRouter(me: "host")
        #expect(router.linkUp("a") == [.send(.reach(["host"]), to: "a")])
        // b arrives: a hears of b, b hears of a.
        #expect(router.linkUp("b") == [.send(.reach(["b", "host"]), to: "a"), .send(.reach(["a", "host"]), to: "b")])
        #expect(router.receive(.reach(["a"]), from: "a").isEmpty, "nothing new, nothing said")
        #expect(router.repeatReach().count == 2, "the once-a-second line that keeps a link alive")
    }

    @Test func theWireSurvivesTheTrip() throws {
        let wires: [PartyWire] = [
            .reach(["a", "b"]),
            .message(from: "a", to: nil, .away(true)),
            .message(from: "a", to: "b", .hello(PartyHello(version: 3, name: "Sam", rating: 12))),
        ]
        for wire in wires {
            let data = try JSONEncoder().encode(wire)
            #expect(try JSONDecoder().decode(PartyWire.self, from: data) == wire)
        }
    }
}
