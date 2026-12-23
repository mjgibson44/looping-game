package com.mgibson.loopinggame.ui.components

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import com.mgibson.loopinggame.core.Haptics
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.min
import kotlin.math.sin

/** Whether the player asked the system for less motion. The app sets it at launch. */
object Motion {
    var isReduced = false
}

/**
 * The logo: two thumbs up facing each other, each with a cuff and sparks over the thumb. It is the app
 * icon's drawing without its background. In light mode the hands are ink and the cuffs and sparks
 * vermillion; in dark mode the hands are vermillion, the cuffs light and the sparks amber.
 *
 * The logo is drawn centred in whatever frame it is given. With [animatesEntrance], the hands fly in
 * from the sides of that frame, slam together and throw the sparks, once per launch; a tap plays it
 * again. Give it the full width of the screen so the hands start off screen.
 *
 * The run's result card uses it too ([thumbsDown], [replays]): after every game the hands fly in, thumbs
 * up for a win, or turned upside down for a loss.
 */
@Composable
fun BrandMark(
    modifier: Modifier = Modifier,
    animatesEntrance: Boolean = false,
    /** Turns the hands upside down, sparks and all. */
    thumbsDown: Boolean = false,
    /** Plays the entrance every time the view appears, not just once per launch, quicker and with no thud. */
    replays: Boolean = false,
) {
    // Hidden until it plays, so the hands never flash in place first.
    val playsAtFirst = remember { animatesEntrance && (replays || !hasPlayedEntrance) && !Motion.isReduced }
    var pose by remember { mutableStateOf(if (playsAtFirst) Pose(1.0, 0.0, 0.0) else Pose.rest) }
    var plays by remember { mutableIntStateOf(if (playsAtFirst) 1 else 0) }
    LaunchedEffect(plays) {
        if (plays == 0) return@LaunchedEffect
        if (!replays) hasPlayedEntrance = true
        // The result card's entrance runs much faster: the fists meet about 0.15s in and settle by
        // 0.35s. It skips the wait before the hands set off: the card is only up for a moment.
        val speed = if (replays) 2.8 else 1.0
        val head = if (replays) LEAD else 0.0
        val start = withFrameNanos { it }
        var hasHit = false
        while (true) {
            val t = withFrameNanos { (it - start) / 1e9 } * speed + head
            if (t >= IMPACT && !hasHit) {
                hasHit = true
                if (!replays) Haptics.thud()
            }
            if (t >= IMPACT + SETTLE) break
            pose = pose(t)
        }
        pose = Pose.rest
    }
    val tap = if (animatesEntrance && !replays) {
        Modifier.pointerInput(Unit) { detectTapGestures { if (!Motion.isReduced) plays += 1 } }
    } else {
        Modifier
    }
    Canvas(modifier.then(tap).semantics { contentDescription = if (thumbsDown) "Two Thumbs Down" else "Two Thumbs Up" }) {
        drawHands(pose, thumbsDown)
    }
}

/** Where the hands and sparks are at one moment. */
private data class Pose(
    /** 1 with the hands off the sides of the frame, 0 with them home. */
    val away: Double,
    /** How far each hand sits outward from home, in design points. Negative pushes the fists together. */
    val nudge: Double,
    /** The sparks' length as a share of their full length. 0 hides them. */
    val spark: Double,
) {
    companion object {
        val rest = Pose(0.0, 0.0, 1.0)
    }
}

private var hasPlayedEntrance = false

/** Two hands 102 points wide with a gap between the fists, and room for the sparks above them. */
private const val DESIGN_WIDTH = 211f
private const val DESIGN_HEIGHT = 140f
/** How far the sparks reach above a hand's own origin. */
private const val SPARK_ROOM = 27.5f
/** Half the gap between the fists: how far each hand travels past home to hit the other. */
private const val REACH = 3.5

// The entrance's timing, in seconds.
private const val LEAD = 0.3
private const val FLIGHT = 0.4
private const val SETTLE = 0.6
private const val IMPACT = LEAD + FLIGHT

/**
 * The entrance `t` seconds in: a short wait, the hands speeding in until the fists meet, then a bounce
 * apart that dies away while the sparks shoot out.
 */
private fun pose(t: Double): Pose {
    if (t < LEAD) return Pose(1.0, 0.0, 0.0)
    if (t < IMPACT) {
        val u = (t - LEAD) / FLIGHT
        val eased = u * u * u
        return Pose(1 - eased, -REACH * eased, 0.0)
    }
    val since = t - IMPACT
    val swing = 2 * PI * since / 0.26
    val nudge = exp(-since / 0.09) * (-REACH * cos(swing) + 12 * sin(swing))
    // The sparks overshoot a little, then pull back to length.
    val p = min(1.0, since / 0.18) - 1
    val spark = 1 + 2.70158 * p * p * p + 1.70158 * p * p
    return Pose(0.0, if (since < SETTLE) nudge else 0.0, spark)
}

