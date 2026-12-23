package com.mgibson.loopinggame.ui.components

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.mgibson.loopinggame.core.DailyKind
import com.mgibson.loopinggame.core.MiniGameID
import com.mgibson.loopinggame.core.MiniGameID.*
import com.mgibson.loopinggame.core.RunStyle

/** A flat surface in the theme's surface colour. */
fun Modifier.card(cornerRadius: Dp = Theme.cornerRadius): Modifier =
    background(Theme.surface, RoundedCornerShape(cornerRadius))

/** The icon shown for the game on the home screen, in Practice and on the Ready badge. */
val MiniGameID.symbol: ImageVector
    get() = when (this) {
        CUBE_COUNT -> Icons.Filled.ViewInAr
        MEMORY_SEQUENCE -> Icons.Filled.Psychology
        GRID_MATH -> Icons.Filled.Calculate
        PICTURE_SELECT -> Icons.Filled.Collections
        STACKER -> Icons.Filled.Layers
        TETRIS_PLACEMENT -> Icons.Filled.Extension
        JUMPER -> Icons.Filled.DirectionsRun
        TARGET_PRACTICE -> Icons.Filled.GpsFixed
        SPOT_DIFFERENCE -> Icons.Filled.Adjust
        SPACESHIP_DEFENSE -> Icons.Filled.RocketLaunch
        ICE_COLD_BEER -> Icons.Filled.SportsBar
        ROAD_CROSSING -> Icons.Filled.DirectionsCar
        NUMBER_ORDER -> Icons.Filled.FormatListNumbered
        BASEBALL -> Icons.Filled.SportsBaseball
        ISLAND_GOLF -> Icons.Filled.GolfCourse
        SANDWICH -> Icons.Filled.LunchDining
        PATHFINDER -> Icons.Filled.AltRoute
        PIANO -> Icons.Filled.Piano
        FLASH_COUNT -> Icons.Filled.AutoAwesome
        GRID_MEMORY -> Icons.Filled.Apps
        SKI -> Icons.Filled.DownhillSkiing
        BRICKS -> Icons.Filled.ViewQuilt
        UNSCRAMBLE -> Icons.Filled.Abc
        FLUTTER -> Icons.Filled.FlutterDash
        ECHO -> Icons.Filled.GridView
        BEAT_TAP -> Icons.Filled.MusicNote
        LEDGES -> Icons.Filled.Stairs
        DEER -> Icons.Filled.DirectionsCarFilled
        INNER_CLOCK -> Icons.Filled.Timer
        FLURRY -> Icons.Filled.Air
        KEEP_COUNT -> Icons.Filled.AvTimer
    }

/** The icon for each of the day's challenges. */
val DailyKind.symbol: ImageVector
    get() = when (this) {
        DailyKind.CLASSIC -> Icons.Filled.CalendarMonth
        DailyKind.EXPERT -> Icons.Filled.Bolt
        DailyKind.PRECISION -> Icons.Filled.Extension
        DailyKind.BTC -> Icons.Filled.ThumbUp
    }

/** The icon for each style of run. */
val RunStyle.symbol: ImageVector
    get() = when (this) {
        RunStyle.TIMED -> Icons.Filled.Timer
        RunStyle.LIVES -> Icons.Filled.Favorite
    }

/** A hairline separator between rows. */
@androidx.compose.runtime.Composable
fun Divider(modifier: Modifier = Modifier, color: androidx.compose.ui.graphics.Color = Theme.surfaceStrong) {
    androidx.compose.foundation.layout.Box(
        modifier.fillMaxWidth().height(androidx.compose.ui.unit.Dp.Hairline.coerceAtLeast(0.5.dp)).background(color),
    )
}
