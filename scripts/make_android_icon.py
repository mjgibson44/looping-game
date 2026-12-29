#!/usr/bin/env python3
"""Draws the Android launcher icon and the Google Play graphics from the same shapes as the iOS icon
(scripts/make_app_icon.swift: change both together).

Usage: python3 scripts/make_android_icon.py
Writes the adaptive icon's vector layers into android/app/src/main/res/drawable/, and icon.svg (512x512)
and feature.svg (1024x500) into android/store/graphics/. Google Play wants PNGs of the last two: open them in a
browser, or run scripts/render_svg.js, which uses Playwright.
"""
import os

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
RES = os.path.join(ROOT, "android/app/src/main/res/drawable")
STORE = os.path.join(ROOT, "android/store/graphics")
PAPER, INK, AMBER, VERMILLION = "#F6F1E7", "#1D1B16", "#F2B33D", "#E4572E"


def hand():
    d = ["M18,70", "C25,70 27,65 30,62", "C36,54 43,46 45,32", "C46,22 47,7 59,7", "C70,7 73,16 72,26",
         "C71,34 68,38 69,45"]
    fronts, weights = [100, 102, 98, 92], [15.5, 14, 13.5, 11.5]
    gap, start, top, bottom = 4, 66, 45, 110
    room, y = bottom - top - 3 * gap, top
    for i in range(4):
        h = weights[i] / sum(weights) * room
        r = h / 2
        d += [f"L{fronts[i] - r:.3f},{y:.3f}", f"A{r:.3f},{r:.3f} 0 0 1 {fronts[i] - r:.3f},{y + h:.3f}"]
        y += h
        if i < 3:
            d += [f"L{start},{y:.3f}", f"A{gap / 2:g},{gap / 2:g} 0 0 0 {start},{y + gap:.3f}"]
            y += gap
    return " ".join(d + ["L46,110", "C36,110 30,104 18,104", "Z"])


# The sleeve runs off the side: further than on iOS, because launchers slide the layers about.
SLEEVE = "M-90,62 H19 A5,5 0 0 1 24,67 V107 A5,5 0 0 1 19,112 H-90 Z"
SLEEVE_APART = "M-90,62 H7 A5,5 0 0 1 12,67 V107 A5,5 0 0 1 7,112 H-90 Z"
SPARKS = "M59,-6 L59,-24 M51.5,-3.6 L41.2,-18.4 M66.5,-3.6 L76.8,-18.4 M46.8,2.6 L35.5,-1.6 M71.2,2.6 L82.5,-1.6"
# Each hand's place on the icon's 180-unit square: (scale x, scale y, move x, move y).
HANDS = [(0.9, 0.9, -4.8, 50), (-0.9, 0.9, 184.8, 50)]


def vector(hand_color, sleeve_color, spark_color, sleeve, comment):
    # The part of the 108dp layer that a launcher shows is the 72dp in the middle: the 180-unit design fills it.
    s = 72 / 180
    groups = "".join(f"""
    <group android:scaleX="{sx * s:.4g}" android:scaleY="{sy * s:.4g}" android:translateX="{18 + tx * s:.5g}" android:translateY="{18 + ty * s:.5g}">
        <path android:fillColor="{hand_color}" android:pathData="{hand()}" />
        <path android:fillColor="{sleeve_color}" android:pathData="{sleeve}" />
        <path android:strokeColor="{spark_color}" android:strokeWidth="5.2" android:strokeLineCap="round" android:pathData="{SPARKS}" />
    </group>""" for sx, sy, tx, ty in HANDS)
    return f"""<?xml version="1.0" encoding="utf-8"?>
<!-- {comment} Drawn by scripts/make_android_icon.py: change it there. -->
<vector xmlns:android="http://schemas.android.com/apk/res/android"
    android:width="108dp"
    android:height="108dp"
    android:viewportWidth="108"
    android:viewportHeight="108">{groups}
</vector>
"""


def svg(width, height, scale, x, y):
    groups = "".join(
        f'<g transform="translate({tx} {ty}) scale({sx} {sy})"><path fill="{VERMILLION}" d="{hand()}"/>'
        f'<path fill="{PAPER}" d="{SLEEVE.replace("-90", "-600")}"/>'
        f'<path stroke="{AMBER}" stroke-width="5.2" stroke-linecap="round" d="{SPARKS}"/></g>'
        for sx, sy, tx, ty in HANDS)
    return (f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}">'
            f'<rect width="100%" height="100%" fill="{INK}"/>'
            f'<g transform="translate({x} {y}) scale({scale})">{groups}</g></svg>\n')


def write(folder, name, text):
    os.makedirs(folder, exist_ok=True)
    with open(os.path.join(folder, name), "w") as f:
        f.write(text)
    print("Wrote", os.path.relpath(os.path.join(folder, name), ROOT))


write(RES, "ic_launcher_foreground.xml", vector(VERMILLION, PAPER, AMBER, SLEEVE, "Two thumbs up, over the ink background."))
write(RES, "ic_launcher_monochrome.xml", vector("#FFFFFF", "#FFFFFF", "#FFFFFF", SLEEVE_APART,
      "The icon in one colour, which Android tints for themed icons."))
write(STORE, "icon.svg", svg(512, 512, 512 / 180, 0, 0))
write(STORE, "feature.svg", svg(1024, 500, 2.5, 512 - 90 * 2.5, 250 - 88 * 2.5))
