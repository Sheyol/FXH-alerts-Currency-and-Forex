package com.fxh.forex_crypto_alerts

import android.app.NotificationManager
import android.content.Context
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    private val dndChannelName = "com.fxh.forex_crypto_alerts/dnd"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        // Native channel to query live device Do Not Disturb (DND) status
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, dndChannelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isDndActive" -> result.success(isDndActive())
                    else -> result.notImplemented()
                }
            }
    }

    /**
     * Returns true when the device is actively filtering interruptions:
     * Priority only, Alarms only, or Total silence (None).
     * INTERRUPTION_FILTER_ALL means nothing is filtered (normal mode).
     */
    private fun isDndActive(): Boolean {
        return try {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            when (nm.currentInterruptionFilter) {
                NotificationManager.INTERRUPTION_FILTER_PRIORITY,
                NotificationManager.INTERRUPTION_FILTER_ALARMS,
                NotificationManager.INTERRUPTION_FILTER_NONE -> true
                else -> false
            }
        } catch (e: Exception) {
            false
        }
    }
}
