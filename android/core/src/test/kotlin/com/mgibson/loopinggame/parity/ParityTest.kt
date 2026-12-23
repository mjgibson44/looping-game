package com.mgibson.loopinggame.parity

import com.mgibson.loopinggame.core.*
import com.mgibson.loopinggame.games.baseball.BaseballGenerator
import com.mgibson.loopinggame.games.beattap.BeatTapGenerator
import com.mgibson.loopinggame.games.bricks.BricksGenerator
import com.mgibson.loopinggame.games.cubecount.CubeCountGenerator
import com.mgibson.loopinggame.games.deer.DeerGenerator
import com.mgibson.loopinggame.games.echo.EchoGenerator
import com.mgibson.loopinggame.games.flashcount.FlashCountGenerator
import com.mgibson.loopinggame.games.flurry.FlurryGenerator
import com.mgibson.loopinggame.games.flutter.FlutterGenerator
import com.mgibson.loopinggame.games.gridmath.GridMathGenerator
import com.mgibson.loopinggame.games.gridmemory.GridMemoryGenerator
import com.mgibson.loopinggame.games.icecoldbeer.IceColdBeerGenerator
import com.mgibson.loopinggame.games.innerclock.InnerClockGenerator
import com.mgibson.loopinggame.games.islandgolf.IslandGolfGenerator
import com.mgibson.loopinggame.games.jumper.JumperGenerator
import com.mgibson.loopinggame.games.jumper.JumperInput
import com.mgibson.loopinggame.games.keepcount.KeepCountGenerator
import com.mgibson.loopinggame.games.ledges.LedgesGenerator
import com.mgibson.loopinggame.games.memorysequence.MemorySequenceGenerator
import com.mgibson.loopinggame.games.numberorder.NumberOrderGenerator
import com.mgibson.loopinggame.games.pathfinder.PathfinderGenerator
import com.mgibson.loopinggame.games.piano.PianoGenerator
import com.mgibson.loopinggame.games.pictureselect.PictureSelectGenerator
import com.mgibson.loopinggame.games.roadcrossing.RoadCrossingGenerator
import com.mgibson.loopinggame.games.sandwich.SandwichGenerator
import com.mgibson.loopinggame.games.ski.SkiGenerator
import com.mgibson.loopinggame.games.spaceshipdefense.SpaceshipDefenseGenerator
import com.mgibson.loopinggame.games.spotdifference.SpotDifferenceGenerator
import com.mgibson.loopinggame.games.stacker.StackerGenerator
import com.mgibson.loopinggame.games.targetpractice.TargetPracticeGenerator
import com.mgibson.loopinggame.games.tetrisplacement.TetrisPlacementGenerator
import com.mgibson.loopinggame.games.unscramble.UnscrambleGenerator
import java.io.File
import java.lang.reflect.Modifier
import java.util.IdentityHashMap
import java.util.Locale
import kotlin.math.abs
import kotlin.math.max
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

/**
 * Checks Android against `parity/golden.txt`, which `parity/generate.sh` writes by running the iOS
 * app's own Swift. A failure means the two apps now play differently: see docs/PARITY.md.
 */
class ParityTest {
    private val golden: List<String> by lazy {
        generateSequence(File("").absoluteFile) { it.parentFile }
            .map { File(it, "parity/golden.txt") }.first { it.exists() }
            .readLines().filter { !it.startsWith("#") }
    }

    private fun golden(kind: String) = golden.filter { it.startsWith("$kind ") }

    private fun assertLines(kind: String, actual: List<String>) {
        val expected = golden(kind)
        for ((ios, android) in expected.zip(actual)) assertEquals(ios, android, "iOS (expected) and Android (actual) differ")
        assertEquals(expected.size, actual.size, "number of `$kind` lines")
    }

    @Test fun theGamesAreTheSame() = assertLines("game", MiniGameRegistry.all.map {
        "game ${it.id.rawValue} | ${it.title} | ${it.reward} | ${it.hidesClock} | ${it.id.challengeGroup?.name?.lowercase() ?: "none"}"
    })

