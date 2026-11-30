package com.example.exm1

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject

class MainActivity : FlutterActivity() {
    private var permissionResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "getAlerts" -> {
                        val symbol = call.argument<String>("symbol") ?: ""
                        val source = call.argument<String>("source") ?: ""
                        val all = PriceAlertService.load(this)
                        val filtered = JSONArray()
                        for (i in 0 until all.length()) {
                            val item = all.optJSONObject(i) ?: continue
                            if (item.optString("symbol") == symbol && item.optString("source") == source) filtered.put(item)
                        }
                        result.success(filtered.toString())
                    }
                    "saveAlert" -> {
                        val map = call.argument<Map<String, Any?>>("alert") ?: throw IllegalArgumentException("alert is required")
                        val alert = JSONObject(map)
                        val all = PriceAlertService.load(this)
                        val updated = JSONArray()
                        var replaced = false
                        for (i in 0 until all.length()) {
                            val item = all.optJSONObject(i) ?: continue
                            if (item.optString("id") == alert.optString("id")) {
                                updated.put(alert); replaced = true
                            } else updated.put(item)
                        }
                        if (!replaced) updated.put(alert)
                        PriceAlertService.save(this, updated)
                        if (PriceAlertService.hasEnabledAlerts(this)) PriceAlertService.start(this) else PriceAlertService.stop(this)
                        result.success(true)
                    }
                    "setAlertEnabled" -> {
                        val id = call.argument<String>("id") ?: ""
                        val enabled = call.argument<Boolean>("enabled") ?: false
                        val all = PriceAlertService.load(this)
                        for (i in 0 until all.length()) {
                            val item = all.optJSONObject(i) ?: continue
                            if (item.optString("id") == id) {
                                item.put("enabled", enabled)
                                if (enabled) item.put("armed", true)
                            }
                        }
                        PriceAlertService.save(this, all)
                        if (PriceAlertService.hasEnabledAlerts(this)) PriceAlertService.start(this) else PriceAlertService.stop(this)
                        result.success(true)
                    }
                    "deleteAlert" -> {
                        val id = call.argument<String>("id") ?: ""
                        val all = PriceAlertService.load(this)
                        val updated = JSONArray()
                        for (i in 0 until all.length()) {
                            val item = all.optJSONObject(i) ?: continue
                            if (item.optString("id") != id) updated.put(item)
                        }
                        PriceAlertService.save(this, updated)
                        if (PriceAlertService.hasEnabledAlerts(this)) PriceAlertService.start(this) else PriceAlertService.stop(this)
                        result.success(true)
                    }
                    "requestNotificationPermission" -> {
                        if (Build.VERSION.SDK_INT < 33 || ContextCompat.checkSelfPermission(this, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) {
                            result.success(true)
                        } else {
                            permissionResult = result
                            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), NOTIFICATION_PERMISSION_REQUEST)
                        }
                    }
                    else -> result.notImplemented()
                }
            } catch (error: Exception) {
                result.error("PRICE_ALERT_ERROR", error.message, null)
            }
        }
    }

    @Deprecated("Deprecated in Android")
    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == NOTIFICATION_PERMISSION_REQUEST) {
            permissionResult?.success(grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED)
            permissionResult = null
        }
    }

    companion object {
        private const val CHANNEL = "signal_trade/price_alerts"
        private const val NOTIFICATION_PERMISSION_REQUEST = 9107
    }
}
