package com.ironiq.ironiq_gym_app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Receives offline supplement reminder alarms and embedded notification action
 * taps ("Mark Taken" and "Snooze 1h"), even when the Flutter app is killed.
 */
class SupplementReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent?) {
        val action = intent?.action ?: return
        val supplementId = intent.getStringExtra(SupplementReminderLogic.EXTRA_SUPPLEMENT_ID)
        val notificationId = intent.getIntExtra(SupplementReminderLogic.EXTRA_NOTIFICATION_ID, -1)
            .takeIf { it > 0 }

        when (action) {
            SupplementReminderLogic.ACTION_FIRE_REMINDER -> {
                SupplementReminderManager.handleAlarmFired(
                    context = context,
                    rawSupplementId = supplementId,
                    fallbackName = intent.getStringExtra(SupplementReminderLogic.EXTRA_NAME),
                    fallbackDose = intent.getStringExtra(SupplementReminderLogic.EXTRA_DOSE_LABEL),
                    isSnooze = intent.getBooleanExtra(SupplementReminderLogic.EXTRA_IS_SNOOZE, false),
                )
            }
            SupplementReminderLogic.ACTION_MARK_TAKEN -> {
                SupplementReminderManager.markTakenFromNotification(
                    context = context,
                    rawSupplementId = supplementId,
                    rawDateKey = intent.getStringExtra(SupplementReminderLogic.EXTRA_DATE_KEY),
                    rawSlotKey = intent.getStringExtra(SupplementReminderLogic.EXTRA_SLOT_KEY),
                    notificationId = notificationId,
                )
            }
            SupplementReminderLogic.ACTION_SNOOZE -> {
                SupplementReminderManager.handleSnooze(
                    context = context,
                    rawSupplementId = supplementId,
                    rawName = intent.getStringExtra(SupplementReminderLogic.EXTRA_NAME),
                    rawDoseLabel = intent.getStringExtra(SupplementReminderLogic.EXTRA_DOSE_LABEL),
                    notificationId = notificationId,
                )
            }
        }
    }
}
