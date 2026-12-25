package com.ironiq.ironiq_gym_app

import java.lang.ref.WeakReference
import java.net.URI
import java.net.URLDecoder
import java.nio.charset.StandardCharsets

/**
 * Pure-Kotlin security validator for `idgaf://agent/...` deep links and
 * Android Intent agent payloads, mirroring Dart `AgentDeepLinkParser`.
 */
object AgentIntentValidator {
    const val ACTION_AGENT_COMMAND = "com.ironiq.ironiq_gym_app.AGENT_COMMAND"
    const val CHANNEL_NAME = "com.ironiq.ironiq_gym_app/agent"
    const val ALLOWED_SCHEME = "idgaf"
    const val MAX_URI_LENGTH = 8192
    const val MAX_STRING_LENGTH = 256
    const val MAX_QR_LENGTH = 8192

    val allowedCommands: Set<String> = setOf(
        "get_schema",
        "get_state",
        "list_exercises",
        "get_history",
        "get_body_metrics",
        "get_prediction",
        "preview_rep_adjustment",
        "propose_adjustment",
        "apply_adjustment",
        "approve_proposal",
        "reject_proposal",
        "ignore_proposal",
        "revert_audit_entry",
        "switch_routine",
        "set_aggressiveness",
        "get_audit_log",
        "get_profile",
        "update_profile",
        "get_physique_targets",
        "import_qr_measurement",
        "evaluate_routine_evolution",
        "plan_day_adjustments",
        "apply_routine_swap",
        "update_settings",
        "update_routine_exercise",
        "add_routine_exercise",
        "remove_routine_exercise",
        "batch",
    )

    private val forbiddenKeys: Set<String> = setOf(
        "__proto__",
        "constructor",
        "prototype",
    )

    private val controlCharRegex = Regex("[\\x00-\\x1F\\x7F]")
    private val qrUnsafeControlCharRegex = Regex("[\\x00-\\x08\\x0B\\x0C\\x0E-\\x1F\\x7F]")

    /**
     * Returns the sanitized URI string if [rawUri] is a valid, allowlisted
     * `idgaf://agent/<command>` deep link, or null if rejected.
     */
    fun validateDeepLinkUri(rawUri: String?): String? {
        if (rawUri.isNullOrBlank()) return null
        val trimmed = rawUri.trim()
        if (trimmed.length > MAX_URI_LENGTH) return null
        if (controlCharRegex.containsMatchIn(trimmed)) return null

        val uri = try {
            URI(trimmed)
        } catch (_: Exception) {
            return null
        }

        if (!ALLOWED_SCHEME.equals(uri.scheme, ignoreCase = true)) return null
        if (!"agent".equals(uri.host, ignoreCase = true)) return null
        if (uri.userInfo != null) return null
        if (uri.port != -1) return null

        val segments = (uri.path ?: "")
            .split("/")
            .filter { it.isNotEmpty() }
        if (segments.size != 1) return null

        val command = segments.first()
        if (!allowedCommands.contains(command)) return null

        val rawQuery = uri.rawQuery
        if (!rawQuery.isNullOrEmpty()) {
            for (pair in rawQuery.split("&")) {
                val rawKey = pair.substringBefore("=")
                val rawVal = if (pair.contains("=")) pair.substringAfter("=") else ""
                val decodedKey = try {
                    URLDecoder.decode(rawKey, StandardCharsets.UTF_8.name()).trim()
                } catch (_: Exception) {
                    return null
                }
                val decodedVal = try {
                    URLDecoder.decode(rawVal, StandardCharsets.UTF_8.name())
                } catch (_: Exception) {
                    return null
                }
                if (decodedKey.isEmpty() || forbiddenKeys.contains(decodedKey)) return null
                if (controlCharRegex.containsMatchIn(decodedKey)) return null
                val valUnsafe = if (decodedKey == "rawQr") {
                    qrUnsafeControlCharRegex.containsMatchIn(decodedVal)
                } else {
                    controlCharRegex.containsMatchIn(decodedVal)
                }
                if (valUnsafe) return null
            }
        }

        return trimmed
    }

