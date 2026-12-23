package com.mgibson.loopinggame.core

import com.mgibson.loopinggame.core.RunSession.Phase
import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

private fun near(a: Double, b: Double) = abs(a - b) < 1e-9

/** Fresh session that has finished its "Ready" beat. */
private fun playingSession(seed: Long, config: RunConfig = RunConfig(recordsStats = false)): RunSession {
    val session = RunSession(config, seed)
    session.advance(session.config.readyDuration)
    return session
}

/** Wins the current game and moves on to the next game's playing phase. */
private fun win(session: RunSession) = play(session, 0.0, MiniGameResult.SUCCESS)

/** Plays the current game for `seconds`, finishes it, and moves on to the next game's playing phase. */
private fun play(session: RunSession, seconds: Double, result: MiniGameResult) {
    session.advance(seconds)
    session.finish(session.round, result)
    if (session.phase == Phase.Over) return
    session.advance(session.config.interstitialDuration + 0.01)
    if (session.phase is Phase.TierUp) session.advance(session.config.tierUpDuration + 0.01)
    session.advance(session.config.readyDuration + 0.01)
}

class RunSessionTest {
    @Test fun startsWithFrozenReadyBeat() {
        val session = RunSession(RunConfig(recordsStats = false), 7)
        assertEquals(Phase.Ready, session.phase)
        session.finish(session.round, MiniGameResult.SUCCESS)
        assertEquals(0, session.score) // input ignored while frozen
        session.advance(session.config.readyDuration / 2)
        assertEquals(session.config.startingTime, session.timeRemaining) // clock paused
        session.advance(session.config.readyDuration)
        assertEquals(Phase.Playing, session.phase)
    }

    @Test fun successAddsRewardAndScore() {
        val session = playingSession(1)
        val reward = session.currentReward
        session.finish(session.round, MiniGameResult.SUCCESS)
        assertEquals(1, session.score)
        assertEquals(session.config.startingTime + reward, session.timeRemaining)
        assertEquals(Phase.Result(MiniGameResult.SUCCESS, reward), session.phase)
    }

    @Test fun failureCostsTimeWithoutScore() {
        val session = playingSession(2)
        session.finish(session.round, MiniGameResult.FAILURE)
        assertEquals(0, session.score)
        assertEquals(session.config.startingTime - Tier.ONE.failurePenalty, session.timeRemaining)
    }

    @Test fun staleRoundIsIgnored() {
        val session = playingSession(3)
        val staleRound = session.round
        session.finish(staleRound, MiniGameResult.SUCCESS)
        session.advance(1.0) // past the interstitial
        assertEquals(Phase.Ready, session.phase)
        assertEquals(staleRound + 1, session.round)
        session.advance(session.config.readyDuration)
        session.finish(staleRound, MiniGameResult.SUCCESS)
        assertEquals(1, session.score)
    }

    @Test fun runningOutMidGameStartsSuddenDeath() {
        val session = playingSession(5)
        session.advance(session.config.startingTime + 1)
        assertTrue(session.isSuddenDeath)
        assertEquals(Phase.Playing, session.phase, "the game on screen carries on")
        assertEquals(0.0, session.timeRemaining)
        assertTrue(near(session.currentReward - 1, session.suddenDeathTimeLeft), "the step's leftover second counts")
    }

    @Test fun eachSuddenDeathGameMustBeWonWithinItsReward() {
        val session = playingSession(16)
        session.advance(session.config.startingTime)
        assertEquals(session.currentReward, session.suddenDeathTimeLeft)
        session.advance(session.currentReward / 2)
        session.finish(session.round, MiniGameResult.SUCCESS)
        session.advance(session.config.interstitialDuration + 0.01)
        session.advance(session.config.readyDuration + 0.01)
        assertEquals(session.currentReward, session.suddenDeathTimeLeft, "the next game gets a full limit")
        session.advance(session.currentReward + 1)
        assertEquals(Phase.Over, session.phase)
        assertEquals(listOf(GameStats.Outcome.WIN, GameStats.Outcome.TIMEOUT), session.history.rounds.map { it.outcome })
        assertEquals(session.history.playTime, session.history.bankSamples.last().playTime)
    }

