package com.tidi.tidistockmobileapp

import android.app.PictureInPictureParams
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.os.Build
import android.os.Bundle
import android.util.Rational
import android.view.WindowManager
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : AudioServiceActivity() {
    private val screenProtectionChannel = "com.tidi.tidistockmobileapp/screen_protection"
    private val homeWidgetChannelName = "com.tidi.tidistockmobileapp/home_widget"
    private val pipChannelName = "com.tidi.tidistockmobileapp/pip"

    private var homeWidgetChannel: MethodChannel? = null
    private var pipChannel: MethodChannel? = null
    private var pendingWidgetDeepLink: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        captureWidgetDeepLink(intent, dispatchImmediately = false)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        captureWidgetDeepLink(intent, dispatchImmediately = true)
    }

    private fun captureWidgetDeepLink(intent: Intent?, dispatchImmediately: Boolean) {
        val data = intent?.data ?: return
        if (data.scheme == "tidiwealth") {
            val uriStr = data.toString()
            if (dispatchImmediately && homeWidgetChannel != null) {
                homeWidgetChannel?.invokeMethod("onWidgetDeepLink", uriStr)
            } else {
                pendingWidgetDeepLink = uriStr
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // 1. Existing screen protection channel (FLAG_SECURE)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, screenProtectionChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "enableProtection" -> {
                        window.setFlags(
                            WindowManager.LayoutParams.FLAG_SECURE,
                            WindowManager.LayoutParams.FLAG_SECURE
                        )
                        result.success(null)
                    }
                    "disableProtection" -> {
                        window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        // 2. Home-screen Morning Pulse widget sync + deep-link channel
        homeWidgetChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            homeWidgetChannelName
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "updateMorningPulseWidget" -> {
                        val args = call.arguments as? Map<*, *>
                        if (args != null) {
                            val prefs = getSharedPreferences(
                                TidiMorningPulseWidgetProvider.PREFS_NAME,
                                Context.MODE_PRIVATE
                            )
                            prefs.edit().apply {
                                putString("title", args["title"]?.toString() ?: "TIDI Morning Pulse")
                                putString("subtitle", args["subtitle"]?.toString() ?: "")
                                putString("niftyMood", args["niftyMood"]?.toString() ?: "neutral")
                                putString("moodLabel", args["moodLabel"]?.toString() ?: "NEUTRAL")
                                putString("niftyLevel", args["niftyLevel"]?.toString() ?: "")
                                putString("niftyChangePct", args["niftyChangePct"]?.toString() ?: "")
                                putString(
                                    "playDeepLink",
                                    args["playDeepLink"]?.toString()
                                        ?: TidiMorningPulseWidgetProvider.DEFAULT_DEEP_LINK
                                )
                                putString("language", args["language"]?.toString() ?: "en")
                                putString("updatedAt", args["updatedAt"]?.toString() ?: "")
                                apply()
                            }
                            TidiMorningPulseWidgetProvider.refreshAllWidgets(this)
                        }
                        result.success(true)
                    }
                    "consumeInitialDeepLink" -> {
                        val link = pendingWidgetDeepLink
                        pendingWidgetDeepLink = null
                        result.success(link)
                    }
                    else -> result.notImplemented()
                }
            }
        }

        // 3. Picture-in-Picture (PiP) video channel
        pipChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            pipChannelName
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "isPipSupported" -> {
                        val supported = Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                            packageManager.hasSystemFeature(
                                PackageManager.FEATURE_PICTURE_IN_PICTURE
                            )
                        result.success(supported)
                    }
                    "enterPipMode" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                            packageManager.hasSystemFeature(
                                PackageManager.FEATURE_PICTURE_IN_PICTURE
                            )
                        ) {
                            val args = call.arguments as? Map<*, *>
                            val ratioDouble = (args?.get("aspectRatio") as? Number)?.toDouble()
                                ?: (16.0 / 9.0)
                            val clamped = ratioDouble.coerceIn(0.42, 2.39)
                            val numerator = (clamped * 100).toInt().coerceAtLeast(1)
                            val params = PictureInPictureParams.Builder()
                                .setAspectRatio(Rational(numerator, 100))
                                .build()
                            val entered = enterPictureInPictureMode(params)
                            result.success(entered)
                        } else {
                            result.success(false)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    override fun onPictureInPictureModeChanged(
        isInPictureInPictureMode: Boolean,
        newConfig: Configuration
    ) {
        super.onPictureInPictureModeChanged(isInPictureInPictureMode, newConfig)
        pipChannel?.invokeMethod("onPipModeChanged", isInPictureInPictureMode)
    }
}
