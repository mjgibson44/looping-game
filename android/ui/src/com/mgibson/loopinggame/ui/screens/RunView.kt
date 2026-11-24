package com.mgibson.loopinggame.ui.screens

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.requiredWidth
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Bolt
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.FavoriteBorder
import androidx.compose.material.icons.filled.Home
import androidx.compose.material.icons.filled.LocalFireDepartment
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Star
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.mgibson.loopinggame.core.Haptics
import com.mgibson.loopinggame.core.MiniGameInfo
import com.mgibson.loopinggame.core.MiniGameResult
import com.mgibson.loopinggame.core.RunConfig
import com.mgibson.loopinggame.core.RunSession
import com.mgibson.loopinggame.core.RunSession.Phase
import com.mgibson.loopinggame.core.Sound
import com.mgibson.loopinggame.core.Tier
import com.mgibson.loopinggame.games.MiniGameView
import com.mgibson.loopinggame.ui.components.AppFont
import com.mgibson.loopinggame.ui.components.GameLoopPaused
import com.mgibson.loopinggame.ui.components.PressButton
import com.mgibson.loopinggame.ui.components.Theme
import com.mgibson.loopinggame.ui.components.symbol
import kotlinx.coroutines.delay
import kotlin.math.max
import kotlin.math.min

/** Holds a [RunSession] and redraws whatever reads it when it changes. */
private class RunState(config: RunConfig) {
    private val version = mutableIntStateOf(0)
    var session by mutableStateOf(makeSession(config))
        private set

    /** Reading this subscribes the reader to every change in the session. */
    val observed: RunSession
        get() {
            version.intValue
            return session
        }

    fun restart(config: RunConfig) {
        session = makeSession(config)
    }

    private fun makeSession(config: RunConfig) = RunSession(config).also {
        it.onChange = { version.intValue += 1 }
        it.onBonus = { Sound.play(Sound.Effect.BONUS) }
    }
}

@Composable
fun RunView(config: RunConfig, onExit: () -> Unit) {
    val state = remember { RunState(config) }
    val session = state.observed
    val playAgain = { state.restart(config) }

    // The run's clock: advance by each frame's time while the run is on screen.
    LaunchedEffect(state.session) {
        val running = state.session
        var last: Long? = null
        while (running.phase != Phase.Over) {
            withFrameNanos { now ->
                val previous = last
                last = now
                // A long gap (the app was in the background) doesn't count against the bank.
                if (previous != null) running.advance(min((now - previous) / 1e9, 0.1))
            }
        }
    }

    LaunchedEffect(session.isSuddenDeath) { if (session.isSuddenDeath) Haptics.warning() }
    val phase = session.phase
    LaunchedEffect(phase) {
        when (phase) {
            is Phase.Result -> if (phase.result == MiniGameResult.SUCCESS) {
                Haptics.success()
                if (session.lastRound.streakStep != null) {
                    delay(260)
                    Sound.play(Sound.Effect.STREAK)
                }
            } else {
                Haptics.failure()
            }
            Phase.Over -> Haptics.failure(Sound.Effect.GAME_OVER)
            is Phase.TierUp -> Haptics.success(Sound.Effect.TIER_UP)
            else -> {}
        }
    }

    Column(Modifier.fillMaxSize().background(Theme.background)) {
        RunHUD(
            timeRemaining = if (session.isSuddenDeath) session.suddenDeathTimeLeft else session.timeRemaining,
            score = session.score,
            flash = session.flash,
            fullScale = if (session.isSuddenDeath) session.suddenDeathLimit else session.config.maxBank,
            isSuddenDeath = session.isSuddenDeath,
            lives = if (session.usesLives) session.lives else null,
            maxLives = session.config.startingLives,
            onPause = if (phase == Phase.Over || session.isPaused) null else ({ session.pause() }),
        )
        // A new run (Play again, Restart) starts every view in it afresh.
        key(state.session) { Box(Modifier.fillMaxWidth().weight(1f)) {
            val contentKey = when (phase) {
                Phase.Ready, Phase.Playing -> "game${session.round}"
                is Phase.Result -> "result${session.round}"
                is Phase.TierUp -> "tier${session.round}"
                Phase.Over -> "over"
            }
            AnimatedContent(
                targetState = contentKey,
                transitionSpec = { fadeIn(tween(150)) togetherWith fadeOut(tween(150)) },
                label = "phase",
            ) { target ->
                Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                    when {
                        target.startsWith("game") -> {
                            // One branch for both phases so the game keeps its identity when it starts.
                            val isReady = session.phase == Phase.Ready
                            key(session.round) {
                                val ctx = remember { session.context() }
                                GameLoopPaused(isReady || session.isPaused) {
                                    Box(Modifier.fillMaxSize()) {
                                        MiniGameView(session.current.id, ctx)
                                        // Swallows touches during the Ready beat.
                                        if (isReady || session.isPaused) {
                                            Box(Modifier.fillMaxSize().pointerInput(Unit) {
                                                awaitPointerEventScope { while (true) awaitPointerEvent().changes.forEach { it.consume() } }
                                            })
                                        }
                                    }
                                }
                            }
                            androidx.compose.animation.AnimatedVisibility(isReady, enter = fadeIn() + scaleIn(initialScale = 0.85f), exit = fadeOut()) {
                                ReadyBadge(session.current)
                            }
                        }
                        target.startsWith("result") -> {
                            val result = phase as? Phase.Result
                            if (result != null) {
                                ResultCard(
                                    result = result.result,
                                    delta = result.delta,
                                    summary = session.lastRound,
                                    winsInARow = if (session.isSuddenDeath) null else session.winsInARow,
                                    streakEvery = if (session.usesLives) session.config.lifeBackEvery else session.config.streakBonusEvery,
                                    isSuddenDeath = session.isSuddenDeath,
                                    lives = if (session.usesLives) session.lives else null,
                                    maxLives = session.config.startingLives,
                                )
                            }
                        }
                        target.startsWith("tier") -> (phase as? Phase.TierUp)?.let { TierUpCard(it.tier) }
                        else -> GameOverView(
                            mode = session.config.mode,
                            score = session.score,
                            isNewBest = session.isNewBest,
                            history = session.history,
                            onPlayAgain = playAgain,
                            onExit = onExit,
                        )
                    }
                }
            }
            // Covers the game while paused, so a puzzle can't be studied with the clock stopped.
            if (session.isPaused) {
                PauseMenu(onResume = { session.resume() }, onRestart = playAgain, onHome = onExit)
            }
        } }
    }
}