    /**
     * Validates and sanitizes an Intent extras map into a Flutter MethodChannel
     * safe `Map<String, Any>` (only finite numbers, booleans, and bounded strings),
     * or returns null if invalid.
     */
    fun validateExtrasMap(rawExtras: Map<String, Any?>): Map<String, Any>? {
        // Check forbidden keys across ALL entries first (including when `uri` is present).
        for (rawKey in rawExtras.keys) {
            val cleanKey = rawKey.trim()
            if (cleanKey.isEmpty() || forbiddenKeys.contains(cleanKey)) return null
        }

        if (rawExtras.containsKey("uri")) {
            val uriRaw = rawExtras["uri"] as? String ?: return null
            val validUri = validateDeepLinkUri(uriRaw) ?: return null
            val rawActor = rawExtras["actor"]
            if (rawActor != null && rawActor !is String) return null
            val actor = sanitizeText(rawActor) ?: "android-intent"
            return mapOf(
                "uri" to validUri,
                "actor" to actor,
            )
        }

        val command = (rawExtras["command"] as? String)?.trim() ?: return null
        if (!allowedCommands.contains(command)) return null

        val sanitized = mutableMapOf<String, Any>("command" to command)
        for ((key, value) in rawExtras) {
            val cleanKey = key.trim()
            if (cleanKey == "command" || cleanKey == "uri") continue
            if (value == null) continue

            when (value) {
                is String -> {
                    val clean = when (cleanKey) {
                        "rawQr" -> sanitizeQrPayload(value, maxLength = MAX_QR_LENGTH)
                        "ops" -> {
                            if (value.length > MAX_URI_LENGTH || controlCharRegex.containsMatchIn(value)) {
                                return null
                            }
                            value.trim().takeIf { it.isNotEmpty() }
                        }
                        else -> sanitizeText(value, maxLength = MAX_STRING_LENGTH)
                    } ?: continue
                    sanitized[cleanKey] = clean
                }
                is Boolean -> sanitized[cleanKey] = value
                is Int -> sanitized[cleanKey] = value
                is Long -> sanitized[cleanKey] = value
                is Double -> {
                    if (!value.isFinite()) return null
                    sanitized[cleanKey] = value
                }
                is Float -> {
                    if (!value.isFinite()) return null
                    sanitized[cleanKey] = value.toDouble()
                }
                else -> return null
            }
        }
        return sanitized
    }

    fun sanitizeQrPayload(input: String?, maxLength: Int = MAX_QR_LENGTH): String? {
        if (input == null) return null
        val cleaned = qrUnsafeControlCharRegex.replace(input, "").trim()
        if (cleaned.isEmpty()) return null
        return if (cleaned.length <= maxLength) {
            cleaned
        } else {
            cleaned.substring(0, maxLength)
        }
    }

    fun sanitizeText(input: String?, maxLength: Int = MAX_STRING_LENGTH): String? {
        if (input == null) return null
        val cleaned = controlCharRegex.replace(input, "").trim()
        if (cleaned.isEmpty()) return null
        return if (cleaned.length <= maxLength) {
            cleaned
        } else {
            cleaned.substring(0, maxLength)
        }
    }
}

/**
 * Bounded thread-safe queue bridging cold-start Intents / BroadcastReceiver
 * deliveries to the active [MainActivity] Flutter MethodChannel without leaking
 * Activity references or dropping cold-start intents before Dart is ready.
 */
object AgentCommandBus {
    const val MAX_QUEUED = 32
    private val lock = Any()
    private val pending = ArrayDeque<Any>()
    private var activeActivityRef: WeakReference<MainActivity>? = null
    private var dartReady: Boolean = false

    fun attach(activity: MainActivity) {
        synchronized(lock) {
            activeActivityRef = WeakReference(activity)
        }
    }

    fun detach(activity: MainActivity) {
        synchronized(lock) {
            if (activeActivityRef?.get() === activity) {
                activeActivityRef = null
                dartReady = false
            }
        }
    }

    /**
     * Called when Dart `PlatformAgentBridge.attach()` registers its handler.
     * Marks Dart ready for live delivery and atomically drains all queued
     * cold-start commands in FIFO order.
     */
    fun markDartReadyAndDrain(): List<Any> {
        return synchronized(lock) {
            dartReady = true
            val drained = pending.toList()
            pending.clear()
            drained
        }
    }

    fun isDartReady(): Boolean = synchronized(lock) { dartReady }

    fun dispatchOrQueue(payload: Any) {
        val target = synchronized(lock) {
            val act = activeActivityRef?.get()
            if (act != null && dartReady) {
                act
            } else {
                if (pending.size >= MAX_QUEUED) {
                    pending.removeFirst()
                }
                pending.addLast(payload)
                null
            }
        }
        target?.deliverAgentPayload(payload)
    }

    fun requeueFront(payload: Any) {
        synchronized(lock) {
            dartReady = false
            if (pending.size >= MAX_QUEUED) {
                pending.removeLast()
            }
            pending.addFirst(payload)
        }
    }

    fun pollNext(): Any? {
        return synchronized(lock) {
            if (pending.isEmpty()) null else pending.removeFirst()
        }
    }

    internal fun resetForTesting() {
        synchronized(lock) {
            pending.clear()
            activeActivityRef = null
            dartReady = false
        }
    }
}
