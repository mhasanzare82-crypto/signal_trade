package com.example.exm1

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.net.Uri
import android.os.VibrationEffect
import android.os.Vibrator
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import okhttp3.OkHttpClient
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Request
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import org.json.JSONArray
import org.json.JSONObject
import java.io.IOException
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

class PriceAlertService : Service() {
    private val executor = Executors.newSingleThreadScheduledExecutor()
    private val http = OkHttpClient.Builder().callTimeout(20, TimeUnit.SECONDS).build()
    private val prefs by lazy { getSharedPreferences(PREFS, Context.MODE_PRIVATE) }
    @Volatile private var pollingStarted = false
    private var cpuWakeLock: PowerManager.WakeLock? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    @Volatile private var alertPlayer: MediaPlayer? = null

    override fun onCreate() {
        super.onCreate()
        createNotificationChannels()
        val powerManager = getSystemService(Context.POWER_SERVICE) as PowerManager
        cpuWakeLock = powerManager.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "SignalTrade:PriceAlertMonitor").apply { acquire() }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        startAsForeground()
        if (!pollingStarted && !executor.isShutdown) {
            pollingStarted = true
            executor.scheduleWithFixedDelay({ pollAlerts() }, 0, 60, TimeUnit.SECONDS)
        }
        return START_STICKY
    }

    private fun startAsForeground() {
        val notification = Notification.Builder(this, SERVICE_CHANNEL)
            .setSmallIcon(android.R.drawable.ic_dialog_info)
            .setContentTitle("پایش هشدارهای قیمت فعال است")
            .setContentText("قیمت دارایی‌های انتخاب‌شده بررسی می‌شود.")
            .setOngoing(true)
            .setCategory(Notification.CATEGORY_SERVICE)
            .build()
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(SERVICE_NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(SERVICE_NOTIFICATION_ID, notification)
        }
    }

    private fun pollAlerts() {
        val alerts = readAlerts()
        val active = (0 until alerts.length()).mapNotNull { index ->
            alerts.optJSONObject(index)?.takeIf { it.optBoolean("enabled", false) }
        }
        if (active.isEmpty()) {
            Handler(Looper.getMainLooper()).post { stopSelf() }
            return
        }

        var changed = false
        val priceCache = mutableMapOf<String, Double?>()
        for (alert in active) {
            try {
                val symbol = alert.getString("symbol")
                val source = alert.getString("source")
                val target = alert.getDouble("target")
                val direction = alert.optString("direction", "cross_up")
                val sourceSymbol = alert.optString("sourceSymbol", symbol)
                val cacheKey = "$source|$sourceSymbol"
                val price = if (priceCache.containsKey(cacheKey)) priceCache[cacheKey] else fetchPrice(source, sourceSymbol).also { priceCache[cacheKey] = it }
                if (price == null) continue
                val previousPrice = if (alert.has("lastPrice") && !alert.isNull("lastPrice")) {
                    alert.optDouble("lastPrice").takeIf { it.isFinite() && it > 0 }
                } else {
                    null
                }
                // The first successful quote establishes a baseline only. A real
                // crossing requires two consecutive samples on opposite sides.
                val crossedUp = previousPrice != null && previousPrice < target && price >= target
                val crossedDown = previousPrice != null && previousPrice > target && price <= target
                val shouldTrigger = when (direction) {
                    "cross_down" -> crossedDown
                    "both" -> crossedUp || crossedDown
                    else -> crossedUp // Also preserves legacy cross_up alerts.
                }
                if (shouldTrigger) {
                    playAlertFeedback(alert)
                    showAlertNotification(alert, price, crossedUp)
                    alert.put("lastTriggeredAt", System.currentTimeMillis())
                }
                // Updating the baseline after every quote naturally re-arms the
                // alert for the next crossing, in either permitted direction.
                alert.put("armed", true)
                alert.put("lastPrice", price)
                alert.put("lastCheckedAt", System.currentTimeMillis())
                changed = true
            } catch (_: Exception) {
                // A temporary source outage must not delete or disable the alert.
            }
        }
        if (changed) writeAlerts(alerts)
    }

    private fun fetchPrice(source: String, symbol: String): Double? {
        return when (source.lowercase()) {
            "binance" -> {
                val body = get("https://fapi.binance.com/fapi/v1/ticker/price?symbol=$symbol")
                JSONObject(body).optString("price").toDoubleOrNull()
            }
            "lbank" -> {
                val body = post("https://openapi.lbank.com/api/v3/market/tickers-full", "{\"category\":\"linear\"}")
                val list = JSONObject(body).optJSONObject("data")?.optJSONArray("list") ?: return null
                (0 until list.length()).firstNotNullOfOrNull { i ->
                    list.optJSONObject(i)?.takeIf { it.optString("s").equals(symbol, true) }?.optString("c")?.toDoubleOrNull()
                }
            }
            "biquote" -> {
                val body = get("https://biquote.io/api/$symbol?allowStale=false")
                JSONObject(body).optDouble("mid").takeIf { it.isFinite() && it > 0 }
            }
            "deriv" -> fetchDerivPrice(symbol)
            else -> null
        }?.takeIf { it.isFinite() && it > 0 }
    }

    private fun get(url: String): String {
        val request = Request.Builder().url(url).header("Accept", "application/json").build()
        http.newCall(request).execute().use { response ->
            if (!response.isSuccessful) throw IOException("HTTP ${response.code}")
            return response.body?.string() ?: throw IOException("Empty response")
        }
    }

    private fun post(url: String, json: String): String {
        val body = json.toRequestBody(
            "application/json; charset=utf-8".toMediaType()
        )
        val request = Request.Builder().url(url).post(body).header("Accept", "application/json").build()
        http.newCall(request).execute().use { response ->
            if (!response.isSuccessful) throw IOException("HTTP ${response.code}")
            return response.body?.string() ?: throw IOException("Empty response")
        }
    }

    private fun fetchDerivPrice(symbol: String): Double? {
        val latch = CountDownLatch(1)
        var result: Double? = null
        val request = Request.Builder().url("wss://api.derivws.com/trading/v1/options/ws/public").build()
        val socket = http.newWebSocket(request, object : WebSocketListener() {
            override fun onOpen(webSocket: WebSocket, response: Response) {
                webSocket.send(JSONObject().put("ticks", symbol).put("req_id", 771).toString())
            }
            override fun onMessage(webSocket: WebSocket, text: String) {
                try {
                    val root = JSONObject(text)
                    if (root.optString("msg_type") == "tick") {
                        result = root.optJSONObject("tick")?.optDouble("quote")?.takeIf { it.isFinite() && it > 0 }
                        latch.countDown()
                        webSocket.close(1000, "done")
                    } else if (root.has("error")) {
                        latch.countDown()
                        webSocket.close(1000, "error")
                    }
                } catch (_: Exception) {
                    latch.countDown()
                }
            }
            override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) {
                latch.countDown()
            }
        })
        latch.await(18, TimeUnit.SECONDS)
        socket.cancel()
        return result
    }

    private fun playAlertFeedback(alert: JSONObject) {
        val soundPath = alert.optString("soundPath").takeIf { it.isNotBlank() }
        val defaultSound = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_ALARM)
        val repeatCount = alert.optInt("repeatCount", 1).coerceIn(1, 10)
        val volume = alert.optInt("volumePercent", 100).coerceIn(0, 100) / 100f
        if (alert.optBoolean("vibrationEnabled", true)) {
            try {
                val vibrator = getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator
                if (vibrator != null && vibrator.hasVibrator()) {
                    if (Build.VERSION.SDK_INT >= 26) {
                        vibrator.vibrate(VibrationEffect.createWaveform(longArrayOf(0, 350, 180, 350), -1))
                    } else {
                        @Suppress("DEPRECATION")
                        vibrator.vibrate(700)
                    }
                }
            } catch (_: Exception) { }
        }
        if (soundPath == null && defaultSound == null) return
        mainHandler.post {
            try {
                alertPlayer?.release()
                val player = MediaPlayer()
                alertPlayer = player
                var remaining = repeatCount
                player.setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_ALARM)
                        .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                        .build()
                )
                if (soundPath != null) player.setDataSource(soundPath) else player.setDataSource(this, defaultSound!!)
                player.setOnCompletionListener { completed ->
                    remaining -= 1
                    if (remaining > 0) {
                        try { completed.seekTo(0); completed.start() }
                        catch (_: Exception) { completed.release(); if (alertPlayer === completed) alertPlayer = null }
                    } else {
                        completed.release()
                        if (alertPlayer === completed) alertPlayer = null
                    }
                }
                player.setOnErrorListener { failed, _, _ ->
                    failed.release()
                    if (alertPlayer === failed) alertPlayer = null
                    true
                }
                player.prepare()
                player.start()
            } catch (_: Exception) {
                alertPlayer?.release()
                alertPlayer = null
            }
        }
    }

    private fun showAlertNotification(alert: JSONObject, price: Double, crossedUp: Boolean) {
        val symbol = alert.optString("symbol")
        val source = alert.optString("source")
        val target = alert.optDouble("target")
        val directionText = if (crossedUp) "از پایین به بالا" else "از بالا به پایین"
        val alertTitle = alert.optString("title").takeIf { it.isNotBlank() } ?: "هشدار قیمت $symbol"
        val description = alert.optString("description").takeIf { it.isNotBlank() }
        val intent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val pending = PendingIntent.getActivity(
            this, alert.optString("id").hashCode(), intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val notification = Notification.Builder(this, ALERT_CHANNEL)
            .setSmallIcon(android.R.drawable.ic_dialog_info)
            .setContentTitle(alertTitle)
            .setContentText("$symbol · $source: قیمت ${format(price)} · هدف ${format(target)} ($directionText)")
            .setStyle(Notification.BigTextStyle().bigText(buildString {
                append("$symbol · $source: قیمت ${format(price)} به شرط ${format(target)} رسید ($directionText).")
                if (description != null) append("\\n$description")
            }))
            .setAutoCancel(true)
            .setContentIntent(pending)
            .build()
        val manager = getSystemService(NotificationManager::class.java)
        manager.notify(alert.optString("id").hashCode(), notification)
    }

    private fun format(value: Double): String = if (value >= 100) "%.2f".format(value) else "%.6f".format(value)

    private fun readAlerts(): JSONArray = try {
        JSONArray(prefs.getString(ALERTS_KEY, "[]") ?: "[]")
    } catch (_: Exception) { JSONArray() }

    private fun writeAlerts(alerts: JSONArray) {
        prefs.edit().putString(ALERTS_KEY, alerts.toString()).apply()
    }

    private fun createNotificationChannels() {
        if (Build.VERSION.SDK_INT >= 26) {
            val manager = getSystemService(NotificationManager::class.java)
            manager.createNotificationChannel(NotificationChannel(SERVICE_CHANNEL, "پایش قیمت", NotificationManager.IMPORTANCE_LOW))
            val alertChannel = NotificationChannel(ALERT_CHANNEL, "هشدارهای قیمت", NotificationManager.IMPORTANCE_HIGH)
            alertChannel.setSound(null, null)
            alertChannel.enableVibration(false)
            manager.createNotificationChannel(alertChannel)
        }
    }

    override fun onDestroy() {
        if (!executor.isShutdown) executor.shutdownNow()
        if (cpuWakeLock?.isHeld == true) cpuWakeLock?.release()
        mainHandler.post { alertPlayer?.release(); alertPlayer = null }
        cpuWakeLock = null
        http.dispatcher.executorService.shutdown()
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    companion object {
        const val PREFS = "signal_trade_price_alerts"
        const val ALERTS_KEY = "alerts_json_v1"
        private const val SERVICE_CHANNEL = "price_monitor_service"
        private const val ALERT_CHANNEL = "price_alert_events_v2"
        private const val SERVICE_NOTIFICATION_ID = 8701

        fun start(context: Context) {
            val intent = Intent(context, PriceAlertService::class.java)
            if (Build.VERSION.SDK_INT >= 26) context.startForegroundService(intent) else context.startService(intent)
        }
        fun stop(context: Context) { context.stopService(Intent(context, PriceAlertService::class.java)) }
        fun load(context: Context): JSONArray {
            val raw = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(ALERTS_KEY, "[]")
            return try { JSONArray(raw ?: "[]") } catch (_: Exception) { JSONArray() }
        }
        fun save(context: Context, alerts: JSONArray) {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putString(ALERTS_KEY, alerts.toString()).apply()
        }
        fun hasEnabledAlerts(context: Context): Boolean {
            val items = load(context)
            return (0 until items.length()).any { items.optJSONObject(it)?.optBoolean("enabled", false) == true }
        }
    }
}
