import Foundation

#if DEBUG
/// Pretend players for trying a party on one device. Each bot is a real `PartySession` joined to
/// the same in-memory party as the local player, so the lobby, the scoreboard, a bot taking over
/// as host and everything else run the code a real party runs. Only the playing is faked: a bot
/// "finishes" each game after a while, winning more or less often by its skill.
final class PartyBots {
    private struct Bot {
        let session: PartySession
        /// 0...1: how often it wins at tier 1.
        let skill: Double
        var plannedPlay = 0
        var finishAt: TimeInterval = 0
        var wins = false
        var quality = 0.0
    }

    let hub = LoopbackPartyHub()
    private var bots: [Bot] = []
    private var rng = SeededRNG(seed: UInt64.random(in: .min ... .max))
    private var task: Task<Void, Never>?
    private let count: Int
    private let code: String

    init(count: Int, code: String) {
        self.count = max(1, min(count, PartyRules.maxPlayers - 1))
        self.code = code
        hub.deliversAsSent = true
    }

    /// The local player's line into the party.
    func localConnection(name: String) -> LoopbackPartyConnection {
        hub.connection(id: "me", name: name)
    }

    /// Brings the bots in. Call once the local player's session exists.
    func start() {
        guard task == nil else { return }
        for index in 1...count {
            let skill = Double.lerp(0.35, 0.95, rng.unit())
            let session = PartySession(
                connection: hub.connection(id: "bot\(index)", name: "Bot \(index)"),
                role: .guest, code: code,
                // A solo best to match, so dealing teams and Head start have something to go on.
                rating: Int(skill * 60)
            )
            bots.append(Bot(session: session, skill: skill))
        }
        task = Task { [weak self] in
            let step = 0.066
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(66))
                self?.tick(step)
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        bots.forEach { $0.session.leave() }
        bots = []
    }

    private func tick(_ dt: TimeInterval) {
        for index in bots.indices {
            let session = bots[index].session
            session.advance(by: dt)
            guard session.phase == .playing else { continue }
            if bots[index].plannedPlay != session.play {
                let tier = session.currentTier
                bots[index].plannedPlay = session.play
                bots[index].finishAt = Double.lerp(2.5, max(3, session.currentLimit - 1), rng.unit())
                bots[index].wins = rng.chance(bots[index].skill - 0.07 * Double(tier.rawValue - 1))
                bots[index].quality = bots[index].wins ? Double.lerp(0.3, 1, rng.unit()) : Double.lerp(0, 0.8, rng.unit())
            }
            if session.gameElapsed >= bots[index].finishAt {
                session.score(play: session.play, quality: bots[index].quality)
                session.finish(play: session.play, result: bots[index].wins ? .success : .failure)
            }
        }
    }
}
#endif
