package com.mgibson.loopinggame.games.pictureselect

import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Tier
import com.mgibson.loopinggame.games.pictureselect.PictureSelectTag.ANIMAL
import com.mgibson.loopinggame.games.pictureselect.PictureSelectTag.CAN_FLY
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue
import kotlin.test.fail

class PictureSelectTest {
    private val difficulties = listOf(0.2, 0.36, 0.52, 0.68, 0.84, 1.0)

    private fun rng(seed: Int) = SeededRNG(seed.toLong() * 0x9E37 + 101)

    /** Checks every invariant of one generated puzzle. */
    private fun validate(puzzle: PictureSelectPuzzle, difficulty: Double) {
        val params = PictureSelectGenerator.Parameters(difficulty)
        val tiles = puzzle.tiles
        assertEquals(tiles.size, tiles.map { it.name }.toSet().size, "duplicate item in ${puzzle.rule.id}")
        assertEquals(tiles.size, tiles.map { it.emoji }.toSet().size, "duplicate emoji in ${puzzle.rule.id}")

        val kind = puzzle.rule.kind
        val goal = puzzle.goal
        when {
            kind is PictureSelectRule.Kind.Filter && goal is PictureSelectPuzzle.Goal.Filter -> {
                val matches = goal.matches
                assertEquals(PictureSelectGenerator.FILTER_COLUMNS * params.filterRows, tiles.size)
                val pool = PictureSelectCatalog.all.count { puzzle.rule.matches(it) == true }
                val range = PictureSelectGenerator.matchRange(params.matches, pool)
                assertTrue(matches.size >= 2)
                assertTrue(matches.size in range, "${puzzle.rule.id} has ${matches.size} matches")
                for ((index, item) in tiles.withIndex()) {
                    val verdict = puzzle.rule.matches(item)
                    assertTrue(verdict != null, "${item.name} is debatable for ${puzzle.rule.id}")
                    assertEquals(verdict == true, index in matches, "${item.name} mismatch for ${puzzle.rule.id}")
                }
            }
            kind is PictureSelectRule.Kind.Order && goal is PictureSelectPuzzle.Goal.Order -> {
                assertEquals(params.orderCount, tiles.size)
                assertEquals(tiles.indices.toSet(), goal.order.toSet())
                val values = goal.order.map { puzzle.rule.value(tiles[it]) }
                assertTrue(values.all { it != null }, "missing value in ${puzzle.rule.id}")
                val numbers = values.filterNotNull()
                val sorted = if (kind.ascending) numbers else numbers.reversed()
                for (i in 1 until sorted.size) {
                    assertTrue(sorted[i] >= sorted[i - 1] * 3, "${puzzle.rule.id}: $sorted not 3x apart")
                    assertTrue(sorted[i] >= sorted[i - 1] * params.orderRatio - 1e-9)
                }
            }
            else -> fail("Goal kind does not match rule kind for ${puzzle.rule.id}")
        }
    }

    @Test fun catalogIsLargeAndUnique() {
        val items = PictureSelectCatalog.all
        assertTrue(items.size >= 100)
        assertEquals(items.size, items.map { it.name }.toSet().size)
        assertEquals(items.size, items.map { it.emoji }.toSet().size)
        for (item in items) {
            assertTrue(item.tags.intersect(item.unsure).isEmpty(), "${item.name} is both sure and unsure")
            for (value in listOfNotNull(item.size, item.weight, item.speed)) assertTrue(value > 0)
            if (!item.isA(ANIMAL)) assertNull(item.legs, "${item.name} has legs")
        }
    }

    @Test fun thereAreEnoughRuleTemplates() {
        val rules = PictureSelectRules.all
        assertTrue(rules.size >= 20)
        assertEquals(rules.size, rules.map { it.id }.toSet().size)
        assertTrue(rules.count { it.isOrder } >= 4)
        assertTrue(rules.count { !it.isOrder } >= 15)
        val combined = rules.filter { it.isCombined }
        assertTrue(combined.size >= 6)
        assertTrue(combined.all { !it.isOrder })
        val negated = rules.filter { it.isNegated }
        assertTrue(negated.size >= 4)
        assertTrue(negated.all { it.isCombined })
    }

