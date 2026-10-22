package com.mgibson.loopinggame.games.beattap

import com.mgibson.loopinggame.core.MiniGameID
import com.mgibson.loopinggame.core.MiniGameRegistry
import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import com.mgibson.loopinggame.core.roundedAway
import kotlin.math.abs
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

class BeatTapTest {
    private val tiers = Tier.entries

    private fun chart(seed: Long, tier: Tier): BeatTapChart = BeatTapGenerator.make(tier.difficulty, SeededRNG(seed))

    /** Steps the game clock at the game loop's 120 Hz until `time`. */
    private fun advance(model: BeatTapModel, time: Double) {
        while (model.time < time && model.outcome == BeatTapModel.Outcome.PLAYING) model.step(1.0 / 120)
    }

    /** Taps every tile on its middle once it's halfway down the lanes, skipping the tiles in `skip`. */
    private fun play(model: BeatTapModel, skip: Set<Int> = emptySet()) {
        for ((index, note) in model.chart.notes.withIndex()) {
            advance(model, note.time - model.chart.lookAhead / 2)
            if (model.outcome != BeatTapModel.Outcome.PLAYING) return
            if (index !in skip) model.tap(note.lane, note.time)
        }
        advance(model, BeatTapGenerator.SONG_LENGTH)
    }

    // Generator

    @Test fun tierTableGetsHarder() {
        val rows = Tier.entries.map { BeatTapGenerator.settings(it) }
        assertEquals(listOf(0.6, 0.45, 0.3, 0.3, 0.3, 0.3), rows.map { it.leadIn }, "longer to get oriented on tiers 1 and 2")
        for ((easier, harder) in rows.zipWithNext()) {
            assertTrue(harder.beat < easier.beat)
            assertTrue(harder.lookAhead < easier.lookAhead)
            assertTrue(harder.hearts <= easier.hearts)
            assertTrue(harder.chordChance >= easier.chordChance)
        }
        assertEquals(listOf(1, 1, 1, 1, 1, 1), rows.map { it.hearts }, "no mistakes allowed")
        assertTrue(rows.all { it.chordChance > 0 }, "two-tile rows at every tier")
    }

    @Test fun songFitsInsideTheReward() {
        assertTrue(BeatTapGenerator.SONG_LENGTH <= MiniGameRegistry.info(MiniGameID.BEAT_TAP).reward - 3)
        for (tier in Tier.entries) {
            for (seed in 0L until 200L) {
                val c = chart(seed, tier)
                assertTrue(c.endTime + BeatTapGenerator.FINISH_DELAY <= BeatTapGenerator.SONG_LENGTH + 1e-9)
            }
        }
    }

    @Test fun generatorIsDeterministic() {
        assertEquals(chart(3, Tier.FOUR), chart(3, Tier.FOUR))
        val songs = (0L until 50L).map { seed -> chart(seed, Tier.FOUR).notes.map { it.lane } }.toSet()
        assertTrue(songs.size > 45)
    }

    @Test fun chartsArePlayable() {
        for (tier in tiers) {
            val settings = BeatTapGenerator.settings(tier)
            var chords = 0
            for (seed in 0L until 300L) {
                val c = chart(seed, tier)
                assertTrue(c.lookAhead == settings.lookAhead && c.hearts == settings.hearts)
                assertTrue(abs(c.tileLength - settings.beat * BeatTapGenerator.TILE_FRACTION) < 1e-12)
                assertTrue(c.notes.size >= 7, "seed $seed: only ${c.notes.size} notes")
                assertTrue(c.notes.first().time - c.tileLength / 2 >= c.lookAhead, "the first tile starts above the lanes")
                for (note in c.notes) assertTrue(note.lane in 0 until BeatTapChart.LANE_COUNT)
                // At most two notes at once, in different lanes.
                val byTime = c.notes.groupBy { it.time }
                for (group in byTime.values) {
                    assertTrue(group.size <= 2)
                    assertEquals(group.size, group.map { it.lane }.toSet().size)
                    if (group.size == 2) chords += 1
                }
                // Same-lane tiles are far enough apart to tap twice, never touch, and leave room between
                // their tap areas.
                for (lane in 0 until BeatTapChart.LANE_COUNT) {
                    val times = c.notes.filter { it.lane == lane }.map { it.time }
                    for ((a, b) in times.zipWithNext()) {
                        assertTrue(b - a >= BeatTapGenerator.MIN_SAME_LANE_GAP - 1e-9)
                        assertTrue(b - a > c.tileLength)
                    }
                }
                assertTrue(c.notes.zipWithNext().all { (a, b) -> a.time <= b.time }, "sorted by time")
                // Two-tile rows are spread out: never back to back or alternating with single rows.
                val doubles = byTime.filter { it.value.size == 2 }.keys.sorted()
                assertTrue(doubles.zipWithNext().all { (a, b) ->
                    b - a >= BeatTapGenerator.MIN_ROWS_BETWEEN_DOUBLES * c.beat - 1e-9
                }, "seed $seed: doubles too close together")
                // Tiles sit on the beat grid, with a tile on every row: no empty rows.
                val rows = c.notes.map { it.time }.toSet().sorted()
                assertTrue(rows.all { time ->
                    val slot = (time - c.firstBeat) / c.beat
                    abs(slot - slot.roundedAway()) < 1e-6
                })
                assertTrue(rows.zipWithNext().all { (a, b) -> abs(b - a - c.beat) < 1e-9 }, "seed $seed: an empty row")
            }
            assertTrue(chords > 0)
        }
    }

