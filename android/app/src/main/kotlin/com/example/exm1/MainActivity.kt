package com.example.exm1

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import android.content.Intent
import android.net.Uri
import java.io.File
import java.io.FileOutputStream
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject

class MainActivity : FlutterActivity() {
    private var permissionResult: MethodChannel.Result? = null
    private var mediaPickerResult: MethodChannel.Result? = null
    private var mediaPickerKind: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "pickAlertImage", "pickAlertSound" -> {
                        if (mediaPickerResult != null) throw IllegalStateException("A media picker is already open")
                        mediaPickerResult = result
                        mediaPickerKind = if (call.method == "pickAlertImage") "image" else "audio"
                        val picker = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = if (mediaPickerKind == "image") "image/*" else "audio/*"
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                        }
                        startActivityForResult(picker, MEDIA_PICKER_REQUEST)
                    }
                    "getAllAlerts" -> {
                        result.success(PriceAlertService.load(this).toString())
                    }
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
                        if (Build.VERSION.SDK_INT < 33 || checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) {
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
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != MEDIA_PICKER_REQUEST) return
        val callback = mediaPickerResult
        mediaPickerResult = null
        val kind = mediaPickerKind
        mediaPickerKind = null
        if (callback == null) return
        if (resultCode != RESULT_OK || data?.data == null) {
            callback.success(null)
            return
        }
        try {
            val uri: Uri = data.data!!
            val folder = File(filesDir, "alert_media").apply { mkdirs() }
            val extension = if (kind == "image") ".img" else ".audio"
            val destination = File(folder, "${System.currentTimeMillis()}$extension")
            contentResolver.openInputStream(uri).use { input ->
                requireNotNull(input) { "Unable to read selected file" }
                FileOutputStream(destination).use { output -> input.copyTo(output) }
            }
            callback.success(destination.absolutePath)
        } catch (error: Exception) {
            callback.error("MEDIA_PICKER_ERROR", error.message, null)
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
        private const val MEDIA_PICKER_REQUEST = 9108
    }
}
