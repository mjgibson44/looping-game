package com.mgibson.loopinggame.ui.components

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/**
 * Minimal shared palette. Stick to these so the games feel like one app. Every colour adapts to dark
 * mode: the root view sets [isDark], and reading a colour (in composition or inside a `Canvas`) follows
 * it. The values match iOS's system colours, so the Android app looks like the iOS one.
 */
object Theme {
    var isDark by mutableStateOf(false)

    /** A colour with a light and a dark value. */
    fun dynamic(light: Color, dark: Color): Color = if (isDark) dark else light

    val background get() = dynamic(Color(0xFFFFFFFF), Color(0xFF000000))
    val surface get() = dynamic(Color(0xFFF2F2F7), Color(0xFF1C1C1E))
    val surfaceStrong get() = dynamic(Color(0x1F767680), Color(0x3D767680))
    val ink get() = dynamic(Color(0xFF000000), Color(0xFFFFFFFF))
    val mutedInk get() = dynamic(Color(0x993C3C43), Color(0x99EBEBF5))
    val accent get() = SystemColors.blue
    val success get() = SystemColors.green
    val failure get() = SystemColors.red
    val warning get() = SystemColors.orange

    val cornerRadius = 14.dp
}

/**
 * iOS's system colours (`Color.red`, `.blue`, ...) for the games that need several distinct colours
 * (Piano keys, Picture Select, Sandwich). Each adapts to dark mode like on iOS.
 */
object SystemColors {
    val red get() = Theme.dynamic(Color(0xFFFF3B30), Color(0xFFFF453A))
    val orange get() = Theme.dynamic(Color(0xFFFF9500), Color(0xFFFF9F0A))
    val yellow get() = Theme.dynamic(Color(0xFFFFCC00), Color(0xFFFFD60A))
    val green get() = Theme.dynamic(Color(0xFF34C759), Color(0xFF30D158))
    val mint get() = Theme.dynamic(Color(0xFF00C7BE), Color(0xFF63E6E2))
    val teal get() = Theme.dynamic(Color(0xFF30B0C7), Color(0xFF40C8E0))
    val cyan get() = Theme.dynamic(Color(0xFF32ADE6), Color(0xFF64D2FF))
    val blue get() = Theme.dynamic(Color(0xFF007AFF), Color(0xFF0A84FF))
    val indigo get() = Theme.dynamic(Color(0xFF5856D6), Color(0xFF5E5CE6))
    val purple get() = Theme.dynamic(Color(0xFFAF52DE), Color(0xFFBF5AF2))
    val pink get() = Theme.dynamic(Color(0xFFFF2D55), Color(0xFFFF375F))
    val brown get() = Theme.dynamic(Color(0xFFA2845E), Color(0xFFAC8E68))
    val gray get() = Theme.dynamic(Color(0xFF8E8E93), Color(0xFF8E8E93))
}

/**
 * iOS's text styles, so sizes match the iOS app (`.title2` is 22pt and so on). The iOS app uses the
 * rounded system font; Android has no rounded system font, so these use the default one.
 */
object AppFont {
    val largeTitle = TextStyle(fontSize = 34.sp)
    val title = TextStyle(fontSize = 28.sp)
    val title2 = TextStyle(fontSize = 22.sp)
    val title3 = TextStyle(fontSize = 20.sp)
    val headline = TextStyle(fontSize = 17.sp, fontWeight = FontWeight.SemiBold)
    val body = TextStyle(fontSize = 17.sp)
    val callout = TextStyle(fontSize = 16.sp)
    val subheadline = TextStyle(fontSize = 15.sp)
    val footnote = TextStyle(fontSize = 13.sp)
    val caption = TextStyle(fontSize = 12.sp)
    val caption2 = TextStyle(fontSize = 11.sp)

    /** SwiftUI's `.heavy`. */
    val heavy = FontWeight.ExtraBold
}
