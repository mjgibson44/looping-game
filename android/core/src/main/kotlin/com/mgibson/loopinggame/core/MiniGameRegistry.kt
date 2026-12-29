package com.mgibson.loopinggame.core

import com.mgibson.loopinggame.core.MiniGameID.*

/** Every game's title and reward, in the order Practice lists them. */
object MiniGameRegistry {
    val all: List<MiniGameInfo> = listOf(
        MiniGameInfo(CUBE_COUNT, "Cube Count", 11.0),
        MiniGameInfo(MEMORY_SEQUENCE, "Memory Sequence", 10.0),
        MiniGameInfo(GRID_MATH, "Grid Math", 8.0),
        MiniGameInfo(PICTURE_SELECT, "Picture Select", 8.0),
        MiniGameInfo(STACKER, "Stacker", 10.0),
        MiniGameInfo(TETRIS_PLACEMENT, "Block Fit", 11.0),
        MiniGameInfo(JUMPER, "Jumper", 10.0),
        MiniGameInfo(TARGET_PRACTICE, "Target Practice", 9.0),
        MiniGameInfo(SPOT_DIFFERENCE, "Spot the Match", 8.0),
        MiniGameInfo(SPACESHIP_DEFENSE, "Spaceship Defense", 11.0),
        MiniGameInfo(ICE_COLD_BEER, "Ice Cold Beer", 12.0),
        MiniGameInfo(ROAD_CROSSING, "Road Crossing", 11.0),
        MiniGameInfo(NUMBER_ORDER, "Number Order", 8.0),
        MiniGameInfo(BASEBALL, "Baseball", 9.0),
        MiniGameInfo(ISLAND_GOLF, "Island Golf", 8.0),
        MiniGameInfo(SANDWICH, "Sandwich", 11.0),
        MiniGameInfo(PATHFINDER, "Pathfinder", 9.0),
        MiniGameInfo(PIANO, "Piano", 8.0),
        MiniGameInfo(FLASH_COUNT, "Flash Count", 6.0),
        MiniGameInfo(GRID_MEMORY, "Grid Memory", 9.0),
        MiniGameInfo(SKI, "Slalom", 10.0),
        MiniGameInfo(BRICKS, "Bricks", 11.0),
        MiniGameInfo(UNSCRAMBLE, "Unscramble", 11.0),
        MiniGameInfo(FLUTTER, "Flutter", 10.0),
        MiniGameInfo(ECHO, "Echo", 11.0),
        MiniGameInfo(BEAT_TAP, "Beat Tap", 11.0),
        MiniGameInfo(LEDGES, "Ledges", 10.0),
        MiniGameInfo(DEER, "Oh Deer", 8.0),
        // The run's clock counts seconds too, so it would do the counting for you.
        MiniGameInfo(INNER_CLOCK, "Inner Clock", 10.0, hidesClock = true),
        MiniGameInfo(FLURRY, "Flurry", 10.0),
        // The run's clock ticks off seconds, which would keep the beat for you.
        MiniGameInfo(KEEP_COUNT, "Keep Count", 14.0, hidesClock = true),
    )

    fun info(id: MiniGameID): MiniGameInfo =
        all.firstOrNull { it.id == id } ?: error("No game registered for $id")
}
