package com.kinetik.kinetik_camera

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioManager
import android.media.SoundPool
import io.flutter.FlutterInjector
import java.util.concurrent.ConcurrentHashMap
import kotlin.random.Random

class CameraAudioPool(private val context: Context) {
    private val soundPool: SoundPool
    private val soundIds = ConcurrentHashMap<String, List<Int>>()
    private val audioManager = context.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private var lastTickIndex = 0
    private var lastShutterIndex = 0

    init {
        val attrs = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_ASSISTANCE_SONIFICATION)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        soundPool = SoundPool.Builder()
            .setMaxStreams(8)
            .setAudioAttributes(attrs)
            .build()
        preloadSounds()
    }

    private fun loadAssetSound(assetPath: String): Int? {
        return try {
            val loader = FlutterInjector.instance().flutterLoader()
            val key = loader.getLookupKeyForAsset(assetPath)
            val afd = context.assets.openFd(key)
            val id = soundPool.load(afd, 1)
            afd.close()
            id
        } catch (_: Exception) {
            null
        }
    }

    private fun preloadSounds() {
        val categories = mapOf(
            "shutter" to (1..4).map { "assets/sounds/shutter_$it.wav" },
            "dial_tick" to (1..6).map { "assets/sounds/dial_tick_$it.wav" },
            "switch_on" to listOf("assets/sounds/switch_on.wav"),
            "switch_off" to listOf("assets/sounds/switch_off.wav"),
            "lens_clunk" to (1..2).map { "assets/sounds/lens_clunk_$it.wav" },
            "focus_tick" to (1..2).map { "assets/sounds/focus_tick_$it.wav" },
            "timer_beep" to listOf("assets/sounds/timer_beep.wav"),
            "video_start" to listOf("assets/sounds/video_start.wav"),
            "video_stop" to listOf("assets/sounds/video_stop.wav"),
        )
        for ((key, paths) in categories) {
            val loaded = paths.mapNotNull { loadAssetSound(it) }
            if (loaded.isNotEmpty()) {
                soundIds[key] = loaded
            }
        }
    }

    fun play(category: String, respectMute: Boolean, volume: Float = 0.85f) {
        if (respectMute && audioManager.ringerMode != AudioManager.RINGER_MODE_NORMAL) {
            return
        }
        val list = soundIds[category] ?: return
        if (list.isEmpty()) return

        val soundId = when (category) {
            "dial_tick" -> {
                lastTickIndex = (lastTickIndex + 1 + Random.nextInt(0, 2)) % list.size
                list[lastTickIndex]
            }
            "shutter" -> {
                lastShutterIndex = (lastShutterIndex + 1) % list.size
                list[lastShutterIndex]
            }
            else -> list[Random.nextInt(list.size)]
        }

        val clampedVol = volume.coerceIn(0.0f, 1.0f)
        val rate = if (category == "dial_tick" || category == "focus_tick" || category == "shutter") {
            0.97f + Random.nextFloat() * 0.06f
        } else {
            1.0f
        }
        soundPool.play(soundId, clampedVol, clampedVol, 1, 0, rate)
    }

    fun release() {
        soundPool.release()
        soundIds.clear()
    }
}
