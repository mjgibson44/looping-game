package com.mgibson.loopinggame.games.deer

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.unit.dp
import com.mgibson.loopinggame.core.Haptics
import com.mgibson.loopinggame.core.MiniGameContext
import com.mgibson.loopinggame.core.MiniGameResult
import com.mgibson.loopinggame.core.Sound
import com.mgibson.loopinggame.core.lerp
import com.mgibson.loopinggame.core.roundToIntAway
import com.mgibson.loopinggame.ui.components.GameLoop
import com.mgibson.loopinggame.ui.components.MIN_HEIGHT
import com.mgibson.loopinggame.ui.components.MiniGameScaffold
import com.mgibson.loopinggame.ui.components.PressButton
import com.mgibson.loopinggame.ui.components.Theme
import com.mgibson.loopinggame.ui.components.miniGamePlayArea
import com.mgibson.loopinggame.ui.components.rememberModel
import kotlinx.coroutines.delay
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min

@Composable
fun DeerView(ctx: MiniGameContext) {
    val game = rememberModel { DeerModel(DeerGenerator.make(ctx.difficulty, ctx.makeRNG())) }
    val reported = remember { mutableStateOf(false) }
    val model = game.model

    val headline = when {
        model.tooSoon -> "Too soon"
        model.hit -> "Too late"
        model.reaction != null -> "${(model.reaction!! * 1000).roundToIntAway()}ms"
        else -> "Brake for the deer"
    }

    GameLoop(running = model.outcome == DeerModel.Outcome.PLAYING) { dt -> game.update { step(dt) } }
    LaunchedEffect(model.deerVisible) { if (model.deerVisible) Sound.play(Sound.Effect.WHOOSH) }
    LaunchedEffect(model.outcome) {
        val outcome = model.outcome
        if (outcome == DeerModel.Outcome.PLAYING || reported.value) return@LaunchedEffect
        reported.value = true
        if (model.hit) Haptics.thud()
        delay(if (outcome == DeerModel.Outcome.LOST) 500L else 150L)
        if (ctx.rules.scored) ctx.score(model.quality)
        ctx.finish(if (outcome == DeerModel.Outcome.WON) MiniGameResult.SUCCESS else MiniGameResult.FAILURE)
    }

    MiniGameScaffold(headline) {
        // The road takes what it needs first; the button fills the rest.
        BoxWithConstraints {
            // Read the model inside this lambda: a value captured from outside would never look changed.
            val model = game.model
            val height = floor(min((maxWidth / 1.05f).value, (maxHeight - MIN_HEIGHT - 12.dp).value)).dp
            Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
                    Canvas(
                        Modifier
                            .miniGamePlayArea()
                            .size(height * 1.05f, height)
                            .clip(RoundedCornerShape(Theme.cornerRadius)),
                    ) { drawRoad(game.model) }
                }
                PressButton(
                    "Brake",
                    Modifier.weight(1f),
                    isEnabled = model.outcome == DeerModel.Outcome.PLAYING && model.brakedAt == null,
                    fillsHeight = true,
                ) { game.update { brake() } }
            }
        }
    }
}

// Drawing

/** Verge grass: a soft green by day, a dark green at night, so the road and the deer stand out. */
private val grass get() = Theme.dynamic(Color(0xFFB8D6A8), Color(0xFF29452E))
/** Tarmac: mid grey by day, a darker grey at night. */
private val road get() = Theme.dynamic(Color(0xFF8C8C8C), Color(0xFF4D4D4D))
private val marking get() = Theme.dynamic(Color(0xFFF7F7F7), Color(0xFFBFBFBF))

/** Driver's eye height, in metres. */
private const val EYE_HEIGHT = 1.2
/** Edge-line dashes: this long, every `DASH_EVERY` metres, `EDGE_INSET` in from each side of the road. */
private const val DASH_LENGTH = 3.0
private const val DASH_EVERY = 9.0
private const val EDGE_INSET = 0.35
private const val FAR_Z = 120.0
/** Seconds per stride of the gallop. */
private const val STRIDE = 0.3

