package com.example.smartumc

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private val ALLOWED_RETURN_ROUTES = setOf("location_privacy", "qr_scanner")
    }

    private var wasRestoredFromState: Boolean = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        wasRestoredFromState = savedInstanceState != null
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "smartumc/device_settings",
        ).setMethodCallHandler { call, result ->
            val prefs = getSharedPreferences("smartumc_nav", Context.MODE_PRIVATE)
            when (call.method) {
                "openAppSettings" -> {
                    val requestedRoute = call.argument<String>("returnRoute")
                    val safeRoute = if (requestedRoute in ALLOWED_RETURN_ROUTES) {
                        requestedRoute!!
                    } else {
                        "location_privacy"
                    }
                    prefs.edit()
                        .putString("pending_return_route", safeRoute)
                        .putLong("pending_return_at", System.currentTimeMillis())
                        .apply()
                    val intent = Intent(
                        Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                        Uri.fromParts("package", packageName, null),
                    )
                    try {
                        startActivity(intent)
                        result.success(true)
                    } catch (_: ActivityNotFoundException) {
                        result.success(false)
                    }
                }
                "consumeResumeContext" -> {
                    val route = prefs.getString("pending_return_route", null)
                    val savedAt = prefs.getLong("pending_return_at", 0L)
                    val isFresh = route != null &&
                        (System.currentTimeMillis() - savedAt) <= 5 * 60 * 1000L
                    prefs.edit()
                        .remove("pending_return_route")
                        .remove("pending_return_at")
                        .apply()
                    val restored = wasRestoredFromState || isFresh
                    wasRestoredFromState = false
                    result.success(
                        mapOf(
                            "restored" to restored,
                            "returnRoute" to if (isFresh) route else null,
                        ),
                    )
                }
                else -> result.notImplemented()
            }
        }
    }
}
