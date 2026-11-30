package com.example.exm1

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

class PriceAlertBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        if (intent?.action == Intent.ACTION_BOOT_COMPLETED && PriceAlertService.hasEnabledAlerts(context)) {
            PriceAlertService.start(context)
        }
    }
}
