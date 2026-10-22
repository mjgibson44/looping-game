package com.mgibson.loopinggame.core

/**
 * Vibration. Each platform plugs in a [HapticsBackend]. Every haptic also plays its matching [Sound]
 * effect, so use haptics lightly (tap, thud) and `Sound.play` for extras.
 */
object Haptics {
    enum class Kind { TAP, THUD, SUCCESS, FAILURE, WARNING }

    var backend: (Kind) -> Unit = {}

    fun tap() { backend(Kind.TAP); Sound.play(Sound.Effect.TAP) }
    fun thud() { backend(Kind.THUD); Sound.play(Sound.Effect.THUD) }
    fun success(sound: Sound.Effect = Sound.Effect.SUCCESS) { backend(Kind.SUCCESS); Sound.play(sound) }
    fun failure(sound: Sound.Effect = Sound.Effect.FAILURE) { backend(Kind.FAILURE); Sound.play(sound) }
    fun warning() { backend(Kind.WARNING); Sound.play(Sound.Effect.TICK) }
}