    @Test fun theLevelsAreTheSame() = assertLines("level", (1..RunLevel.TOP).map(::RunLevel).map {
        "level ${it.number} ${it.tier.difficulty} ${it.speed} ${it.rewardScale} ${it.failurePenalty} ${it.reward(11.0)}"
    })

    @Test fun theModesAreTheSame() = assertLines("mode", RunMode.all.map { mode ->
        val r = mode.rules
        val start = Tier.thresholds.getValue(mode.difficulty.startTier)
        "mode ${mode.key} | ${mode.title} | ${r.bonuses} ${r.hardcore} ${r.expert} ${r.scored} ${r.untimedStudy} | " +
            (0..70).joinToString("") { "${Tier.forScore(it + start).rawValue}" }
    })

    @Test fun theRunsSettingsAreTheSame() = RunConfig().let {
        assertLines("config", listOf("config ${it.startingTime} ${it.maxBank} ${it.interstitialDuration} ${it.readyDuration} " +
            "${it.tierUpDuration} ${it.streakBonusEvery} ${it.streakBonusSeconds} ${it.startingLives} ${it.lifeBackEvery}"))
    }

    private val days = listOf(DailyDay(2026, 12, 7), DailyDay(2027, 2, 28))

    @Test fun theDailyChallengesAreTheSame() {
        assertLines("daily", DailyKind.entries.map { kind ->
            val r = kind.rules
            "daily ${kind.rawValue} | ${kind.title} | ${kind.shortTitle} | ${kind.lives} ${kind.isOneLife} | " +
                "${r.bonuses} ${r.hardcore} ${r.expert} ${r.untimedStudy} | " + (0..60).joinToString(",") { "${kind.level(it).number}" }
        })
        assertLines("dailyGames", DailyKind.entries.flatMap { kind ->
            days.map { day ->
                val challenge = DailyChallenge(kind, day)
                "dailyGames ${kind.rawValue} ${day.key} | ${challenge.title} | ${challenge.seed.toULong().toString(16)} | " +
                    challenge.games(40).joinToString(",") { it.rawValue }
            }
        })
    }

    @Test fun wholeRunsPlayOutTheSame() {
        val quiet = RunConfig(recordsStats = false)
        assertLines("run", listOf(1L to 0.8, 2L to 0.95, 3L to 0.6).flatMap { (seed, chance) ->
            RunMode.all.map { scriptedRun(it.key, quiet.copy(mode = it), seed, chance) } +
                DailyKind.entries.map { scriptedRun("daily.${it.rawValue}", quiet.playing(DailyChallenge(it, days[0])), seed, chance) } +
                scriptedRun("highScore.stacker", RunConfig.highScore(MiniGameID.STACKER).copy(recordsStats = false), seed, chance)
        })
    }

    /** The same scripted player as `scriptedRun` in parity/swift/main.swift. */
    private fun scriptedRun(name: String, config: RunConfig, seed: Long, winChance: Double): String {
        val session = RunSession(config, seed)
        val player = SeededRNG(seed xor 0xA5A5)
        val trace = mutableListOf<String>()
        while (session.phase != RunSession.Phase.Over && trace.size < 80) {
            session.advance(session.config.readyDuration + 0.01)
            val round = session.round
            session.advance(1 + 9 * player.unit())
            if (player.chance(0.2)) session.bonus(round, 2.0)
            if (player.chance(0.1)) session.penalize(round, 3.0)
            session.finish(round, if (player.chance(winChance)) MiniGameResult.SUCCESS else MiniGameResult.FAILURE)
            trace += "${session.current.id.rawValue}:${session.score}:${session.level.number}:" +
                "${"%.3f".format(Locale.ROOT, session.timeRemaining)}:${session.lives}:${if (session.isSuddenDeath) 1 else 0}"
            if (session.phase == RunSession.Phase.Over) break
            session.advance(session.config.interstitialDuration + 0.01)
            if (session.phase is RunSession.Phase.TierUp) session.advance(session.config.tierUpDuration + 0.01)
        }
        return "run $name $seed $winChance | ${trace.joinToString(" ")}"
    }

