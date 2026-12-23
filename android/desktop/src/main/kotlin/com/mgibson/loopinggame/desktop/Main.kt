package com.mgibson.loopinggame.desktop

import androidx.compose.runtime.Composable
import androidx.compose.ui.ImageComposeScene
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.input.pointer.PointerEventType
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Window
import androidx.compose.ui.window.WindowState
import androidx.compose.ui.window.application
import com.mgibson.loopinggame.core.InMemoryStore
import com.mgibson.loopinggame.core.MiniGameRegistry
import com.mgibson.loopinggame.core.StatsMigration
import com.mgibson.loopinggame.core.Storage
import com.mgibson.loopinggame.ui.LaunchOptions
import com.mgibson.loopinggame.ui.LoopingApp
import org.jetbrains.skia.EncodedImageFormat
import java.io.File

/**
 * The desktop build of the shared UI, for checking the games without an Android device.
 *
 * Interactive: `./gradlew :desktop:run -PappArgs="-practice stacker -tier 3"` (needs a display).
 *
 * Headless screenshots: add `-screenshot out.png`. Options:
 * - `-dark` renders in dark mode; `-se` uses an iPhone SE-sized screen (375×667) instead of 390×844.
 * - `-time <s>` how long to run before the shot (default 1.5).
 * - `-tap x,y@t` taps at (x, y) in dp at time t; `-hold x,y@t1-t2` holds; `-drag x1,y1>x2,y2@t1-t2`
 *   drags. Repeat any of them.
 * - `-frames <dir>` also writes a shot every `-every <s>` seconds (default 0.25) into a folder.
 *
 * A whole gallery at once: `-gallery <dir>` writes the home screen, its menus and every game (at `-tier`)
 * into a folder, in light and dark (or one, with `-light`/`-dark`), to look over after a change to the look.
 * `-only a,b` limits it to some of them.
 *
 * Points are in the app's coordinates (dp), the screenshot is at 2x.
 */
fun main(args: Array<String>) {
    val arguments = args.toList()
    val options = LaunchOptions.parse(arguments)
    Storage.store = FileStore(File(System.getProperty("user.home"), ".looping-game/settings.properties"))
    StatsMigration.run()
    val screenshot = value(arguments, "-screenshot")
    val dark = "-dark" in arguments
    val gallery = value(arguments, "-gallery")
    if (gallery != null) {
        renderGallery(arguments, File(gallery))
        return
    }
    if (screenshot != null) {
        Storage.store = InMemoryStore()
        renderHeadless(arguments, File(screenshot)) { LoopingApp(darkTheme = dark, options = options) }
        return
    }
    application {
        Window(onCloseRequest = ::exitApplication, title = "Two Thumbs Up", state = WindowState(size = DpSize(390.dp, 844.dp))) {
            LoopingApp(darkTheme = dark, options = options)
        }
    }
}

private fun value(arguments: List<String>, flag: String): String? {
    val index = arguments.indexOf(flag)
    return if (index >= 0 && index + 1 < arguments.size) arguments[index + 1] else null
}

private fun values(arguments: List<String>, flag: String): List<String> =
    arguments.withIndex().filter { it.value == flag && it.index + 1 < arguments.size }.map { arguments[it.index + 1] }

private sealed class Touch {
    abstract val start: Double
    abstract val end: Double
    abstract fun position(t: Double): Offset
}

private class Press(val at: Offset, override val start: Double, override val end: Double) : Touch() {
    override fun position(t: Double) = at
}

private class Drag(val from: Offset, val to: Offset, override val start: Double, override val end: Double) : Touch() {
    override fun position(t: Double): Offset {
        val f = ((t - start) / (end - start).coerceAtLeast(1e-6)).coerceIn(0.0, 1.0).toFloat()
        return Offset(from.x + (to.x - from.x) * f, from.y + (to.y - from.y) * f)
    }
}

private fun point(text: String): Offset {
    val (x, y) = text.split(",").map { it.trim().toFloat() }
    return Offset(x, y)
}

private class Shot(val name: String, val arguments: List<String>, val seconds: Double)

