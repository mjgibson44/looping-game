import Testing
import Foundation
@testable import LoopingGame

struct DuelRulesTests {
    @Test func showdownScoreThenTimeThenReplay() {
        let a = ShowdownEntry(score: 5, seconds: 20)
        #expect(ShowdownRules.winner(host: a, guest: ShowdownEntry(score: 4, seconds: 60)) == .host)
        #expect(ShowdownRules.winner(host: a, guest: ShowdownEntry(score: 5, seconds: 21)) == .guest)
        #expect(ShowdownRules.winner(host: a, guest: ShowdownEntry(score: 5, seconds: 20.001)) == nil)
        #expect(ShowdownRules.survivorHasWon(out: a, survivorScore: 6))
        #expect(!ShowdownRules.survivorHasWon(out: a, survivorScore: 5))
    }

    @Test func tugRopeKeepsItsTotalAndEndsWhenASideEmpties() {
        var rope = TugRope()
        #expect(rope.side(.host) == TugRope.sideSeconds && rope.side(.guest) == TugRope.sideSeconds)
        #expect(rope.apply(TugEvent(by: .guest, seconds: 10, game: .stacker, won: true)) == nil)
        #expect(rope.side(.guest) == TugRope.sideSeconds + 10)
        #expect(rope.side(.host) + rope.side(.guest) == TugRope.total)
        // A loss gives time away.
        rope.apply(TugEvent(by: .guest, seconds: -4, game: .stacker, won: false))
        #expect(rope.side(.host) == TugRope.sideSeconds - 6)
        #expect(rope.apply(TugEvent(by: .guest, seconds: 100, game: .stacker, won: true)) == .guest)
        #expect(rope.side(.host) == 0)
    }

    @Test func tugTierClimbsFromTheDifficulty() {
        #expect(TugRules.tier(start: .one, elapsed: 0) == .one)
        #expect(TugRules.tier(start: .one, elapsed: TugRules.tierStepSeconds) == .two)
        #expect(TugRules.tier(start: .four, elapsed: 1000) == .six)
    }

    @Test func settingsMatchOnlyWhatMatters() {
        let showdown = DuelSettings(format: .showdown, pack: .puzzle, difficulty: .expert)
        #expect(showdown.playerGroup == DuelSettings(format: .showdown).playerGroup)
        let groups = Set(GamePack.allCases.flatMap { pack in
            RunDifficulty.allCases.map { DuelSettings(format: .tugOfWar, pack: pack, difficulty: $0).playerGroup }
        } + [showdown.playerGroup])
        #expect(groups.count == GamePack.allCases.count * RunDifficulty.allCases.count + 1)
    }
}

/// A host and a guest wired together in memory.
private struct Duel {
    let host: DuelSession
    let guest: DuelSession
    let link: LoopbackDuelConnection
    let guestLink: LoopbackDuelConnection

    init(_ settings: DuelSettings) {
        let (hostLink, guestLink) = LoopbackDuelConnection.pair()
        let config = DuelConfig(settings: settings)
        host = DuelSession(connection: hostLink, config: config)
        guest = DuelSession(connection: guestLink, config: config)
        link = hostLink
        self.guestLink = guestLink
        link.deliver()
    }

    func deliver() { link.deliver() }

    /// Advances both past the intro and Ready beat.
    func startPlaying() {
        for session in [host, guest] {
            session.advance(by: session.config.introDuration + 0.01)
            session.advance(by: session.config.readyDuration + 0.01)
        }
    }

    func advance(_ seconds: TimeInterval) {
        host.advance(by: seconds)
        guest.advance(by: seconds)
        deliver()
    }
}

struct DuelSessionTests {
    @Test func showdownBothPlayTheSameRoundAndTheHostDecides() {
        let duel = Duel(DuelSettings(format: .showdown))
        #expect(duel.host.matchNumber == 1 && duel.guest.matchNumber == 1)
        #expect(duel.host.current?.id == duel.guest.current?.id)
        #expect(duel.host.gameSeed == duel.guest.gameSeed)
        #expect(MiniGameID.infiniteGames.contains(duel.host.current!.id))
        duel.startPlaying()
        #expect(duel.host.phase == .playing && duel.guest.phase == .playing)
        #expect(duel.guest.context().rules.infinite)

        duel.guest.progress(play: duel.guest.play, score: 3)
        duel.deliver()
        #expect(duel.host.opponentScore == 3)
        duel.guest.finish(play: duel.guest.play, result: .failure)
        duel.deliver()
        #expect(duel.guest.phase == .out)
        #expect(duel.host.phase == .playing)  // 0 isn't past 3 yet
        duel.host.progress(play: duel.host.play, score: 3)
        duel.deliver()
        #expect(duel.host.phase == .playing)  // a tie on score isn't a win yet
        duel.host.progress(play: duel.host.play, score: 4)
        duel.deliver()
        guard case .roundResult(let round) = duel.guest.phase else {
            Issue.record("guest should see the result")
            return
        }
        #expect(round.winner == .host)
        #expect(duel.host.rounds == duel.guest.rounds)
        #expect(duel.guest.opponentRoundWins == 1)
    }

