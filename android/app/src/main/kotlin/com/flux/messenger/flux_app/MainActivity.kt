package com.flux.messenger.flux_app

import android.content.Context
import android.content.Intent
import android.media.AudioManager
import android.media.Ringtone
import android.media.RingtoneManager
import android.media.ToneGenerator
import android.net.Uri
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import android.provider.Settings
import android.view.WindowManager
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val securityChannel = "flux/call_security"
    private val updaterChannel = "flux/updater"
    private val feedbackChannel = "flux/feedback"
    private var toneGenerator: ToneGenerator? = null
    private var ringbackGenerator: ToneGenerator? = null
    private var activeRingtone: Ringtone? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, securityChannel)
            .setMethodCallHandler { call, result ->
                if (call.method == "setSecure") {
                    val enable = call.argument<Boolean>("enable") ?: false
                    runOnUiThread {
                        if (enable) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        }
                    }
                    result.success(null)
                } else {
                    result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, updaterChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getCacheDir" -> result.success(cacheDir.absolutePath)
                    "canInstallPackages" -> {
                        val canInstall = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            packageManager.canRequestPackageInstalls()
                        } else {
                            true
                        }
                        result.success(canInstall)
                    }
                    "openInstallSettings" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            val intent = Intent(
                                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                Uri.parse("package:$packageName")
                            ).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                        }
                        result.success(null)
                    }
                    "installApk" -> {
                        val filePath = call.argument<String>("path")
                        if (filePath != null) {
                            installApk(filePath)
                            result.success(true)
                        } else {
                            result.success(false)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, feedbackChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "playTone" -> {
                        try {
                            if (toneGenerator == null) {
                                toneGenerator = ToneGenerator(AudioManager.STREAM_NOTIFICATION, 85)
                            }
                            toneGenerator?.startTone(ToneGenerator.TONE_PROP_BEEP, 80)
                        } catch (_: Exception) {}
                        result.success(null)
                    }
                    "vibrate" -> {
                        val duration = (call.argument<Int>("duration") ?: 45).toLong()
                        triggerVibration(duration)
                        result.success(null)
                    }
                    "startRingtone" -> {
                        stopAllRinging()
                        try {
                            val uri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
                            activeRingtone = RingtoneManager.getRingtone(applicationContext, uri)
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                                activeRingtone?.isLooping = true
                            }
                            activeRingtone?.play()
                        } catch (_: Exception) {}
                        result.success(null)
                    }
                    "startRingback" -> {
                        stopAllRinging()
                        try {
                            ringbackGenerator = ToneGenerator(AudioManager.STREAM_VOICE_CALL, 70)
                            ringbackGenerator?.startTone(ToneGenerator.TONE_SUP_RINGTONE)
                        } catch (_: Exception) {}
                        result.success(null)
                    }
                    "stopRingtone" -> {
                        stopAllRinging()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun stopAllRinging() {
        try {
            activeRingtone?.stop()
            activeRingtone = null
        } catch (_: Exception) {}
        try {
            ringbackGenerator?.stopTone()
            ringbackGenerator?.release()
            ringbackGenerator = null
        } catch (_: Exception) {}
    }

    private fun triggerVibration(durationMs: Long) {
        try {
            val vibrator = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                val vm = getSystemService(Context.VIBRATOR_MANAGER_SERVICE) as VibratorManager
                vm.defaultVibrator
            } else {
                @Suppress("DEPRECATION")
                getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
            }

            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                vibrator.vibrate(
                    VibrationEffect.createOneShot(durationMs, VibrationEffect.DEFAULT_AMPLITUDE)
                )
            } else {
                @Suppress("DEPRECATION")
                vibrator.vibrate(durationMs)
            }
        } catch (_: Exception) {}
    }

    private fun installApk(filePath: String) {
        val file = File(filePath)
        if (!file.exists()) return

        val apkUri: Uri = FileProvider.getUriForFile(
            this,
            "$packageName.fileprovider",
            file
        )

        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(apkUri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        startActivity(intent)
    }

    override fun onDestroy() {
        stopAllRinging()
        toneGenerator?.release()
        toneGenerator = null
        super.onDestroy()
    }
}