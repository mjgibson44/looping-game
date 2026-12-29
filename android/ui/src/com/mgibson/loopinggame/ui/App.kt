package com.mgibson.loopinggame.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import com.mgibson.loopinggame.core.DailyChallenge
import com.mgibson.loopinggame.core.DailyKind
import com.mgibson.loopinggame.core.MiniGameID
import com.mgibson.loopinggame.core.RunConfig
import com.mgibson.loopinggame.core.RunLevel
import com.mgibson.loopinggame.core.RunMode
import com.mgibson.loopinggame.ui.components.Theme
import com.mgibson.loopinggame.ui.screens.HomeView
import com.mgibson.loopinggame.ui.screens.PracticeRules
import com.mgibson.loopinggame.ui.screens.PracticeView
import com.mgibson.loopinggame.ui.screens.RunView

/**
 * Debug launch options, from the desktop command line or (on Android) the launch intent's extras. They
 * match the iOS app's: `-pool <id,id,...>` limits a run to some games; `-startingTime <seconds>` shrinks
 * the starting bank; `-startingScore <n>` starts a run at that score without saving anything; `-run` opens
 * straight into a Classic Timed run; `-daily classic|expert|marathon|gauntlet` opens today's challenge
 * without using a try or saving the score; `-practice <id> [-tier 1...12] [-rules Timed|Lives|"Lives Expert"|Points] [-seed <hex>]` opens a game in Practice.
 */
data class LaunchOptions(
    val pool: List<MiniGameID>? = null,
    val startingTime: Double? = null,
    val startingScore: Int? = null,
    val run: Boolean = false,
    val daily: DailyKind? = null,
    val practice: MiniGameID? = null,
    val level: RunLevel = RunLevel(1),
    val rules: PracticeRules = PracticeRules.STANDARD,
    /** Practice's first puzzle uses this seed (hex), so a test can replay a known puzzle. */
    val seed: Long? = null,
) {
    fun runConfig(mode: RunMode): RunConfig {
        var config = RunConfig(mode = mode)
        if (pool != null) config = config.copy(pool = pool)
        if (startingTime != null) config = config.copy(startingTime = startingTime)
        // A pretend score for screenshots. The run saves nothing, so it can't set a best score.
        if (startingScore != null) config = config.copy(startingScore = startingScore, recordsStats = false)
        return config
    }

    /** A try at a daily challenge. It keeps its own best, apart from the solo modes' scores. */
    fun dailyConfig(challenge: DailyChallenge): RunConfig {
        val config = runConfig(challenge.kind.mode).playing(challenge)
        return if (daily != null) config.copy(recordsStats = false) else config
    }

    companion object {
        fun parse(arguments: List<String>): LaunchOptions {
            fun value(flag: String): String? {
                val index = arguments.indexOf(flag)
                return if (index >= 0 && index + 1 < arguments.size) arguments[index + 1] else null
            }
            return LaunchOptions(
                pool = value("-pool")?.split(",")?.mapNotNull { MiniGameID.fromRaw(it.trim()) }?.takeIf { it.isNotEmpty() },
                startingTime = value("-startingTime")?.toDoubleOrNull(),
                startingScore = value("-startingScore")?.toIntOrNull(),
                run = "-run" in arguments,
                daily = DailyKind.fromRaw(value("-daily")),
                practice = value("-practice")?.let { MiniGameID.fromRaw(it) },
                level = RunLevel(value("-tier")?.toIntOrNull() ?: 1),
                rules = PracticeRules.fromTitle(value("-rules")) ?: PracticeRules.STANDARD,
                seed = value("-seed")?.let { java.lang.Long.parseUnsignedLong(it, 16) },
            )
        }
    }
}

private enum class Screen { HOME, RUN, PRACTICE }

/** The whole app: home, a run, or Practice. */
@Composable
fun LoopingApp(darkTheme: Boolean, options: LaunchOptions = LaunchOptions()) {
    SideEffect { Theme.isDark = darkTheme }
    Theme.isDark = darkTheme
    var screen by remember {
        mutableStateOf(
            when {
                options.practice != null -> Screen.PRACTICE
                options.run || options.daily != null -> Screen.RUN
                else -> Screen.HOME
            },
        )
    }
    var config by remember {
        mutableStateOf(options.daily?.let { options.dailyConfig(DailyChallenge(it)) } ?: options.runConfig(RunMode.standard))
    }
    MaterialTheme(colorScheme = if (darkTheme) darkColorScheme() else lightColorScheme()) {
        CompositionLocalProvider(LocalContentColor provides Theme.ink) {
            Box(Modifier.fillMaxSize().background(Theme.background)) {
                when (screen) {
                    Screen.HOME -> HomeView(
                        onPlay = { config = options.runConfig(it); screen = Screen.RUN },
                        onDaily = { config = options.dailyConfig(it); screen = Screen.RUN },
                        onPractice = { screen = Screen.PRACTICE },
                    )
                    Screen.RUN -> RunView(config, onExit = { screen = Screen.HOME })
                    Screen.PRACTICE -> PracticeView(
                        onExit = { screen = Screen.HOME },
                        initialLevel = options.level,
                        initialGame = options.practice,
                        initialRules = options.rules,
                        initialSeed = options.seed,
                    )
                }
            }
        }
    }
}
