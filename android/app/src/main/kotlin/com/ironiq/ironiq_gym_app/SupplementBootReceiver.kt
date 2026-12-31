package com.ironiq.ironiq_gym_app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Reschedules persisted offline supplement reminder alarms after device reboot
 * or app update so daily reminders survive restarts without needing the app to
 * be opened first.
 */
class SupplementBootReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        when (intent?.action) {
            Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_MY_PACKAGE_REPLACED,
            -> SupplementReminderManager.rescheduleAllFromStorage(context)
        }
    }
}
