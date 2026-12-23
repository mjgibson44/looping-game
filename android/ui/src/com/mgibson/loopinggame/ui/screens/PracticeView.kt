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
import com.mgibson.loopinggame.core.HighScorePractice
import com.mgibson.loopinggame.core.MiniGameContext
import com.mgibson.loopinggame.core.MiniGameID
import com.mgibson.loopinggame.core.MiniGameInfo
import com.mgibson.loopinggame.core.MiniGameRegistry
import com.mgibson.loopinggame.core.MiniGameResult
import com.mgibson.loopinggame.core.MiniGameRules
import com.mgibson.loopinggame.core.PracticeBestStore
import com.mgibson.loopinggame.core.RunConfig
import com.mgibson.loopinggame.core.RunLevel
import com.mgibson.loopinggame.core.RunSession
import com.mgibson.loopinggame.core.SeededRNG
import com.mgibson.loopinggame.core.Sound
import com.mgibson.loopinggame.core.roundToIntAway
import com.mgibson.loopinggame.games.MiniGameView
import com.mgibson.loopinggame.ui.components.AppFont
import com.mgibson.loopinggame.ui.components.GameLoopPaused
import com.mgibson.loopinggame.ui.components.Theme
import com.mgibson.loopinggame.ui.components.card
import com.mgibson.loopinggame.ui.components.symbol
import kotlin.random.Random

/**
 * The rules a mode plays a game with. Practice always plays the Timed rules; debug builds can open a game
 * with another set (`-rules`) to try the Lives and Points versions.
 */
enum class PracticeRules(val title: String, val rules: MiniGameRules) {
    STANDARD("Timed", MiniGameRules.standard),
    LIVES("Lives", MiniGameRules(bonuses = false)),
    LIVES_EXPERT("Lives Expert", MiniGameRules(bonuses = false, hardcore = true, expert = true)),
    POINTS("Points", MiniGameRules(bonuses = false, scored = true));

    companion object {
        fun fromTitle(title: String?): PracticeRules? = entries.firstOrNull { it.title.equals(title, ignoreCase = true) }
    }
}

private enum class PracticeMode(val title: String) { ONE("One game"), SEVERAL("Several games"), HIGH_SCORE("High score") }

/** Every tier Practice offers: the 6 tiers, then the faster levels 7...12. */
private val practiceLevels = (1..RunLevel.TOP).map(::RunLevel)

/**
 * Play mini games with no time bank: one game at a chosen tier, or a mix of several games and tiers back
 * to back. Or High score: one game over and over on the Timed clock, a tier harder every 3 wins, with a
 * best score for each game. Used for learning games, testing and tuning.
 */