/** Home's buttons, in dp on the 390×844 screen: Solo, then Daily and Practice under it. */
private val menuShots = listOf(
    Shot("home", emptyList(), 2.0),
    Shot("solo", listOf("-tap", "195,630@1.5"), 2.0),
    Shot("daily", listOf("-tap", "110,730@1.5"), 2.0),
    Shot("practice", listOf("-tap", "280,730@1.5"), 2.0),
)

private fun renderGallery(arguments: List<String>, folder: File) {
    val only = value(arguments, "-only")?.split(",")
    val tier = value(arguments, "-tier") ?: "3"
    val games = MiniGameRegistry.all.map { Shot(it.id.rawValue, listOf("-practice", it.id.rawValue, "-tier", tier, "-seed", "7"), 1.5) }
    for (dark in listOf(false, true)) {
        if (dark && "-light" in arguments || !dark && "-dark" in arguments) continue
        for (shot in menuShots + games) {
            if (only != null && shot.name !in only) continue
            Storage.store = InMemoryStore()
            val all = arguments + shot.arguments + listOf("-time", "${shot.seconds}")
            val out = File(folder, "${shot.name}-${if (dark) "dark" else "light"}.png")
            renderHeadless(all, out) { LoopingApp(darkTheme = dark, options = LaunchOptions.parse(shot.arguments)) }
        }
    }
}

private fun renderHeadless(arguments: List<String>, out: File, content: @Composable () -> Unit) {
    val scale = 2f
    val se = "-se" in arguments
    val width = if (se) 375 else 390
    val height = if (se) 667 else 844
    val duration = value(arguments, "-time")?.toDouble() ?: 1.5
    val framesDir = value(arguments, "-frames")?.let { File(it).also { dir -> dir.mkdirs() } }
    val every = value(arguments, "-every")?.toDouble() ?: 0.25
    val touches = mutableListOf<Touch>()
    for (tap in values(arguments, "-tap")) {
        val (p, t) = tap.split("@")
        touches += Press(point(p), t.toDouble(), t.toDouble() + 0.05)
    }
    for (hold in values(arguments, "-hold")) {
        val (p, t) = hold.split("@")
        val (t1, t2) = t.split("-").map { it.toDouble() }
        touches += Press(point(p), t1, t2)
    }
    for (drag in values(arguments, "-drag")) {
        val (p, t) = drag.split("@")
        val (a, b) = p.split(">")
        val (t1, t2) = t.split("-").map { it.toDouble() }
        touches += Drag(point(a), point(b), t1, t2)
    }
    val scene = ImageComposeScene((width * scale).toInt(), (height * scale).toInt(), Density(scale), content = content)
    val frame = 1.0 / 60
    var time = 0.0
    var nextShot = 0.0
    var shot = 0
    val active = mutableSetOf<Touch>()
    while (time <= duration + 1e-9) {
        for (touch in touches) {
            val px = touch.position(time) * scale
            if (touch !in active && time >= touch.start && time < touch.end) {
                active += touch
                scene.sendPointerEvent(PointerEventType.Press, px)
            } else if (touch in active && time >= touch.end) {
                active -= touch
                scene.sendPointerEvent(PointerEventType.Release, touch.position(touch.end) * scale)
            } else if (touch in active) {
                scene.sendPointerEvent(PointerEventType.Move, px)
            }
        }
        val image = scene.render((time * 1e9).toLong())
        if (framesDir != null && time + 1e-9 >= nextShot) {
            File(framesDir, "frame_%03d.png".format(shot++)).writeBytes(image.encodeToData(EncodedImageFormat.PNG)!!.bytes)
            nextShot += every
        }
        if (time + frame > duration + 1e-9) {
            out.absoluteFile.parentFile?.mkdirs()
            out.writeBytes(image.encodeToData(EncodedImageFormat.PNG)!!.bytes)
        }
        // Native memory the garbage collector doesn't see.
        image.close()
        time += frame
        // Let coroutines that wait on real time (short delays before a result) catch up a little.
        Thread.sleep(2)
    }
    scene.close()
    println("Wrote ${out.absolutePath}")
}