    @Test fun scaleGoesUpAndBackDown() {
        val up = (0 until 16).map { BeatTapScale.pitch(60, it, false) }
        assertEquals(listOf(60, 62, 64, 65, 67, 69, 71, 72, 71, 69, 67, 65, 64, 62, 60, 62), up)
        val down = (0 until 9).map { BeatTapScale.pitch(60, it, true) }
        assertEquals(listOf(72, 71, 69, 67, 65, 64, 62, 60, 62), down)
    }

    /** The top tile of each row plays the next note of a major scale, one step from the row before. */
    @Test fun tilesPlayAScale() {
        for (tier in tiers) {
            for (seed in 0L until 100L) {
                val c = chart(seed, tier)
                val groups = c.notes.groupBy { it.time }
                val melody = groups.toSortedMap().values.map { group -> group.maxOf { it.pitch } }
                val matches = BeatTapScale.roots.any { root ->
                    listOf(false, true).any { descendingFirst ->
                        melody.indices.all { melody[it] == BeatTapScale.pitch(root, it, descendingFirst) }
                    }
                }
                assertTrue(matches, "seed $seed")
                assertTrue(melody.all { it in 60..79 }, "C4 to G5")
                for (group in groups.values) {
                    if (group.size == 2) {
                        assertEquals(12, group.maxOf { it.pitch } - group.minOf { it.pitch }, "the harmony is an octave below")
                    }
                }
            }
        }
    }

    // Model

    @Test fun perfectPlayerWinsEveryTier() {
        for (tier in tiers) {
            for (seed in 0L until 40L) {
                val model = BeatTapModel(chart(seed, tier))
                play(model)
                assertEquals(BeatTapModel.Outcome.WON, model.outcome, "seed $seed")
                assertEquals(0, model.misses)
                assertTrue(model.states.all { it == BeatTapModel.NoteState.HIT })
                assertTrue(model.time <= model.chart.endTime + 0.01)
            }
        }
    }

    @Test fun missesUpToTheLastHeartStillWin() {
        for (tier in tiers) {
            val c = chart(8, tier)
            val model = BeatTapModel(c)
            play(model, (0 until c.hearts - 1).toSet())
            assertEquals(BeatTapModel.Outcome.WON, model.outcome)
            assertEquals(1, model.heartsLeft)

            val losing = BeatTapModel(c)
            play(losing, (0 until c.hearts).toSet())
            assertEquals(BeatTapModel.Outcome.LOST, losing.outcome)
            assertEquals(0, losing.heartsLeft)
        }
    }

    @Test fun idleOrRandomTappingLoses() {
        for (tier in tiers) {
            for (seed in 0L until 30L) {
                val idle = BeatTapModel(chart(seed, tier))
                advance(idle, BeatTapGenerator.SONG_LENGTH)
                assertEquals(BeatTapModel.Outcome.LOST, idle.outcome)

                val model = BeatTapModel(chart(seed, tier))
                val rng = SeededRNG(seed + 1000)
                while (model.outcome == BeatTapModel.Outcome.PLAYING && model.time < BeatTapGenerator.SONG_LENGTH) {
                    model.step(1.0 / 120)
                    if (rng.chance(5.0 / 120)) {
                        val spot = model.time + rng.unit() * model.chart.lookAhead
                        model.tap(rng.nextInt(0 until 4), spot)
                    }
                }
                assertEquals(BeatTapModel.Outcome.LOST, model.outcome, "seed $seed")
            }
        }
    }

    @Test fun aTapCountsAnywhereOnTheTile() {
        for (tier in tiers) {
            val c = chart(2, tier)
            val note = c.notes[0]
            val edge = c.tileLength / 2 + BeatTapModel.TOUCH_SLOP
            val cases = listOf(
                -edge - 0.002 to false, -edge + 0.002 to true, -c.tileLength / 4 to true, 0.0 to true,
                c.tileLength / 4 to true, edge - 0.002 to true, edge + 0.002 to false,
            )
            for ((offset, hits) in cases) {
                val model = BeatTapModel(c)
                // The tile is halfway down the lanes, well on screen.
                model.step(note.time - c.lookAhead / 2)
                val result = model.tap(note.lane, note.time + offset)
                assertEquals(hits, result == BeatTapModel.TapResult.Hit(0), "offset $offset")
                assertEquals(if (hits) 0 else 1, model.misses)
            }
        }
    }

