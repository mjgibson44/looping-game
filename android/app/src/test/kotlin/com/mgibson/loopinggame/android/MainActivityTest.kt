package com.mgibson.loopinggame.android

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.os.Looper
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.createEmptyComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.lifecycle.Lifecycle
import androidx.test.core.app.ActivityScenario
import androidx.test.core.app.ApplicationProvider
import com.mgibson.loopinggame.core.MiniGameRegistry
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf

/** Starts the real app: its activity, theme, storage, sound and vibration set-up, and the first screens. */
@RunWith(RobolectricTestRunner::class)
class MainActivityTest {
    @get:Rule
    val compose = createEmptyComposeRule()

    private fun launch(arguments: String? = null, settle: Long = 3_000): ActivityScenario<MainActivity> {
        val context = ApplicationProvider.getApplicationContext<Context>()
        // The screens animate all the time, so the test moves the clock itself instead of waiting for idle.
        compose.mainClock.autoAdvance = false
        return ActivityScenario.launch<MainActivity>(Intent(context, MainActivity::class.java).putExtra("args", arguments))
            .also { pass(settle) }
    }

    /** Moves time on, letting the screen redraw and lay itself out along the way as it does on a phone. */
    private fun pass(milliseconds: Long) = repeat((milliseconds / 100).toInt()) {
        compose.mainClock.advanceTimeBy(100)
        shadowOf(Looper.getMainLooper()).idle()
    }

    @Test
    fun opensOnTheHomeScreenAndItsMenus() {
        launch().use {
            compose.onNodeWithText("Solo").assertIsDisplayed().performClick()
            pass(1_000)
            compose.onNodeWithText("Expert Lives").assertIsDisplayed()
        }
    }

    @Test
    fun backPausesARunThenResumesIt() {
        launch("-run -pool stacker").use { scenario ->
            compose.onNodeWithText("Stack to the top").assertIsDisplayed()
            scenario.onActivity { it.onBackPressedDispatcher.onBackPressed() }
            pass(500)
            compose.onNodeWithText("Paused").assertIsDisplayed()
            scenario.onActivity { it.onBackPressedDispatcher.onBackPressed() }
            pass(500)
            compose.onNodeWithText("Paused").assertDoesNotExist()
        }
    }

    @Test
    fun survivesGoingToTheBackground() {
        launch("-run -pool stacker").use { scenario ->
            scenario.moveToState(Lifecycle.State.CREATED)
            scenario.moveToState(Lifecycle.State.RESUMED)
            pass(500)
            compose.onNodeWithText("Stack to the top").assertIsDisplayed()
        }
    }

    /** Each game opens and draws (half of them in dark mode), a second into play. */
    @Test
    fun everyGameOpensAndDraws() {
        for ((index, game) in MiniGameRegistry.all.withIndex()) {
            RuntimeEnvironment.setQualifiers(if (index % 2 == 0) "+notnight" else "+night")
            launch("-practice ${game.id.rawValue} -tier 3 -seed 7", settle = 1_000).use { scenario ->
                compose.onNodeWithText(game.title).assertIsDisplayed()
                scenario.onActivity { activity ->
                    val view = activity.window.decorView
                    view.draw(Canvas(Bitmap.createBitmap(view.width, view.height, Bitmap.Config.ARGB_8888)))
                }
            }
        }
    }

    @Test
    fun savesSettingsAndScores() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val store = PreferencesStore(context.getSharedPreferences("looping", Context.MODE_PRIVATE))
        store.putString("key", "value")
        assertEquals("value", store.getString("key"))
        store.putString("key", null)
        assertTrue(store.getString("key") == null)
    }
}
