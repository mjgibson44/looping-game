package com.mgibson.loopinggame.core

import com.mgibson.loopinggame.core.RunSession.Phase
import com.mgibson.loopinggame.games.gridmemory.GridMemoryGenerator
import com.mgibson.loopinggame.games.gridmemory.GridMemoryModel
import com.mgibson.loopinggame.games.memorysequence.MemorySequenceGenerator
import com.mgibson.loopinggame.games.memorysequence.MemorySequenceModel
import com.mgibson.loopinggame.games.sandwich.SandwichGenerator
import com.mgibson.loopinggame.games.sandwich.SandwichModel
import java.time.Instant
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNotEquals
import kotlin.test.assertTrue

/** Plays the game on screen and moves on to the next one's Ready beat. */
private fun play(session: RunSession, result: MiniGameResult) {
    if (session.phase == Phase.Ready) session.advance(session.config.readyDuration + 0.01)
    session.finish(session.round, result)
    session.advance(session.config.interstitialDuration + 0.01)
    if (session.phase is Phase.TierUp) session.advance(session.config.tierUpDuration + 0.01)
}

private fun win(session: RunSession) = play(session, MiniGameResult.SUCCESS)
private fun lose(session: RunSession) = play(session, MiniGameResult.FAILURE)

class RunLevelTest {
    @Test fun levelsUpToSixAreTheTiers() {
        for (tier in Tier.entries) {
            val level = RunLevel(tier)
            assertEquals(tier.rawValue, level.number)
            assertTrue(level.tier == tier && level.over == 0 && level.speed == 1.0)
            assertEquals(tier.rewardScale, level.rewardScale)
            assertEquals(tier.failurePenalty, level.failurePenalty)
        }
    }

    @Test fun pastSixEveryStepIsFasterPaysNoMoreAndCostsMore() {
        for ((previous, level) in (6..RunLevel.TOP).map { RunLevel(it) }.zipWithNext()) {
            assertEquals(Tier.SIX, level.tier)
            assertTrue(level.speed > previous.speed)
            assertTrue(level.rewardScale <= previous.rewardScale)
            assertTrue(level.failurePenalty > previous.failurePenalty)
        }
        assertEquals(RunLevel.TOP, RunLevel(99).number)
        assertEquals(1, RunLevel(0).number)
    }

    /** A fixed-length game is at most `reward - 3` seconds long, and past tier 6 it runs faster. */
    @Test fun aWinStillAddsMoreTimeThanAFixedLengthGameTook() {
        for (number in 7..RunLevel.TOP) for (game in MiniGameRegistry.all) {
            val level = RunLevel(number)
            assertTrue(level.reward(game.reward) > (game.reward - 3) / level.speed, "${game.title} at level $number")
        }
    }
}

class DailyChallengeTest {
    private val day = DailyDay(2026, 12, 7)
    private val tomorrow = DailyDay(2026, 12, 8)
    private val store = InMemoryStore()

    private fun session(kind: DailyKind, seed: Long = 1) =
        RunSession(RunConfig(maxBank = 1000.0, recordsStats = false).playing(DailyChallenge(kind, day)), seed)

    @Test fun daysAreNumberedFromTheFirstOfDecember() {
        assertEquals(1, DailyDay(2026, 12, 1).number)
        assertEquals(7, day.number)
        assertEquals(32, DailyDay(2027, 1, 1).number)
        assertEquals("2026-12-07", day.key)
        assertEquals("Daily Expert #7", DailyChallenge(DailyKind.EXPERT, day).title)
    }

    @Test fun theDayChangesAtMidnightPacificForEveryone() {
        fun at(text: String) = Instant.parse(text)
        // Midnight Pacific Standard Time is 08:00 UTC, wherever the player is.
        assertEquals(day, DailyDay.at(at("2026-12-08T07:59:00Z")))
        assertEquals(tomorrow, DailyDay.at(at("2026-12-08T08:00:00Z")))
        // A fixed offset: still 08:00 UTC in summer.
        assertEquals(DailyDay(2027, 6, 30), DailyDay.at(at("2027-07-01T07:59:00Z")))
        assertEquals(at("2026-12-08T08:00:00Z"), DailyDay.nextStart(at("2026-12-07T16:34:00Z")))
        assertEquals(at("2026-12-09T08:00:00Z"), DailyDay.nextStart(at("2026-12-08T08:00:00Z")))
        assertEquals("15h 26m", DailyDay.countdown(at("2026-12-07T16:34:00Z")))
        assertEquals("1m", DailyDay.countdown(at("2026-12-08T07:59:30Z")))
    }

