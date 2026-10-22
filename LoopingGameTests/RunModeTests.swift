import Testing
import Foundation
@testable import LoopingGame

struct RunModeTests {
    @Test func everyModeHasItsOwnBoardAndBest() {
        #expect(RunMode.all.map(\.title) == ["Classic Timed", "Classic Lives", "Expert Timed", "Expert Lives"])
        #expect(Set(RunMode.all.map(GameCenter.leaderboardID(for:))).count == 4)
        #expect(Set(RunMode.all.map(HighScoreStore.key(for:))).count == 4)
        // The original mode keeps its scores, and the others keep the boards they had as All-pack modes.
        #expect(GameCenter.leaderboardID(for: .standard) == "com.mgibson.loopinggame.streak.v3")
        #expect(HighScoreStore.key(for: .standard) == "bestScore")
        #expect(GameCenter.leaderboardID(for: RunMode(style: .lives, difficulty: .expert))
                == "com.mgibson.loopinggame.all.lives.expert")
        #expect(HighScoreStore.key(for: RunMode(difficulty: .expert)) == "bestScore.all.timed.expert")
    }

    @Test func aRunPlaysEveryGame() {
        #expect(RunConfig().games == MiniGameID.allCases)
    }

    @Test func expertStartsAtTierFourWithTheSameGaps() {
        let session = RunSession(config: RunConfig(mode: RunMode(difficulty: .expert), maxBank: 10_000, recordsStats: false), seed: 4)
        #expect(session.tier == .four)
        #expect(session.difficulty == Tier.four.difficulty)
        #expect(session.context().difficulty == Tier.four.difficulty)
        // Tier 5 is 14 wins on, as it is from tier 4 in Classic.
        for _ in 0..<14 {
            session.advance(by: session.config.readyDuration + 0.01)
            session.finish(round: session.round, result: .success)
            session.advance(by: session.config.interstitialDuration + 0.01)
        }
        #expect(session.tier == .five)
        #expect(session.phase == .tierUp(.five))
        #expect(session.history.tierStarts.isEmpty, "no tier line at the start")
    }
}

struct LivesTests {
    private func session(seed: UInt64) -> RunSession {
        let session = RunSession(config: RunConfig(mode: RunMode(style: .lives), recordsStats: false), seed: seed)
        session.advance(by: session.config.readyDuration + 0.01)
        return session
    }

    private func play(_ session: RunSession, _ result: MiniGameResult) {
        session.finish(round: session.round, result: result)
        guard session.phase != .over else { return }
        session.advance(by: session.config.interstitialDuration + 0.01)
        if case .tierUp = session.phase { session.advance(by: session.config.tierUpDuration + 0.01) }
        session.advance(by: session.config.readyDuration + 0.01)
    }

    @Test func thereIsNoClock() {
        let session = session(seed: 1)
        session.advance(by: 500)
        #expect(session.phase == .playing)
        #expect(!session.isSuddenDeath)
        #expect(abs(session.currentGameElapsed - 500) < 1e-9, "the game's time still counts for stats")
        session.penalize(round: session.round, seconds: 100)
        session.context().bonus(5)
        #expect(session.phase == .playing)
        #expect(session.timeRemaining == session.config.startingTime)
        session.finish(round: session.round, result: .success)
        #expect(session.phase == .result(.success, delta: 0))
        #expect(session.lastRound.gameBonus == 0)
    }

    @Test func eachLossCostsALifeAndTheThirdEndsTheRun() {
        let session = session(seed: 2)
        #expect(session.lives == 3)
        play(session, .success)
        play(session, .failure)
        #expect(session.lives == 2)
        #expect(session.winsInARow == 0)
        play(session, .failure)
        #expect(session.lives == 1)
        #expect(session.phase == .playing)
        play(session, .failure)
        #expect(session.phase == .over)
        #expect(session.lives == 0)
        #expect(session.score == 1)
        #expect(session.history.rounds.map(\.outcome) == [.win, .loss, .loss, .loss])
    }

    @Test func tenWinsInARowWinALifeBackUpToThree() {
        let session = session(seed: 3)
        play(session, .failure)
        #expect(session.lives == 2)
        for _ in 0..<9 { play(session, .success) }
        #expect(session.lives == 2)
        session.finish(round: session.round, result: .success)
        #expect(session.lives == 3)
        #expect(session.lastRound.streakStep == 10)
        #expect(session.lastRound.gainedLife)
        session.advance(by: session.config.interstitialDuration + 0.01)
        if case .tierUp = session.phase { session.advance(by: session.config.tierUpDuration + 0.01) }
        session.advance(by: session.config.readyDuration + 0.01)
        // With every life left, the next ten in a row win nothing more.
        for _ in 0..<9 { play(session, .success) }
        session.finish(round: session.round, result: .success)
        #expect(session.lives == 3)
        #expect(session.lastRound.streakStep == 20)
        #expect(!session.lastRound.gainedLife)
    }
}

struct RunModeStorageTests {
    @Test func savedModesStillDecode() throws {
        let old = #"{"pack":"puzzle","style":"lives","difficulty":"expert","game":"stacker"}"#
        let mode = try JSONDecoder().decode(RunMode.self, from: Data(old.utf8))
        #expect(mode == RunMode(style: .lives, difficulty: .expert))
        let unknown = #"{"pack":"puzzle","style":"duel","difficulty":"expert","game":"nope"}"#
        #expect(try JSONDecoder().decode(RunMode.self, from: Data(unknown.utf8)).style == .timed)
    }

    @Test func rulesFollowTheMode() {
        #expect(RunMode.standard.rules == .standard)
        #expect(RunMode(difficulty: .expert).rules == MiniGameRules(expert: true))
        #expect(RunMode(style: .lives).rules == MiniGameRules(bonuses: false))
        #expect(RunMode(style: .lives, difficulty: .expert).rules == MiniGameRules(bonuses: false, hardcore: true, expert: true))
    }

    @Test func livesRunIgnoresBonuses() {
        let session = RunSession(config: RunConfig(mode: RunMode(style: .lives), recordsStats: false), seed: 8)
        session.advance(by: session.config.readyDuration + 0.01)
        session.context().bonus(5)
        session.finish(round: session.round, result: .success)
        #expect(session.lastRound.gameBonus == 0)
    }

    /// Runs from the retired Infinite style and Puzzle and Agility packs leave the log rather than
    /// turning into Timed or all-games runs.
    @Test func runLogDropsRetiredRuns() throws {
        let json = #"""
        {"recent":[
          {"score":7,"games":9,"date":0,"mode":{"pack":"all","style":"timed","difficulty":"classic"}},
          {"score":40,"games":1,"date":1,"mode":{"pack":"all","style":"infinite","difficulty":"classic","game":"ski"}},
          {"score":12,"games":15,"date":2,"mode":{"pack":"puzzle","style":"lives","difficulty":"expert"}},
          {"score":5,"games":6,"date":3,"mode":{"style":"lives","difficulty":"expert"}},
          {"score":3,"games":4,"date":4}
        ],"totalRuns":5,"totalGames":35}
        """#
        let log = try JSONDecoder().decode(RunLog.self, from: Data(json.utf8))
        #expect(log.recent.map(\.score) == [7, 5, 3])
        #expect(log.recent.map(\.runMode) == [.standard, RunMode(style: .lives, difficulty: .expert), .standard])
        #expect(log.totalRuns == 5)
    }
}