    @Test fun suddenDeathWinsScoreButAddNoTime() {
        val session = playingSession(13)
        session.advance(session.config.startingTime)
        assertTrue(session.isSuddenDeath)
        session.context().bonus(5.0)
        session.finish(session.round, MiniGameResult.SUCCESS)
        assertEquals(1, session.score)
        assertEquals(0.0, session.timeRemaining)
        assertEquals(Phase.Result(MiniGameResult.SUCCESS, 0.0), session.phase)
        assertEquals(RunSession.RoundSummary(), session.lastRound, "no game or streak bonus")
        session.advance(session.config.interstitialDuration + 0.01)
        session.advance(session.config.readyDuration + 0.01)
        assertTrue(session.phase == Phase.Playing && session.isSuddenDeath)
        session.penalize(session.round, 3.0)
        assertEquals(Phase.Playing, session.phase, "a penalty can't end the run")
    }

    @Test fun aSuddenDeathLossEndsTheRun() {
        val session = playingSession(14)
        session.advance(session.config.startingTime)
        session.finish(session.round, MiniGameResult.SUCCESS)
        session.advance(session.config.interstitialDuration + 0.01)
        session.advance(session.config.readyDuration + 0.01)
        session.finish(session.round, MiniGameResult.FAILURE)
        assertEquals(Phase.Over, session.phase)
        assertEquals(1, session.score)
        assertEquals(listOf(GameStats.Outcome.WIN, GameStats.Outcome.LOSS), session.history.rounds.map { it.outcome })
        assertEquals(1, session.history.suddenDeathWins)
    }

    @Test fun aLossThatEmptiesTheBankStillEndsTheRun() {
        val session = playingSession(15, RunConfig(startingTime = 5.0, recordsStats = false))
        session.finish(session.round, MiniGameResult.FAILURE)
        assertEquals(Phase.Over, session.phase)
        assertFalse(session.isSuddenDeath)
    }

    @Test fun clockPausedBetweenGames() {
        val session = playingSession(8)
        session.finish(session.round, MiniGameResult.SUCCESS)
        val banked = session.timeRemaining
        session.advance(0.3)
        assertEquals(banked, session.timeRemaining)
        session.advance(session.config.interstitialDuration)
        assertEquals(Phase.Ready, session.phase)
        session.advance(session.config.readyDuration / 2)
        assertEquals(banked, session.timeRemaining)
    }

    @Test fun pausingFreezesTheClock() {
        val session = playingSession(10)
        session.pause()
        session.advance(5.0)
        assertEquals(session.config.startingTime, session.timeRemaining)
        session.resume()
        session.advance(5.0)
        assertEquals(session.config.startingTime - 5, session.timeRemaining)
    }

    @Test fun theBankIsCapped() {
        val session = playingSession(12, RunConfig(startingTime = 85.0, maxBank = 90.0, recordsStats = false))
        assertTrue(session.currentReward > 5)
        session.finish(session.round, MiniGameResult.SUCCESS)
        assertEquals(90.0, session.timeRemaining)
        assertEquals(90.0, session.history.bankSamples.last().bank)
    }

    @Test fun aPenaltyThatEmptiesTheBankStartsSuddenDeath() {
        val session = playingSession(6)
        session.penalize(session.round, 100.0)
        assertTrue(session.isSuddenDeath)
        assertEquals(Phase.Playing, session.phase)
        assertEquals(0.0, session.timeRemaining)
    }