/** The pause menu: resume the run, start a new one, or leave for the home screen. */
@Composable
private fun PauseMenu(onResume: () -> Unit, onRestart: () -> Unit, onHome: () -> Unit) {
    Column(
        Modifier.fillMaxSize().background(Theme.background).pointerInput(Unit) {}.padding(horizontal = 32.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp, Alignment.CenterVertically),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text("Paused", fontSize = 34.sp, fontWeight = AppFont.heavy, color = Theme.ink, modifier = Modifier.padding(bottom = 10.dp))
        PressButton("Resume", icon = Icons.Filled.PlayArrow, onPress = onResume)
        PressButton("Restart", icon = Icons.Filled.Refresh, tint = Theme.mutedInk, onPress = onRestart)
        PressButton("Home", icon = Icons.Filled.Home, tint = Theme.mutedInk, onPress = onHome)
    }
}

@Composable
fun ReadyBadge(game: MiniGameInfo) {
    Row(
        Modifier.background(Theme.surface, RoundedCornerShape(50)).padding(start = 8.dp, end = 20.dp, top = 8.dp, bottom = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Box(Modifier.size(38.dp).background(Theme.ink, CircleShape), contentAlignment = Alignment.Center) {
            Icon(game.id.symbol, null, tint = Theme.background, modifier = Modifier.size(22.dp))
        }
        Column {
            Text(game.title, style = AppFont.headline, fontWeight = AppFont.heavy, color = Theme.ink)
            Text("Ready…", style = AppFont.subheadline, fontWeight = FontWeight.SemiBold, color = Theme.mutedInk)
        }
    }
}

/** Shown for a couple of seconds when the streak reaches a new tier. */
@Composable
private fun TierUpCard(tier: Tier) {
    Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text("Tier ${tier.rawValue}", fontSize = 76.sp, fontWeight = AppFont.heavy, color = Theme.ink)
        Text("Getting harder", style = AppFont.title2, fontWeight = AppFont.heavy, color = Theme.mutedInk)
        // The logo's bar, one segment per tier.
        Row(Modifier.padding(top = 8.dp), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            for (step in Tier.entries) {
                Box(Modifier.size(36.dp, 12.dp).background(if (step <= tier) Theme.highlight else Theme.surfaceStrong, RoundedCornerShape(50)))
            }
        }
    }
}