@Composable
fun PracticeView(
    onExit: () -> Unit,
    initialLevel: RunLevel = RunLevel(1),
    initialGame: MiniGameID? = null,
    initialRules: PracticeRules = PracticeRules.STANDARD,
    initialSeed: Long? = null,
) {
    var mode by remember { mutableStateOf(PracticeMode.ONE) }
    // Past 6 the game keeps its tier 6 settings and runs faster (`RunLevel`).
    var level by remember { mutableStateOf(initialLevel) }
    var levels by remember { mutableStateOf(setOf(initialLevel)) }
    var picked by remember { mutableStateOf(setOf<MiniGameID>()) }
    var selected by remember { mutableStateOf(initialGame) }
    var plan by remember { mutableStateOf<Pair<List<MiniGameID>, List<RunLevel>>?>(null) }
    var highScoreGame by remember { mutableStateOf<MiniGameID?>(null) }

    val current = selected
    val currentPlan = plan
    val currentHighScore = highScoreGame
    when {
        currentHighScore != null -> {
            RunView(remember { RunConfig.highScore(currentHighScore) }, onExit = { highScoreGame = null })
            return
        }
        current != null -> {
            BackHandler { selected = null }
            PracticeGameScreen(MiniGameRegistry.info(current), level, initialRules.rules, onClose = { selected = null }, initialSeed = initialSeed)
            return
        }
        currentPlan != null -> {
            BackHandler { plan = null }
            PracticeSessionScreen(currentPlan.first, currentPlan.second, onClose = { plan = null })
            return
        }
    }
    BackHandler(onBack = onExit)

    val canStart = mode == PracticeMode.SEVERAL && picked.isNotEmpty()
    Column(Modifier.fillMaxSize().background(Theme.background)) {
        TopBar("Practice", onClose = onExit)
        LazyColumn(Modifier.weight(1f).fillMaxWidth().padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            item { Segmented(PracticeMode.entries.map { it.title }, mode.ordinal) { mode = PracticeMode.entries[it] } }
            when (mode) {
                PracticeMode.ONE -> {
                    item { SectionHeader("Tier") }
                    item { Segmented(practiceLevels.map { "${it.number}" }, practiceLevels.indexOf(level)) { level = practiceLevels[it] } }
                }
                PracticeMode.SEVERAL -> {
                    item { SectionHeader("Tiers") }
                    item {
                        // Any number can be on, but not none.
                        TierToggles(levels) { tapped -> levels = if (tapped !in levels) levels + tapped else if (levels.size > 1) levels - tapped else levels }
                    }
                    item { Footer("Every game is played at the lowest tier, then every game at the next tier, and so on.") }
                }
                PracticeMode.HIGH_SCORE -> item {
                    Footer("Play one game over and over on the clock. Every ${HighScorePractice.WINS_PER_TIER} wins it gets a tier harder.")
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
                            color = Theme.ink,
                            modifier = Modifier.clickableNoRipple { picked = if (count == all.size) emptySet() else all.toSet() },
                        )
                    }
                }
            }
            items(MiniGameRegistry.all, key = { it.id }) { game ->
                val isPicked = game.id in picked
                Row(
                    Modifier.fillMaxWidth().card().clickableNoRipple {
                        when (mode) {
                            PracticeMode.ONE -> selected = game.id
                            PracticeMode.HIGH_SCORE -> highScoreGame = game.id
                            PracticeMode.SEVERAL -> picked = if (isPicked) picked - game.id else picked + game.id
                        }
                    }.padding(horizontal = 12.dp, vertical = 10.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    if (mode == PracticeMode.SEVERAL) {
                        Icon(if (isPicked) Icons.Filled.CheckCircle else Icons.Outlined.Circle, null,
                            tint = if (isPicked) Theme.ink else Theme.mutedInk, modifier = Modifier.size(24.dp))
                    }
                    Box(Modifier.size(28.dp), contentAlignment = Alignment.Center) {
                        Icon(game.id.symbol, null, tint = Theme.ink, modifier = Modifier.size(20.dp))
                    }
                    Text(game.title, style = AppFont.body, color = Theme.ink, modifier = Modifier.weight(1f))
                    if (mode == PracticeMode.HIGH_SCORE) {
                        val best = PracticeBestStore.best(game.id)
                        Text(if (best > 0) "$best" else "–", style = AppFont.headline, fontWeight = AppFont.heavy, color = if (best > 0) Theme.ink else Theme.mutedInk)
                    }
                }
            }
            item { Spacer(Modifier.height(16.dp)) }
        }
        if (canStart) {
            Box(Modifier.fillMaxWidth().background(Theme.background).padding(horizontal = 16.dp, vertical = 10.dp)) {
                Row(
                    Modifier.fillMaxWidth().heightIn(min = 56.dp).background(Theme.ink, RoundedCornerShape(Theme.cornerRadius))
                        .clickableNoRipple {
                            plan = MiniGameRegistry.all.map { it.id }.filter { it in picked } to practiceLevels.filter { it in levels }
                        },
                    horizontalArrangement = Arrangement.Center, verticalAlignment = Alignment.CenterVertically,
                ) {
                    Icon(Icons.Filled.PlayArrow, null, tint = Theme.background)
                    Text("Start Practice", style = AppFont.title3, fontWeight = AppFont.heavy, color = Theme.background)
                }
            }
        }
    }
}

@Composable
private fun SectionHeader(title: String) {
    Text(title.uppercase(), style = AppFont.footnote, color = Theme.mutedInk, modifier = Modifier.padding(top = 8.dp))
}

@Composable
private fun Footer(text: String) {
    Text(text, style = AppFont.footnote, color = Theme.mutedInk)
}