    @Test fun sessionTracksTimeInTheCurrentGame() {
        val session = playingSession(9)
        assertEquals(0.0, session.currentGameElapsed)
        session.advance(2.5)
        assertTrue(near(2.5, session.currentGameElapsed))
        session.finish(session.round, MiniGameResult.SUCCESS)
        session.advance(session.config.interstitialDuration + 0.01)
        assertEquals(0.0, session.currentGameElapsed)
    }
}

class TierTest {
    @Test fun thresholds() {
        val expected = mapOf(0 to Tier.ONE, 7 to Tier.ONE, 8 to Tier.TWO, 17 to Tier.TWO, 18 to Tier.THREE, 29 to Tier.THREE,
            30 to Tier.FOUR, 44 to Tier.FIVE, 59 to Tier.FIVE, 60 to Tier.SIX, 500 to Tier.SIX)
        for ((score, tier) in expected) assertEquals(tier, Tier.forScore(score), "score $score")
        for (tier in Tier.entries) assertEquals(tier, Tier.of(tier.difficulty))
    }

    @Test fun lossesCostMoreAndWinsPayLessAsTheTiersGoUp() {
        assertEquals(listOf(8.0, 9.0, 10.0, 11.0, 12.0, 13.0), Tier.entries.map { it.failurePenalty })
        for ((easier, harder) in Tier.entries.zipWithNext()) assertTrue(harder.rewardScale < easier.rewardScale)
        assertEquals(9.0, Tier.ONE.reward(9.0))
        assertEquals(8.0, Tier.SIX.reward(10.0))
        // Rounds halves up like Swift: 11 × 0.92 = 10.12 → 10, 10 × 0.88 = 8.8 → 9, 6 × 0.92 = 5.52 → 6.
        assertEquals(10.0, Tier.THREE.reward(11.0))
        assertEquals(9.0, Tier.FOUR.reward(10.0))
        // A fixed-length game lasts at most `reward - 3` seconds; a win still adds at least that. (Keep
        // Count's 14 s rounds down to exactly 11 at tier 6, but it is over in well under that: KeepCountTest.)
        for (tier in Tier.entries) {
            for (game in MiniGameRegistry.all) assertTrue(tier.reward(game.reward) >= game.reward - 3, "${game.title} at tier ${tier.rawValue}")
        }
    }

    @Test fun reachingANewTierShowsTheSplashWithTheClockPaused() {
        val session = RunSession(RunConfig(recordsStats = false), 11)
        repeat(8) {
            session.advance(session.config.readyDuration)
            session.finish(session.round, MiniGameResult.SUCCESS)
            session.advance(session.config.interstitialDuration + 0.01)
        }
        assertEquals(Tier.TWO, session.tier)
        assertEquals(Phase.TierUp(Tier.TWO), session.phase)
        val banked = session.timeRemaining
        session.advance(session.config.tierUpDuration / 2)
        assertEquals(banked, session.timeRemaining)
        session.advance(session.config.tierUpDuration)
        assertEquals(Phase.Ready, session.phase)
        assertEquals(Tier.TWO.difficulty, session.difficulty)
    }

    @Test fun everyGameIsRegisteredOnce() {
        assertEquals(MiniGameID.entries.toSet(), MiniGameRegistry.all.map { it.id }.toSet())
        assertEquals(MiniGameID.entries.size, MiniGameRegistry.all.size)
    }
}

class GameStatsTest {
    @Test fun recordsWinsLossesAndAverages() {
        var stats = GameStats()
        assertNull(stats.winRate)
        assertNull(stats.averageSeconds)
        stats = stats.recording(GameStats.Outcome.WIN, 6.0)
            .recording(GameStats.Outcome.LOSS, 10.0)
            .recording(GameStats.Outcome.TIMEOUT, 30.0)
        assertEquals(3, stats.plays)
        assertEquals(1.0 / 3.0, stats.winRate)
        assertEquals(8.0, stats.averageSeconds) // timeouts don't count toward time
    }

