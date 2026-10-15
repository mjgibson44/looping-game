import Testing
import Foundation
@testable import LoopingGame

struct RunSessionTests {
    /// Fresh session that has finished its "Ready" beat.
    private func playingSession(seed: UInt64) -> RunSession {
        let session = RunSession(config: RunConfig(recordsStats: false), seed: seed)
        session.advance(by: session.config.readyDuration)
        return session
    }

    @Test func startsWithFrozenReadyBeat() {
        let session = RunSession(config: RunConfig(recordsStats: false), seed: 7)
        #expect(session.phase == .ready)
        session.finish(round: session.round, result: .success)
        #expect(session.score == 0)  // input ignored while frozen
        session.advance(by: session.config.readyDuration / 2)
        #expect(session.timeRemaining == session.config.startingTime)  // clock paused
        session.advance(by: session.config.readyDuration)
        #expect(session.phase == .playing)
    }

    @Test func successAddsRewardAndScore() {
        let session = playingSession(seed: 1)
        let reward = session.current.reward
        session.finish(round: session.round, result: .success)
        #expect(session.score == 1)
        #expect(session.timeRemaining == session.config.startingTime + reward)
        #expect(session.phase == .result(.success, delta: reward))
    }

    @Test func failureCostsTimeWithoutScore() {
        let session = playingSession(seed: 2)
        session.finish(round: session.round, result: .failure)
        #expect(session.score == 0)
        #expect(session.timeRemaining == session.config.startingTime - session.config.failurePenalty)
    }

    @Test func staleRoundIsIgnored() {
        let session = playingSession(seed: 3)
        let staleRound = session.round
        session.finish(round: staleRound, result: .success)
        session.advance(by: 1)  // past the interstitial
        #expect(session.phase == .ready)
        #expect(session.round == staleRound + 1)
        session.advance(by: session.config.readyDuration)
        session.finish(round: staleRound, result: .success)
        #expect(session.score == 1)
    }

    @Test func clockPausesDuringInterstitial() {
        let session = playingSession(seed: 4)
        session.finish(round: session.round, result: .success)
        let before = session.timeRemaining
        session.advance(by: 0.3)
        #expect(session.timeRemaining == before)
    }

    @Test func runEndsWhenTimeRunsOut() {
        let session = playingSession(seed: 5)
        session.advance(by: session.config.startingTime + 1)
        #expect(session.phase == .over)
        #expect(session.timeRemaining == 0)
    }

    @Test func clockPausedDuringReadyBeatBetweenGames() {
        let session = playingSession(seed: 8)
        session.finish(round: session.round, result: .success)
        let banked = session.timeRemaining
        session.advance(by: session.config.interstitialDuration + 0.01)
        #expect(session.phase == .ready)
        session.advance(by: session.config.readyDuration / 2)
        #expect(session.timeRemaining == banked)
    }

    @Test func penaltyCanEndRun() {
        let session = playingSession(seed: 6)
        session.penalize(round: session.round, seconds: 100)
        #expect(session.phase == .over)
    }
}

struct TierTests {
    @Test func thresholds() {
        #expect(Tier.forScore(0) == .one)
        #expect(Tier.forScore(7) == .one)
        #expect(Tier.forScore(8) == .two)
        #expect(Tier.forScore(16) == .three)
        #expect(Tier.forScore(31) == .three)
        #expect(Tier.forScore(32) == .four)
        for tier in Tier.allCases { #expect(Tier(difficulty: tier.difficulty) == tier) }
    }

    @Test func reachingANewTierShowsTheSplashWithTheClockPaused() {
        let session = RunSession(config: RunConfig(recordsStats: false), seed: 11)
        for _ in 0..<8 {
            session.advance(by: session.config.readyDuration)
            session.finish(round: session.round, result: .success)
            session.advance(by: session.config.interstitialDuration + 0.01)
        }
        #expect(session.tier == .two)
        #expect(session.phase == .tierUp(.two))
        let banked = session.timeRemaining
        session.advance(by: session.config.tierUpDuration / 2)
        #expect(session.timeRemaining == banked)
        session.advance(by: session.config.tierUpDuration)
        #expect(session.phase == .ready)
        #expect(session.difficulty == Tier.two.difficulty)
    }
}

struct GameStatsTests {
    @Test func recordsWinsLossesAndAverages() {
        var stats = GameStats()
        #expect(stats.winRate == nil && stats.averageSeconds == nil)
        stats.record(.win, seconds: 6)
        stats.record(.loss, seconds: 10)
        stats.record(.timeout, seconds: 30)
        #expect(stats.plays == 3)
        #expect(stats.winRate == 1.0 / 3.0)
        #expect(stats.averageSeconds == 8)  // timeouts don't count toward time
    }