    @Test fun eachDayAndKindHasItsOwnGames() {
        val classic = DailyChallenge(DailyKind.CLASSIC, day)
        assertNotEquals(classic.seed, DailyChallenge(DailyKind.EXPERT, day).seed)
        assertNotEquals(classic.seed, DailyChallenge(DailyKind.CLASSIC, tomorrow).seed)
    }

    @Test fun everyoneGetsTheSameGamesAndLayouts() {
        for (kind in DailyKind.entries) {
            val a = session(kind, 1)
            val b = session(kind, 2)
            val games = mutableListOf<MiniGameID>()
            // One loses where the other wins (where a loss doesn't end the run): what comes next
            // doesn't depend on how it went.
            val losses = if (kind.isOneLife) emptySet() else setOf(3, 7)
            for (round in 0 until 12) {
                assertEquals(a.current.id, b.current.id)
                assertEquals(a.roundSeed, b.roundSeed)
                games.add(a.current.id)
                win(a)
                if (round in losses) lose(b) else win(b)
            }
            assertEquals(DailyChallenge(kind, day).games(12), games)
        }
    }

    @Test fun classicStartsAtTierOneAndClimbsLikeASoloRun() {
        val kind = DailyKind.CLASSIC
        assertEquals(listOf(1, 1, 2, 3, 6, 6), listOf(0, 7, 8, 18, 60, 500).map { kind.level(it).number })
        assertEquals(1.0, kind.level(500).speed)
        for (score in 0..80) assertEquals(Tier.forScore(score), kind.level(score).tier)
        val run = session(kind)
        assertEquals(Tier.ONE, run.tier)
        assertEquals(RunMode(RunStyle.LIVES, RunDifficulty.CLASSIC).rules, run.context().rules)
    }

    @Test fun expertStartsAtTierFourWithExpertsRules() {
        val kind = DailyKind.EXPERT
        assertEquals(listOf(4, 4, 5, 6, 6), listOf(0, 13, 14, 30, 1000).map { kind.level(it).number })
        val run = session(kind)
        assertEquals(RunMode(RunStyle.LIVES, RunDifficulty.EXPERT).rules, run.context().rules)
        repeat(13) { win(run) }
        assertEquals(Tier.FOUR, run.tier)
        run.advance(run.config.readyDuration + 0.01)
        run.finish(run.round, MiniGameResult.SUCCESS)
        assertEquals(5, run.level.number)
        run.advance(run.config.interstitialDuration + 0.01)
        assertEquals<Phase>(Phase.TierUp(Tier.FIVE), run.phase)
        run.advance(run.config.tierUpDuration + 0.01)
        assertEquals(Tier.FIVE.difficulty, run.difficulty)
        // Each game is logged at the level it was played at.
        assertEquals(List(14) { 4 }, run.history.rounds.map { it.level })
        lose(run)
        assertEquals(listOf(4, 5), run.history.levelsPlayed)
    }

    @Test fun classicAndExpertAreLivesRuns() {
        val classic = session(DailyKind.CLASSIC)
        assertTrue(classic.usesLives && classic.lives == 5 && classic.config.startingLives == 5)
        val expert = session(DailyKind.EXPERT)
        assertTrue(expert.usesLives && expert.lives == 3 && expert.context().rules.hardcore)
        // A loss costs a life; the last one ends the run.
        repeat(2) { lose(expert) }
        assertTrue(expert.lives == 1 && expert.phase != Phase.Over)
        lose(expert)
        assertEquals<Phase>(Phase.Over, expert.phase)
    }