    @Test fun everyRuleCanGenerateAtEveryDifficulty() {
        for (rule in PictureSelectRules.all) {
            val matchCount = PictureSelectCatalog.all.count { rule.matches(it) == true }
            val nonMatchCount = PictureSelectCatalog.all.count { rule.matches(it) == false }
            if (!rule.isOrder) {
                assertTrue(matchCount >= 2, "${rule.id} only has $matchCount matches")
                assertTrue(nonMatchCount >= 10, "${rule.id} only has $nonMatchCount distractors")
            }
            for (difficulty in difficulties) {
                for (seed in 0 until 20) {
                    val puzzle = PictureSelectGenerator.make(rule, difficulty, rng(seed))
                    assertEquals(rule.id, puzzle.rule.id)
                    validate(puzzle, difficulty)
                }
            }
        }
    }

    @Test fun randomPuzzlesSatisfyInvariants() {
        for (difficulty in difficulties) {
            val ruleIDs = mutableSetOf<String>()
            for (seed in 0 until 600) {
                val puzzle = PictureSelectGenerator.make(difficulty, rng(seed))
                ruleIDs += puzzle.rule.id
                validate(puzzle, difficulty)
            }
            // "Not" rules only appear from tier 3; everything else at every tier.
            val expected = PictureSelectRules.all.filter { Tier.of(difficulty).rawValue >= 3 || !it.isNegated }
            assertEquals(expected.map { it.id }.toSet(), ruleIDs, "not every eligible rule was picked")
        }
    }

    @Test fun combinedRulesAreAboutSeventyPercentOfTopTierFilterRounds() {
        var filters = 0
        var combined = 0
        var negated = 0
        for (seed in 0 until 1000) {
            val puzzle = PictureSelectGenerator.make(1.0, rng(seed))
            if (puzzle.rule.isOrder) continue
            filters++
            if (puzzle.rule.isCombined) combined++
            if (puzzle.rule.isNegated) negated++
        }
        val share = combined.toDouble() / filters
        assertTrue(share > 0.62 && share < 0.78, "combined share $share")
        val negatedShare = negated.toDouble() / combined
        assertTrue(negatedShare > 0.4 && negatedShare < 0.6, "negated share $negatedShare")
    }

    private fun item(name: String) = PictureSelectCatalog.all.first { it.name == name }
    private fun rule(id: String) = PictureSelectRules.all.first { it.id == id }

    @Test fun negatedRuleMatchesTheOpposite() {
        val rule = rule("animals-noFly")
        assertEquals(true, rule.matches(item("dog")))
        assertEquals(false, rule.matches(item("eagle")))
        assertEquals(false, rule.matches(item("plane")))
        assertNull(rule.matches(item("chicken"))) // whether it flies is debatable
    }

    @Test fun combinedRuleDecoysSatisfyOneHalf() {
        val rule = rule("animals-fly")
        // A plane flies but isn't an animal; a dog is an animal that can't fly: both are clear non-matches.
        assertEquals(false, rule.matches(item("plane")))
        assertEquals(false, rule.matches(item("dog")))
        assertNull(rule.matches(item("chicken"))) // debatable: never a match or decoy
        assertEquals(true, rule.matches(item("eagle")))

        // At the top tier, decoys are drawn from both halves: flying non-animals and non-flying animals.
        var bothHalvesShown = 0
        for (seed in 0 until 200) {
            val puzzle = PictureSelectGenerator.make(rule, 1.0, rng(seed))
            val flyingNonAnimal = puzzle.tiles.any { !it.isA(ANIMAL) && it.isA(CAN_FLY) }
            val groundedAnimal = puzzle.tiles.any { it.isA(ANIMAL) && it.has(CAN_FLY) == false }
            if (flyingNonAnimal && groundedAnimal) bothHalvesShown++
        }
        assertTrue(bothHalvesShown > 180)
    }

    @Test fun generationIsDeterministic() {
        val first = PictureSelectGenerator.make(0.5, rng(77))
        val second = PictureSelectGenerator.make(0.5, rng(77))
        assertEquals(first.tiles, second.tiles)
        assertEquals(first.goal, second.goal)
    }

