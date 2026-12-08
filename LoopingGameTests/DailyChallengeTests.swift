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
        config.play(DailyChallenge(kind: kind, day: day))
        return RunSession(config: config, seed: seed)
    }

    @Test func daysAreNumberedFromTheFirstOfDecember() {
        #expect(DailyDay(year: 2026, month: 12, day: 1).number == 1)
        #expect(day.number == 7)
        #expect(DailyDay(year: 2027, month: 1, day: 1).number == 32)
        #expect(day.key == "2026-12-07")
        #expect(DailyChallenge(kind: .expert, day: day).title == "Daily Expert #7")
    }

    @Test func theDayChangesAtMidnightPacificForEveryone() {
        func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }
        // Midnight Pacific Standard Time is 08:00 UTC, wherever the player is.
        #expect(DailyDay(date: date("2026-12-08T07:59:00Z")) == DailyDay(year: 2026, month: 12, day: 7))
        #expect(DailyDay(date: date("2026-12-08T08:00:00Z")) == DailyDay(year: 2026, month: 12, day: 8))
        // A fixed offset: still 08:00 UTC in summer.
        #expect(DailyDay(date: date("2027-07-01T07:59:00Z")) == DailyDay(year: 2027, month: 6, day: 30))
        #expect(DailyDay.nextStart(after: date("2026-12-07T16:34:00Z")) == date("2026-12-08T08:00:00Z"))
        #expect(DailyDay.nextStart(after: date("2026-12-08T08:00:00Z")) == date("2026-12-09T08:00:00Z"))
        #expect(DailySetupView.countdown(from: date("2026-12-07T16:34:00Z")) == "15h 26m")
        #expect(DailySetupView.countdown(from: date("2026-12-08T07:59:30Z")) == "1m")
    }

    @Test func eachDailyHasItsOwnBoard() {
        #expect(GameCenter.leaderboardID(for: DailyKind.classic) == "com.mgibson.loopinggame.daily.classic")
        #expect(GameCenter.leaderboardID(for: DailyKind.expert) == "com.mgibson.loopinggame.daily.expert")
        #expect(GameCenter.leaderboardID(for: DailyKind.marathon) == "com.mgibson.loopinggame.daily.marathon")
        #expect(GameCenter.leaderboardID(for: DailyKind.gauntlet) == "com.mgibson.loopinggame.daily.gauntlet")
        let ids = GameCenter.Leaderboard.runs.map(\.id) + GameCenter.Leaderboard.dailies.map(\.id)
        #expect(Set(ids).count == ids.count)
    }

    @Test func eachDayAndKindHasItsOwnGames() {
        let classic = DailyChallenge(kind: .classic, day: day)
        #expect(classic.seed == DailyChallenge(kind: .classic, day: day).seed)
        #expect(classic.seed != DailyChallenge(kind: .expert, day: day).seed)
        #expect(classic.seed != DailyChallenge(kind: .classic, day: DailyDay(year: 2026, month: 12, day: 8)).seed)
    }

    @Test func everyoneGetsTheSameGamesAndLayouts() {
        for kind in DailyKind.allCases {
            let a = session(kind, seed: 1)
            let b = session(kind, seed: 2)
            var games: [MiniGameID] = []
            // One loses where the other wins (where a loss doesn't end the run): what comes next
            // doesn't depend on how it went.
            let losses: Set<Int> = kind.isOneLife ? [] : [3, 7]
            for round in 0..<12 {
                #expect(a.current.id == b.current.id)
                #expect(a.roundSeed == b.roundSeed)
                games.append(a.current.id)
                play(a, .success)
                play(b, losses.contains(round) ? .failure : .success)
            }
            #expect(games == DailyChallenge(kind: kind, day: day).games(12))
        }
    }

    @Test func classicStartsAtTierOneAndClimbsLikeASoloRun() {
        let kind = DailyKind.classic
        #expect(kind.startTier == .one)
        #expect(kind.level(score: 0).number == 1)
        #expect(kind.level(score: 7).number == 1)
        #expect(kind.level(score: 8).number == 2)
        #expect(kind.level(score: 18).number == 3)
        #expect(kind.level(score: 60).number == 6)
        #expect(kind.level(score: 500).number == 6)
        #expect(kind.level(score: 500).speed == 1)
        // The same climb as a Classic run.
        for score in 0...80 { #expect(kind.level(score: score).tier == Tier.forScore(score)) }
        let run = session(.classic)
        #expect(run.tier == .one)
        #expect(run.context().rules == RunMode(style: .lives, difficulty: .classic).rules)
    }

    @Test func expertStartsAtTierFourWithExpertsRules() {
        let kind = DailyKind.expert
        #expect(kind.startTier == .four)
        #expect(kind.level(score: 0).number == 4)
        #expect(kind.level(score: 13).number == 4)
        #expect(kind.level(score: 14).number == 5)
        #expect(kind.level(score: 30).number == 6)
        #expect(kind.level(score: 1000).number == 6)

        let run = session(.expert)
        #expect(run.level.number == 4 && run.tier == .four)
        #expect(run.context().rules.expert)
        #expect(run.context().rules == RunMode(style: .lives, difficulty: .expert).rules)
        for _ in 0..<13 { play(run, .success) }
        #expect(run.tier == .four)
        if run.phase == .ready { run.advance(by: run.config.readyDuration + 0.01) }
        run.finish(round: run.round, result: .success)
        #expect(run.level.number == 5)
        run.advance(by: run.config.interstitialDuration + 0.01)
        #expect(run.phase == .tierUp(.five))
        run.advance(by: run.config.tierUpDuration + 0.01)
        #expect(run.phase == .ready)
        #expect(run.difficulty == Tier.five.difficulty)
        #expect(run.level.speed == 1)
        #expect(run.currentPenalty == Tier.five.failurePenalty)
        // Each game is logged at the level it was played at.
        #expect(run.history.rounds.map(\.level) == Array(repeating: 4, count: 14))
        play(run, .failure)
        #expect(run.history.rounds.last?.level == 5)
        #expect(run.history.levelsPlayed == [4, 5])
    }

    @Test func classicAndExpertAreLivesRuns() {
        let classic = session(.classic)
        #expect(classic.usesLives && classic.lives == 5 && classic.config.startingLives == 5)
        #expect(!classic.isSuddenDeath)
        let expert = session(.expert)
        #expect(expert.usesLives && expert.lives == 3)
        #expect(expert.context().rules.hardcore)
        // A loss costs a life; the last one ends the run.
        for _ in 0..<2 { play(expert, .failure) }
        #expect(expert.lives == 1 && expert.phase != .over)
        play(expert, .failure)
        #expect(expert.phase == .over)
    }

    @Test func marathonIsThePuzzlesAndGauntletTheRest() {
        let marathon = DailyKind.marathon.games
        let gauntlet = DailyKind.gauntlet.games
        #expect(marathon.count == 10 && gauntlet.count == 13)
        #expect(Set(marathon).isDisjoint(with: gauntlet))
        #expect(marathon.contains(.pathfinder) && gauntlet.contains(.ledges))
        // These are only in the Classic and Expert dailies.
        let neither: Set<MiniGameID> = [.deer, .piano, .echo, .tetrisPlacement, .flashCount, .innerClock]
        #expect(Set(marathon).union(gauntlet).union(neither) == Set(MiniGameID.allCases))
        #expect(Set(marathon).union(gauntlet).isDisjoint(with: neither))
        #expect(Set(DailyKind.classic.games) == Set(MiniGameID.allCases))
        for kind in [DailyKind.marathon, .gauntlet] {
            let run = session(kind)
            var seen: Set<MiniGameID> = []
            for _ in 0..<30 {
                seen.insert(run.current.id)
                play(run, .success)
            }
            #expect(seen == Set(kind.games))
            #expect(DailyChallenge(kind: kind, day: day).games(40).allSatisfy(kind.games.contains))
        }
    }

    @Test func marathonAndGauntletClimbAboutThreeTimesAsFast() {
        for kind in [DailyKind.marathon, .gauntlet] {
            let levels = [0, 2, 3, 6, 7, 10, 11, 15, 16, 20, 21, 25].map { kind.level(score: $0).number }
            #expect(levels == [1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6])
            let run = session(kind)
            for _ in 0..<3 { play(run, .success) }
            #expect(run.tier == .two)
        }
    }

    @Test func gauntletGoesPastTierSixButMarathonDoesNot() {
        let gauntlet = [26, 30, 31, 46, 51, 500].map { DailyKind.gauntlet.level(score: $0).number }
        #expect(gauntlet == [7, 7, 8, 11, 12, 12])
        #expect(DailyKind.gauntlet.level(score: 26).tier == .six)
        #expect(DailyKind.gauntlet.level(score: 26).speed > 1)
        #expect(DailyKind.marathon.level(score: 500).number == 6)
        #expect(DailyKind.classic.level(score: 500).number == 6)
        #expect(DailyKind.expert.level(score: 500).number == 6)
    }

    @Test func marathonAndGauntletHaveOneLifeAndNoClock() {
        for kind in [DailyKind.marathon, .gauntlet] {
            #expect(kind.startTier == .one)
            let run = session(kind)
            #expect(run.usesLives && run.lives == 1 && !run.isSuddenDeath)
            #expect(!run.context().rules.bonuses)
            #expect(run.context().rules.untimedStudy == (kind == .marathon))
            // No clock: a game can take as long as it takes.
            run.advance(by: run.config.readyDuration + 0.01)
            run.advance(by: 600)
            #expect(run.phase == .playing)
            for _ in 0..<5 { play(run, .success) }
            #expect(run.score == 5 && run.phase != .over)
            play(run, .failure)
            #expect(run.phase == .over && run.score == 5)
        }
    }

    @Test func marathonsMemorizeGamesWaitForThePlayer() {
        var rng = SeededRNG(seed: 7)
        var sequence = MemorySequenceModel(puzzle: MemorySequenceGenerator.generate(difficulty: 1, rng: &rng), untimedStudy: true)
        var sandwich = SandwichModel(puzzle: SandwichGenerator.make(difficulty: 1, rng: &rng), untimedStudy: true)
        var grid = GridMemoryModel(puzzle: GridMemoryGenerator.make(difficulty: 1, rng: &rng), untimedStudy: true)
        for _ in 0..<600 {
            sequence.step(dt: 0.1)
            sandwich.step(dt: 0.1)
            grid.step(dt: 0.1)
        }
        #expect(sequence.phase == .showing && sandwich.phase == .studying && grid.phase == .studying)
        sequence.startEarly()
        sandwich.startEarly()
        grid.startEarly()
        #expect(sequence.phase == .input && sandwich.phase == .building && grid.phase == .recall)
        // Timed as usual elsewhere.
        var timed = SandwichModel(puzzle: SandwichGenerator.make(difficulty: 1, rng: &rng))
        for _ in 0..<600 { timed.step(dt: 0.1) }
        #expect(timed.phase == .building)
    }

    @Test func everyDailyHasOneTryADay() {
        let defaults = emptyDefaults()
        for kind in DailyKind.allCases {
            let challenge = DailyChallenge(kind: kind, day: day)
            #expect(DailyStore.triesLeft(challenge, today: day, in: defaults) == 1)
            #expect(DailyStore.beginTry(challenge, today: day, in: defaults))
            // A second go at the same games would be played from memory.
            #expect(!DailyStore.beginTry(challenge, today: day, in: defaults))
            #expect(DailyStore.triesLeft(challenge, today: day, in: defaults) == 0)
        }
    }

    @Test func aDayKeepsItsScoreAndTheBestEver() {
        let defaults = emptyDefaults()
        let challenge = DailyChallenge(kind: .classic, day: day)
        DailyStore.beginTry(challenge, today: day, in: defaults)
        #expect(DailyStore.record(12, for: challenge, in: defaults))
        #expect(DailyStore.record(for: challenge, in: defaults).best == 12)

        // Another day: the score is kept for that day, and it's a new best only past 12.
        let tomorrow = DailyDay(year: 2026, month: 12, day: 8)
        let next = DailyChallenge(kind: .classic, day: tomorrow)
        #expect(!DailyStore.record(9, for: next, in: defaults))
        #expect(DailyStore.record(for: next, in: defaults).best == 9)
        #expect(DailyStore.allTimeBest(.classic, in: defaults) == 12)
        let dayAfter = DailyChallenge(kind: .classic, day: DailyDay(year: 2026, month: 12, day: 9))
        #expect(DailyStore.record(15, for: dayAfter, in: defaults))
        #expect(DailyStore.allTimeBest(.classic, in: defaults) == 15)
        // Each kind keeps its own.
        #expect(DailyStore.allTimeBest(.expert, in: defaults) == 0)
    }

    @Test func aNewDayStartsClean() {
        let defaults = emptyDefaults()
        let challenge = DailyChallenge(kind: .classic, day: day)
        DailyStore.beginTry(challenge, today: day, in: defaults)
        DailyStore.record(12, for: challenge, in: defaults)

        let tomorrow = DailyDay(year: 2026, month: 12, day: 8)
        let next = DailyChallenge(kind: .classic, day: tomorrow)
        #expect(DailyStore.triesLeft(next, today: tomorrow, in: defaults) == 1)
        #expect(DailyStore.record(for: next, in: defaults).best == 0)
        #expect(DailyStore.allTimeBest(.classic, in: defaults) == 12)
        // Yesterday's challenge can't be played today.
        #expect(DailyStore.triesLeft(challenge, today: tomorrow, in: defaults) == 0)
        #expect(!DailyStore.beginTry(challenge, today: tomorrow, in: defaults))
    }
}
