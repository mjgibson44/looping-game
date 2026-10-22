import Testing
import Foundation
@testable import LoopingGame

struct RunModeTests {
    @Test func everyGameIsInExactlyOnePack() {
        let puzzle = Set(GamePack.puzzle.games)
        let agility = Set(GamePack.agility.games)
        #expect(puzzle.isDisjoint(with: agility))
        #expect(puzzle.union(agility) == Set(MiniGameID.allCases))
        #expect(GamePack.all.games == MiniGameID.allCases)
        #expect(agility == [
            .ledges, .baseball, .targetPractice, .spaceshipDefense, .ski, .beatTap, .bricks, .jumper,
            .iceColdBeer, .islandGolf, .roadCrossing, .flutter, .stacker,
        ])
    }

    @Test func everyModeHasItsOwnBoardAndBest() {
        let count = 12 + MiniGameID.infiniteGames.count
        #expect(RunMode.all.count == count)
        #expect(Set(RunMode.all.map(GameCenter.leaderboardID(for:))).count == count)
        #expect(Set(RunMode.all.map(HighScoreStore.key(for:))).count == count)
        #expect(Set(RunMode.all.map(\.title)).count == count)
        // The original mode keeps its scores.
        #expect(GameCenter.leaderboardID(for: .standard) == "com.mgibson.loopinggame.streak.v3")
        #expect(HighScoreStore.key(for: .standard) == "bestScore")
        #expect(RunMode.standard.title == "All Timed Classic")
        #expect(RunMode(pack: .puzzle, style: .lives, difficulty: .expert).title == "Puzzle Lives Expert")
    }

    @Test func aPackRunOnlyPlaysItsGames() {
        let mode = RunMode(pack: .agility)
        let session = RunSession(config: RunConfig(mode: mode, recordsStats: false), seed: 3)
        for _ in 0..<40 {
            #expect(session.current.id.pack == .agility)
            session.advance(by: session.config.readyDuration + 0.01)
            session.finish(round: session.round, result: .success)
            session.advance(by: session.config.interstitialDuration + 0.01)
            if case .tierUp = session.phase { session.advance(by: session.config.tierUpDuration + 0.01) }
        }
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

struct RotationAcrossPacksTests {
    /// A pack's run saves where its own games are in the cycle without wiping the other pack's.
    @Test func aPackRunKeepsTheOtherPacksCycle() {
        let defaults = UserDefaults.standard
        let keys = ["rotation.played", "rotation.last"]
        let saved = keys.map { defaults.object(forKey: $0) }
        defer { for (key, value) in zip(keys, saved) { defaults.set(value, forKey: key) } }
        keys.forEach { defaults.removeObject(forKey: $0) }

        let agility = GamePack.agility.games
        RotationStore.save(GameSelector(pool: MiniGameID.allCases, played: Set(agility.prefix(4))))
        var puzzle = RotationStore.load(pool: GamePack.puzzle.games)
        var rng = SeededRNG(seed: 1)
        let first = puzzle.next(using: &rng)
        RotationStore.save(puzzle)
        #expect(RotationStore.load(pool: MiniGameID.allCases).played == Set(agility.prefix(4)).union([first]))
    }

    @Test func infiniteDropsPackAndDifficulty() {
        let draft = RunMode(pack: .puzzle, style: .infinite, difficulty: .expert, game: .jumper)
        #expect(draft.normalized == .infinite(.jumper))
        #expect(draft.normalized.title == "Infinite Jumper")
        #expect(draft.normalized.key == "infinite.jumper")
        // The other styles drop the game, so a remembered Infinite pick doesn't split their bests.
        #expect(RunMode(pack: .puzzle, style: .lives, game: .jumper).normalized == RunMode(pack: .puzzle, style: .lives))
    }

    @Test func modesSavedBeforeInfiniteStillDecode() throws {
        let old = #"{"pack":"puzzle","style":"lives","difficulty":"expert"}"#
        let mode = try JSONDecoder().decode(RunMode.self, from: Data(old.utf8))
        #expect(mode == RunMode(pack: .puzzle, style: .lives, difficulty: .expert))
        let unknown = #"{"pack":"puzzle","style":"duel","difficulty":"expert","game":"nope"}"#
        #expect(try JSONDecoder().decode(RunMode.self, from: Data(unknown.utf8)).style == .timed)
    }

    @Test func rulesFollowTheMode() {
        #expect(RunMode.standard.rules == .standard)
        #expect(RunMode(difficulty: .expert).rules == MiniGameRules(expert: true))
        #expect(RunMode(style: .lives).rules == MiniGameRules(bonuses: false))
        #expect(RunMode(style: .lives, difficulty: .expert).rules == MiniGameRules(bonuses: false, hardcore: true, expert: true))
        #expect(RunMode.infinite(.stacker).rules == MiniGameRules(bonuses: false, infinite: true))
    }

    @Test func infiniteRampStepsEveryTenSecondsFromTierThree() {
        #expect(InfiniteRamp.tier(at: 0) == .three)
        #expect(InfiniteRamp.tier(at: 9.9) == .three)
        #expect(InfiniteRamp.tier(at: 10) == .four)
        #expect(InfiniteRamp.tier(at: 25) == .five)
        #expect(InfiniteRamp.tier(at: 30) == .six)
        #expect(InfiniteRamp.tier(at: 1000) == .six)
        #expect(InfiniteRamp.level(at: 0) == 3 && InfiniteRamp.level(at: 30) == 6)
        #expect(InfiniteRamp.level(at: 45) == 7 && InfiniteRamp.level(at: 100) == 13)
        #expect(InfiniteRamp.overdrive(at: 29) == 0 && InfiniteRamp.overdrive(at: 30) == 0)
        #expect(InfiniteRamp.overdrive(at: 45) == 1.5)
    }

    @Test func infiniteRunPlaysOneGameUntilALoss() {
        let session = RunSession(config: RunConfig(mode: .infinite(.ski), recordsStats: false), seed: 5)
        #expect(session.current.id == .ski)
        let ctx = session.context()
        #expect(ctx.rules.infinite && !ctx.rules.bonuses)
        #expect(ctx.tier == InfiniteRamp.startTier)
        session.advance(by: session.config.readyDuration + 0.01)
        session.advance(by: 120)  // no clock to run out
        #expect(session.phase == .playing)
        ctx.progress(4)
        ctx.bonus(3)
        #expect(session.score == 4)
        ctx.progress(9)
        #expect(session.score == 9)
        ctx.finish(.failure)
        #expect(session.phase == .over)
        #expect(session.score == 9)
    }

    @Test func livesRunIgnoresBonuses() {
        let session = RunSession(config: RunConfig(mode: RunMode(style: .lives), recordsStats: false), seed: 8)
        session.advance(by: session.config.readyDuration + 0.01)
        session.context().bonus(5)
        session.finish(round: session.round, result: .success)
        #expect(session.lastRound.gameBonus == 0)
    }
}
