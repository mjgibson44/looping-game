package com.mgibson.loopinggame.android

import android.content.Context
import android.media.AudioAttributes
import android.media.SoundPool
import com.mgibson.loopinggame.core.Sound
import java.io.File
import java.io.FileOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * Plays the synthesised sounds through a SoundPool, which starts short clips with low latency and lets
 * them overlap. Each sound is written once as a small WAV file in the cache folder and loaded from there.
 */
class SoundPoolBackend(context: Context) : Sound.Backend {
    private val directory = File(context.cacheDir, "sounds").also { it.mkdirs() }
    private val pool = SoundPool.Builder()
        .setMaxStreams(6)
        .setAudioAttributes(
            AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_GAME)
                .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                .build(),
        )
        .build()
    private val ids = mutableMapOf<String, Int>()

    override fun load(key: String, samples: FloatArray, sampleRate: Int) {
        val file = File(directory, "$key.wav")
        writeWav(file, samples, sampleRate)
        ids[key] = pool.load(file.absolutePath, 1)
    }

    override fun play(key: String) {
        val id = ids[key] ?: return
        pool.play(id, 0.8f, 0.8f, 1, 0, 1f)
    }

    private fun writeWav(file: File, samples: FloatArray, sampleRate: Int) {
        val dataSize = samples.size * 2
        val buffer = ByteBuffer.allocate(44 + dataSize).order(ByteOrder.LITTLE_ENDIAN)
        buffer.put("RIFF".toByteArray()).putInt(36 + dataSize).put("WAVE".toByteArray())
        buffer.put("fmt ".toByteArray()).putInt(16).putShort(1).putShort(1)
            .putInt(sampleRate).putInt(sampleRate * 2).putShort(2).putShort(16)
        buffer.put("data".toByteArray()).putInt(dataSize)
        for (sample in samples) buffer.putShort((sample.coerceIn(-1f, 1f) * Short.MAX_VALUE).toInt().toShort())
        FileOutputStream(file).use { it.write(buffer.array()) }
    }
}
