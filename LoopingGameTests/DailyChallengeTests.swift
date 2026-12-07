import Testing
import Foundation
@testable import LoopingGame

struct RunLevelTests {
    @Test func levelsUpToSixAreTheTiers() {
        for tier in Tier.allCases {
            let level = RunLevel(tier)
            #expect(level.number == tier.rawValue)
            #expect(level.tier == tier && level.over == 0 && level.speed == 1)
            #expect(level.rewardScale == tier.rewardScale)
            #expect(level.failurePenalty == tier.failurePenalty)
        }
    }

    @Test func pastSixEveryStepIsFasterPaysNoMoreAndCostsMore() {
        var previous = RunLevel(.six)
        for number in 7...RunLevel.top {
            let level = RunLevel(number)
            #expect(level.tier == .six)
            #expect(level.speed > previous.speed)
            #expect(level.rewardScale <= previous.rewardScale)
            #expect(level.failurePenalty > previous.failurePenalty)
            previous = level
        }
        #expect(RunLevel(99).number == RunLevel.top)
        #expect(RunLevel(0).number == 1)
    }

    /// A fixed-length game is at most `reward - 3` seconds long, and past tier 6 it runs faster.
    @Test func aWinStillAddsMoreTimeThanAFixedLengthGameTook() {
        for number in 7...RunLevel.top {
            let level = RunLevel(number)
            for game in MiniGameRegistry.all {
                #expect(level.reward(game.reward) > (game.reward - 3) / level.speed, "\(game.title) at level \(number)")
            }
        }
    }
}

struct DailyChallengeTests {
    private let day = DailyDay(year: 2026, month: 12, day: 7)

    private func emptyDefaults() -> UserDefaults {
        let name = "daily-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    /// Plays the game on screen and moves on to the next one's Ready beat.
    private func play(_ session: RunSession, _ result: MiniGameResult) {
        if session.phase == .ready { session.advance(by: session.config.readyDuration + 0.01) }
        session.finish(round: session.round, result: result)
        session.advance(by: session.config.interstitialDuration + 0.01)
        if case .tierUp = session.phase { session.advance(by: session.config.tierUpDuration + 0.01) }
    }

    private func session(_ kind: DailyKind, seed: UInt64 = 1) -> RunSession {
        var config = RunConfig(maxBank: 1000, recordsStats: false)
        config.daily = DailyChallenge(kind: kind, day: day)
        return RunSession(config: config, seed: seed)
    }

    @Test func daysAreNumberedFromTheFirstOfDecember() {
        #expect(DailyDay(year: 2026, month: 12, day: 1).number == 1)
        #expect(day.number == 7)
        #expect(DailyDay(year: 2027, month: 1, day: 1).number == 32)
        #expect(day.key == "2026-12-07")
        #expect(DailyChallenge(kind: .psycho, day: day).title == "Psycho #7")
    }

    @Test func theDayIsThePlayersOwnDate() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Pacific/Auckland")!
        // 11:30 UTC on the 7th is already the 8th in Auckland.
        let date = ISO8601DateFormatter().date(from: "2026-12-07T11:30:00Z")!
        #expect(DailyDay(date: date, calendar: calendar) == DailyDay(year: 2026, month: 12, day: 8))
    }

    @Test func eachDayAndKindHasItsOwnGames() {
        let regular = DailyChallenge(kind: .regular, day: day)
        #expect(regular.seed == DailyChallenge(kind: .regular, day: day).seed)
        #expect(regular.seed != DailyChallenge(kind: .psycho, day: day).seed)
        #expect(regular.seed != DailyChallenge(kind: .regular, day: DailyDay(year: 2026, month: 12, day: 8)).seed)
    }

    @Test func everyoneGetsTheSameGamesAndLayouts() {
        for kind in DailyKind.allCases {
            let a = session(kind, seed: 1)
            let b = session(kind, seed: 2)
            var games: [MiniGameID] = []
            for round in 0..<12 {
                #expect(a.current.id == b.current.id)
                #expect(a.roundSeed == b.roundSeed)
                games.append(a.current.id)
                // One wins where the other loses: what comes next doesn't depend on how it went.
                play(a, .success)
                play(b, round % 3 == 0 ? .failure : .success)
            }
            #expect(games == DailyChallenge(kind: kind, day: day).games(12))
        }
    }

