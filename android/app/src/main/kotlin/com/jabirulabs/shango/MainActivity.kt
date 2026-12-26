package com.jabirulabs.shango

import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "com.jabirulabs.shango/notification_intent"
    private var methodChannel: MethodChannel? = null
    private var pendingInitialExtras: Map<String, String>? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            setShowWhenLocked(true)
            setTurnScreenOn(true)
        } else {
            @Suppress("DEPRECATION")
            window.addFlags(
                WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                    WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON or
                    WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
            )
        }
        extractNotificationExtras(intent)?.let {
            pendingInitialExtras = it
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        methodChannel = channel
        channel.setMethodCallHandler { call, result ->
            if (call.method == "consumeInitialIntent") {
                val data = pendingInitialExtras
                pendingInitialExtras = null
                result.success(data)
            } else {
                result.notImplemented()
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        extractNotificationExtras(intent)?.let { extras ->
            val ch = methodChannel
            if (ch != null) {
                ch.invokeMethod("onNotificationIntent", extras)
            } else {
                pendingInitialExtras = extras
            }
        }
    }

    private fun extractNotificationExtras(intent: Intent?): Map<String, String>? {
        if (intent == null) return null
        val bundle = intent.extras ?: return null
        val map = mutableMapOf<String, String>()
        val keysOfInterest = listOf(
            "payload",
            "type",
            "ride_request_id",
            "rideId",
            "booking_id",
            "reference_id",
            "referenceId",
            "notification_id"
        )
        for (k in keysOfInterest) {
            val v = bundle.get(k)?.toString()?.trim()
            if (!v.isNullOrEmpty()) {
                map[k] = v
            }
        }
        return if (map.isNotEmpty()) map else null
    }
}