    @Test fun storesRoundTrip() {
        Storage.store = InMemoryStore()
        GameStatsStore.record(MiniGameID.STACKER, GameStats.Outcome.WIN, 4.0)
        GameStatsStore.record(MiniGameID.STACKER, GameStats.Outcome.LOSS, 6.0)
        assertEquals(GameStats(wins = 1, losses = 1, finishedSeconds = 10.0), GameStatsStore.all()[MiniGameID.STACKER])
        assertTrue(HighScoreStore.record(5, RunMode.standard))
        assertFalse(HighScoreStore.record(4, RunMode.standard))
        assertEquals(5, HighScoreStore.best(RunMode.standard))
        RunLogStore.record(5, 7, RunMode(RunStyle.LIVES, RunDifficulty.EXPERT))
        val log = RunLogStore.load()
        assertEquals(1, log.totalRuns)
        assertEquals(RunMode(RunStyle.LIVES, RunDifficulty.EXPERT), log.recent.single().runMode)
        RunModeStore.last = RunMode(difficulty = RunDifficulty.EXPERT)
        assertEquals(RunMode(difficulty = RunDifficulty.EXPERT), RunModeStore.last)
    }

    @Test fun migrationWipesOldStats() {
        Storage.store = InMemoryStore()
        HighScoreStore.record(9, RunMode.standard)
        StatsMigration.run()
        assertEquals(0, HighScoreStore.best(RunMode.standard))
        HighScoreStore.record(9, RunMode.standard)
        StatsMigration.run() // already current: keeps it
        assertEquals(9, HighScoreStore.best(RunMode.standard))
    }

    @Test fun keepsTheLastHundredRunsAndTotals() {
        var log = RunLog()
        for (score in 0 until 150) log = log.recording(RunLog.Entry(score, 2, 0))
        assertEquals(RunLog.LIMIT, log.recent.size)
        assertEquals(50, log.recent.first().score)
        assertEquals(150, log.totalRuns)
        assertEquals(300, log.totalGames)
    }
}

class BonusTest {
    /** The bank cap is lifted so the bonuses can be counted. */
    private fun session(seed: Long) = playingSession(seed, RunConfig(maxBank = 1000.0, recordsStats = false))

    @Test fun gameBonusIsPaidWithTheWin() {
        val session = session(31)
        val start = session.timeRemaining
        session.context().bonus(4.0)
        assertEquals(start, session.timeRemaining, "held until the game is won")
        val reward = session.currentReward
        session.finish(session.round, MiniGameResult.SUCCESS)
        assertEquals(4.0, session.lastRound.gameBonus)
        assertEquals(start + 4 + reward, session.timeRemaining)
    }

    @Test fun losingForfeitsTheGameBonus() {
        val session = session(34)
        val start = session.timeRemaining
        session.context().bonus(4.0)
        session.finish(session.round, MiniGameResult.FAILURE)
        assertEquals(0.0, session.lastRound.gameBonus)
        assertEquals(start - Tier.ONE.failurePenalty, session.timeRemaining)
    }

    @Test fun bonusFromAStaleRoundIsIgnored() {
        val session = session(32)
        val stale = session.context()
        win(session)
        val before = session.timeRemaining
        stale.bonus(5.0)
        assertEquals(before, session.timeRemaining)
        assertEquals(0.0, session.lastRound.gameBonus)
    }

    @Test fun everyFiveWinsInARowAddsAStackingBonus() {
        val session = session(33)
        val every = session.config.streakBonusEvery
        val seconds = session.config.streakBonusSeconds
        repeat(every - 1) { win(session) }
        var before = session.timeRemaining
        var reward = session.currentReward
        session.finish(session.round, MiniGameResult.SUCCESS)
        assertEquals(every, session.lastRound.streakStep)
        assertEquals(before + reward + seconds, session.timeRemaining)
        session.advance(session.config.interstitialDuration + 0.01)
        session.advance(session.config.readyDuration + 0.01)

        repeat(every - 1) { win(session) }
        before = session.timeRemaining
        reward = session.currentReward
        session.finish(session.round, MiniGameResult.SUCCESS)
        assertEquals(every * 2, session.lastRound.streakStep)
        assertEquals(before + reward + 2 * seconds, session.timeRemaining) // stacks
    }

