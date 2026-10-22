package com.mgibson.loopinggame.android

import android.content.Context
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import com.mgibson.loopinggame.core.Haptics

/** Short vibrations for taps, knocks, wins and losses. */
class AndroidHaptics(context: Context) {
    private val vibrator: Vibrator? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
        (context.getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager)?.defaultVibrator
    } else {
        @Suppress("DEPRECATION")
        context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
    }

    fun perform(kind: Haptics.Kind) {
        val vibrator = vibrator ?: return
        if (!vibrator.hasVibrator()) return
        val effect = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            VibrationEffect.createPredefined(
                when (kind) {
                    Haptics.Kind.TAP -> VibrationEffect.EFFECT_TICK
                    Haptics.Kind.THUD -> VibrationEffect.EFFECT_HEAVY_CLICK
                    Haptics.Kind.SUCCESS -> VibrationEffect.EFFECT_CLICK
                    Haptics.Kind.FAILURE, Haptics.Kind.WARNING -> VibrationEffect.EFFECT_DOUBLE_CLICK
                },
            )
        } else {
            when (kind) {
                Haptics.Kind.TAP -> VibrationEffect.createOneShot(8, 80)
                Haptics.Kind.THUD -> VibrationEffect.createOneShot(20, 200)
                Haptics.Kind.SUCCESS -> VibrationEffect.createOneShot(15, 140)
                Haptics.Kind.FAILURE, Haptics.Kind.WARNING ->
                    VibrationEffect.createWaveform(longArrayOf(0, 15, 60, 15), intArrayOf(0, 180, 0, 180), -1)
            }
        }
        vibrator.vibrate(effect)
    }
}
