package com.mgibson.loopinggame.ui.screens

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.outlined.Circle
import com.mgibson.loopinggame.ui.components.Divider
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.mgibson.loopinggame.core.GameSelector
import com.mgibson.loopinggame.core.Haptics
import com.mgibson.loopinggame.core.MiniGameContext
import com.mgibson.loopinggame.core.MiniGameID
import com.mgibson.loopinggame.core.MiniGameInfo
import com.mgibson.loopinggame.core.MiniGameRegistry
import com.mgibson.loopinggame.core.MiniGameResult
import com.mgibson.loopinggame.core.MiniGameRules
import com.mgibson.loopinggame.core.RunSession
import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Sound
import com.mgibson.loopinggame.core.Tier
import com.mgibson.loopinggame.games.MiniGameView
import com.mgibson.loopinggame.ui.components.AppFont
import com.mgibson.loopinggame.ui.components.Theme
import com.mgibson.loopinggame.ui.components.card
import com.mgibson.loopinggame.ui.components.symbol
import kotlin.random.Random

/** The rules a mode plays a game with, for trying the Lives and Points versions. */
enum class PracticeRules(val title: String, val rules: MiniGameRules) {
    STANDARD("Timed", MiniGameRules.standard),
    LIVES("Lives", MiniGameRules(bonuses = false)),
    LIVES_EXPERT("Lives Expert", MiniGameRules(bonuses = false, hardcore = true, expert = true)),
    POINTS("Points", MiniGameRules(bonuses = false, scored = true));

    companion object {
        fun fromTitle(title: String?): PracticeRules? = entries.firstOrNull { it.title.equals(title, ignoreCase = true) }
    }
}

private enum class PracticeMode(val title: String) { ONE("One game"), SEVERAL("Several games") }

/**
 * Play mini games with no time bank: one game at a chosen tier, or a mix of several games and tiers back
 * to back. Used for learning games, testing and tuning.
 */
