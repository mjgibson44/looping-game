package com.mgibson.loopinggame.games.pictureselect

import com.mgibson.loopinggame.games.pictureselect.PictureSelectColor.GREEN
import com.mgibson.loopinggame.games.pictureselect.PictureSelectColor.RED
import com.mgibson.loopinggame.games.pictureselect.PictureSelectColor.YELLOW
import com.mgibson.loopinggame.games.pictureselect.PictureSelectTag.*

private typealias Item = PictureSelectItem

class PictureSelectRule(
    val id: String,
    val phrase: String,
    val kind: Kind,
    /** Combines two attributes ("animals that can fly"). */
    val isCombined: Boolean = false,
    /** A combined rule whose second half is negated ("animals that can't fly"). Only from tier 3. */
    val isNegated: Boolean = false,
    /**
     * For combined rules: one predicate per half. Tempting decoys are drawn alternately from each half,
     * so a rare half (flying non-animals) still shows up next to a common one (non-flying animals).
     */
    val decoyHalves: List<(Item) -> Boolean> = emptyList(),
) {
    sealed class Kind {
        /**
         * `matches` returns null when the item can't be used for this rule (debatable or not applicable).
         * `tempting` marks non-matching items that look like they might match (used more at higher difficulty).
         */
        class Filter(val matches: (Item) -> Boolean?, val tempting: ((Item) -> Boolean)?) : Kind()

        /** Tap items in order of `value`, ascending or descending. */
        class Order(val value: (Item) -> Double?, val ascending: Boolean) : Kind()
    }

    val isOrder: Boolean get() = kind is Kind.Order

    /** null = item is not eligible. For order rules every item with a value is eligible and "matches". */
    fun matches(item: Item): Boolean? = when (kind) {
        is Kind.Filter -> kind.matches(item)
        is Kind.Order -> if (kind.value(item) == null) null else true
    }

    fun value(item: Item): Double? = (kind as? Kind.Order)?.value?.invoke(item)
}

object PictureSelectRules {
    private fun filter(
        id: String, phrase: String, tempting: ((Item) -> Boolean)? = null, matches: (Item) -> Boolean?,
    ) = PictureSelectRule(id, phrase, PictureSelectRule.Kind.Filter(matches, tempting))

    /** Rule on a single tag ("Select the insects"). */
    private fun tagRule(id: String, phrase: String, tag: PictureSelectTag, tempting: ((Item) -> Boolean)? = null) =
        filter(id, phrase, tempting) { it.has(tag) }

    /** "Select the animals with N legs". Non-animals never match; animals with debatable legs are skipped. */
    private fun legsRule(legs: Int, phrase: String, tempting: (Item) -> Boolean) =
        filter("legs$legs", phrase, tempting) { item ->
            if (!item.isA(ANIMAL)) false else item.legs?.let { it == legs }
        }

    /** "Select the red foods". Non-foods never match; foods with no single clear colour are skipped. */
    private fun colorFoodRule(color: PictureSelectColor, phrase: String) =
        filter("food-${color.name.lowercase()}", phrase, tempting = { it.color == color || it.isA(FOOD) }) { item ->
            if (!item.isA(FOOD)) false else item.color?.let { it == color }
        }

    /**
     * "Select the animals that can fly". Three-valued AND: an item is a clear non-match if either half is
     * clearly false (the sun is not an animal, so whether it "flies" doesn't matter), a match only if both
     * halves are clearly true, and otherwise debatable and skipped (a chicken). Tempting decoys satisfy
     * one half but not the other (a plane, a dog).
     */
    private fun combined(
        id: String, phrase: String, first: (Item) -> Boolean?, second: (Item) -> Boolean?, negated: Boolean = false,
    ) = PictureSelectRule(
        id, phrase,
        PictureSelectRule.Kind.Filter(
            matches = { item ->
                val a = first(item)
                val b = second(item)
                when {
                    a == false || b == false -> false
                    a == true && b == true -> true
                    else -> null
                }
            },
            tempting = { first(it) == true || second(it) == true },
        ),
        isCombined = true,
        isNegated = negated,
        decoyHalves = listOf({ first(it) == true }, { second(it) == true }),
    )

    private fun tag(tag: PictureSelectTag): (Item) -> Boolean? = { it.has(tag) }
    private fun color(color: PictureSelectColor): (Item) -> Boolean? = { item -> item.color?.let { it == color } }
    /** The opposite of a clear-cut attribute; still null when it's debatable. */
    private fun not(predicate: (Item) -> Boolean?): (Item) -> Boolean? = { item -> predicate(item)?.let { !it } }

