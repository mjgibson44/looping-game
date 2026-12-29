package com.mgibson.loopinggame.core

import kotlinx.serialization.Serializable
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneOffset
import java.time.temporal.ChronoUnit

/** The four challenges set each day. Each climbs through the tiers the way the solo run of its difficulty does. */
enum class DailyKind(
    /** Keys the saved scores (and, on iOS, the Game Center boards), so it must never change. */
    val rawValue: String,
    /** "Classic", "Expert", "Puzzle Precision", "Golden Thumb". */
    val title: String,
    /** For the home screen's small cards. */
    val shortTitle: String,
    /** The solo difficulty it plays like. */
    val difficulty: RunDifficulty,
    /** Lives at the start, which is also the most the run can win back to. */
    val lives: Int,
) {
    /** A Lives run with 5 lives from tier 1, on every game. */
    CLASSIC("classic", "Classic", "Classic", RunDifficulty.CLASSIC, 5),
    /** A Lives run with 3 lives from tier 4 with Lives Expert's rules, on every game. */
    EXPERT("expert", "Expert", "Expert", RunDifficulty.EXPERT, 3),
    /** Puzzle Precision: only the puzzle games, from tier 1, with one life. */
    PRECISION("marathon", "Puzzle Precision", "Precision", RunDifficulty.CLASSIC, 1),
    /** Golden Thumb: only the skill games, from tier 1, with one life. */
    BTC("gauntlet", "Golden Thumb", "Golden Thumb", RunDifficulty.CLASSIC, 1);

    /** The games it draws from. */
    val games: List<MiniGameID>
        get() = when (this) {
            CLASSIC, EXPERT -> MiniGameID.entries
            PRECISION -> MiniGameID.entries.filter { it.challengeGroup == ChallengeGroup.PUZZLE }
            BTC -> MiniGameID.entries.filter { it.challengeGroup == ChallengeGroup.SKILL }
        }

    /** Puzzle Precision and Golden Thumb have one life: the first loss ends the run. */
    val isOneLife: Boolean get() = this == PRECISION || this == BTC

    /** Every daily is a Lives run, with no clock. */
    val mode: RunMode get() = RunMode(RunStyle.LIVES, difficulty)

    val startTier: Tier get() = difficulty.startTier

    /**
     * The level a run with this many wins is on. Classic and Expert climb like the solo run (tier 2
     * after 8 wins from tier 1, and so on), counted from the starting tier, to tier 6; the one-life
     * dailies climb faster ([oneLifeThresholds]) and go on past tier 6 to level 12.
     */
    fun level(score: Int): RunLevel {
        val wins = score.coerceAtLeast(0)
        if (isOneLife) {
            val six = oneLifeThresholds.last()
            if (wins < six) return RunLevel(1 + oneLifeThresholds.count { wins >= it })
            return RunLevel(6 + (wins - six) / WINS_PER_LEVEL_PAST_SIX)
        }
        return RunLevel(Tier.forScore(wins + Tier.thresholds.getValue(startTier)))
    }

    /**
     * Each plays by its Lives mode's rules (no bonuses). Puzzle Precision also lets the player study a
     * memorize game for as long as they like.
     */
    val rules: MiniGameRules get() = mode.rules.copy(untimedStudy = this == PRECISION)

    companion object {
        /**
         * Wins at which a one-life daily reaches tiers 2 to 6: about three times as fast as a solo run's
         * 8, 18, 30, 44 and 60, since one life ends most runs early.
         */
        val oneLifeThresholds = listOf(3, 7, 11, 16, 21)
        /**
         * Both one-life dailies keep climbing past tier 6: a level every this many wins (level 7 at 26
         * wins), up to [RunLevel.TOP].
         */
        const val WINS_PER_LEVEL_PAST_SIX = 5

        fun fromRaw(raw: String?): DailyKind? = entries.firstOrNull { it.rawValue == raw }
    }
}

/** Which one-life daily a game belongs to. */
enum class ChallengeGroup {
    /** Puzzle Precision: something to work out or memorize at your own pace. */
    PUZZLE,
    /** Golden Thumb: skill and reflexes. */
    SKILL,
}

/**
 * Puzzle Precision's and Golden Thumb's games. Null for the games that are only in the Classic and Expert
 * dailies: ones that are easy to fail on a single beat of timing or memory (Piano, Echo, Block Fit, Flash
 * Count, Inner Clock) and Oh Deer. Every new game must be placed here.
 */
val MiniGameID.challengeGroup: ChallengeGroup?
    get() = when (this) {
        MiniGameID.CUBE_COUNT, MiniGameID.MEMORY_SEQUENCE, MiniGameID.GRID_MATH, MiniGameID.PICTURE_SELECT,
        MiniGameID.SPOT_DIFFERENCE, MiniGameID.NUMBER_ORDER, MiniGameID.SANDWICH, MiniGameID.PATHFINDER,
        MiniGameID.GRID_MEMORY, MiniGameID.UNSCRAMBLE,
        -> ChallengeGroup.PUZZLE
        MiniGameID.LEDGES, MiniGameID.BASEBALL, MiniGameID.TARGET_PRACTICE, MiniGameID.SPACESHIP_DEFENSE,
        MiniGameID.SKI, MiniGameID.BEAT_TAP, MiniGameID.BRICKS, MiniGameID.JUMPER, MiniGameID.ICE_COLD_BEER,
        MiniGameID.ISLAND_GOLF, MiniGameID.ROAD_CROSSING, MiniGameID.FLUTTER, MiniGameID.STACKER,
        MiniGameID.FLURRY, MiniGameID.KEEP_COUNT,
        -> ChallengeGroup.SKILL
        MiniGameID.DEER, MiniGameID.PIANO, MiniGameID.ECHO, MiniGameID.TETRIS_PLACEMENT,
        MiniGameID.FLASH_COUNT, MiniGameID.INNER_CLOCK,
        -> null
    }