    @Test fun precisionIsThePuzzlesAndGoldenThumbTheSkills() {
        val precision = DailyKind.PRECISION.games.toSet()
        val skills = DailyKind.BTC.games.toSet()
        assertEquals(10 to 15, precision.size to skills.size)
        assertTrue((precision intersect skills).isEmpty())
        // These are only in the Classic and Expert dailies.
        val neither = setOf(
            MiniGameID.DEER, MiniGameID.PIANO, MiniGameID.ECHO, MiniGameID.TETRIS_PLACEMENT,
            MiniGameID.FLASH_COUNT, MiniGameID.INNER_CLOCK,
        )
        assertEquals(MiniGameID.entries.toSet(), precision + skills + neither)
        for (kind in listOf(DailyKind.PRECISION, DailyKind.BTC)) {
            val run = session(kind)
            val seen = mutableSetOf<MiniGameID>()
            repeat(30) { seen.add(run.current.id); win(run) }
            assertEquals(kind.games.toSet(), seen)
        }
    }

    @Test fun oneLifeDailiesClimbFasterAndPastTierSix() {
        for (kind in listOf(DailyKind.PRECISION, DailyKind.BTC)) {
            val wins = listOf(0, 2, 3, 6, 7, 10, 11, 15, 16, 20, 21, 25, 26, 30, 31, 46, 51, 500)
            assertEquals(listOf(1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 11, 12, 12), wins.map { kind.level(it).number })
            assertTrue(kind.level(26).tier == Tier.SIX && kind.level(26).speed > 1)
        }
    }

    @Test fun oneLifeDailiesHaveOneLifeAndNoClock() {
        for (kind in listOf(DailyKind.PRECISION, DailyKind.BTC)) {
            val run = session(kind)
            assertTrue(run.usesLives && run.lives == 1 && !run.isSuddenDeath)
            assertFalse(run.context().rules.bonuses)
            assertEquals(kind == DailyKind.PRECISION, run.context().rules.untimedStudy)
            // No clock: a game can take as long as it takes.
            run.advance(run.config.readyDuration + 0.01)
            run.advance(600.0)
            assertEquals<Phase>(Phase.Playing, run.phase)
            repeat(5) { win(run) }
            lose(run)
            assertTrue(run.phase == Phase.Over && run.score == 5)
        }
    }

    @Test fun precisionsMemorizeGamesWaitForThePlayer() {
        val rng = SeededRNG(7)
        val sequence = MemorySequenceModel(MemorySequenceGenerator.generate(1.0, rng), untimedStudy = true)
        val sandwich = SandwichModel(SandwichGenerator.make(1.0, rng), untimedStudy = true)
        val grid = GridMemoryModel(GridMemoryGenerator.make(1.0, rng), untimedStudy = true)
        repeat(600) { sequence.step(0.1); sandwich.step(0.1); grid.step(0.1) }
        assertEquals(MemorySequenceModel.Phase.SHOWING, sequence.phase)
        assertEquals(SandwichModel.Phase.STUDYING, sandwich.phase)
        assertEquals(GridMemoryModel.Phase.STUDYING, grid.phase)
        sequence.startEarly(); sandwich.startEarly(); grid.startEarly()
        assertEquals(MemorySequenceModel.Phase.INPUT, sequence.phase)
        assertEquals(SandwichModel.Phase.BUILDING, sandwich.phase)
        assertEquals(GridMemoryModel.Phase.RECALL, grid.phase)
        // Timed as usual elsewhere.
        val timed = SandwichModel(SandwichGenerator.make(1.0, rng))
        repeat(600) { timed.step(0.1) }
        assertEquals(SandwichModel.Phase.BUILDING, timed.phase)
    }

    @Test fun everyDailyHasOneTryADay() {
        for (kind in DailyKind.entries) {
            val challenge = DailyChallenge(kind, day)
            assertEquals(1, DailyStore.triesLeft(challenge, day, store))
            assertTrue(DailyStore.beginTry(challenge, day, store))
            // A second go at the same games would be played from memory.
            assertFalse(DailyStore.beginTry(challenge, day, store))
            assertEquals(0, DailyStore.triesLeft(challenge, day, store))
        }
    }