    @Test fun anyMistakeLoses() {
        val c = chart(5, Tier.ONE)
        val note = c.notes[0]

        // A tap on empty space ends the round.
        val stray = BeatTapModel(c)
        stray.step(0.5)
        assertEquals(BeatTapModel.TapResult.Stray, stray.tap(0, 0.6))
        assertEquals(BeatTapModel.Outcome.LOST, stray.outcome)
        assertEquals(BeatTapModel.LaneTap(0.5, false), stray.lastTaps[0])
        assertEquals(BeatTapModel.TapResult.Ignored, stray.tap(0, 0.6), "nothing counts after the loss")

        // So does the right row in the wrong lane.
        val wrongLane = (note.lane + 1) % BeatTapChart.LANE_COUNT
        if (c.notes.none { it.time == note.time && it.lane == wrongLane }) {
            val wrong = BeatTapModel(c)
            wrong.step(note.time - c.lookAhead / 2)
            assertEquals(BeatTapModel.TapResult.Stray, wrong.tap(wrongLane, note.time))
            assertEquals(BeatTapModel.Outcome.LOST, wrong.outcome)
        }

        // A tile is hit once; tapping the same spot again is a miss.
        val model = BeatTapModel(c)
        model.step(note.time - c.lookAhead / 2)
        assertEquals(BeatTapModel.TapResult.Hit(0), model.tap(note.lane, note.time))
        assertEquals(BeatTapModel.Outcome.PLAYING, model.outcome)
        assertEquals(BeatTapModel.TapResult.Stray, model.tap(note.lane, note.time), "a tile can only be hit once")
        assertEquals(BeatTapModel.Outcome.LOST, model.outcome)
        assertEquals(BeatTapModel.TapResult.Ignored, model.tap(7, note.time))
    }

    @Test fun aTileIsMissedOnlyOnceItHasLeftTheBottom() {
        val c = chart(1, Tier.THREE)
        val model = BeatTapModel(c)
        val gone = c.notes[0].time + c.tileLength / 2
        model.step(gone - 0.01)
        assertEquals(BeatTapModel.NoteState.PENDING, model.states[0], "still partly on screen, so still tappable")
        assertEquals(BeatTapModel.TapResult.Hit(0), model.tap(c.notes[0].lane, c.notes[0].time))

        val late = BeatTapModel(c)
        late.step(gone + 0.01)
        assertEquals(BeatTapModel.NoteState.MISSED, late.states[0])
        assertEquals(1, late.misses)
    }

    // Points duel

    @Test fun earlinessRunsFromFirstSightToLastChance() {
        val c = chart(4, Tier.TWO)
        val note = c.notes[3]
        val start = BeatTapModel.firstVisible(note, c)
        val end = BeatTapModel.lastHittable(note, c)
        assertTrue(abs(end - start - (c.lookAhead + c.tileLength)) < 1e-12)
        assertEquals(1.0, BeatTapModel.earliness(start, note, c))
        assertEquals(0.0, BeatTapModel.earliness(end, note, c))
        assertTrue(abs(BeatTapModel.earliness((start + end) / 2, note, c) - 0.5) < 1e-12)
        assertEquals(1.0, BeatTapModel.earliness(start - 0.1, note, c), "within the touch slop")
    }

    /** Taps each tile as soon as it shows at the top of the lanes, on the spot at the top. */
    private fun playEarly(model: BeatTapModel) {
        for (note in model.chart.notes) {
            advance(model, BeatTapModel.firstVisible(note, model.chart))
            if (model.outcome != BeatTapModel.Outcome.PLAYING) return
            model.tap(note.lane, model.time + model.chart.lookAhead)
        }
        advance(model, BeatTapGenerator.SONG_LENGTH)
    }

    @Test fun tappingEarlierScoresMore() {
        for (tier in tiers) {
            for (seed in 0L until 20L) {
                val early = BeatTapModel(chart(seed, tier))
                playEarly(early)
                val halfway = BeatTapModel(chart(seed, tier))
                play(halfway)
                assertTrue(early.outcome == BeatTapModel.Outcome.WON && halfway.outcome == BeatTapModel.Outcome.WON, "seed $seed")
                assertTrue(early.quality > 0.95, "seed $seed: ${early.quality}")
                // Halfway down the lanes is halfway through each tile's window (less a step's rounding).
                assertTrue(abs(halfway.quality - 0.5) < 0.02, "seed $seed: ${halfway.quality}")
                val mean = halfway.chart.notes.indices.sumOf { halfway.earliness(it)!! } / halfway.chart.notes.size
                assertTrue(abs(halfway.quality - mean) < 1e-12)
            }
        }
    }

    @Test fun lossQualityIsTheShareHit() {
        val c = chart(6, Tier.ONE)
        val model = BeatTapModel(c)
        for (note in c.notes.take(3)) {
            advance(model, note.time - c.lookAhead / 2)
            model.tap(note.lane, note.time)
        }
        advance(model, BeatTapGenerator.SONG_LENGTH)
        assertEquals(BeatTapModel.Outcome.LOST, model.outcome)
        assertEquals(3, model.hitCount)
        assertTrue(abs(model.quality - 3.0 / c.notes.size) < 1e-12)
    }
}