    @Test fun theRandomNumbersAreTheSame() {
        val rng = SeededRNG(42)
        assertLines("rng", listOf("rng " + List(4) { rng.next().toULong().toString(16) }.joinToString(" ") +
            " | " + List(8) { rng.nextInt(-3..17) }.joinToString(" ") +
            " | " + List(8) { rng.pick((0 until 13).toList()) }.joinToString(" ") +
            " | " + rng.shuffled((0 until 20).toList()).joinToString(" ")))
    }

    // Puzzles

    private val generators: Map<String, (Double, SeededRNG) -> Any> = mapOf(
        "cubeCount" to CubeCountGenerator::generate,
        "memorySequence" to MemorySequenceGenerator::generate,
        "gridMath" to GridMathGenerator::generate,
        "pictureSelect" to { d, r -> PictureSelectGenerator.make(d, r) },
        "stacker" to StackerGenerator::make,
        "tetrisPlacement" to TetrisPlacementGenerator::make,
        "jumper" to { d, r -> JumperGenerator.generate(d, r) },
        "targetPractice" to { d, r -> TargetPracticeGenerator.generate(d, r) },
        "targetPractice.plain" to { d, r -> TargetPracticeGenerator.generate(d, r, bonuses = false) },
        "spotDifference" to SpotDifferenceGenerator::make,
        "spaceshipDefense" to { d, r -> SpaceshipDefenseGenerator.make(d, r) },
        "spaceshipDefense.plain" to { d, r -> SpaceshipDefenseGenerator.make(d, r, bonuses = false) },
        "iceColdBeer" to { d, r -> IceColdBeerGenerator.make(d, r) },
        "iceColdBeer.plain" to { d, r -> IceColdBeerGenerator.make(d, r, withBonus = false) },
        "roadCrossing" to { d, r -> RoadCrossingGenerator.generate(d, r) },
        "roadCrossing.plain" to { d, r -> RoadCrossingGenerator.generate(d, r, bonuses = false) },
        "numberOrder" to NumberOrderGenerator::make,
        "baseball" to BaseballGenerator::make,
        "islandGolf" to { d, r -> IslandGolfGenerator.make(d, r) },
        "sandwich" to SandwichGenerator::make,
        "pathfinder" to PathfinderGenerator::make,
        "piano" to PianoGenerator::make,
        "flashCount" to FlashCountGenerator::generate,
        "gridMemory" to GridMemoryGenerator::make,
        "ski" to { d, r -> SkiGenerator.generate(d, r) },
        "ski.plain" to { d, r -> SkiGenerator.generate(d, r, bonuses = false) },
        "bricks" to { d, r -> BricksGenerator.generate(d, r) },
        "bricks.plain" to { d, r -> BricksGenerator.generate(d, r, bonuses = false) },
        "unscramble" to { d, r -> UnscrambleGenerator.make(d, r) },
        "flutter" to { d, r -> FlutterGenerator.generate(d, r) },
        "flutter.plain" to { d, r -> FlutterGenerator.generate(d, r, bonuses = false) },
        "echo" to EchoGenerator::make,
        "beatTap" to BeatTapGenerator::make,
        "ledges" to LedgesGenerator::make,
        "deer" to DeerGenerator::make,
        "innerClock" to InnerClockGenerator::make,
        "flurry" to FlurryGenerator::generate,
        "keepCount" to KeepCountGenerator::make,
    )