    @Test fun aLossResetsTheWinsInARow() {
        val session = session(34)
        repeat(4) { win(session) }
        assertEquals(4, session.winsInARow)
        play(session, 0.0, MiniGameResult.FAILURE)
        assertEquals(0, session.winsInARow)
        assertEquals(4, session.score)
        win(session)
        assertNull(session.lastRound.streakStep)
    }
}

class RotationTest {
    /** Only a game that actually starts counts as played in the cycle. */
    @Test fun onlyGamesThatStartUseUpTheCycle() {
        Storage.store = InMemoryStore()
        for (seed in 1L..5L) RunSession(RunConfig(), seed)
        assertTrue(RotationStore.load().played.isEmpty(), "thrown-away runs use up nothing")
        val session = RunSession(RunConfig(), 6)
        session.advance(session.config.readyDuration + 0.01)
        assertEquals(Phase.Playing, session.phase)
        assertEquals(setOf(session.current.id), RotationStore.load().played)
    }

    @Test fun aCycleCarriesOverFromWhereItLeftOff() {
        val rng = SeededRNG(7)
        val all = MiniGameID.entries
        val first = GameSelector(all)
        val seen = mutableSetOf<MiniGameID>()
        repeat(5) { seen += first.next(rng) }
        // A new run restored from the saved state finishes the same cycle before repeating.
        val second = GameSelector(all, first.played, first.last)
        repeat(all.size - 5) {
            val id = second.next(rng)
            assertFalse(id in seen)
            seen += id
        }
        assertEquals(all.size, seen.size)
    }

    @Test fun aRunPlaysEveryGameOnceBeforeAnyRepeats() {
        val all = MiniGameID.entries
        for (seed in 0L until 50L) {
            val rng = SeededRNG(seed)
            val leftOver = rng.shuffled(all).take(3)
            val selector = GameSelector(all, all.toSet() - leftOver.toSet(), null)
            val firstPass = List(all.size) { selector.next(rng) }
            assertEquals(all.size, firstPass.toSet().size, "seed $seed: a game repeated in the first pass")
            assertEquals(leftOver.toSet(), firstPass.take(3).toSet(), "the games the last run didn't reach come first")
            val secondPass = List(all.size) { selector.next(rng) }
            assertEquals(all.size, secondPass.toSet().size, "seed $seed: a game repeated in the second pass")
            assertTrue(secondPass.first() != firstPass.last())
            assertTrue(secondPass != firstPass)
        }
    }

    @Test fun everyGamePlaysBeforeRepeatsAndNoBackToBack() {
        val rng = SeededRNG(42)
        val selector = GameSelector(MiniGameID.entries)
        var previous: MiniGameID? = null
        repeat(20) {
            val seen = mutableSetOf<MiniGameID>()
            repeat(MiniGameID.entries.size) {
                val id = selector.next(rng)
                assertTrue(id != previous)
                seen += id
                previous = id
            }
            assertEquals(MiniGameID.entries.size, seen.size)
        }
    }
}

class RunHistoryTest {
    @Test fun recordsEachGameWithOutcomeTierAndDuration() {
        val session = playingSession(21)
        val first = session.current
        play(session, 4.0, MiniGameResult.SUCCESS)
        val second = session.current
        play(session, 6.0, MiniGameResult.FAILURE)
        val rounds = session.history.rounds
        assertEquals(2, rounds.size)
        assertTrue(rounds[0].game == first.id && rounds[0].title == first.title)
        assertTrue(rounds[0].outcome == GameStats.Outcome.WIN && rounds[0].tier == Tier.ONE)
        assertTrue(near(4.0, rounds[0].seconds))
        assertTrue(rounds[1].game == second.id && rounds[1].outcome == GameStats.Outcome.LOSS)
        assertTrue(near(6.0, rounds[1].seconds))
        assertTrue(near(4.0, rounds[1].startedAt)) // pauses between games don't count
        assertEquals(session.timeRemaining, rounds[1].bankAfter)
    }