@Composable
fun ResultCard(
    result: MiniGameResult,
    delta: Double,
    summary: RunSession.RoundSummary = RunSession.RoundSummary(),
    /** Wins in a row after this game; null hides the streak pips (Practice). */
    winsInARow: Int? = null,
    streakEvery: Int = 5,
    /** A sudden death win adds no time, so the card says "Sudden death" instead of "+0s". */
    isSuddenDeath: Boolean = false,
    /** Lives style: lives left after this game, shown as hearts instead of the time change. */
    lives: Int? = null,
    maxLives: Int = 3,
) {
    val appear = remember { Animatable(0f) }
    LaunchedEffect(Unit) { appear.animateTo(1f, spring(dampingRatio = 0.55f, stiffness = Spring.StiffnessMediumLow)) }
    val color = if (result == MiniGameResult.SUCCESS) Theme.success else Theme.failure
    val a = appear.value
    Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(14.dp)) {
        Box(contentAlignment = Alignment.Center) {
            Box(Modifier.size(150.dp).scale(0.5f + 0.5f * a).background(color.copy(alpha = 0.18f), CircleShape))
            Box(Modifier.size(104.dp).background(color, CircleShape))
            Icon(
                if (result == MiniGameResult.SUCCESS) Icons.Filled.Check else Icons.Filled.Close, null,
                tint = Color.White, modifier = Modifier.size(64.dp).scale(0.3f + 0.7f * a),
            )
        }
        if (lives != null) {
            if (result == MiniGameResult.FAILURE) {
                Text("−1 life", fontSize = 40.sp, fontWeight = AppFont.heavy, color = color)
            }
            Hearts(lives, maxLives, 34.dp, 10.dp)
        } else {
            Text(
                if (isSuddenDeath) "Sudden death" else signedSeconds(delta),
                fontSize = 40.sp, fontWeight = AppFont.heavy, color = if (isSuddenDeath) Theme.failure else color,
            )
        }
        if (summary.gameBonus > 0) BonusLine("Bonus ${signedSeconds(summary.gameBonus)}", Icons.Filled.Star, a)
        summary.streakStep?.let { step ->
            if (lives == null) {
                BonusLine("$step in a row ${signedSeconds(summary.streakBonus)}", Icons.Filled.LocalFireDepartment, a)
            } else {
                BonusLine(
                    if (summary.gainedLife) "$step in a row +1 life" else "$step in a row",
                    if (summary.gainedLife) Icons.Filled.Favorite else Icons.Filled.LocalFireDepartment, a,
                )
            }
        }
        // In the Lives style the pips count towards a life back, so they show only when one is lost.
        if (winsInARow != null && result == MiniGameResult.SUCCESS && summary.streakStep == null && winsInARow > 0 &&
            (lives ?: 0) < maxLives
        ) {
            Row(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                val filled = winsInARow % streakEvery
                for (index in 0 until streakEvery) {
                    Box(Modifier.size(if (streakEvery > 5) 18.dp else 26.dp, 10.dp)
                        .background(if (index < filled) Theme.highlight else Theme.surfaceStrong, RoundedCornerShape(50)))
                }
            }
        }
    }
}

@Composable
private fun BonusLine(title: String, icon: ImageVector, appear: Float) {
    Row(Modifier.scale(0.6f + 0.4f * appear), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        Icon(icon, null, tint = Theme.highlight, modifier = Modifier.size(22.dp))
        Text(title, style = AppFont.title3, fontWeight = AppFont.heavy, color = Theme.highlight)
    }
}

@Composable
fun Hearts(lives: Int, maxLives: Int, size: androidx.compose.ui.unit.Dp, spacing: androidx.compose.ui.unit.Dp) {
    Row(horizontalArrangement = Arrangement.spacedBy(spacing)) {
        for (index in 0 until maxLives) {
            val full = index < lives
            Icon(
                if (full) Icons.Filled.Favorite else Icons.Filled.FavoriteBorder, null,
                tint = if (full) Theme.failure else Theme.mutedInk.copy(alpha = Theme.mutedInk.alpha * 0.5f),
                modifier = Modifier.size(size),
            )
        }
    }
}

/** "+5s" / "-8s". */
fun signedSeconds(seconds: Double): String = if (seconds >= 0) "+${"%.0f".format(seconds)}s" else "${"%.0f".format(seconds)}s"

