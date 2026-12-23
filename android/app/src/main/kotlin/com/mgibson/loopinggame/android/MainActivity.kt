package com.mgibson.loopinggame.android

import android.content.Intent
import android.content.pm.ApplicationInfo
import android.media.AudioManager
import android.os.Bundle
import android.provider.Settings
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.background
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import com.mgibson.loopinggame.core.Haptics
import com.mgibson.loopinggame.core.Sound
import com.mgibson.loopinggame.core.StatsMigration
import com.mgibson.loopinggame.core.Storage
import com.mgibson.loopinggame.ui.LaunchOptions
import com.mgibson.loopinggame.ui.LoopingApp
import com.mgibson.loopinggame.ui.components.Motion
import com.mgibson.loopinggame.ui.components.Theme
import com.mgibson.loopinggame.ui.screens.LocalBackHandler
import com.mgibson.loopinggame.ui.screens.LocalShare
import androidx.activity.compose.BackHandler as SystemBackHandler

class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        // Like the iPhone app: no status bar. A swipe down from the top shows it for a moment.
        WindowCompat.getInsetsController(window, window.decorView).apply {
            hide(WindowInsetsCompat.Type.statusBars())
            systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        }
        volumeControlStream = AudioManager.STREAM_MUSIC
        Storage.store = PreferencesStore(getSharedPreferences("looping", MODE_PRIVATE))
        StatsMigration.run()
        Haptics.backend = AndroidHaptics(this)::perform
        Sound.backend = SoundPoolBackend(this)
        Sound.prepare()

        val options = LaunchOptions.parse(debugArguments())
        setContent {
            val dark = isSystemInDarkTheme()
            Theme.isDark = dark
            val density = LocalDensity.current
            CompositionLocalProvider(
                LocalBackHandler provides { enabled, onBack -> SystemBackHandler(enabled, onBack) },
                LocalShare provides ::share,
                // The games' boards and buttons are laid out to fit the screen, so very large text would push
                // them off it.
                LocalDensity provides Density(density.density, density.fontScale.coerceAtMost(MAX_FONT_SCALE)),
            ) {
                // Draws behind the camera cutout and navigation bar, and keeps the app clear of them. On a
                // tablet the game keeps a phone's width, in the middle.
                Box(
                    Modifier.fillMaxSize().background(Theme.background).safeDrawingPadding(),
                    contentAlignment = Alignment.TopCenter,
                ) {
                    Box(Modifier.widthIn(max = MAX_WIDTH)) { LoopingApp(darkTheme = dark, options = options) }
                }
            }
        }
    }

    override fun onResume() {
        super.onResume()
        // "Remove animations" in the accessibility settings, which sets this to 0.
        Motion.isReduced = Settings.Global.getFloat(contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f
    }

    private fun share(text: String) {
        val send = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text)
        startActivity(Intent.createChooser(send, null))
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

    private companion object {
        const val MAX_FONT_SCALE = 1.15f
        val MAX_WIDTH = 480.dp
    }
}