    @Test fun bankSamplesTraceTheTimeBank() {
        val session = playingSession(22)
        val start = session.config.startingTime
        val reward = session.currentReward
        play(session, 5.0, MiniGameResult.SUCCESS)
        session.advance(2.0)
        session.penalize(session.round, 1.0)
        val samples = session.history.bankSamples.map { listOf(it.playTime, it.bank) }
        val expected = listOf(
            listOf(0.0, start),
            listOf(5.0, start - 5), listOf(5.0, start - 5 + reward), // win
            listOf(7.0, start - 7 + reward), listOf(7.0, start - 8 + reward), // penalty
        )
        assertEquals(expected.size, samples.size)
        for ((a, b) in samples.zip(expected)) assertTrue(near(a[0], b[0]) && near(a[1], b[1]), "$a vs $b")
    }

    @Test fun aLossThatEmptiesTheBankIsRecordedOnce() {
        val session = playingSession(24, RunConfig(startingTime = 2.0, recordsStats = false))
        session.finish(session.round, MiniGameResult.FAILURE)
        assertEquals(Phase.Over, session.phase)
        assertEquals(listOf(GameStats.Outcome.LOSS), session.history.rounds.map { it.outcome })
        assertEquals(listOf(2.0, 2.0, 0.0), session.history.bankSamples.map { it.bank })
    }

    @Test fun groupsGamesByTier() {
        val session = playingSession(25)
        repeat(9) { play(session, 1.0, MiniGameResult.SUCCESS) }
        val history = session.history
        assertEquals(listOf(Tier.ONE, Tier.TWO), history.tiersPlayed)
        assertEquals(8, history.rounds.count { it.tier == Tier.ONE })
        assertEquals(Tier.TWO, history.rounds.last().tier)
        assertEquals(listOf(Tier.TWO), history.tierStarts.map { it.tier })
        assertTrue(near(8.0, history.tierStarts[0].playTime))
        assertEquals((0..9).toList(), history.scoreMarks.map { it.score })
        assertTrue(near(3.0, history.scoreMarks[3].playTime))
    }
}

class RunModeTest {
    @Test fun everyModeHasItsOwnBest() {
        assertEquals(listOf("Classic Timed", "Classic Lives", "Expert Timed", "Expert Lives"), RunMode.all.map { it.title })
        assertEquals(4, RunMode.all.map { HighScoreStore.key(it) }.toSet().size)
        assertEquals("bestScore", HighScoreStore.key(RunMode.standard))
        assertEquals("bestScore.all.timed.expert", HighScoreStore.key(RunMode(difficulty = RunDifficulty.EXPERT)))
    }

    @Test fun aRunPlaysEveryGame() {
        assertEquals(MiniGameID.entries, RunConfig().games)
    }

    @Test fun rulesFollowTheMode() {
        assertEquals(MiniGameRules.standard, RunMode.standard.rules)
        assertEquals(MiniGameRules(expert = true), RunMode(difficulty = RunDifficulty.EXPERT).rules)
        assertEquals(MiniGameRules(bonuses = false), RunMode(RunStyle.LIVES).rules)
        assertEquals(MiniGameRules(bonuses = false, hardcore = true, expert = true), RunMode(RunStyle.LIVES, RunDifficulty.EXPERT).rules)
    }