private fun DrawScope.drawHands(pose: Pose, thumbsDown: Boolean) {
    val scale = min(size.width / DESIGN_WIDTH, size.height / DESIGN_HEIGHT)
    if (scale <= 0) return
    // Far enough out that a whole hand is past the side of the frame.
    val offFrame = size.width / scale / 2 + 10
    val outward = (pose.away * offFrame + pose.nudge).toFloat()
    withTransform({
        translate((size.width - DESIGN_WIDTH * scale) / 2, (size.height - DESIGN_HEIGHT * scale) / 2)
        scale(scale, scale, Offset.Zero)
        // Flip about the middle of the design frame, so the fists still sit in the same place.
        if (thumbsDown) scale(1f, -1f, Offset(0f, DESIGN_HEIGHT / 2))
        translate(0f, SPARK_ROOM)
    }) {
        for (mirrored in listOf(false, true)) {
            withTransform({
                if (mirrored) scale(-1f, 1f, Offset(DESIGN_WIDTH / 2, 0f))
                translate(-outward, 0f)
            }) {
                drawPath(BrandShapes.hand, BrandShapes.handColor)
                drawPath(BrandShapes.cuff, BrandShapes.cuffColor)
                if (pose.spark > 0) drawSparks(pose.spark.toFloat())
            }
        }
    }
}

/** The sparks over the thumb, in the logo's own units. */
fun DrawScope.drawSparks(length: Float) {
    for ((from, to) in BrandShapes.sparks) {
        drawLine(BrandShapes.sparkColor, from, from + (to - from) * length, strokeWidth = 5.2f, cap = StrokeCap.Round)
    }
}

/** The logo's shapes and colours. Jumper's runner is this hand on two legs. */
object BrandShapes {
    val handColor: Color get() = Theme.dynamic(Theme.ink, Theme.highlight)
    val cuffColor: Color get() = Theme.dynamic(Theme.highlight, Theme.ink)
    val sparkColor: Color get() = Theme.dynamic(Theme.highlight, Theme.warning)

    /**
     * A thumbs-up hand about 110 points tall: the wrist on the left, the thumb up and four curled
     * fingers on the right, divided by gaps that run out to the front of the fist.
     */
    val hand: Path by lazy {
        Path().apply {
            // Wrist, then up the back of the thumb, over its tip and down to the fist.
            moveTo(18f, 70f)
            cubicTo(25f, 70f, 27f, 65f, 30f, 62f)
            cubicTo(36f, 54f, 43f, 46f, 45f, 32f)
            cubicTo(46f, 22f, 47f, 7f, 59f, 7f)
            cubicTo(70f, 7f, 73f, 16f, 72f, 26f)
            cubicTo(71f, 34f, 68f, 38f, 69f, 45f)

            // Four fingers down the front, the middle finger furthest out.
            val fronts = listOf(100f, 102f, 98f, 92f)
            val weights = listOf(15.5f, 14f, 13.5f, 11.5f)
            val gap = 4f
            val gapStart = 66f
            val top = 45f
            val bottom = 110f
            val room = (bottom - top) - 3 * gap
            var y = top
            for (i in 0 until 4) {
                val height = weights[i] / weights.sum() * room
                val radius = height / 2
                val cx = fronts[i] - radius
                lineTo(cx, y)
                arcTo(Rect(Offset(cx, y + radius), radius), -90f, 180f, forceMoveTo = false)
                y += height
                if (i < 3) {
                    lineTo(gapStart, y)
                    arcTo(Rect(Offset(gapStart, y + gap / 2), gap / 2), -90f, -180f, forceMoveTo = false)
                    y += gap
                }
            }

            // Along the bottom and back up to the wrist.
            lineTo(46f, 110f)
            cubicTo(36f, 110f, 30f, 104f, 18f, 104f)
            close()
        }
    }

    /** What the hand and cuff fill together, without the sparks. */
    val bounds = Rect(0f, 7f, 102f, 112f)

    /** The cuff the wrist comes out of. */
    val cuff: Path by lazy {
        Path().apply { addRoundRect(RoundRect(Rect(Offset(0f, 62f), Size(24f, 50f)), CornerRadius(5f))) }
    }

    /** Five sparks fanned over the thumb's tip, at (59, 7), each from its near end to its far end. */
    val sparks: List<Pair<Offset, Offset>> = listOf(
        Offset(59f, -6f) to Offset(59f, -24f),
        Offset(51.5f, -3.6f) to Offset(41.2f, -18.4f),
        Offset(66.5f, -3.6f) to Offset(76.8f, -18.4f),
        Offset(46.8f, 2.6f) to Offset(35.5f, -1.6f),
        Offset(71.2f, 2.6f) to Offset(82.5f, -1.6f),
    )
}