    @Test func regularStartsAtTierThreeAndStopsAtSix() {
        let kind = DailyKind.regular
        #expect(kind.level(score: 0).number == 3)
        #expect(kind.level(score: 7).number == 3)
        #expect(kind.level(score: 8).number == 4)
        #expect(kind.level(score: 24).number == 6)
        #expect(kind.level(score: 200).number == 6)
        #expect(kind.level(score: 200).speed == 1)
        let run = session(.regular)
        #expect(run.tier == .three)
        #expect(run.context().rules == MiniGameRules())
    }

    @Test func psychoStartsAtTierSixAndGoesPastIt() {
        let kind = DailyKind.psycho
        #expect(kind.level(score: 0).number == 6)
        #expect(kind.level(score: 4).number == 6)
        #expect(kind.level(score: 5).number == 7)
        #expect(kind.level(score: 1000).number == RunLevel.top)

        let run = session(.psycho)
        #expect(run.level.number == 6 && run.tier == .six)
        #expect(run.context().rules.expert)
        for _ in 0..<4 { play(run, .success) }
        run.advance(by: run.config.readyDuration + 0.01)
        run.finish(round: run.round, result: .success)
        #expect(run.level.number == 7)
        run.advance(by: run.config.interstitialDuration + 0.01)
        // The games keep tier 6's settings, so the splash's tier is still 6; the card shows the level.
        #expect(run.phase == .tierUp(.six))
        run.advance(by: run.config.tierUpDuration + 0.01)
        #expect(run.phase == .ready)
        #expect(run.difficulty == Tier.six.difficulty)
        #expect(run.level.speed > 1)
        #expect(run.currentReward == RunLevel(7).reward(run.current.reward))
        #expect(run.currentPenalty == Tier.six.failurePenalty + 1)
        // Each game is logged at the level it was played at.
        #expect(run.history.rounds.map(\.level) == [6, 6, 6, 6, 6])
        play(run, .failure)
        #expect(run.history.rounds.last?.level == 7)
        #expect(run.history.levelsPlayed == [6, 7])
    }

    @Test func aDayHasThreeTriesAndKeepsTheBest() {
        let defaults = emptyDefaults()
        let challenge = DailyChallenge(kind: .regular, day: day)
        #expect(DailyStore.triesLeft(challenge, today: day, in: defaults) == 3)
        for _ in 0..<3 { #expect(DailyStore.beginTry(challenge, today: day, in: defaults)) }
        #expect(!DailyStore.beginTry(challenge, today: day, in: defaults))
        #expect(DailyStore.triesLeft(challenge, today: day, in: defaults) == 0)
        #expect(DailyStore.record(12, for: challenge, in: defaults))
        #expect(!DailyStore.record(9, for: challenge, in: defaults))
        #expect(DailyStore.record(for: challenge, in: defaults).best == 12)
        // The other challenge has its own tries.
        #expect(DailyStore.triesLeft(DailyChallenge(kind: .psycho, day: day), today: day, in: defaults) == 3)
    }

    @Test func aNewDayStartsClean() {
        let defaults = emptyDefaults()
        let challenge = DailyChallenge(kind: .regular, day: day)
        for _ in 0..<3 { DailyStore.beginTry(challenge, today: day, in: defaults) }
        DailyStore.record(12, for: challenge, in: defaults)

        let tomorrow = DailyDay(year: 2026, month: 12, day: 8)
        let next = DailyChallenge(kind: .regular, day: tomorrow)
        #expect(DailyStore.triesLeft(next, today: tomorrow, in: defaults) == 3)
        #expect(DailyStore.record(for: next, in: defaults).best == 0)
        #expect(DailyStore.allTimeBest(.regular, in: defaults) == 12)
        // Yesterday's challenge can't be played today.
        #expect(DailyStore.triesLeft(challenge, today: tomorrow, in: defaults) == 0)
        #expect(!DailyStore.beginTry(challenge, today: tomorrow, in: defaults))
    }
}