    @Test fun expertStartsAtTierFourWithTheSameGaps() {
        val session = RunSession(RunConfig(mode = RunMode(difficulty = RunDifficulty.EXPERT), maxBank = 10_000.0, recordsStats = false), 4)
        assertEquals(Tier.FOUR, session.tier)
        assertEquals(Tier.FOUR.difficulty, session.context().difficulty)
        // Tier 5 is 14 wins on, as it is from tier 4 in Classic.
        repeat(14) {
            session.advance(session.config.readyDuration + 0.01)
            session.finish(session.round, MiniGameResult.SUCCESS)
            session.advance(session.config.interstitialDuration + 0.01)
        }
        assertEquals(Tier.FIVE, session.tier)
        assertEquals(Phase.TierUp(Tier.FIVE), session.phase)
        assertTrue(session.history.tierStarts.isEmpty(), "no tier line at the start")
    }
}

class LivesTest {
    private fun session(seed: Long) = playingSession(seed, RunConfig(mode = RunMode(RunStyle.LIVES), recordsStats = false))

    @Test fun thereIsNoClock() {
        val session = session(1)
        session.advance(500.0)
        assertEquals(Phase.Playing, session.phase)
        assertFalse(session.isSuddenDeath)
        assertTrue(near(500.0, session.currentGameElapsed), "the game's time still counts for stats")
        session.penalize(session.round, 100.0)
        session.context().bonus(5.0)
        assertEquals(Phase.Playing, session.phase)
        assertEquals(session.config.startingTime, session.timeRemaining)
        session.finish(session.round, MiniGameResult.SUCCESS)
        assertEquals(Phase.Result(MiniGameResult.SUCCESS, 0.0), session.phase)
        assertEquals(0.0, session.lastRound.gameBonus)
    }

    @Test fun eachLossCostsALifeAndTheThirdEndsTheRun() {
        val session = session(2)
        assertEquals(3, session.lives)
        play(session, 0.0, MiniGameResult.SUCCESS)
        play(session, 0.0, MiniGameResult.FAILURE)
        assertEquals(2, session.lives)
        assertEquals(0, session.winsInARow)
        play(session, 0.0, MiniGameResult.FAILURE)
        assertEquals(1, session.lives)
        assertEquals(Phase.Playing, session.phase)
        play(session, 0.0, MiniGameResult.FAILURE)
        assertEquals(Phase.Over, session.phase)
        assertEquals(0, session.lives)
        assertEquals(1, session.score)
    }

    @Test fun tenWinsInARowWinALifeBackUpToThree() {
        val session = session(3)
        play(session, 0.0, MiniGameResult.FAILURE)
        assertEquals(2, session.lives)
        repeat(9) { win(session) }
        assertEquals(2, session.lives)
        session.finish(session.round, MiniGameResult.SUCCESS)
        assertEquals(3, session.lives)
        assertEquals(10, session.lastRound.streakStep)
        assertTrue(session.lastRound.gainedLife)
        session.advance(session.config.interstitialDuration + 0.01)
        if (session.phase is Phase.TierUp) session.advance(session.config.tierUpDuration + 0.01)
        session.advance(session.config.readyDuration + 0.01)
        repeat(9) { win(session) }
        session.finish(session.round, MiniGameResult.SUCCESS)
        assertEquals(3, session.lives)
        assertEquals(20, session.lastRound.streakStep)
        assertFalse(session.lastRound.gainedLife)
    }
}

class SeededRNGTest {
    /** The same SplitMix64 as the iOS app, so a seed gives the same raw numbers on both. */
    @Test fun matchesSplitMix64() {
        val rng = SeededRNG(0)
        assertEquals("e220a8397b1dcdaf", java.lang.Long.toHexString(rng.next()))
        assertEquals("6e789e6aa1b965f4", java.lang.Long.toHexString(rng.next()))
    }

    @Test fun roundsHalvesAwayFromZeroLikeSwift() {
        assertEquals(3.0, 2.5.roundedAway())
        assertEquals(-3.0, (-2.5).roundedAway())
        assertEquals(2.0, 2.4.roundedAway())
        assertEquals(3, lerp(2, 4, 0.25))
    }
}
