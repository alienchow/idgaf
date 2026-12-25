package com.ironiq.ironiq_gym_app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Signature-protected BroadcastReceiver enabling trusted Android agents or
 * local adb automation to inspect or adjust IronIQ recommendations safely.
 */
class AgentIntentReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context?, intent: Intent?) {
        if (intent == null) return
        if (intent.action != AgentIntentValidator.ACTION_AGENT_COMMAND) return

        val dataUri = intent.dataString
        if (!dataUri.isNullOrBlank()) {
            val validUri = AgentIntentValidator.validateDeepLinkUri(dataUri) ?: return
            AgentCommandBus.dispatchOrQueue(validUri)
            return
        }

        val rawMap = mutableMapOf<String, Any?>()
        try {
            val bundle = intent.extras ?: return
            @Suppress("DEPRECATION")
            for (key in bundle.keySet()) {
                rawMap[key] = bundle.get(key)
            }
        } catch (_: RuntimeException) {
            // Defend against BadParcelableException / malformed third-party Parcelables.
            return
        }

        val validated = AgentIntentValidator.validateExtrasMap(rawMap) ?: return
        AgentCommandBus.dispatchOrQueue(validated)
    }
}