@Composable
fun PracticeView(
    onExit: () -> Unit,
    initialTier: Tier = Tier.ONE,
    initialGame: MiniGameID? = null,
    initialRules: PracticeRules = PracticeRules.STANDARD,
    initialSeed: Long? = null,
) {
    var mode by remember { mutableStateOf(PracticeMode.ONE) }
    var tier by remember { mutableStateOf(initialTier) }
    var rules by remember { mutableStateOf(initialRules) }
    var tiers by remember { mutableStateOf(setOf(initialTier)) }
    var picked by remember { mutableStateOf(setOf<MiniGameID>()) }
    var selected by remember { mutableStateOf(initialGame) }
    var plan by remember { mutableStateOf<Pair<List<MiniGameID>, List<Tier>>?>(null) }

    val current = selected
    val currentPlan = plan
    when {
        current != null -> {
            BackHandler { selected = null }
            PracticeGameScreen(MiniGameRegistry.info(current), tier, rules.rules, onClose = { selected = null }, initialSeed = initialSeed)
            return
        }
        currentPlan != null -> {
            BackHandler { plan = null }
            PracticeSessionScreen(currentPlan.first, currentPlan.second, onClose = { plan = null })
            return
        }
    }
    BackHandler(onBack = onExit)

    val canStart = mode == PracticeMode.SEVERAL && picked.isNotEmpty() && tiers.isNotEmpty()
    Column(Modifier.fillMaxSize().background(Theme.background)) {
        TopBar("Practice", leading = "Done", onLeading = onExit)
        LazyColumn(Modifier.weight(1f).fillMaxWidth().padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            item { Segmented(PracticeMode.entries.map { it.title }, mode.ordinal) { mode = PracticeMode.entries[it] } }
            if (mode == PracticeMode.ONE) {
                item { SectionHeader("Rules") }
                item { Segmented(PracticeRules.entries.map { it.title }, rules.ordinal) { rules = PracticeRules.entries[it] } }
                item { SectionHeader("Tier") }
                item { Segmented(Tier.entries.map { "${it.rawValue}" }, tier.ordinal) { tier = Tier.entries[it] } }
            } else {
                item { SectionHeader("Tiers") }
                item {
                    Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                        for (t in Tier.entries) {
                            val on = t in tiers
                            Box(
                                Modifier.weight(1f).heightIn(min = 34.dp)
                                    .background(if (on) Theme.accent else Theme.surfaceStrong, RoundedCornerShape(50))
                                    .clickableNoRipple { tiers = if (on) (if (tiers.size > 1) tiers - t else tiers) else tiers + t },
                                contentAlignment = Alignment.Center,
                            ) {
                                Text("${t.rawValue}", style = AppFont.headline, fontWeight = FontWeight.Bold, color = if (on) Color.White else Theme.ink)
                            }
                        }
                    }
                }
                item {
                    Text("Every game is played at the lowest tier, then every game at the next tier, and so on.",
                        style = AppFont.footnote, color = Theme.mutedInk)
                }
            }
            item {
                Row(Modifier.padding(top = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                    SectionHeader("Games")
                    if (mode == PracticeMode.SEVERAL) {
                        val all = MiniGameID.entries
                        val count = all.count { it in picked }
                        if (count > 0) Text("  $count of ${all.size}", style = AppFont.footnote, color = Theme.mutedInk)
                        Spacer(Modifier.weight(1f))
                        Text(
                            if (count == all.size) "Clear" else "Select all", style = AppFont.footnote, fontWeight = FontWeight.SemiBold,
                            color = Theme.accent,
                            modifier = Modifier.clickableNoRipple { picked = if (count == all.size) emptySet() else all.toSet() },
                        )
                    }
                }
            }
            items(MiniGameRegistry.all, key = { it.id }) { game ->
                val isPicked = game.id in picked
                Row(
                    Modifier.fillMaxWidth().card().clickableNoRipple {
                        if (mode == PracticeMode.ONE) selected = game.id
                        else picked = if (isPicked) picked - game.id else picked + game.id
                    }.padding(horizontal = 12.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    if (mode == PracticeMode.SEVERAL) {
                        Icon(if (isPicked) Icons.Filled.CheckCircle else Icons.Outlined.Circle, null,
                            tint = if (isPicked) Theme.accent else Theme.mutedInk, modifier = Modifier.size(24.dp))
                    }
                    Box(Modifier.size(28.dp).background(Theme.accent, RoundedCornerShape(7.dp)), contentAlignment = Alignment.Center) {
                        Icon(game.id.symbol, null, tint = Color.White, modifier = Modifier.size(18.dp))
                    }
                    Text(game.title, style = AppFont.body, color = Theme.ink)
                }
            }
            item { Spacer(Modifier.height(16.dp)) }
        }
        if (canStart) {
            Box(Modifier.fillMaxWidth().background(Theme.surface).padding(horizontal = 16.dp, vertical = 10.dp)) {
                Row(
                    Modifier.fillMaxWidth().heightIn(min = 56.dp).background(Theme.accent, RoundedCornerShape(Theme.cornerRadius))
                        .clickableNoRipple {
                            plan = MiniGameRegistry.all.map { it.id }.filter { it in picked } to Tier.entries.filter { it in tiers }
                        },
                    horizontalArrangement = Arrangement.Center, verticalAlignment = Alignment.CenterVertically,
                ) {
                    Icon(Icons.Filled.PlayArrow, null, tint = Color.White)
                    Text("Start Practice", style = AppFont.title3, fontWeight = AppFont.heavy, color = Color.White)
                }
            }
        }
    }
}

@Composable
private fun SectionHeader(title: String) {
    Text(title.uppercase(), style = AppFont.footnote, color = Theme.mutedInk, modifier = Modifier.padding(top = 8.dp))
}

/** A segmented control: one capsule per option, the selected one highlighted. */
@Composable
fun Segmented(options: List<String>, selected: Int, onSelect: (Int) -> Unit) {
    Row(Modifier.fillMaxWidth().background(Theme.surfaceStrong, RoundedCornerShape(9.dp)).padding(2.dp)) {
        options.forEachIndexed { index, title ->
            val on = index == selected
            Box(
                Modifier.weight(1f).heightIn(min = 32.dp)
                    .background(if (on) Theme.dynamic(Color.White, Color(0xFF636366)) else Color.Transparent, RoundedCornerShape(7.dp))
                    .clickableNoRipple { onSelect(index) },
                contentAlignment = Alignment.Center,
            ) {
                Text(title, style = AppFont.footnote, fontWeight = if (on) FontWeight.SemiBold else FontWeight.Normal,
                    color = Theme.ink, maxLines = 1, textAlign = TextAlign.Center)
            }
        }
    }
}

/** A navigation bar: a text button on the left and a centred title (and caption). */
@Composable
fun TopBar(title: String, caption: String? = null, leading: String, onLeading: () -> Unit, trailing: @Composable () -> Unit = {}) {
    Box(Modifier.fillMaxWidth().height(52.dp).padding(horizontal = 16.dp)) {
        Text(leading, style = AppFont.body, color = Theme.accent, modifier = Modifier.align(Alignment.CenterStart).clickableNoRipple(onLeading))
        Column(Modifier.align(Alignment.Center), horizontalAlignment = Alignment.CenterHorizontally) {
            Text(title, style = AppFont.headline, color = Theme.ink)
            if (caption != null) Text(caption, style = AppFont.caption, color = Theme.mutedInk)
        }
        Box(Modifier.align(Alignment.CenterEnd)) { trailing() }
    }
}

/**
 * Plays every chosen game once, in random order, at the lowest chosen tier, then every game again at the
 * next tier, and so on. After the highest tier it starts over at the lowest.
 */
@Composable
private fun PracticeSessionScreen(games: List<MiniGameID>, tiers: List<Tier>, onClose: () -> Unit) {
    val rng = remember { SeededRNG(Random.nextLong()) }
    val selector = remember { GameSelector(games) }
    var game by remember { mutableStateOf(selector.next(rng)) }
    var tierIndex by remember { mutableIntStateOf(0) }
    var playedAtTier by remember { mutableIntStateOf(1) }
    var round by remember { mutableIntStateOf(0) }
    var played by remember { mutableIntStateOf(0) }
    var wins by remember { mutableIntStateOf(0) }
    val tier = tiers[tierIndex]
    key(round) {
        PracticeGameScreen(
            MiniGameRegistry.info(game), tier, MiniGameRules.standard, onClose = onClose,
            caption = if (played == 0) "Tier ${tier.rawValue}" else "Tier ${tier.rawValue} · $wins of $played won",
            nextTitle = "Next game",
            onResult = { result ->
                played += 1
                if (result == MiniGameResult.SUCCESS) wins += 1
            },
            onNext = {
                // The selector starts a fresh cycle once every game has been played, which is when the tier steps up.
                if (playedAtTier >= games.size) {
                    tierIndex = (tierIndex + 1) % tiers.size
                    playedAtTier = 0
                }
                game = selector.next(rng)
                playedAtTier += 1
                round += 1
            },
        )
    }
}

@Composable
fun PracticeGameScreen(
    game: MiniGameInfo,
    tier: Tier,
    rules: MiniGameRules,
    onClose: () -> Unit,
    /** Shown under the title; defaults to the tier. */
    caption: String? = null,
    nextTitle: String = "Next",
    onResult: ((MiniGameResult) -> Unit)? = null,
    /** Replaces "Next" (a new seed of the same game) when set. */
    onNext: (() -> Unit)? = null,
    initialSeed: Long? = null,
) {
    var attempt by remember { mutableIntStateOf(0) }
    var seed by remember { mutableStateOf(initialSeed ?: Random.nextLong()) }
    var result by remember { mutableStateOf<MiniGameResult?>(null) }
    var penalties by remember { mutableDoubleStateOf(0.0) }
    var bonuses by remember { mutableDoubleStateOf(0.0) }
    var quality by remember { mutableStateOf<Double?>(null) }

    fun restart(newSeed: Boolean) {
        if (newSeed) seed = Random.nextLong()
        penalties = 0.0
        bonuses = 0.0
        quality = null
        result = null
        attempt += 1
    }

    val captionText = caption ?: if (rules.scored && quality != null) {
        "Tier ${tier.rawValue} · Quality ${(quality!! * 100).toInt()}%"
    } else {
        "Tier ${tier.rawValue}"
    }
    Column(Modifier.fillMaxSize().background(Theme.background)) {
        TopBar(game.title, captionText, leading = "Close", onLeading = onClose) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                if (bonuses > 0) Text("+%.0fs".format(bonuses), style = AppFont.headline, color = Theme.success)
                if (penalties > 0) Text("−%.0fs".format(penalties), style = AppFont.headline, color = Theme.failure)
            }
        }
        Box(Modifier.fillMaxWidth().weight(1f), contentAlignment = Alignment.Center) {
            val finished = result
            if (finished != null) {
                Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(24.dp)) {
                    ResultCard(
                        finished,
                        if (finished == MiniGameResult.SUCCESS) tier.reward(game.reward) else -tier.failurePenalty,
                        RunSession.RoundSummary(gameBonus = if (finished == MiniGameResult.SUCCESS) bonuses else 0.0),
                    )
                    Text("Seed ${java.lang.Long.toHexString(seed)}", style = AppFont.caption, fontFamily = FontFamily.Monospace, color = Theme.mutedInk)
                    Row(Modifier.padding(horizontal = 24.dp), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        BarButton("Same puzzle", prominent = false, modifier = Modifier.width(150.dp)) { restart(newSeed = false) }
                        BarButton(nextTitle, prominent = true, modifier = Modifier.width(150.dp)) {
                            if (onNext != null) onNext() else restart(newSeed = true)
                        }
                    }
                }
            } else {
                key(attempt) {
                    val thisAttempt = attempt
                    val ctx = remember {
                        MiniGameContext(
                            difficulty = tier.difficulty,
                            seed = seed,
                            finish = { outcome ->
                                if (attempt == thisAttempt && result == null) {
                                    if (outcome == MiniGameResult.SUCCESS) Haptics.success() else Haptics.failure()
                                    result = outcome
                                    onResult?.invoke(outcome)
                                }
                            },
                            penalize = { seconds ->
                                if (attempt == thisAttempt) {
                                    Haptics.warning()
                                    penalties += seconds
                                }
                            },
                            bonus = { seconds ->
                                if (attempt == thisAttempt && result == null && seconds > 0) {
                                    Sound.play(Sound.Effect.BONUS)
                                    bonuses += seconds
                                }
                            },
                            rules = rules,
                            score = { q -> if (attempt == thisAttempt) quality = q },
                        )
                    }
                    MiniGameView(game.id, ctx)
                }
            }
        }
    }
}
