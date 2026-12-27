package com.routercontrol.app

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.net.wifi.WifiManager
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// FlutterFragmentActivity is required by local_auth (BiometricPrompt).
class MainActivity : FlutterFragmentActivity() {

    private var pendingPermResult: MethodChannel.Result? = null
    private var pendingPermCode: Int = 0

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "getWifiSignal" -> result.success(readWifiSignal())
                    "hasLocationPermission" -> result.success(hasFineLocation())
                    "requestLocationPermission" -> {
                        if (hasFineLocation()) {
                            result.success(true)
                        } else {
                            requestPerm(REQ_LOCATION, arrayOf(Manifest.permission.ACCESS_FINE_LOCATION), result)
                        }
                    }
                    "requestNotificationPermission" -> {
                        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
                            ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) ==
                            PackageManager.PERMISSION_GRANTED
                        ) {
                            result.success(true)
                        } else {
                            requestPerm(REQ_NOTIF, arrayOf(Manifest.permission.POST_NOTIFICATIONS), result)
                        }
                    }
                    "isIgnoringBatteryOptimizations" -> {
                        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
                        result.success(pm.isIgnoringBatteryOptimizations(packageName))
                    }
                    "requestIgnoreBatteryOptimizations" -> {
                        val direct = Intent(
                            Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
                            Uri.parse("package:$packageName")
                        )
                        if (direct.resolveActivity(packageManager) != null) {
                            startActivity(direct)
                        } else {
                            startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
                        }
                        result.success(null)
                    }
                    "openAppSettings" -> {
                        startActivity(
                            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))
                                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        )
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("native_error", e.message, null)
            }
        }
    }

    private fun hasFineLocation(): Boolean =
        ContextCompat.checkSelfPermission(this, Manifest.permission.ACCESS_FINE_LOCATION) ==
            PackageManager.PERMISSION_GRANTED

    private fun requestPerm(code: Int, perms: Array<String>, result: MethodChannel.Result) {
        pendingPermResult?.success(false)
        pendingPermCode = code
        pendingPermResult = result
        ActivityCompat.requestPermissions(this, perms, code)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == pendingPermCode && pendingPermResult != null) {
            val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
            pendingPermResult?.success(granted)
            pendingPermResult = null
            pendingPermCode = 0
        }
    }

    /** Live Wi-Fi reading of the phone's current connection (Walk Test). Null when not on Wi-Fi. */
    @Suppress("DEPRECATION")
    private fun readWifiSignal(): Map<String, Any?>? {
        val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager
        if (!wm.isWifiEnabled) return null
        val info = wm.connectionInfo ?: return null
        if (info.networkId == -1 || info.rssi <= -127) return null
        val ssid = info.ssid?.trim('"')?.takeUnless { it == "<unknown ssid>" }
        return mapOf(
            "rssi" to info.rssi,
            "frequency" to info.frequency,
            "linkSpeed" to info.linkSpeed,
            "ssid" to ssid,
            "bssid" to info.bssid,
            "level" to WifiManager.calculateSignalLevel(info.rssi, 5),
        )
    }

    companion object {
        private const val CHANNEL = "router_control/native"
        private const val REQ_LOCATION = 4101
        private const val REQ_NOTIF = 4102
    }
}