    @Test fun hardSixLegRoundsIncludeTemptingDistractors() {
        val rule = rule("legs6")
        val eightLegged = (0 until 200).count { seed ->
            PictureSelectGenerator.make(rule, 1.0, rng(seed)).tiles.any { it.legs == 8 }
        }
        assertTrue(eightLegged > 150)
    }

    @Test fun tierTableMatchesSpec() {
        val tiers = Tier.entries.map { PictureSelectGenerator.Parameters(it.difficulty) }
        // Tier 1 is the old top tier; every tier above is at least as hard on every axis.
        assertEquals(listOf(4, 4, 5, 5, 6, 6), tiers.map { it.filterRows })
        assertEquals(listOf(2..4, 3..4, 3..5, 3..5, 4..6, 4..6), tiers.map { it.matches })
        assertEquals(listOf(0.75, 0.85, 0.85, 0.9, 0.95, 1.0), tiers.map { it.temptingShare })
        assertEquals(listOf(5, 5, 6, 6, 6, 7), tiers.map { it.orderCount })
        assertTrue(tiers.all { it.orderRatio == 3.0 })
        assertEquals(listOf(0.4, 0.5, 0.5, 0.6, 0.6, 0.7), tiers.map { it.combinedShare })
        assertEquals(listOf(0.0, 0.0, 0.3, 0.4, 0.5, 0.5), tiers.map { it.negatedShare })
        for ((lower, upper) in tiers.zipWithNext()) {
            assertTrue(upper.filterRows >= lower.filterRows)
            assertTrue(upper.matches.first >= lower.matches.first)
            assertTrue(upper.temptingShare >= lower.temptingShare)
            assertTrue(upper.orderCount >= lower.orderCount)
            assertTrue(upper.combinedShare >= lower.combinedShare)
        }
    }

    // Model

    private fun puzzle(ruleID: String, seed: Int = 1, difficulty: Double = 0.35) =
        PictureSelectGenerator.make(rule(ruleID), difficulty, rng(seed))

    @Test fun tappingAllMatchesWins() {
        val p = puzzle("insects")
        val goal = assertNotNull(p.goal as? PictureSelectPuzzle.Goal.Filter, "wrong goal")
        val model = PictureSelectModel(p)
        for ((i, tile) in goal.matches.sorted().withIndex()) {
            assertEquals(PictureSelectModel.Outcome.PLAYING, model.outcome)
            model.tap(tile)
            model.tap(tile) // a repeat tap on a selected tile is ignored
            assertEquals(i + 1, model.selected.size)
        }
        assertEquals(PictureSelectModel.Outcome.WON, model.outcome)
    }

    @Test fun tappingANonMatchLoses() {
        val p = puzzle("fruits")
        val matches = assertNotNull(p.goal as? PictureSelectPuzzle.Goal.Filter, "wrong goal").matches
        val model = PictureSelectModel(p)
        model.tap(matches.first())
        val wrong = p.tiles.indices.first { it !in matches }
        model.tap(wrong)
        assertEquals(PictureSelectModel.Outcome.LOST, model.outcome)
        assertEquals(wrong, model.wrongTile)
        model.tap(matches.sorted().last())
        assertEquals(PictureSelectModel.Outcome.LOST, model.outcome)
    }

    @Test fun tappingInOrderWins() {
        val p = puzzle("weight-up", difficulty = 1.0)
        val order = assertNotNull(p.goal as? PictureSelectPuzzle.Goal.Order, "wrong goal").order
        val model = PictureSelectModel(p)
        for ((i, tile) in order.withIndex()) {
            model.tap(tile)
            assertEquals(i + 1, model.orderNumber(tile))
        }
        assertEquals(PictureSelectModel.Outcome.WON, model.outcome)
    }

    @Test fun tappingOutOfOrderLoses() {
        val p = puzzle("speed-down")
        val order = assertNotNull(p.goal as? PictureSelectPuzzle.Goal.Order, "wrong goal").order
        val model = PictureSelectModel(p)
        model.tap(order[0])
        model.tap(order[0]) // ignored, already tapped
        assertEquals(PictureSelectModel.Outcome.PLAYING, model.outcome)
        model.tap(order[2])
        assertEquals(PictureSelectModel.Outcome.LOST, model.outcome)
        assertEquals(order[2], model.wrongTile)
    }
}