    @Test fun thePuzzlesAreTheSame() {
        val problems = linkedMapOf<String, MutableList<String>>()
        val seen = mutableSetOf<String>()
        for (line in golden("puzzle")) {
            val f = line.split(" ")
            val (name, tier, seed) = Triple(f[1], f[2].toInt(), f[3].toLong())
            val make = generators[name]
            if (make == null) {
                problems.getOrPut(name) { mutableListOf() } += "no Android generator in ParityTest"
                continue
            }
            seen += name
            val rng = SeededRNG(seed)
            val puzzle = make(Tier.entries[tier - 1].difficulty, rng)
            val next = rng.next().toULong().toString(16)
            val print = Fingerprint(puzzle)
            val wrong = buildList {
                if (next != f[4]) add("drew different random numbers")
                if (print.numbers.size != f[5].toInt()) add("${print.numbers.size} numbers, iOS ${f[5]}")
                else {
                    val sum = print.numbers.sum()
                    val squares = print.numbers.sumOf { it * it }
                    if (!close(sum, f[6]) || !close(squares, f[7])) add("numbers differ (sum $sum, iOS ${f[6]})")
                }
                if (print.words.size != f[8].toInt()) add("${print.words.size} words, iOS ${f[8]}")
                else if (print.wordHash != f[9]) add("words differ")
            }
            if (wrong.isNotEmpty()) problems.getOrPut(name) { mutableListOf() } += "tier $tier seed $seed: ${wrong.joinToString()}"
        }
        assertEquals(generators.keys, seen + problems.keys, "generators checked")
        assertTrue(problems.isEmpty(), "Android deals different puzzles from iOS. Compare one with\n" +
            "  parity/generate.sh puzzle <game> <tier> <seed>\n" +
            problems.entries.joinToString("\n") { (game, list) -> "  $game (${list.size} of 24): ${list.first()}" })
    }

    private fun close(android: Double, ios: String) = ios.toDouble().let { abs(android - it) <= 1e-7 * max(1.0, abs(it)) }
}

/**
 * Everything a puzzle holds, whatever its fields are called, as parity/swift/main.swift reads it:
 * its numbers, and its words (enum cases, strings, booleans).
 */
private class Fingerprint(value: Any) {
    val numbers = mutableListOf<Double>()
    val words = mutableListOf<String>()

    init { walk(value) }

    private fun walk(value: Any?) {
        when (value) {
            null -> {}
            is Boolean -> words += "$value"
            is Long -> words += value.toULong().toString(16) // Swift's UInt64: seeds
            is Number -> numbers += value.toDouble()
            is String -> words += word(value)
            is Char -> words += word("$value")
            is Enum<*> -> words += word(value.name)
            is Function<*> -> {} // a rule's closures: the tiles they pick are checked instead
            // iOS has `.jump(time)` and `.duck(time)` here.
            is JumperInput -> { words += if (value.isDuck) "duck" else "jump"; walk(value.time) }
            is Map<*, *> -> value.forEach { (k, v) -> walk(k); walk(v) }
            is ClosedFloatingPointRange<*> -> { walk(value.start); walk(value.endInclusive) }
            is IntRange -> { walk(value.first); walk(value.last) }
            is Iterable<*> -> value.forEach(::walk)
            is Array<*> -> value.forEach(::walk)
            is IntArray -> value.forEach(::walk)
            is DoubleArray -> value.forEach(::walk)
            is BooleanArray -> value.forEach(::walk)
            else -> {
                // A Swift enum with values is a sealed class here: its name is a word too.
                if (value.javaClass.superclass != Any::class.java) words += word(value.javaClass.simpleName)
                fields(value.javaClass).forEach { walk(it.get(value)) }
            }
        }
    }

    private fun fields(type: Class<*>): List<java.lang.reflect.Field> = cache.getOrPut(type) {
        generateSequence(type) { it.superclass }.takeWhile { it != Any::class.java }.flatMap { it.declaredFields.asSequence() }
            .filter { !Modifier.isStatic(it.modifiers) && !it.isSynthetic }.onEach { it.isAccessible = true }.toList()
    }

    val wordHash: String
        get() {
            var hash = 0xcbf29ce484222325uL
            for (byte in words.sorted().joinToString("|").encodeToByteArray()) hash = (hash xor byte.toUByte().toULong()) * 0x100000001b3uL
            return hash.toString(16)
        }

    companion object {
        private val cache = IdentityHashMap<Class<*>, List<java.lang.reflect.Field>>()

        fun word(text: String) = text.lowercase().replace("_", "")
    }
}
