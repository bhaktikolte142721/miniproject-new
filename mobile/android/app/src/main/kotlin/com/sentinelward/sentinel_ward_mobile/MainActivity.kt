package com.sentinelward.sentinel_ward_mobile

import android.content.Context
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.net.Uri
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaPlayer
import android.os.Build
import android.os.VibrationAttributes
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.util.Log
import io.flutter.FlutterInjector
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL_NAME = "com.sentinelward.sentinel_ward_mobile/alarm_audio"
        private const val TAG = "SentinelAlarmAudio"
    }

    private var mediaPlayer: MediaPlayer? = null
    private var audioManager: AudioManager? = null
    private var audioFocusRequest: AudioFocusRequest? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        audioManager = getSystemService(Context.AUDIO_SERVICE) as? AudioManager

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL_NAME)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "createPushAlarmChannel" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            val channel = NotificationChannel(
                                "sentinel_critical_alerts_v1",
                                "Critical ward alerts",
                                NotificationManager.IMPORTANCE_HIGH,
                            )
                            channel.description = "New critical alerts when SENTINEL-Ward is in the background"
                            channel.lockscreenVisibility = Notification.VISIBILITY_PRIVATE
                            channel.enableVibration(true)
                            val sound = resources.getResourceEntryName(R.raw.sentinel_critical_alarm)
                            channel.setSound(
                                Uri.parse("android.resource://$packageName/raw/$sound"),
                                AudioAttributes.Builder()
                                    .setUsage(AudioAttributes.USAGE_ALARM)
                                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                                    .build(),
                            )
                            getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
                        }
                        result.success(null)
                    }
                    "play" -> {
                        val assetPath = call.argument<String>("assetPath")
                        val volume = call.argument<Double>("volume") ?: 1.0
                        if (assetPath.isNullOrBlank()) {
                            result.error("INVALID_ASSET", "Missing alarm assetPath", null)
                            return@setMethodCallHandler
                        }
                        try {
                            playAsset(assetPath, volume.toFloat().coerceIn(0f, 1f))
                            result.success(true)
                        } catch (err: Exception) {
                            Log.e(TAG, "Failed to play alarm asset $assetPath", err)
                            result.error("AUDIO_PLAY_FAILED", err.message, null)
                        }
                    }

                    "stop" -> {
                        stopPlayback()
                        cancelVibration()
                        result.success(true)
                    }

                    "vibrate" -> {
                        val critical = call.argument<Boolean>("critical") ?: true
                        vibrateAlarm(critical)
                        result.success(true)
                    }

                    "dispose" -> {
                        stopPlayback()
                        cancelVibration()
                        result.success(true)
                    }

                    else -> result.notImplemented()
                }
            }
    }

    private fun playAsset(assetPath: String, volume: Float) {
        stopAndReleasePlayer()
        requestAlarmFocus()

        val loader = FlutterInjector.instance().flutterLoader()
        val lookupKey = loader.getLookupKeyForAsset(assetPath)
        val player = MediaPlayer()
        val attrs = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_ALARM)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()
        player.setAudioAttributes(attrs)
        player.isLooping = false

        assets.openFd(lookupKey).use { afd ->
            player.setDataSource(afd.fileDescriptor, afd.startOffset, afd.length)
        }

        player.setOnCompletionListener { completed ->
            if (mediaPlayer === completed) {
                stopAndReleasePlayer()
                abandonAlarmFocus()
            }
        }
        player.setOnErrorListener { failed, what, extra ->
            Log.e(TAG, "MediaPlayer error what=$what extra=$extra")
            if (mediaPlayer === failed) {
                stopAndReleasePlayer()
                abandonAlarmFocus()
            }
            true
        }

        player.prepare()
        player.setVolume(volume, volume)
        player.start()
        mediaPlayer = player
        Log.i(TAG, "Started Android USAGE_ALARM playback for $assetPath (vol=$volume)")
    }

    private fun stopPlayback() {
        stopAndReleasePlayer()
        abandonAlarmFocus()
        Log.i(TAG, "Stopped Android alarm playback")
    }

    private fun stopAndReleasePlayer() {
        val current = mediaPlayer ?: return
        mediaPlayer = null
        try {
            if (current.isPlaying) {
                current.stop()
            }
        } catch (_: IllegalStateException) {
            // Ignore invalid state during teardown.
        } catch (err: Exception) {
            Log.w(TAG, "Error stopping MediaPlayer", err)
        }
        try {
            current.reset()
        } catch (_: Exception) {
            // Ignore reset failure on release.
        }
        try {
            current.release()
        } catch (_: Exception) {
            // Ignore release failure.
        }
    }

    private fun requestAlarmFocus() {
        val manager = audioManager ?: return
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val attrs = AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ALARM)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()
                val req = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK)
                    .setAudioAttributes(attrs)
                    .setAcceptsDelayedFocusGain(false)
                    .build()
                audioFocusRequest = req
                manager.requestAudioFocus(req)
            } else {
                @Suppress("DEPRECATION")
                manager.requestAudioFocus(
                    null,
                    AudioManager.STREAM_ALARM,
                    AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK
                )
            }
        } catch (err: Exception) {
            Log.w(TAG, "Audio focus request failed", err)
        }
    }

    private fun abandonAlarmFocus() {
        val manager = audioManager ?: return
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                audioFocusRequest?.let { req ->
                    manager.abandonAudioFocusRequest(req)
                }
                audioFocusRequest = null
            } else {
                @Suppress("DEPRECATION")
                manager.abandonAudioFocus(null)
            }
        } catch (_: Exception) {
            // Ignore focus release errors.
        }
    }

    private fun getAlarmVibrator(): Vibrator? {
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val manager = getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as? VibratorManager
                manager?.defaultVibrator
            } else {
                @Suppress("DEPRECATION")
                getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
            }
        } catch (err: Exception) {
            Log.w(TAG, "Unable to access system Vibrator", err)
            null
        }
    }

    private fun vibrateAlarm(critical: Boolean) {
        val vibrator = getAlarmVibrator() ?: return
        if (!vibrator.hasVibrator()) {
            Log.d(TAG, "Device reports no hardware vibrator")
            return
        }
        val timings = if (critical) {
            longArrayOf(0L, 320L, 140L, 320L, 140L, 420L)
        } else {
            longArrayOf(0L, 240L, 160L, 240L)
        }
        val amplitudes = if (critical) {
            intArrayOf(0, 255, 0, 255, 0, 255)
        } else {
            intArrayOf(0, 200, 0, 200)
        }
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                val effect = VibrationEffect.createWaveform(timings, amplitudes, -1)
                val attrs = VibrationAttributes.Builder()
                    .setUsage(VibrationAttributes.USAGE_ALARM)
                    .build()
                vibrator.vibrate(effect, attrs)
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val effect = VibrationEffect.createWaveform(timings, amplitudes, -1)
                val attrs = AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ALARM)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()
                @Suppress("DEPRECATION")
                vibrator.vibrate(effect, attrs)
            } else {
                @Suppress("DEPRECATION")
                vibrator.vibrate(timings, -1)
            }
            Log.i(TAG, "Triggered Android USAGE_ALARM vibration (critical=$critical)")
        } catch (err: Exception) {
            Log.w(TAG, "Failed to trigger alarm vibration", err)
        }
    }

    private fun cancelVibration() {
        try {
            getAlarmVibrator()?.cancel()
        } catch (_: Exception) {
            // Ignore vibration cancellation failures.
        }
    }

    override fun onDestroy() {
        stopPlayback()
        cancelVibration()
        super.onDestroy()
    }
}