/** One capsule per tier, in two rows. */
@Composable
private fun TierToggles(on: Set<RunLevel>, onTap: (RunLevel) -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        for (row in practiceLevels.chunked(6)) {
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                for (level in row) {
                    val isOn = level in on
                    Box(
                        Modifier.weight(1f).heightIn(min = 34.dp)
                            .background(if (isOn) Theme.ink else Theme.surfaceStrong, RoundedCornerShape(50))
                            .clickableNoRipple { onTap(level) },
                        contentAlignment = Alignment.Center,
                    ) {
                        Text("${level.number}", style = AppFont.headline, fontWeight = FontWeight.Bold, color = if (isOn) Theme.background else Theme.ink)
                    }
                }
            }
        }
    }
}

/** A segmented control: one capsule per option, the selected one highlighted. */
@Composable
fun Segmented(options: List<String>, selected: Int, onSelect: (Int) -> Unit) {
    Row(Modifier.fillMaxWidth().background(Theme.surfaceStrong, RoundedCornerShape(9.dp)).padding(2.dp)) {
        options.forEachIndexed { index, title ->
            val on = index == selected
            Box(
                Modifier.weight(1f).heightIn(min = 32.dp)
                    .background(if (on) Theme.surface else Color.Transparent, RoundedCornerShape(7.dp))
                    .clickableNoRipple { onSelect(index) },
                contentAlignment = Alignment.Center,
            ) {
                Text(title, style = AppFont.footnote, fontWeight = if (on) FontWeight.SemiBold else FontWeight.Normal,
                    color = Theme.ink, maxLines = 1, textAlign = TextAlign.Center)
            }
        }
    }
}

/** A navigation bar: a close button on the left and a centred title (and caption). */
@Composable
fun TopBar(title: String, caption: String? = null, onClose: () -> Unit, trailing: @Composable () -> Unit = {}) {
    Box(Modifier.fillMaxWidth().height(52.dp).padding(horizontal = 16.dp)) {
        CloseButton(Modifier.align(Alignment.CenterStart), onClose)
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
private fun PracticeSessionScreen(games: List<MiniGameID>, levels: List<RunLevel>, onClose: () -> Unit) {
    val rng = remember { SeededRNG(Random.nextLong()) }
    val selector = remember { GameSelector(games) }
    var game by remember { mutableStateOf(selector.next(rng)) }
    var tierIndex by remember { mutableIntStateOf(0) }
    var playedAtTier by remember { mutableIntStateOf(1) }
    var round by remember { mutableIntStateOf(0) }
    var played by remember { mutableIntStateOf(0) }
    var wins by remember { mutableIntStateOf(0) }
    val level = levels[tierIndex]
    key(round) {
        PracticeGameScreen(
            MiniGameRegistry.info(game), level, MiniGameRules.standard, onClose = onClose,
            caption = if (played == 0) "Tier ${level.number}" else "Tier ${level.number} · $wins of $played won",
            nextTitle = "Next game",
            onResult = { result ->
                played += 1
                if (result == MiniGameResult.SUCCESS) wins += 1
            },
            onNext = {
                // The selector starts a fresh cycle once every game has been played, which is when the tier steps up.
                if (playedAtTier >= games.size) {
                    tierIndex = (tierIndex + 1) % levels.size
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
    /** Past tier 6 the game keeps its tier 6 settings and runs faster. */
    level: RunLevel,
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
        "Tier ${level.number} · Quality ${(quality!! * 100).roundToIntAway()}%"
    } else {
        "Tier ${level.number}"
    }
    Column(Modifier.fillMaxSize().background(Theme.background)) {
        TopBar(game.title, captionText, onClose) {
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
                        if (finished == MiniGameResult.SUCCESS) level.reward(game.reward) else -level.failurePenalty,
                        summary = RunSession.RoundSummary(gameBonus = if (finished == MiniGameResult.SUCCESS) bonuses else 0.0),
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
                            difficulty = level.tier.difficulty,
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
                    GameLoopPaused(paused = false, speed = level.speed) { MiniGameView(game.id, ctx) }
                }
            }
        }
    }
}