    @Test func showdownIsBestOfFiveAndReplaysTies() {
        let duel = Duel(DuelSettings(format: .showdown))
        var played: [MiniGameID] = []
        func playRound(host: Int, guest: Int) {
            duel.startPlaying()
            played.append(duel.host.current!.id)
            duel.host.progress(play: duel.host.play, score: host)
            duel.guest.progress(play: duel.guest.play, score: guest)
            duel.deliver()
            duel.host.finish(play: duel.host.play, result: .failure)
            duel.guest.finish(play: duel.guest.play, result: .failure)
            duel.deliver()
            duel.advance(duel.host.config.roundResultDuration + 0.01)
        }
        playRound(host: 2, guest: 5)  // guest
        #expect(duel.host.roundIndex == 2)
        playRound(host: 6, guest: 1)  // host
        // Same score and (in this test) the same zero play time: replayed with another game.
        playRound(host: 4, guest: 4)
        #expect(duel.host.roundIndex == 3 && duel.host.attempt == 2)
        #expect(duel.guest.roundIndex == 3 && duel.guest.attempt == 2)
        #expect(played[2] != duel.host.current!.id)
        playRound(host: 1, guest: 2)
        playRound(host: 1, guest: 2)
        #expect(duel.host.phase == .over && duel.guest.phase == .over)
        #expect(duel.host.winner == .guest && duel.guest.winner == .guest)
        #expect(duel.guest.didWin && !duel.host.didWin)
        #expect(duel.guest.myRoundWins == 3 && duel.guest.opponentRoundWins == 1)
    }

    @Test func tugOfWarWinsMoveTheSharedBank() {
        let duel = Duel(DuelSettings(format: .tugOfWar, pack: .puzzle))
        #expect(duel.host.current?.id == duel.guest.current?.id)
        #expect(duel.host.current?.id.pack == .puzzle)
        duel.startPlaying()
        var guestWins = 0
        while duel.guest.phase != .over, guestWins < 20 {
            duel.guest.finish(play: duel.guest.play, result: .success)
            duel.deliver()
            guestWins += 1
            #expect(duel.host.rope == duel.guest.rope)
            #expect(duel.host.rope.side(.host) + duel.host.rope.side(.guest) == TugRope.total)
            duel.guest.advance(by: duel.guest.config.gameResultDuration + 0.01)
            duel.guest.advance(by: duel.guest.config.readyDuration + 0.01)
        }
        #expect(guestWins >= 3)
        #expect(duel.host.winner == .guest && duel.guest.winner == .guest)
        #expect(duel.host.phase == .over)
    }

    @Test func aTugGameThatRunsTooLongIsALoss() {
        let duel = Duel(DuelSettings(format: .tugOfWar))
        duel.startPlaying()
        duel.host.advance(by: TugRules.gameTimeLimit + 0.1)
        #expect(duel.host.phase == .gameResult(.failure))
        #expect(duel.host.rope.side(.host) < TugRope.sideSeconds)
    }

    @Test func theOneLeftBehindWins() {
        let duel = Duel(DuelSettings(format: .showdown))
        duel.startPlaying()
        duel.guest.leave()
        duel.deliver()
        #expect(duel.host.phase == .over && duel.host.winner == .host && duel.host.opponentLeft)
    }

    @Test func aRematchNeedsBoth() {
        let duel = Duel(DuelSettings(format: .tugOfWar))
        duel.startPlaying()
        while duel.host.phase != .over {
            duel.host.finish(play: duel.host.play, result: .success)
            duel.deliver()
            duel.host.advance(by: duel.host.config.gameResultDuration + 0.01)
            duel.host.advance(by: duel.host.config.readyDuration + 0.01)
        }
        duel.host.requestRematch()
        duel.deliver()
        #expect(duel.host.matchNumber == 1 && duel.guest.opponentWantsRematch)
        duel.guest.requestRematch()
        duel.deliver()
        #expect(duel.host.matchNumber == 2 && duel.guest.matchNumber == 2)
        #expect(duel.host.rope == TugRope() && duel.guest.winner == nil)
        #expect(duel.guest.phase == .intro)
    }
}
