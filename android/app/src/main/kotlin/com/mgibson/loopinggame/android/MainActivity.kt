package com.mgibson.loopinggame.android

import android.content.pm.ApplicationInfo
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.background
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Modifier
import com.mgibson.loopinggame.core.Haptics
import com.mgibson.loopinggame.core.Sound
import com.mgibson.loopinggame.core.StatsMigration
import com.mgibson.loopinggame.core.Storage
import com.mgibson.loopinggame.ui.LaunchOptions
import com.mgibson.loopinggame.ui.LoopingApp
import com.mgibson.loopinggame.ui.components.Theme
import com.mgibson.loopinggame.ui.screens.LocalBackHandler
import androidx.activity.compose.BackHandler as SystemBackHandler

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        Storage.store = PreferencesStore(getSharedPreferences("looping", MODE_PRIVATE))
        StatsMigration.run()
        Haptics.backend = AndroidHaptics(this)::perform
        Sound.backend = SoundPoolBackend(this)
        Sound.prepare()

        val options = LaunchOptions.parse(debugArguments())
        setContent {
            val dark = isSystemInDarkTheme()
            Theme.isDark = dark
            CompositionLocalProvider(
                LocalBackHandler provides { enabled, onBack -> SystemBackHandler(enabled, onBack) },
            ) {
                // Draws behind the status and navigation bars, and keeps the app clear of them.
                Box(Modifier.fillMaxSize().background(Theme.background).safeDrawingPadding()) {
                    LoopingApp(darkTheme = dark, options = options)
                }
            }
        }
    }

    /**
     * Debug builds read launch options from an `args` extra, e.g.
     * `adb shell am start -n com.mgibson.loopinggame/.android.MainActivity --es args "-practice stacker -tier 3"`.
     */
    private fun debugArguments(): List<String> {
        val debuggable = (applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE) != 0
        if (!debuggable) return emptyList()
        val raw = intent?.getStringExtra("args") ?: return emptyList()
        // Splits on spaces, keeping "quoted words" together (for -rules "Lives Expert").
        return Regex("\"([^\"]*)\"|(\\S+)").findAll(raw).map { it.groupValues[1].ifEmpty { it.groupValues[2] } }.toList()
    }
}