/**
 * A challenge day. Days change at midnight Pacific Standard Time (08:00 UTC) at the same moment for
 * everyone, on iOS and Android alike. The offset is fixed, so in summer the games change at 1 AM Pacific.
 */
data class DailyDay(val year: Int, val month: Int, val day: Int) {
    /** "2026-12-07". Also what the day's games are drawn from, so it must never change. */
    val key: String
        get() = "${year.toString().padStart(4, '0')}-${month.toString().padStart(2, '0')}-${day.toString().padStart(2, '0')}"

    /** Days are numbered from 1 on 1 December 2026. */
    val number: Int
        get() = ChronoUnit.DAYS.between(LocalDate.of(2026, 12, 1), LocalDate.of(year, month, day)).toInt() + 1

    companion object {
        private val zone = ZoneOffset.ofHours(-8)

        fun at(date: Instant): DailyDay = date.atOffset(zone).let { DailyDay(it.year, it.monthValue, it.dayOfMonth) }

        val today: DailyDay get() = at(Instant.now())

        /** When the next day's games arrive. */
        fun nextStart(after: Instant = Instant.now()): Instant =
            after.atOffset(zone).toLocalDate().plusDays(1).atStartOfDay().toInstant(zone)

        /** "15h 26m", or "1m" in the last minute: how long until [nextStart]. */
        fun countdown(from: Instant = Instant.now()): String {
            val seconds = ChronoUnit.SECONDS.between(from, nextStart(from))
            val minutes = ((seconds + 59) / 60).coerceAtLeast(1)
            return if (minutes >= 60) "${minutes / 60}h ${minutes % 60}m" else "${minutes}m"
        }
    }
}

/**
 * One day's challenge of one kind: the same games in the same order with the same layouts for everyone,
 * and one try at it.
 */
data class DailyChallenge(val kind: DailyKind, val day: DailyDay = DailyDay.today) {
    /** "Daily Classic #7", "Daily Golden Thumb #7". */
    val title: String get() = "Daily ${kind.title} #${day.number}"

    /**
     * What the run's games and their layouts are drawn from: the day and the kind, hashed (FNV-1a) so
     * every phone, iOS or Android, works out the same number.
     */
    val seed: Long
        get() {
            var hash = -0x340d631b7bdddcdbL // 0xcbf29ce484222325
            for (byte in "${day.key}.${kind.rawValue}".toByteArray()) {
                hash = hash xor (byte.toLong() and 0xff)
                hash *= 0x0000_0100_0000_01b3L
            }
            return hash
        }

    /** The first games of the day, in order. */
    fun games(count: Int): List<MiniGameID> {
        val rng = SeededRNG(seed)
        val selector = GameSelector(kind.games)
        return List(count) { selector.next(rng).also { rng.next() } }
    }

    companion object {
        /** One try a day at every daily: a second go at the same games would be played from memory. */
        const val TRIES_PER_DAY = 1
    }
}

/** What the player has done with a day's challenge. */
@Serializable
data class DailyRecord(
    val day: String,
    /** Tries started (one a day). */
    val tries: Int = 0,
    /** The day's score. */
    val best: Int = 0,
)

/** Saves whether today's challenges have been tried and what they scored, and the best ever for each kind. */
object DailyStore {
    private fun key(kind: DailyKind) = "daily.${kind.rawValue}"
    private fun bestKey(kind: DailyKind) = "daily.best.${kind.rawValue}"

    /** The record for the challenge's day; a new day starts clean. */
    fun record(challenge: DailyChallenge, store: KeyValueStore = Storage.store): DailyRecord {
        val saved = store.getString(key(challenge.kind))
            ?.let { runCatching { Storage.json.decodeFromString(DailyRecord.serializer(), it) }.getOrNull() }
        return if (saved?.day == challenge.day.key) saved else DailyRecord(challenge.day.key)
    }

    private fun save(record: DailyRecord, kind: DailyKind, store: KeyValueStore) =
        store.putString(key(kind), Storage.json.encodeToString(DailyRecord.serializer(), record))

    /** Tries left today. A challenge from another day has none. */
    fun triesLeft(challenge: DailyChallenge, today: DailyDay = DailyDay.today, store: KeyValueStore = Storage.store): Int =
        if (challenge.day != today) 0
        else (DailyChallenge.TRIES_PER_DAY - record(challenge, store).tries).coerceAtLeast(0)

    /** Uses one of today's tries. False when there are none left. */
    fun beginTry(challenge: DailyChallenge, today: DailyDay = DailyDay.today, store: KeyValueStore = Storage.store): Boolean {
        if (triesLeft(challenge, today, store) <= 0) return false
        val entry = record(challenge, store)
        save(entry.copy(tries = entry.tries + 1), challenge.kind, store)
        return true
    }

    /** Saves the day's score. Returns true when it beats every earlier day's at this kind. */
    fun record(score: Int, challenge: DailyChallenge, store: KeyValueStore = Storage.store): Boolean {
        val isNewBest = score > allTimeBest(challenge.kind, store)
        if (isNewBest) store.putInt(bestKey(challenge.kind), score)
        val entry = record(challenge, store)
        if (score > entry.best) save(entry.copy(best = score), challenge.kind, store)
        return isNewBest
    }

    fun allTimeBest(kind: DailyKind, store: KeyValueStore = Storage.store): Int = store.getInt(bestKey(kind)) ?: 0
}
