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
        let reward = session.currentReward
        session.finish(round: session.round, result: .success)
        #expect(session.score == 1)
        #expect(session.timeRemaining == session.config.startingTime + reward)
        #expect(session.phase == .result(.success, delta: reward))
    }

    @Test func failureCostsTimeWithoutScore() {
        let session = playingSession(seed: 2)
        session.finish(round: session.round, result: .failure)
        #expect(session.score == 0)
        #expect(session.timeRemaining == session.config.startingTime - Tier.one.failurePenalty)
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

    @Test func runningOutMidGameStartsSuddenDeath() {
        let session = playingSession(seed: 5)
        session.advance(by: session.config.startingTime + 1)
        #expect(session.isSuddenDeath)
        #expect(session.phase == .playing, "the game on screen carries on")
        #expect(session.timeRemaining == 0)
        #expect(session.suddenDeathTimeLeft == session.currentReward - 1, "the step's leftover second counts")
    }

    @Test func eachSuddenDeathGameMustBeWonWithinItsReward() {
        let session = playingSession(seed: 16)
        session.advance(by: session.config.startingTime)
        #expect(session.suddenDeathTimeLeft == session.currentReward)
        session.advance(by: session.currentReward / 2)
        session.finish(round: session.round, result: .success)
        session.advance(by: session.config.interstitialDuration + 0.01)
        session.advance(by: session.config.readyDuration + 0.01)
        #expect(session.suddenDeathTimeLeft == session.currentReward, "the next game gets a full limit")
        session.advance(by: session.currentReward + 1)
        #expect(session.phase == .over)
        #expect(session.history.rounds.map(\.outcome) == [.win, .timeout])
        #expect(session.history.bankSamples.last?.playTime == session.history.playTime)
    }

    @Test func suddenDeathWinsScoreButAddNoTime() {
        let session = playingSession(seed: 13)
        session.advance(by: session.config.startingTime)
        #expect(session.isSuddenDeath)
        session.context().bonus(5)
        session.finish(round: session.round, result: .success)
        #expect(session.score == 1)
        #expect(session.timeRemaining == 0)
        #expect(session.phase == .result(.success, delta: 0))
        #expect(session.lastRound == RunSession.RoundSummary(), "no game or streak bonus")
        session.advance(by: session.config.interstitialDuration + 0.01)
        session.advance(by: session.config.readyDuration + 0.01)
        #expect(session.phase == .playing && session.isSuddenDeath)
        session.penalize(round: session.round, seconds: 3)
        #expect(session.phase == .playing, "a penalty can't end the run")
    }

    @Test func aSuddenDeathLossEndsTheRun() {
        let session = playingSession(seed: 14)
        session.advance(by: session.config.startingTime)
        session.finish(round: session.round, result: .success)
        session.advance(by: session.config.interstitialDuration + 0.01)
        session.advance(by: session.config.readyDuration + 0.01)
        session.finish(round: session.round, result: .failure)
        #expect(session.phase == .over)
        #expect(session.score == 1)
        #expect(session.history.rounds.map(\.outcome) == [.win, .loss])
        #expect(session.history.suddenDeathWins == 1)
    }

    @Test func aLossThatEmptiesTheBankStillEndsTheRun() {
        let session = RunSession(config: RunConfig(startingTime: 5, recordsStats: false), seed: 15)
        session.advance(by: session.config.readyDuration)
        session.finish(round: session.round, result: .failure)
        #expect(session.phase == .over)
        #expect(!session.isSuddenDeath)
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

    @Test func theBankIsCapped() {
        let session = RunSession(config: RunConfig(startingTime: 85, maxBank: 90, recordsStats: false), seed: 12)
        session.advance(by: session.config.readyDuration)
        #expect(session.currentReward > 5)
        session.finish(round: session.round, result: .success)
        #expect(session.timeRemaining == 90)
        #expect(session.history.bankSamples.last?.bank == 90)
    }

    @Test func aPenaltyThatEmptiesTheBankStartsSuddenDeath() {
        let session = playingSession(seed: 6)
        session.penalize(round: session.round, seconds: 100)
        #expect(session.isSuddenDeath)
        #expect(session.phase == .playing)
        #expect(session.timeRemaining == 0)
    }
}

struct TierTests {
    @Test func thresholds() {
        #expect(Tier.forScore(0) == .one)
        #expect(Tier.forScore(7) == .one)
        #expect(Tier.forScore(8) == .two)
        #expect(Tier.forScore(17) == .two)
        #expect(Tier.forScore(18) == .three)
        #expect(Tier.forScore(29) == .three)
        #expect(Tier.forScore(30) == .four)
        #expect(Tier.forScore(44) == .five)
        #expect(Tier.forScore(59) == .five)
        #expect(Tier.forScore(60) == .six)
        #expect(Tier.forScore(500) == .six)
        for tier in Tier.allCases { #expect(Tier(difficulty: tier.difficulty) == tier) }
    }

    @Test func lossesCostMoreAndWinsPayLessAsTheTiersGoUp() {
        let tiers = Tier.allCases
        #expect(tiers.map(\.failurePenalty) == [8, 9, 10, 11, 12, 13])
        for (easier, harder) in zip(tiers, tiers.dropFirst()) {
            #expect(harder.rewardScale < easier.rewardScale)
        }
        #expect(Tier.one.reward(9) == 9)
        #expect(Tier.six.reward(10) == 8)
        // A fixed-length game lasts at most `reward - 3` seconds; a win still adds more than that.
        for tier in tiers {
            for game in MiniGameRegistry.all {
                #expect(tier.reward(game.reward) > game.reward - 3, "\(game.title) at tier \(tier.rawValue)")
            }
        }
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

struct BonusTests {
    /// The bank cap is lifted so the bonuses can be counted.
    private func playingSession(seed: UInt64) -> RunSession {
        let session = RunSession(config: RunConfig(maxBank: 1000, recordsStats: false), seed: seed)
        session.advance(by: session.config.readyDuration)
        return session
    }

    private func win(_ session: RunSession) {
        session.finish(round: session.round, result: .success)
        session.advance(by: session.config.interstitialDuration + 0.01)
        if case .tierUp = session.phase { session.advance(by: session.config.tierUpDuration + 0.01) }
        session.advance(by: session.config.readyDuration + 0.01)
    }

    @Test func gameBonusIsPaidWithTheWin() {
        let session = playingSession(seed: 31)
        let start = session.timeRemaining
        session.context().bonus(4)
        #expect(session.timeRemaining == start, "held until the game is won")
        #expect(session.phase == .playing)
        let reward = session.currentReward
        session.finish(round: session.round, result: .success)
        #expect(session.lastRound.gameBonus == 4)
        #expect(session.timeRemaining == start + 4 + reward)
    }

    @Test func losingForfeitsTheGameBonus() {
        let session = playingSession(seed: 34)
        let start = session.timeRemaining
        session.context().bonus(4)
        session.finish(round: session.round, result: .failure)
        #expect(session.lastRound.gameBonus == 0)
        #expect(session.timeRemaining == start - Tier.one.failurePenalty)
    }

    @Test func bonusFromAStaleRoundIsIgnored() {
        let session = playingSession(seed: 32)
        let stale = session.context()
        win(session)
        let before = session.timeRemaining
        stale.bonus(5)
        #expect(session.timeRemaining == before)
        #expect(session.lastRound.gameBonus == 0)
    }

    @Test func everyFiveWinsInARowAddsAStackingBonus() {
        let session = playingSession(seed: 33)
        let every = session.config.streakBonusEvery
        let seconds = session.config.streakBonusSeconds
        for _ in 0..<(every - 1) { win(session) }
        var before = session.timeRemaining
        var reward = session.currentReward
        session.finish(round: session.round, result: .success)
        #expect(session.lastRound.streakStep == every)
        #expect(session.timeRemaining == before + reward + seconds)
        session.advance(by: session.config.interstitialDuration + 0.01)
        session.advance(by: session.config.readyDuration + 0.01)

        for _ in 0..<(every - 1) { win(session) }
        before = session.timeRemaining
        reward = session.currentReward
        session.finish(round: session.round, result: .success)
        #expect(session.lastRound.streakStep == every * 2)
        #expect(session.timeRemaining == before + reward + 2 * seconds)  // stacks
    }

    @Test func aLossResetsTheWinsInARow() {
        let session = playingSession(seed: 34)
        for _ in 0..<4 { win(session) }
        #expect(session.winsInARow == 4)
        session.finish(round: session.round, result: .failure)
        #expect(session.winsInARow == 0)
        #expect(session.score == 4)
        session.advance(by: session.config.interstitialDuration + 0.01)
        session.advance(by: session.config.readyDuration + 0.01)
        win(session)
        #expect(session.lastRound.streakStep == nil)
    }
}

struct RunLogTests {
    @Test func keepsTheLastHundredRunsAndTotals() {
        var log = RunLog()
        for score in 0..<150 { log.record(.init(score: score, games: 2, date: .distantPast)) }
        #expect(log.recent.count == RunLog.limit)
        #expect(log.recent.first?.score == 50)
        #expect(log.totalRuns == 150)
        #expect(log.totalGames == 300)
    }
}

struct RotationSavingTests {
    /// SwiftUI can build a view (and so a run) more than once; only a game that actually starts
    /// counts as played in the cycle.
    @Test func onlyGamesThatStartUseUpTheCycle() {
        let defaults = UserDefaults.standard
        let keys = ["rotation.played", "rotation.last"]
        let saved = keys.map { defaults.object(forKey: $0) }
        defer { for (key, value) in zip(keys, saved) { defaults.set(value, forKey: key) } }
        keys.forEach { defaults.removeObject(forKey: $0) }

        for seed in UInt64(1)...5 { _ = RunSession(config: RunConfig(), seed: seed) }
        #expect(RotationStore.load(pool: MiniGameID.allCases).played.isEmpty, "thrown-away runs use up nothing")

        let session = RunSession(config: RunConfig(), seed: 6)
        session.advance(by: session.config.readyDuration + 0.01)
        #expect(session.phase == .playing)
        #expect(RotationStore.load(pool: MiniGameID.allCases).played == [session.current.id])
    }
}

struct GameSelectorTests {
    @Test func aCycleCarriesOverFromWhereItLeftOff() {
        var rng = SeededRNG(seed: 7)
        var first = GameSelector(pool: MiniGameID.allCases)
        var seen = Set<MiniGameID>()
        for _ in 0..<5 { seen.insert(first.next(using: &rng)) }
        // A new run restored from the saved state finishes the same cycle before repeating.
        var second = GameSelector(pool: MiniGameID.allCases, played: first.played, last: first.last)
        for _ in 0..<(MiniGameID.allCases.count - 5) {
            let id = second.next(using: &rng)
            #expect(!seen.contains(id))
            seen.insert(id)
        }
        #expect(seen.count == MiniGameID.allCases.count)
    }

    /// A run that picks up near the end of the saved cycle still plays every game once before it
    /// repeats any, then every game a second time, each pass in a new order.
    @Test func aRunPlaysEveryGameOnceBeforeAnyRepeats() {
        let all = MiniGameID.allCases
        for seed in UInt64(0)..<50 {
            var rng = SeededRNG(seed: seed)
            let leftOver = Array(all.shuffled(using: &rng).prefix(3))
            var selector = GameSelector(pool: all, played: Set(all).subtracting(leftOver), last: nil)
            let firstPass = (0..<all.count).map { _ in selector.next(using: &rng) }
            #expect(Set(firstPass).count == all.count, "seed \(seed): a game repeated in the first pass")
            #expect(Set(firstPass.prefix(3)) == Set(leftOver), "the games the last run didn't reach come first")
            let secondPass = (0..<all.count).map { _ in selector.next(using: &rng) }
            #expect(Set(secondPass).count == all.count, "seed \(seed): a game repeated in the second pass")
            #expect(secondPass.first != firstPass.last)
            #expect(secondPass != firstPass)
        }
    }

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
        let reward = session.currentReward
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

    @Test func suddenDeathHoldsTheBankAtZeroWhilePlayTimeRuns() {
        let session = playingSession(seed: 23)
        play(session, seconds: 3, .success)
        let bank = session.history.rounds[0].bankAfter
        let extra = session.currentReward / 2
        session.advance(by: bank + extra)
        // Sudden death starts exactly when the bank hit zero.
        #expect(session.history.suddenDeathStart.map { abs($0 - (3 + bank)) < 1e-9 } == true)
        #expect(abs(session.history.playTime - (3 + bank + extra)) < 1e-9)
        session.finish(round: session.round, result: .failure)
        #expect(session.phase == .over)
        #expect(session.history.rounds.last?.outcome == .loss)
        #expect(abs(session.history.rounds.last!.seconds - (bank + extra)) < 1e-9)
        let tail = session.history.bankSamples.suffix(2).map { [$0.playTime, $0.bank] }
        #expect(tail.map { $0[1] } == [0, 0], "flat at zero through sudden death")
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
        #expect(history.scoreMarks.map(\.score) == Array(0...9))
        #expect(history.scoreMarks[3].playTime == 3)
    }
}