    /** Two-attribute rules. Matches must be clear-cut on both attributes. */
    val combinedRules: List<PictureSelectRule> = listOf(
        combined("animals-fly", "Select the animals that can fly", tag(ANIMAL), tag(CAN_FLY)),
        combined("vehicles-fly", "Select the vehicles that can fly", tag(VEHICLE), tag(CAN_FLY)),
        combined("vehicles-wheels", "Select the vehicles with wheels", tag(VEHICLE), tag(HAS_WHEELS)),
        combined("mammals-water", "Select the mammals that live in water", tag(MAMMAL), tag(LIVES_IN_WATER)),
        combined("fruits-red", "Select the red fruits", tag(FRUIT), color(RED)),
        combined("fruits-yellow", "Select the yellow fruits", tag(FRUIT), color(YELLOW)),
        combined("vegetables-green", "Select the green vegetables", tag(VEGETABLE), color(GREEN)),
        // "Not" rules, from tier 3. The tempting decoys are the ones that have the attribute
        // (a flying animal for "animals that can't fly").
        combined("animals-noFly", "Select the animals that can't fly", tag(ANIMAL), not(tag(CAN_FLY)), negated = true),
        combined("vehicles-noWheels", "Select the vehicles without wheels", tag(VEHICLE), not(tag(HAS_WHEELS)), negated = true),
        combined("vehicles-noFly", "Select the vehicles that can't fly", tag(VEHICLE), not(tag(CAN_FLY)), negated = true),
        combined("animals-land", "Select the animals that don't live in water", tag(ANIMAL), not(tag(LIVES_IN_WATER)), negated = true),
        combined("fruits-notRed", "Select the fruits that aren't red", tag(FRUIT), not(color(RED)), negated = true),
    )

    private val singleRules: List<PictureSelectRule> = listOf(
        legsRule(6, "Select the animals with 6 legs") { item ->
            item.legs == 8 || (item.isA(ANIMAL) && (item.size ?: 1.0) <= 0.15)
        },
        legsRule(4, "Select the animals with 4 legs") { it.isA(ANIMAL) },
        legsRule(2, "Select the animals with 2 legs") { it.isA(ANIMAL) },
        legsRule(0, "Select the animals with no legs") { it.isA(ANIMAL) || it.isA(LIVES_IN_WATER) },

        tagRule("fly", "Select the things that can fly", CAN_FLY,
            tempting = { it.isA(BIRD) || it.isA(INSECT) || it.isA(VEHICLE) || it.isA(SPACE) }),
        filter("water", "Select the animals that live in water", tempting = { it.isA(ANIMAL) || it.isA(VEHICLE) }) { item ->
            item.has(LIVES_IN_WATER)?.let { lives -> item.isA(ANIMAL) && lives }
        },
        filter("notAlive", "Select the things that aren't alive", tempting = { it.isA(PLANT) }) { item ->
            item.has(ALIVE)?.let { !it }
        },
        tagRule("alive", "Select the living things", ALIVE, tempting = { it.isA(VEHICLE) || it.isA(SPACE) }),

        tagRule("birds", "Select the birds", BIRD, tempting = { it.isA(CAN_FLY) || it.isA(ANIMAL) }),
        tagRule("insects", "Select the insects", INSECT,
            tempting = { it.legs == 8 || (it.isA(ANIMAL) && (it.size ?: 1.0) <= 0.15) }),
        tagRule("fish", "Select the fish", FISH,
            tempting = { it.isA(LIVES_IN_WATER) || it.has(LIVES_IN_WATER) == null && it.isA(ANIMAL) }),
        tagRule("mammals", "Select the mammals", MAMMAL, tempting = { it.isA(ANIMAL) }),
        tagRule("reptiles", "Select the reptiles", REPTILE, tempting = { it.isA(ANIMAL) && it.legs != null }),
        tagRule("plants", "Select the plants", PLANT, tempting = { it.isA(ALIVE) }),

        tagRule("fruits", "Select the fruits", FRUIT, tempting = { it.isA(FOOD) }),
        tagRule("vegetables", "Select the vegetables", VEGETABLE, tempting = { it.isA(FOOD) }),
        colorFoodRule(RED, "Select the red foods"),
        colorFoodRule(YELLOW, "Select the yellow foods"),
        colorFoodRule(GREEN, "Select the green foods"),

        tagRule("vehicles", "Select the vehicles", VEHICLE, tempting = { it.isA(HAS_WHEELS) || it.isA(CAN_FLY) }),
        tagRule("wheels", "Select the things with wheels", HAS_WHEELS, tempting = { it.isA(VEHICLE) }),
        tagRule("space", "Select the things found in space", SPACE,
            tempting = { it.isA(CAN_FLY) || it.name == "cloud" || it.name == "rainbow" }),
        tagRule("instruments", "Select the musical instruments", INSTRUMENT,
            tempting = { it.name in listOf("microphone", "headphones", "radio") || !it.isA(ALIVE) }),
        tagRule("tools", "Select the tools", TOOL, tempting = { !it.isA(ALIVE) && !it.isA(FOOD) }),
        tagRule("balls", "Select the balls", BALL, tempting = { it.isA(FRUIT) || it.isA(SPACE) }),
        tagRule("clothes", "Select the clothes", CLOTHING, tempting = { !it.isA(ALIVE) && !it.isA(FOOD) }),

        PictureSelectRule("size-up", "Tap smallest to largest", PictureSelectRule.Kind.Order({ it.size }, true)),
        PictureSelectRule("size-down", "Tap largest to smallest", PictureSelectRule.Kind.Order({ it.size }, false)),
        PictureSelectRule("weight-up", "Tap lightest to heaviest", PictureSelectRule.Kind.Order({ it.weight }, true)),
        PictureSelectRule("weight-down", "Tap heaviest to lightest", PictureSelectRule.Kind.Order({ it.weight }, false)),
        PictureSelectRule("speed-up", "Tap slowest to fastest", PictureSelectRule.Kind.Order({ it.speed }, true)),
        PictureSelectRule("speed-down", "Tap fastest to slowest", PictureSelectRule.Kind.Order({ it.speed }, false)),
    )

    val all: List<PictureSelectRule> = singleRules + combinedRules
}