private fun DrawScope.drawRoad(model: DeerModel) {
    val w = size.width.toDouble()
    val h = size.height.toDouble()
    val horizon = h * 0.34
    val focal = w / 2 / DeerTuning.VIEW_HALF_WIDTH
    fun point(x: Double, z: Double, height: Double = 0.0) =
        Offset((w / 2 + focal * (x / z)).toFloat(), (horizon + focal * ((EYE_HEIGHT - height) / z)).toFloat())
    // The nearest ground in view, at the bottom edge.
    val nearZ = focal * EYE_HEIGHT / (h - horizon)

    drawRect(Theme.surface)
    drawRect(grass, Offset(0f, horizon.toFloat()), Size(size.width, (h - horizon).toFloat()))

    val half = DeerTuning.ROAD_HALF_WIDTH
    val roadPath = Path().apply {
        val a = point(-half, nearZ)
        moveTo(a.x, a.y)
        point(half, nearZ).let { lineTo(it.x, it.y) }
        point(half, FAR_Z).let { lineTo(it.x, it.y) }
        point(-half, FAR_Z).let { lineTo(it.x, it.y) }
        close()
    }
    drawPath(roadPath, road)

    // Edge-line dashes down both sides, rushing past.
    val dashes = Path()
    val first = ((model.distance + nearZ) / DASH_EVERY).toInt() - 1
    for (k in first..(first + (FAR_Z / DASH_EVERY).toInt() + 1)) {
        val start = max(nearZ, k * DASH_EVERY - model.distance)
        val end = k * DASH_EVERY + DASH_LENGTH - model.distance
        if (end <= start || start >= FAR_Z) continue
        val dashHalf = 0.08
        for (side in listOf(-1.0, 1.0)) {
            val x = side * (half - EDGE_INSET)
            val p1 = point(x - dashHalf, start)
            val p2 = point(x + dashHalf, start)
            val p3 = point(x + dashHalf, end)
            val p4 = point(x - dashHalf, end)
            dashes.moveTo(p1.x, p1.y)
            dashes.lineTo(p2.x, p2.y)
            dashes.lineTo(p3.x, p3.y)
            dashes.lineTo(p4.x, p4.y)
            dashes.close()
        }
    }
    drawPath(dashes, marking)

    if (model.deerVisible && !model.deerCleared) {
        drawDeer(model, point(model.deerX, model.deerZ), (focal / model.deerZ).toFloat())
    }

    // The car's bonnet along the bottom edge.
    val bonnetTop = size.height * 0.9f
    drawRoundRect(
        Theme.accent,
        Offset(-size.width * 0.1f, bonnetTop),
        Size(size.width * 1.2f, size.height * 0.3f),
        CornerRadius(size.width * 0.25f),
    )

    if (model.hit) drawRect(Theme.failure.copy(alpha = 0.3f))
}

/**
 * The deer side-on, galloping: a body, a neck and head, long legs and antlers, `scale` pixels to the
 * metre.
 */
private fun DrawScope.drawDeer(model: DeerModel, ground: Offset, scale: Float) {
    val dir = if (model.deerFacesRight) 1f else -1f
    // 1 at full stretch, off the ground; 0 with the legs gathered under it.
    val stretch = (1 + cos(2 * PI * model.deerTime / STRIDE)) / 2
    val hop = 0.25 * stretch
    fun p(x: Double, h: Double) = Offset(ground.x + dir * x.toFloat() * scale, ground.y - (h + hop).toFloat() * scale)
    val ink = Theme.ink
    fun lines(segments: List<Pair<Pair<Double, Double>, Pair<Double, Double>>>, width: Float) {
        val stroke = max(1.5f * density, scale * width)
        for ((from, to) in segments) {
            drawLine(ink, p(from.first, from.second), p(to.first, to.second), stroke, StrokeCap.Round)
        }
    }

    // Stretched, the front legs reach forward and the back legs kick back; gathered, the feet land
    // under the shoulders and hips.
    fun leg(hip: Pair<Double, Double>, stretched: Pair<Double, Double>, gathered: Pair<Double, Double>) =
        hip to (lerp(gathered.first, stretched.first, stretch) to lerp(gathered.second, stretched.second, stretch))
    lines(
        listOf(
            leg(0.5 to 0.95, 0.9 to 0.12, 0.38 to 0.0),
            leg(0.42 to 0.95, 0.72 to 0.02, 0.26 to 0.05),
            leg(-0.5 to 0.95, -0.95 to 0.2, -0.32 to 0.0),
            leg(-0.42 to 0.95, -0.8 to 0.08, -0.2 to 0.05),
        ),
        0.07f,
    )
    lines(listOf((0.5 to 1.12) to (0.72 to 1.55)), 0.16f)
    lines(
        listOf(
            (0.72 to 1.72) to (0.6 to 2.1), (0.66 to 1.9) to (0.48 to 1.98),
            (0.8 to 1.72) to (0.88 to 2.08), (0.84 to 1.9) to (1.0 to 1.98),
        ),
        0.045f,
    )

    val bodyLeft = min(p(-0.65, 0.0).x, p(0.65, 0.0).x)
    drawOval(ink, Offset(bodyLeft, p(0.0, 1.25).y), Size(1.3f * scale, 0.42f * scale))
    val head = p(0.86, 1.62)
    drawOval(ink, Offset(head.x - 0.18f * scale, head.y - 0.1f * scale), Size(0.36f * scale, 0.2f * scale))
}