    @Test fun aDayKeepsItsScoreAndTheBestEver() {
        val challenge = DailyChallenge(DailyKind.CLASSIC, day)
        DailyStore.beginTry(challenge, day, store)
        assertTrue(DailyStore.record(12, challenge, store))
        assertEquals(12, DailyStore.record(challenge, store).best)
        // Another day: the score is kept for that day, and it's a new best only past 12.
        val next = DailyChallenge(DailyKind.CLASSIC, tomorrow)
        assertFalse(DailyStore.record(9, next, store))
        assertEquals(9, DailyStore.record(next, store).best)
        assertEquals(12, DailyStore.allTimeBest(DailyKind.CLASSIC, store))
        assertTrue(DailyStore.record(15, DailyChallenge(DailyKind.CLASSIC, DailyDay(2026, 12, 9)), store))
        assertEquals(15, DailyStore.allTimeBest(DailyKind.CLASSIC, store))
        // Each kind keeps its own.
        assertEquals(0, DailyStore.allTimeBest(DailyKind.EXPERT, store))
    }

    @Test fun aNewDayStartsClean() {
        val challenge = DailyChallenge(DailyKind.CLASSIC, day)
        DailyStore.beginTry(challenge, day, store)
        DailyStore.record(12, challenge, store)
        val next = DailyChallenge(DailyKind.CLASSIC, tomorrow)
        assertEquals(1, DailyStore.triesLeft(next, tomorrow, store))
        assertEquals(0, DailyStore.record(next, store).best)
        // Yesterday's challenge can't be played today.
        assertFalse(DailyStore.beginTry(challenge, tomorrow, store))
    }
}

/** Practice's High score: one game over and over on the Timed clock, a tier harder every 3 wins. */
class HighScorePracticeTest {
    @Test fun climbsATierEveryThreeWinsUpToTwelve() {
        val levels = listOf(0, 2, 3, 6, 15, 18, 33, 200).map { HighScorePractice.level(it) }
        assertEquals(listOf(1, 1, 2, 3, 6, 7, 12, 12), levels.map { it.number })
        assertTrue(levels[5].tier == Tier.SIX && levels[5].speed > 1)
    }

    @Test fun playsOnlyTheChosenGameOnTheClock() {
        val session = RunSession(RunConfig.highScore(MiniGameID.STACKER).copy(recordsStats = false), 3)
        assertFalse(session.usesLives)
        assertEquals(MiniGameRules.standard, session.config.rules)
        repeat(7) {
            assertEquals(MiniGameID.STACKER, session.current.id)
            win(session)
        }
        assertEquals(Tier.THREE, session.tier)
    }

    @Test fun showsTheSplashOnTheThirdWin() {
        val session = RunSession(RunConfig.highScore(MiniGameID.CUBE_COUNT).copy(recordsStats = false), 5)
        repeat(2) { win(session) }
        session.advance(session.config.readyDuration + 0.01)
        session.finish(session.round, MiniGameResult.SUCCESS)
        session.advance(session.config.interstitialDuration + 0.01)
        assertEquals<Phase>(Phase.TierUp(Tier.TWO), session.phase)
    }

    @Test fun keepsTheBestForTheGameAloneAndNotTheModes() {
        Storage.store = InMemoryStore()
        val game = MiniGameID.NUMBER_ORDER
        val session = RunSession(RunConfig.highScore(game), 9)
        repeat(2) { win(session) }
        session.advance(session.config.readyDuration + 0.01)
        session.advance(10_000.0) // the bank and then sudden death run out
        assertEquals<Phase>(Phase.Over, session.phase)
        assertTrue(session.isNewBest)
        assertEquals(2, PracticeBestStore.best(game))
        assertEquals(0, HighScoreStore.best(RunMode.standard))
        assertEquals(0, RunLogStore.load().totalRuns)
        assertTrue(GameStatsStore.all().isEmpty())
    }

    @Test fun leavingPartWayKeepsTheScore() {
        Storage.store = InMemoryStore()
        val session = RunSession(RunConfig.highScore(MiniGameID.GRID_MATH), 12)
        win(session)
        session.abandon()
        assertEquals(1, PracticeBestStore.best(MiniGameID.GRID_MATH))
    }
}
