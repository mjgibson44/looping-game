package com.mgibson.loopinggame.games

import androidx.compose.runtime.Composable
import com.mgibson.loopinggame.core.MiniGameContext
import com.mgibson.loopinggame.core.MiniGameID
import com.mgibson.loopinggame.games.baseball.BaseballView
import com.mgibson.loopinggame.games.beattap.BeatTapView
import com.mgibson.loopinggame.games.bricks.BricksView
import com.mgibson.loopinggame.games.cubecount.CubeCountView
import com.mgibson.loopinggame.games.deer.DeerView
import com.mgibson.loopinggame.games.echo.EchoView
import com.mgibson.loopinggame.games.flashcount.FlashCountView
import com.mgibson.loopinggame.games.flurry.FlurryView
import com.mgibson.loopinggame.games.flutter.FlutterView
import com.mgibson.loopinggame.games.gridmath.GridMathView
import com.mgibson.loopinggame.games.gridmemory.GridMemoryView
import com.mgibson.loopinggame.games.icecoldbeer.IceColdBeerView
import com.mgibson.loopinggame.games.innerclock.InnerClockView
import com.mgibson.loopinggame.games.islandgolf.IslandGolfView
import com.mgibson.loopinggame.games.jumper.JumperView
import com.mgibson.loopinggame.games.keepcount.KeepCountView
import com.mgibson.loopinggame.games.ledges.LedgesView
import com.mgibson.loopinggame.games.memorysequence.MemorySequenceView
import com.mgibson.loopinggame.games.numberorder.NumberOrderView
import com.mgibson.loopinggame.games.pathfinder.PathfinderView
import com.mgibson.loopinggame.games.piano.PianoView
import com.mgibson.loopinggame.games.pictureselect.PictureSelectView
import com.mgibson.loopinggame.games.roadcrossing.RoadCrossingView
import com.mgibson.loopinggame.games.sandwich.SandwichView
import com.mgibson.loopinggame.games.ski.SkiView
import com.mgibson.loopinggame.games.spaceshipdefense.SpaceshipDefenseView
import com.mgibson.loopinggame.games.spotdifference.SpotDifferenceView
import com.mgibson.loopinggame.games.stacker.StackerView
import com.mgibson.loopinggame.games.targetpractice.TargetPracticeView
import com.mgibson.loopinggame.games.tetrisplacement.TetrisPlacementView
import com.mgibson.loopinggame.games.unscramble.UnscrambleView

/** The view for each game (Swift's `MiniGameDescriptor.makeView`). */
@Composable
fun MiniGameView(id: MiniGameID, ctx: MiniGameContext) {
    when (id) {
        MiniGameID.CUBE_COUNT -> CubeCountView(ctx)
        MiniGameID.MEMORY_SEQUENCE -> MemorySequenceView(ctx)
        MiniGameID.GRID_MATH -> GridMathView(ctx)
        MiniGameID.PICTURE_SELECT -> PictureSelectView(ctx)
        MiniGameID.STACKER -> StackerView(ctx)
        MiniGameID.TETRIS_PLACEMENT -> TetrisPlacementView(ctx)
        MiniGameID.JUMPER -> JumperView(ctx)
        MiniGameID.TARGET_PRACTICE -> TargetPracticeView(ctx)
        MiniGameID.SPOT_DIFFERENCE -> SpotDifferenceView(ctx)
        MiniGameID.SPACESHIP_DEFENSE -> SpaceshipDefenseView(ctx)
        MiniGameID.ICE_COLD_BEER -> IceColdBeerView(ctx)
        MiniGameID.ROAD_CROSSING -> RoadCrossingView(ctx)
        MiniGameID.NUMBER_ORDER -> NumberOrderView(ctx)
        MiniGameID.BASEBALL -> BaseballView(ctx)
        MiniGameID.ISLAND_GOLF -> IslandGolfView(ctx)
        MiniGameID.SANDWICH -> SandwichView(ctx)
        MiniGameID.PATHFINDER -> PathfinderView(ctx)
        MiniGameID.PIANO -> PianoView(ctx)
        MiniGameID.FLASH_COUNT -> FlashCountView(ctx)
        MiniGameID.GRID_MEMORY -> GridMemoryView(ctx)
        MiniGameID.SKI -> SkiView(ctx)
        MiniGameID.BRICKS -> BricksView(ctx)
        MiniGameID.UNSCRAMBLE -> UnscrambleView(ctx)
        MiniGameID.FLUTTER -> FlutterView(ctx)
        MiniGameID.ECHO -> EchoView(ctx)
        MiniGameID.BEAT_TAP -> BeatTapView(ctx)
        MiniGameID.LEDGES -> LedgesView(ctx)
        MiniGameID.DEER -> DeerView(ctx)
        MiniGameID.INNER_CLOCK -> InnerClockView(ctx)
        MiniGameID.FLURRY -> FlurryView(ctx)
        MiniGameID.KEEP_COUNT -> KeepCountView(ctx)
    }
}