    @Test func sessionTracksTimeInTheCurrentGame() {
        let session = RunSession(config: RunConfig(recordsStats: false), seed: 9)
        session.advance(by: session.config.readyDuration)  // Ready beat doesn't count
        #expect(session.currentGameElapsed == 0)
        session.advance(by: 2.5)
        #expect(abs(session.currentGameElapsed - 2.5) < 1e-9)
        session.finish(round: session.round, result: .success)
        session.advance(by: session.config.interstitialDuration + 0.01)
        #expect(session.currentGameElapsed == 0)
    }
}

struct GameSelectorTests {
    @Test func everyGamePlaysBeforeRepeatsAndNoBackToBack() {
        var rng = SeededRNG(seed: 42)
        var selector = GameSelector(pool: MiniGameID.allCases)
        var previous: MiniGameID?
        for _ in 0..<20 {
            var seen = Set<MiniGameID>()
            for _ in MiniGameID.allCases {
                let id = selector.next(using: &rng)
                #expect(id != previous)
                seen.insert(id)
                previous = id
            }
            #expect(seen.count == MiniGameID.allCases.count)
        }
    }
}

struct RunHistoryTests {
    private func playingSession(seed: UInt64) -> RunSession {
        let session = RunSession(config: RunConfig(recordsStats: false), seed: seed)
        session.advance(by: session.config.readyDuration)
        return session
    }

    /// Plays the current game for `seconds`, finishes it, and moves on to the next game's playing phase.
    private func play(_ session: RunSession, seconds: TimeInterval, _ result: MiniGameResult) {
        session.advance(by: seconds)
        session.finish(round: session.round, result: result)
        session.advance(by: session.config.interstitialDuration + 0.01)
        if case .tierUp = session.phase { session.advance(by: session.config.tierUpDuration + 0.01) }
        session.advance(by: session.config.readyDuration + 0.01)
    }

    @Test func recordsEachGameWithOutcomeTierAndDuration() {
        let session = playingSession(seed: 21)
        let first = session.current
        play(session, seconds: 4, .success)
        let second = session.current
        play(session, seconds: 6, .failure)

        let rounds = session.history.rounds
        #expect(rounds.count == 2)
        #expect(rounds[0].game == first.id && rounds[0].title == first.title)
        #expect(rounds[0].outcome == .win && rounds[0].tier == .one)
        #expect(abs(rounds[0].seconds - 4) < 1e-9)
        #expect(rounds[1].game == second.id && rounds[1].outcome == .loss)
        #expect(abs(rounds[1].seconds - 6) < 1e-9)
        #expect(abs(rounds[1].startedAt - 4) < 1e-9)  // pauses between games don't count
        #expect(rounds[1].bankAfter == session.timeRemaining)
    }

    @Test func bankSamplesTraceTheTimeBank() {
        let session = playingSession(seed: 22)
        let start = session.config.startingTime
        let reward = session.current.reward
        play(session, seconds: 5, .success)
        session.advance(by: 2)
        session.penalize(round: session.round, seconds: 1)

        let samples = session.history.bankSamples.map { [$0.playTime, $0.bank] }
        #expect(samples == [
            [0, start],
            [5, start - 5], [5, start - 5 + reward],  // win
            [7, start - 7 + reward], [7, start - 8 + reward],  // penalty
        ])
    }

    @Test func runningOutMidGameRecordsATimeoutAndEndsAtZero() {
        let session = playingSession(seed: 23)
        play(session, seconds: 3, .success)
        session.advance(by: 1000)
        #expect(session.phase == .over)
        let last = session.history.rounds.last
        #expect(session.history.rounds.count == 2)
        #expect(last?.outcome == .timeout)
        #expect(last?.bankAfter == 0)
        // The history stops exactly when the bank hit zero.
        #expect(abs(session.history.playTime - (3 + session.history.rounds[0].bankAfter)) < 1e-9)
        #expect(session.history.bankSamples.last?.bank == 0)
        #expect(session.history.bankSamples.last?.playTime == session.history.playTime)
    }

    @Test func aLossThatEmptiesTheBankIsRecordedOnce() {
        let session = RunSession(config: RunConfig(startingTime: 2, recordsStats: false), seed: 24)
        session.advance(by: session.config.readyDuration)
        session.finish(round: session.round, result: .failure)
        #expect(session.phase == .over)
        #expect(session.history.rounds.map(\.outcome) == [.loss])
        #expect(session.history.bankSamples.map(\.bank) == [2, 2, 0])
    }

    @Test func groupsGamesByTier() {
        let session = playingSession(seed: 25)
        for _ in 0..<9 { play(session, seconds: 1, .success) }
        let history = session.history
        #expect(history.tiersPlayed == [.one, .two])
        #expect(history.rounds.filter { $0.tier == .one }.count == 8)
        #expect(history.rounds.last?.tier == .two)
        #expect(history.tierStarts.map(\.tier) == [.two])
        #expect(abs(history.tierStarts[0].playTime - 8) < 1e-9)
    }
}
