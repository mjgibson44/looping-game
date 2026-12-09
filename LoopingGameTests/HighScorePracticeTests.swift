import Testing
import Foundation
@testable import LoopingGame

/// Practice's High score: one game over and over on the Timed clock, a tier harder every 3 wins.
@Suite(.serialized)
struct HighScorePracticeTests {
    private func win(_ session: RunSession) {
        session.advance(by: session.config.readyDuration + 0.01)
        session.finish(round: session.round, result: .success)
        session.advance(by: session.config.interstitialDuration + 0.01)
        if case .tierUp = session.phase { session.advance(by: session.config.tierUpDuration + 0.01) }
    }

    @Test func climbsATierEveryThreeWinsUpToTwelve() {
        #expect(HighScorePractice.level(score: 0).number == 1)
        #expect(HighScorePractice.level(score: 2).number == 1)
        #expect(HighScorePractice.level(score: 3).number == 2)
        #expect(HighScorePractice.level(score: 6).number == 3)
        #expect(HighScorePractice.level(score: 15).number == 6)
        #expect(HighScorePractice.level(score: 18).number == 7)
        #expect(HighScorePractice.level(score: 18).tier == .six)
        #expect(HighScorePractice.level(score: 18).speed > 1)
        #expect(HighScorePractice.level(score: 33).number == 12)
        #expect(HighScorePractice.level(score: 200).number == 12)
    }

    @Test func playsOnlyTheChosenGameOnTheClock() {
        var config = RunConfig.highScore(.stacker)
        config.recordsStats = false
        let session = RunSession(config: config, seed: 3)
        #expect(!session.usesLives)
        #expect(session.config.rules == MiniGameRules.standard)
        for _ in 0..<7 {
            #expect(session.current.id == .stacker)
            win(session)
        }
        #expect(session.current.id == .stacker)
        #expect(session.tier == .three)
    }

    @Test func showsTheSplashOnTheThirdWin() {
        var config = RunConfig.highScore(.cubeCount)
        config.recordsStats = false
        let session = RunSession(config: config, seed: 5)
        for _ in 0..<2 { win(session) }
        session.advance(by: session.config.readyDuration + 0.01)
        session.finish(round: session.round, result: .success)
        session.advance(by: session.config.interstitialDuration + 0.01)
        #expect(session.phase == .tierUp(.two))
    }

    @Test func keepsTheBestForTheGameAloneAndNotTheModes() {
        let game = MiniGameID.numberOrder
        let key = PracticeBestStore.key(for: game)
        let saved = UserDefaults.standard.object(forKey: key)
        let modeBest = HighScoreStore.best(for: .standard)
        defer { UserDefaults.standard.set(saved, forKey: key) }
        UserDefaults.standard.removeObject(forKey: key)

        let session = RunSession(config: .highScore(game), seed: 9)
        win(session)
        win(session)
        session.advance(by: session.config.readyDuration + 0.01)
        session.advance(by: 10_000)  // the bank and then sudden death run out
        #expect(session.phase == .over)
        #expect(session.isNewBest)
        #expect(PracticeBestStore.best(for: game) == 2)
        #expect(HighScoreStore.best(for: .standard) == modeBest)

        let worse = RunSession(config: .highScore(game), seed: 10)
        worse.advance(by: worse.config.readyDuration + 0.01)
        worse.advance(by: 10_000)
        #expect(!worse.isNewBest)
        #expect(PracticeBestStore.best(for: game) == 2)
    }
}

extension HighScorePracticeTests {
    @Test func leavingPartWayKeepsTheScore() {
        let game = MiniGameID.gridMath
        let key = PracticeBestStore.key(for: game)
        let saved = UserDefaults.standard.object(forKey: key)
        defer { UserDefaults.standard.set(saved, forKey: key) }
        UserDefaults.standard.removeObject(forKey: key)

        let session = RunSession(config: .highScore(game), seed: 12)
        win(session)
        session.abandon()
        #expect(PracticeBestStore.best(for: game) == 1)
    }
}