/** Run HUD: time bank bar with seconds (or hearts in the Lives style), and the current streak. */
@Composable
fun RunHUD(
    /** The bank, or in sudden death the seconds left to win the current game. */
    timeRemaining: Double,
    score: Int,
    flash: RunSession.TimeFlash?,
    /** Bar is full at this many seconds (in sudden death, the current game's limit). */
    fullScale: Double = 30.0,
    isSuddenDeath: Boolean = false,
    lives: Int? = null,
    maxLives: Int = 3,
    onPause: (() -> Unit)? = null,
) {
    var visibleFlash by remember { mutableStateOf<RunSession.TimeFlash?>(null) }
    LaunchedEffect(flash) {
        val newFlash = flash ?: return@LaunchedEffect
        if (newFlash.delta > 0) Sound.play(Sound.Effect.BONUS) else Haptics.warning()
        visibleFlash = newFlash
        delay(800)
        if (visibleFlash == newFlash) visibleFlash = null
    }
    val isLow = isSuddenDeath || timeRemaining < 5
    val fraction = (timeRemaining / fullScale).coerceIn(0.0, 1.0).toFloat()
    Row(
        Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        if (lives != null) {
            Box(Modifier.weight(1f).height(30.dp), contentAlignment = Alignment.CenterStart) { Hearts(lives, maxLives, 26.dp, 6.dp) }
        } else {
            if (isSuddenDeath) {
                SuddenDeathTag(fraction, Modifier.weight(1f))
            } else {
                // The logo's bar. When time is short the whole bar turns to the failure colour, track
                // included, since the highlight and failure fills alone are too close to tell apart.
                Box(Modifier.weight(1f).height(14.dp).clip(RoundedCornerShape(50))
                    .background(if (isLow) Theme.failure.copy(alpha = 0.18f) else Theme.surfaceStrong)) {
                    Box(Modifier.fillMaxHeight().fillMaxWidth(fraction).background(if (isLow) Theme.failure else Theme.highlight, RoundedCornerShape(50)))
                }
            }
            Box(Modifier.width(48.dp), contentAlignment = Alignment.CenterEnd) {
                Text("%.1f".format(max(0.0, timeRemaining)), style = AppFont.headline, color = if (isLow) Theme.failure else Theme.ink)
                visibleFlash?.let {
                    Text(
                        "%+.0fs".format(it.delta), style = AppFont.caption, fontWeight = FontWeight.Bold,
                        color = if (it.delta > 0) Theme.success else Theme.failure,
                        modifier = Modifier.offset(y = 20.dp),
                    )
                }
            }
        }
        Row(
            Modifier.widthIn(min = 60.dp).background(Theme.surface, RoundedCornerShape(50)).padding(horizontal = 10.dp, vertical = 5.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(4.dp, Alignment.CenterHorizontally),
        ) {
            Icon(Icons.Filled.LocalFireDepartment, null, tint = Theme.highlight, modifier = Modifier.size(18.dp))
            Text("$score", style = AppFont.headline, fontWeight = AppFont.heavy, color = Theme.ink)
        }
        if (onPause != null) {
            Box(
                Modifier.size(36.dp, 32.dp).clip(RoundedCornerShape(50)).background(Theme.surface).clickable(onClick = onPause),
                contentAlignment = Alignment.Center,
            ) {
                Icon(Icons.Filled.Pause, "Pause", tint = Theme.ink, modifier = Modifier.size(20.dp))
            }
        }
    }
}

/** The label is white over the red fill and red over the empty track, so it reads at any fill. */
@Composable
private fun SuddenDeathTag(fraction: Float, modifier: Modifier) {
    val animated by animateFloatAsState(fraction, tween(100), label = "sudden")
    BoxWithConstraints(modifier.height(30.dp).clip(RoundedCornerShape(50)).background(Theme.failure.copy(alpha = 0.18f))) {
        val full = maxWidth
        SuddenDeathLabel(Theme.failure)
        Box(Modifier.fillMaxHeight().width(full * animated).clip(RoundedCornerShape(50)).background(Theme.failure)) {
            Box(Modifier.requiredWidth(full).fillMaxHeight().align(Alignment.CenterStart)) { SuddenDeathLabel(Color.White) }
        }
    }
}

@Composable
private fun SuddenDeathLabel(color: Color) {
    Row(Modifier.fillMaxSize(), horizontalArrangement = Arrangement.Center, verticalAlignment = Alignment.CenterVertically) {
        Icon(Icons.Filled.Bolt, null, tint = color, modifier = Modifier.size(18.dp))
        Text("Sudden death", style = AppFont.headline, fontWeight = AppFont.heavy, color = color, maxLines = 1)
    }
}

