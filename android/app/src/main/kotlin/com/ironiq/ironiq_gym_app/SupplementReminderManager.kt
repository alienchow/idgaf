package com.ironiq.ironiq_gym_app

import android.Manifest
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.pm.PackageManager
import android.graphics.drawable.Icon
import android.os.Build
import java.util.Calendar
import java.util.Locale
import java.util.TimeZone

/**
 * Pure-Kotlin logic for offline multi-schedule supplement reminder scheduling
 * (`daily`, `hourly`, `every_n_days`, `weekly`), notification formatting,
 * sanitization, and SharedPreferences JSON serialization.
 *
 * Kept free of Android framework stubs so every rule is covered by fast JVM
 * unit tests in [SupplementReminderLogicTest].
 */
object SupplementReminderLogic {
    const val CHANNEL_NAME = "com.ironiq.ironiq_gym_app/supplements"

    const val METHOD_REQUEST_PERMISSION = "requestNotificationPermission"
    const val METHOD_SYNC_REMINDERS = "syncReminders"
    const val METHOD_MARK_TAKEN_LOCAL = "markTakenLocal"
    const val METHOD_DRAIN_PENDING_COMPLETIONS = "drainPendingCompletions"
    const val METHOD_SEND_TEST_NOTIFICATION = "sendTestNotification"
    const val CALLBACK_ON_MARKED_TAKEN = "onSupplementMarkedTaken"

    const val SCHEDULE_DAILY = "daily"
    const val SCHEDULE_HOURLY = "hourly"
    const val SCHEDULE_EVERY_N_DAYS = "every_n_days"
    const val SCHEDULE_WEEKLY = "weekly"

    const val NOTIFICATION_CHANNEL_ID = "idgaf_supplements"
    const val NOTIFICATION_CHANNEL_NAME = "Supplement Reminders"
    const val NOTIFICATION_CHANNEL_DESC =
        "Reminders for supplements with quick Mark Taken and Snooze actions."

    const val PREFS_NAME = "idgaf_supplement_prefs"
    const val KEY_REMINDERS_JSON = "reminders_json"
    const val KEY_PENDING_COMPLETIONS = "pending_completions"
    const val KEY_TAKEN_PREFIX = "taken_"

    const val ACTION_FIRE_REMINDER = "com.ironiq.ironiq_gym_app.action.SUPPLEMENT_REMINDER"
    const val ACTION_MARK_TAKEN = "com.ironiq.ironiq_gym_app.action.SUPPLEMENT_MARK_TAKEN"
    const val ACTION_SNOOZE = "com.ironiq.ironiq_gym_app.action.SUPPLEMENT_SNOOZE"

    const val EXTRA_SUPPLEMENT_ID = "supplementId"
    const val EXTRA_NAME = "name"
    const val EXTRA_DOSE_LABEL = "doseLabel"
    const val EXTRA_DATE_KEY = "dateKey"
    const val EXTRA_SLOT_KEY = "slotKey"
    const val EXTRA_NOTIFICATION_ID = "notificationId"
    const val EXTRA_IS_SNOOZE = "isSnooze"

    const val SNOOZE_DELAY_MS = 60L * 60L * 1000L
    const val DEFAULT_INTERVAL_HOURS = 4
    const val DEFAULT_INTERVAL_DAYS = 2
    val DEFAULT_WEEKDAYS: List<Int> = listOf(1, 3, 5)

    const val MAX_REMINDERS = 64
    const val MAX_PENDING_COMPLETIONS = 250
    const val MAX_ID_LENGTH = 64
    const val MAX_NAME_LENGTH = 80
    const val MAX_DOSE_LENGTH = 40

    private const val BASE_NOTIFICATION_ID = 20_000
    private const val HASH_BUCKET_COUNT = 100_000
    private const val REQUEST_CODE_STRIDE = 8
    private const val MILLIS_PER_DAY = 86_400_000L

    const val REQ_OFFSET_DAILY_ALARM = 1
    const val REQ_OFFSET_MARK_TAKEN = 2
    const val REQ_OFFSET_SNOOZE_ACTION = 3
    const val REQ_OFFSET_SNOOZE_ALARM = 4
    const val REQ_OFFSET_CONTENT_TAP = 5

    private val SAFE_ID_REGEX = Regex("^[A-Za-z0-9._-]{1,64}$")
    private val DATE_KEY_REGEX = Regex("^(\\d{4})-(\\d{2})-(\\d{2})$")
    private val SLOT_KEY_REGEX = Regex("^(\\d{4})-(\\d{2})-(\\d{2})-(\\d{2})$")
    private val UNSAFE_TEXT_CHARS_REGEX =
        Regex("[\\u0000-\\u001F\\u007F\\u202A-\\u202E\\u2066-\\u2069\\u200E\\u200F\\u061C]")

    data class ReminderConfig(
        val id: String,
        val name: String,
        val doseLabel: String,
        val reminderHour: Int,
        val reminderMinute: Int,
        val enabled: Boolean,
        val scheduleType: String = SCHEDULE_DAILY,
        val intervalHours: Int = DEFAULT_INTERVAL_HOURS,
        val intervalDays: Int = DEFAULT_INTERVAL_DAYS,
        val weekdays: List<Int> = DEFAULT_WEEKDAYS,
        val anchorDateKey: String = "",
    )

    data class PendingCompletion(
        val supplementId: String,
        val dateKey: String,
        val takenAtIso: String,
        val slotKey: String = "",
    ) {
        fun toMap(): Map<String, String> = buildMap {
            put("supplementId", supplementId)
            put("dateKey", dateKey)
            put("takenAtIso", takenAtIso)
            if (slotKey.isNotEmpty()) {
                put("slotKey", slotKey)
            }
        }
    }

    fun sanitizeId(raw: String?): String? {
        val trimmed = raw?.trim() ?: return null
        if (trimmed.isEmpty() || trimmed.length > MAX_ID_LENGTH) return null
        return if (SAFE_ID_REGEX.matches(trimmed)) trimmed else null
    }

    fun sanitizeLabel(raw: String?, maxLength: Int, fallback: String): String {
        val cleaned = raw
            ?.replace(UNSAFE_TEXT_CHARS_REGEX, " ")
            ?.replace(Regex("\\s+"), " ")
            ?.trim()
            .orEmpty()
        if (cleaned.isEmpty()) return fallback
        return if (cleaned.length <= maxLength) cleaned else cleaned.substring(0, maxLength).trim()
    }

    fun sanitizeScheduleType(raw: String?): String {
        return when (raw?.trim()?.lowercase(Locale.US)) {
            SCHEDULE_HOURLY -> SCHEDULE_HOURLY
            SCHEDULE_EVERY_N_DAYS, "everyndays" -> SCHEDULE_EVERY_N_DAYS
            SCHEDULE_WEEKLY -> SCHEDULE_WEEKLY
            else -> SCHEDULE_DAILY
        }
    }

    fun clampHour(raw: Any?, defaultHour: Int = 20): Int {
        val value = (raw as? Number)?.toInt() ?: defaultHour
        return value.coerceIn(0, 23)
    }

    fun clampMinute(raw: Any?, defaultMinute: Int = 0): Int {
        val value = (raw as? Number)?.toInt() ?: defaultMinute
        return value.coerceIn(0, 59)
    }

    fun clampIntervalHours(raw: Any?, defaultHours: Int = DEFAULT_INTERVAL_HOURS): Int {
        val value = (raw as? Number)?.toInt() ?: defaultHours
        return value.coerceIn(1, 12)
    }

    fun clampIntervalDays(raw: Any?, defaultDays: Int = DEFAULT_INTERVAL_DAYS): Int {
        val value = (raw as? Number)?.toInt() ?: defaultDays
        return value.coerceIn(2, 30)
    }

    fun sanitizeWeekdays(raw: Any?): List<Int> {
        val list = raw as? List<*> ?: return DEFAULT_WEEKDAYS
        val cleaned = list
            .mapNotNull { (it as? Number)?.toInt() }
            .filter { it in 1..7 }
            .distinct()
            .sorted()
        return if (cleaned.isEmpty()) DEFAULT_WEEKDAYS else cleaned
    }

    fun isValidDateKey(raw: String?): Boolean {
        val trimmed = raw?.trim() ?: return false
        val match = DATE_KEY_REGEX.matchEntire(trimmed) ?: return false
        val year = match.groupValues[1].toIntOrNull() ?: return false
        val month = match.groupValues[2].toIntOrNull() ?: return false
        val day = match.groupValues[3].toIntOrNull() ?: return false
        return isValidYmd(year, month, day)
    }

    fun isValidSlotKey(raw: String?): Boolean {
        val trimmed = raw?.trim() ?: return false
        val match = SLOT_KEY_REGEX.matchEntire(trimmed) ?: return false
        val year = match.groupValues[1].toIntOrNull() ?: return false
        val month = match.groupValues[2].toIntOrNull() ?: return false
        val day = match.groupValues[3].toIntOrNull() ?: return false
        val hour = match.groupValues[4].toIntOrNull() ?: return false
        return isValidYmd(year, month, day) && hour in 0..23
    }

    private fun isValidYmd(year: Int, month: Int, day: Int): Boolean {
        if (year < 1970 || year > 2100 || month !in 1..12) return false
        val maxDay = when (month) {
            1, 3, 5, 7, 8, 10, 12 -> 31
            4, 6, 9, 11 -> 30
            2 -> if ((year % 4 == 0 && year % 100 != 0) || year % 400 == 0) 29 else 28
            else -> return false
        }
        return day in 1..maxDay
    }

    fun formatDateKey(epochMillis: Long, timeZone: TimeZone = TimeZone.getDefault()): String {
        val cal = Calendar.getInstance(timeZone).apply { timeInMillis = epochMillis }
        return String.format(
            Locale.US,
            "%04d-%02d-%02d",
            cal.get(Calendar.YEAR),
            cal.get(Calendar.MONTH) + 1,
            cal.get(Calendar.DAY_OF_MONTH),
        )
    }

    fun formatSlotKey(epochMillis: Long, timeZone: TimeZone = TimeZone.getDefault()): String {
        val cal = Calendar.getInstance(timeZone).apply { timeInMillis = epochMillis }
        return String.format(
            Locale.US,
            "%04d-%02d-%02d-%02d",
            cal.get(Calendar.YEAR),
            cal.get(Calendar.MONTH) + 1,
            cal.get(Calendar.DAY_OF_MONTH),
            cal.get(Calendar.HOUR_OF_DAY),
        )
    }

    fun formatIsoUtc(epochMillis: Long): String {
        val cal = Calendar.getInstance(TimeZone.getTimeZone("UTC")).apply {
            timeInMillis = epochMillis
        }
        return String.format(
            Locale.US,
            "%04d-%02d-%02dT%02d:%02d:%02dZ",
            cal.get(Calendar.YEAR),
            cal.get(Calendar.MONTH) + 1,
            cal.get(Calendar.DAY_OF_MONTH),
            cal.get(Calendar.HOUR_OF_DAY),
            cal.get(Calendar.MINUTE),
            cal.get(Calendar.SECOND),
        )
    }

    fun takenPrefKey(supplementId: String, dateOrSlotKey: String): String {
        return "${KEY_TAKEN_PREFIX}${supplementId}_${dateOrSlotKey}"
    }

    /**
     * Returns the suppression key for a reminder at [nowMillis]:
     * - `hourly` -> `YYYY-MM-DD-HH` (per-hour slot)
     * - `daily` / `every_n_days` / `weekly` -> `YYYY-MM-DD` (per-day)
     */
    fun completionPeriodKey(
        scheduleType: String,
        nowMillis: Long,
        timeZone: TimeZone = TimeZone.getDefault(),
    ): String {
        return if (sanitizeScheduleType(scheduleType) == SCHEDULE_HOURLY) {
            formatSlotKey(nowMillis, timeZone)
        } else {
            formatDateKey(nowMillis, timeZone)
        }
    }

    /**
     * Deterministic FNV-1a bucketed base ID so every supplement gets its own
     * non-overlapping notification ID and PendingIntent request codes.
     */
    fun baseIdFor(supplementId: String): Int {
        var hash = 0x811c9dc5.toInt()
        for (ch in supplementId) {
            hash = hash xor ch.code
            hash *= 0x01000193
        }
        val positiveBucket = (hash and 0x7fffffff) % HASH_BUCKET_COUNT
        return BASE_NOTIFICATION_ID + positiveBucket * REQUEST_CODE_STRIDE
    }

    fun notificationIdFor(supplementId: String): Int = baseIdFor(supplementId)

    fun requestCodeFor(supplementId: String, offset: Int): Int {
        return baseIdFor(supplementId) + offset.coerceIn(1, REQUEST_CODE_STRIDE - 1)
    }

    fun shouldSuppressNotification(takenForCurrentPeriod: Boolean): Boolean = takenForCurrentPeriod

    fun buildNotificationTitle(name: String): String {
        val safeName = sanitizeLabel(name, MAX_NAME_LENGTH, "Supplement")
        return "Supplement Reminder · $safeName"
    }

    fun buildNotificationBody(doseLabel: String): String {
        val safeDose = sanitizeLabel(doseLabel, MAX_DOSE_LENGTH, "")
        return if (safeDose.isNotEmpty()) {
            "Time for your $safeDose daily dose — tap Mark Taken once done."
        } else {
            "Time for your daily dose — tap Mark Taken once done."
        }
    }

    /**
     * Computes the next alarm timestamp for any of the 4 supported schedule
     * types (`daily`, `hourly`, `every_n_days`, `weekly`).
     *
     * @param alreadyTakenForPeriod For `hourly`, whether the current
     *   `YYYY-MM-DD-HH` slot is already marked taken; for `daily`,
     *   `every_n_days`, and `weekly`, whether today (`YYYY-MM-DD`) is already
     *   marked taken.
     */
    fun computeNextTriggerMillis(
        reminder: ReminderConfig,
        nowMillis: Long,
        alreadyTakenForPeriod: Boolean,
        timeZone: TimeZone = TimeZone.getDefault(),
    ): Long {
        val hour = reminder.reminderHour.coerceIn(0, 23)
        val minute = reminder.reminderMinute.coerceIn(0, 59)
        return when (sanitizeScheduleType(reminder.scheduleType)) {
            SCHEDULE_HOURLY -> computeNextHourlyTriggerMillis(
                anchorHour = hour,
                anchorMinute = minute,
                intervalHours = reminder.intervalHours.coerceIn(1, 12),
                nowMillis = nowMillis,
                alreadyTakenForCurrentSlot = alreadyTakenForPeriod,
                timeZone = timeZone,
            )
            SCHEDULE_EVERY_N_DAYS -> computeNextEveryNDaysTriggerMillis(
                hour = hour,
                minute = minute,
                intervalDays = reminder.intervalDays.coerceIn(2, 30),
                anchorDateKey = reminder.anchorDateKey,
                nowMillis = nowMillis,
                alreadyTakenToday = alreadyTakenForPeriod,
                timeZone = timeZone,
            )
            SCHEDULE_WEEKLY -> computeNextWeeklyTriggerMillis(
                hour = hour,
                minute = minute,
                weekdays = sanitizeWeekdays(reminder.weekdays),
                nowMillis = nowMillis,
                alreadyTakenToday = alreadyTakenForPeriod,
                timeZone = timeZone,
            )
            else -> computeNextDailyTriggerMillis(
                hour = hour,
                minute = minute,
                nowMillis = nowMillis,
                alreadyTakenToday = alreadyTakenForPeriod,
                timeZone = timeZone,
            )
        }
    }

    /**
     * Legacy convenience overload for `daily` schedules.
     */
    fun computeNextTriggerMillis(
        hour: Int,
        minute: Int,
        nowMillis: Long,
        alreadyTakenToday: Boolean,
        timeZone: TimeZone = TimeZone.getDefault(),
    ): Long {
        return computeNextDailyTriggerMillis(hour, minute, nowMillis, alreadyTakenToday, timeZone)
    }

    fun computeNextDailyTriggerMillis(
        hour: Int,
        minute: Int,
        nowMillis: Long,
        alreadyTakenToday: Boolean,
        timeZone: TimeZone = TimeZone.getDefault(),
    ): Long {
        val clampedHour = hour.coerceIn(0, 23)
        val clampedMinute = minute.coerceIn(0, 59)
        val cal = Calendar.getInstance(timeZone).apply {
            timeInMillis = nowMillis
            set(Calendar.HOUR_OF_DAY, clampedHour)
            set(Calendar.MINUTE, clampedMinute)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }
        if (alreadyTakenToday || cal.timeInMillis <= nowMillis) {
            cal.add(Calendar.DAY_OF_YEAR, 1)
        }
        return cal.timeInMillis
    }

    fun computeNextHourlyTriggerMillis(
        anchorHour: Int,
        anchorMinute: Int,
        intervalHours: Int,
        nowMillis: Long,
        alreadyTakenForCurrentSlot: Boolean,
        timeZone: TimeZone = TimeZone.getDefault(),
    ): Long {
        val clampedHour = anchorHour.coerceIn(0, 23)
        val clampedMinute = anchorMinute.coerceIn(0, 59)
        val stepHours = intervalHours.coerceIn(1, 12)
        val currentSlot = formatSlotKey(nowMillis, timeZone)

        val cal = Calendar.getInstance(timeZone).apply {
            timeInMillis = nowMillis
            set(Calendar.HOUR_OF_DAY, clampedHour)
            set(Calendar.MINUTE, clampedMinute)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }

        // Rewind backward by `stepHours` if today's anchor is in the future so
        // pre-anchor and post-midnight slots are never skipped.
        while (cal.timeInMillis > nowMillis) {
            cal.add(Calendar.HOUR_OF_DAY, -stepHours)
        }

        // Advance forward in `stepHours` increments until we reach a strictly
        // future slot (and skip the current hour slot if already marked taken).
        while (cal.timeInMillis <= nowMillis ||
            (alreadyTakenForCurrentSlot && formatSlotKey(cal.timeInMillis, timeZone) == currentSlot)
        ) {
            cal.add(Calendar.HOUR_OF_DAY, stepHours)
        }
        return cal.timeInMillis
    }

    fun computeNextEveryNDaysTriggerMillis(
        hour: Int,
        minute: Int,
        intervalDays: Int,
        anchorDateKey: String?,
        nowMillis: Long,
        alreadyTakenToday: Boolean,
        timeZone: TimeZone = TimeZone.getDefault(),
    ): Long {
        val clampedHour = hour.coerceIn(0, 23)
        val clampedMinute = minute.coerceIn(0, 59)
        val stepDays = intervalDays.coerceIn(2, 30)
        val todayDateKey = formatDateKey(nowMillis, timeZone)
        val effectiveAnchor = if (isValidDateKey(anchorDateKey)) {
            anchorDateKey!!.trim()
        } else {
            todayDateKey
        }

        val dayOffset = daysBetweenDateKeys(effectiveAnchor, todayDateKey)
        val cal = Calendar.getInstance(timeZone).apply {
            timeInMillis = nowMillis
            set(Calendar.HOUR_OF_DAY, clampedHour)
            set(Calendar.MINUTE, clampedMinute)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }

        if (dayOffset < 0) {
            // Anchor date is in the future; first due date is the anchor itself.
            cal.add(Calendar.DAY_OF_YEAR, (-dayOffset).toInt())
            return cal.timeInMillis
        }

        val remainder = (dayOffset % stepDays).toInt()
        if (remainder == 0) {
            if (alreadyTakenToday || cal.timeInMillis <= nowMillis) {
                cal.add(Calendar.DAY_OF_YEAR, stepDays)
            }
        } else {
            cal.add(Calendar.DAY_OF_YEAR, stepDays - remainder)
        }
        return cal.timeInMillis
    }

    fun computeNextWeeklyTriggerMillis(
        hour: Int,
        minute: Int,
        weekdays: List<Int>,
        nowMillis: Long,
        alreadyTakenToday: Boolean,
        timeZone: TimeZone = TimeZone.getDefault(),
    ): Long {
        val clampedHour = hour.coerceIn(0, 23)
        val clampedMinute = minute.coerceIn(0, 59)
        val allowed = sanitizeWeekdays(weekdays).toSet()

        for (dayDelta in 0..7) {
            val cal = Calendar.getInstance(timeZone).apply {
                timeInMillis = nowMillis
                add(Calendar.DAY_OF_YEAR, dayDelta)
                set(Calendar.HOUR_OF_DAY, clampedHour)
                set(Calendar.MINUTE, clampedMinute)
                set(Calendar.SECOND, 0)
                set(Calendar.MILLISECOND, 0)
            }
            if (isoWeekday(cal) !in allowed) continue
            if (dayDelta == 0 && (alreadyTakenToday || cal.timeInMillis <= nowMillis)) {
                continue
            }
            return cal.timeInMillis
        }
        // Unreachable since `allowed` is guaranteed non-empty, fallback +7d.
        return Calendar.getInstance(timeZone).apply {
            timeInMillis = nowMillis
            add(Calendar.DAY_OF_YEAR, 7)
            set(Calendar.HOUR_OF_DAY, clampedHour)
            set(Calendar.MINUTE, clampedMinute)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }.timeInMillis
    }

    private const val EARLY_FIRE_GUARD_MS = 60_000L

    /**
     * Computes the next scheduled occurrence strictly after the current slot
     * (used right after an alarm fires or after the user taps "Mark Taken").
     * Guards against AlarmManager early-firing just before an hour/midnight
     * boundary (e.g. 11:59:55 for a 12:00 hourly slot or 23:59:59 for 00:00).
     */
    fun computeNextOccurrenceAfterFire(
        reminder: ReminderConfig,
        nowMillis: Long,
        timeZone: TimeZone = TimeZone.getDefault(),
    ): Long {
        val firstNext = computeNextTriggerMillis(
            reminder = reminder,
            nowMillis = nowMillis,
            alreadyTakenForPeriod = true,
            timeZone = timeZone,
        )
        if (firstNext - nowMillis < EARLY_FIRE_GUARD_MS) {
            return computeNextTriggerMillis(
                reminder = reminder,
                nowMillis = firstNext + 1_000L,
                alreadyTakenForPeriod = true,
                timeZone = timeZone,
            )
        }
        return firstNext
    }

    /**
     * Returns whether an undrained background notification completion exists for
     * [supplementId] on [todayDateKey] (and [currentSlotKey] for hourly).
     */
    fun hasPendingCompletionForPeriod(
        pendingCompletions: List<PendingCompletion>,
        supplementId: String,
        scheduleType: String,
        todayDateKey: String,
        currentSlotKey: String,
    ): Boolean {
        val isHourly = sanitizeScheduleType(scheduleType) == SCHEDULE_HOURLY
        return pendingCompletions.any { item ->
            if (item.supplementId != supplementId) return@any false
            if (isHourly) {
                item.slotKey == currentSlotKey ||
                    (item.slotKey.isEmpty() && item.dateKey == todayDateKey)
            } else {
                item.dateKey == todayDateKey
            }
        }
    }

    /**
     * Finds stale `taken_<id>_<YYYY-MM-DD[-HH]>` SharedPreferences keys older
     * than [maxAgeDays] relative to [todayDateKey] so hourly slots never grow
     * SharedPreferences unboundedly.
     */
    fun findStaleTakenPrefKeys(
        allKeys: Set<String>,
        todayDateKey: String,
        maxAgeDays: Int = 14,
    ): List<String> {
        if (!isValidDateKey(todayDateKey)) return emptyList()
        val stale = ArrayList<String>()
        for (key in allKeys) {
            if (!key.startsWith(KEY_TAKEN_PREFIX)) continue
            val lastUnderscore = key.lastIndexOf('_')
            if (lastUnderscore < KEY_TAKEN_PREFIX.length) continue
            val suffix = key.substring(lastUnderscore + 1)
            val datePart = when {
                isValidDateKey(suffix) -> suffix
                isValidSlotKey(suffix) -> suffix.substring(0, 10)
                else -> continue
            }
            if (daysBetweenDateKeys(datePart, todayDateKey) > maxAgeDays.toLong()) {
                stale.add(key)
            }
        }
        return stale
    }

    private fun isoWeekday(cal: Calendar): Int {
        return when (cal.get(Calendar.DAY_OF_WEEK)) {
            Calendar.SUNDAY -> 7
            else -> cal.get(Calendar.DAY_OF_WEEK) - 1
        }
    }

    /**
     * Exact calendar day difference (`toDateKey - fromDateKey`) computed in UTC
     * midnight so DST transitions never introduce off-by-1 errors.
     */
    fun daysBetweenDateKeys(fromDateKey: String, toDateKey: String): Long {
        val fromEpoch = parseUtcMidnightMillis(fromDateKey) ?: return 0L
        val toEpoch = parseUtcMidnightMillis(toDateKey) ?: return 0L
        return (toEpoch - fromEpoch) / MILLIS_PER_DAY
    }

    private fun parseUtcMidnightMillis(dateKey: String): Long? {
        val match = DATE_KEY_REGEX.matchEntire(dateKey.trim()) ?: return null
        val year = match.groupValues[1].toIntOrNull() ?: return null
        val month = match.groupValues[2].toIntOrNull() ?: return null
        val day = match.groupValues[3].toIntOrNull() ?: return null
        if (!isValidYmd(year, month, day)) return null
        return Calendar.getInstance(TimeZone.getTimeZone("UTC")).apply {
            clear()
            set(year, month - 1, day, 0, 0, 0)
        }.timeInMillis
    }

    fun parseReminderMaps(rawList: Any?): List<ReminderConfig> {
        val items = rawList as? List<*> ?: return emptyList()
        val deduped = LinkedHashMap<String, ReminderConfig>()
        for (entry in items) {
            val map = entry as? Map<*, *> ?: continue
            val id = sanitizeId(map["id"] as? String) ?: continue
            val name = sanitizeLabel(map["name"] as? String, MAX_NAME_LENGTH, "Supplement")
            val doseLabel = sanitizeLabel(map["doseLabel"] as? String, MAX_DOSE_LENGTH, "")
            val hour = clampHour(map["reminderHour"])
            val minute = clampMinute(map["reminderMinute"])
            val enabled = (map["enabled"] as? Boolean) ?: true
            val scheduleType = sanitizeScheduleType(map["scheduleType"] as? String)
            val intervalHours = clampIntervalHours(map["intervalHours"])
            val intervalDays = clampIntervalDays(map["intervalDays"])
            val weekdays = sanitizeWeekdays(map["weekdays"])
            val rawAnchor = map["anchorDateKey"] as? String
            val anchorDateKey = if (isValidDateKey(rawAnchor)) rawAnchor!!.trim() else ""
            deduped[id] = ReminderConfig(
                id = id,
                name = name,
                doseLabel = doseLabel,
                reminderHour = hour,
                reminderMinute = minute,
                enabled = enabled,
                scheduleType = scheduleType,
                intervalHours = intervalHours,
                intervalDays = intervalDays,
                weekdays = weekdays,
                anchorDateKey = anchorDateKey,
            )
            if (deduped.size >= MAX_REMINDERS) break
        }
        return deduped.values.toList()
    }

    fun parseTakenMap(rawMap: Any?): Map<String, Boolean> {
        val map = rawMap as? Map<*, *> ?: return emptyMap()
        val result = LinkedHashMap<String, Boolean>()
        for ((k, v) in map) {
            val id = sanitizeId(k as? String) ?: continue
            if (v is Boolean) {
                result[id] = v
            }
            if (result.size >= MAX_REMINDERS) break
        }
        return result
    }

    fun appendPendingCompletion(
        existing: List<PendingCompletion>,
        supplementId: String,
        dateKey: String,
        takenAtIso: String,
        slotKey: String = "",
    ): List<PendingCompletion> {
        val safeId = sanitizeId(supplementId) ?: return existing
        if (!isValidDateKey(dateKey)) return existing
        val safeSlot = if (isValidSlotKey(slotKey)) slotKey.trim() else ""
        val safeIso = sanitizeLabel(takenAtIso, 40, "")
        val filtered = existing.filterNot {
            it.supplementId == safeId && it.dateKey == dateKey && it.slotKey == safeSlot
        }.toMutableList()
        filtered.add(
            PendingCompletion(
                supplementId = safeId,
                dateKey = dateKey,
                takenAtIso = safeIso,
                slotKey = safeSlot,
            ),
        )
        return if (filtered.size > MAX_PENDING_COMPLETIONS) {
            filtered.subList(filtered.size - MAX_PENDING_COMPLETIONS, filtered.size).toList()
        } else {
            filtered.toList()
        }
    }

    fun serializeRemindersJson(reminders: List<ReminderConfig>): String {
        val sb = StringBuilder()
        sb.append('[')
        reminders.take(MAX_REMINDERS).forEachIndexed { idx, item ->
            if (idx > 0) sb.append(',')
            sb.append('{')
            sb.append("\"id\":\"").append(escapeJson(item.id)).append("\",")
            sb.append("\"name\":\"").append(escapeJson(item.name)).append("\",")
            sb.append("\"doseLabel\":\"").append(escapeJson(item.doseLabel)).append("\",")
            sb.append("\"reminderHour\":").append(item.reminderHour.coerceIn(0, 23)).append(',')
            sb.append("\"reminderMinute\":").append(item.reminderMinute.coerceIn(0, 59)).append(',')
            sb.append("\"enabled\":").append(item.enabled).append(',')
            sb.append("\"scheduleType\":\"")
                .append(escapeJson(sanitizeScheduleType(item.scheduleType))).append("\",")
            sb.append("\"intervalHours\":").append(item.intervalHours.coerceIn(1, 12)).append(',')
            sb.append("\"intervalDays\":").append(item.intervalDays.coerceIn(2, 30)).append(',')
            sb.append("\"weekdays\":[")
            val days = sanitizeWeekdays(item.weekdays)
            days.forEachIndexed { dIdx, d ->
                if (dIdx > 0) sb.append(',')
                sb.append(d)
            }
            sb.append("],")
            sb.append("\"anchorDateKey\":\"").append(escapeJson(item.anchorDateKey)).append("\"")
            sb.append('}')
        }
        sb.append(']')
        return sb.toString()
    }

    fun deserializeRemindersJson(json: String?): List<ReminderConfig> {
        val objects = parseJsonObjectArray(json)
        if (objects.isEmpty()) return emptyList()
        val deduped = LinkedHashMap<String, ReminderConfig>()
        for (obj in objects) {
            val id = sanitizeId(obj["id"] as? String) ?: continue
            val name = sanitizeLabel(obj["name"] as? String, MAX_NAME_LENGTH, "Supplement")
            val doseLabel = sanitizeLabel(obj["doseLabel"] as? String, MAX_DOSE_LENGTH, "")
            val hour = clampHour(obj["reminderHour"])
            val minute = clampMinute(obj["reminderMinute"])
            val enabled = (obj["enabled"] as? Boolean) ?: true
            val scheduleType = sanitizeScheduleType(obj["scheduleType"] as? String)
            val intervalHours = clampIntervalHours(obj["intervalHours"])
            val intervalDays = clampIntervalDays(obj["intervalDays"])
            val weekdays = sanitizeWeekdays(obj["weekdays"])
            val rawAnchor = obj["anchorDateKey"] as? String
            val anchorDateKey = if (isValidDateKey(rawAnchor)) rawAnchor!!.trim() else ""
            deduped[id] = ReminderConfig(
                id = id,
                name = name,
                doseLabel = doseLabel,
                reminderHour = hour,
                reminderMinute = minute,
                enabled = enabled,
                scheduleType = scheduleType,
                intervalHours = intervalHours,
                intervalDays = intervalDays,
                weekdays = weekdays,
                anchorDateKey = anchorDateKey,
            )
            if (deduped.size >= MAX_REMINDERS) break
        }
        return deduped.values.toList()
    }

    fun serializePendingCompletionsJson(items: List<PendingCompletion>): String {
        val sb = StringBuilder()
        sb.append('[')
        items.takeLast(MAX_PENDING_COMPLETIONS).forEachIndexed { idx, item ->
            if (idx > 0) sb.append(',')
            sb.append('{')
            sb.append("\"supplementId\":\"").append(escapeJson(item.supplementId)).append("\",")
            sb.append("\"dateKey\":\"").append(escapeJson(item.dateKey)).append("\",")
            sb.append("\"takenAtIso\":\"").append(escapeJson(item.takenAtIso)).append("\",")
            sb.append("\"slotKey\":\"").append(escapeJson(item.slotKey)).append("\"")
            sb.append('}')
        }
        sb.append(']')
        return sb.toString()
    }

    fun deserializePendingCompletionsJson(json: String?): List<PendingCompletion> {
        val objects = parseJsonObjectArray(json)
        if (objects.isEmpty()) return emptyList()
        val result = ArrayList<PendingCompletion>()
        for (obj in objects) {
            val id = sanitizeId(obj["supplementId"] as? String) ?: continue
            val dateKey = obj["dateKey"] as? String ?: continue
            if (!isValidDateKey(dateKey)) continue
            val takenAtIso = sanitizeLabel(obj["takenAtIso"] as? String, 40, "")
            val rawSlot = obj["slotKey"] as? String
            val slotKey = if (isValidSlotKey(rawSlot)) rawSlot!!.trim() else ""
            result.add(
                PendingCompletion(
                    supplementId = id,
                    dateKey = dateKey,
                    takenAtIso = takenAtIso,
                    slotKey = slotKey,
                ),
            )
            if (result.size >= MAX_PENDING_COMPLETIONS) break
        }
        return result
    }

    private fun escapeJson(value: String): String {
        val sb = StringBuilder(value.length + 8)
        for (ch in value) {
            when (ch) {
                '"' -> sb.append("\\\"")
                '\\' -> sb.append("\\\\")
                '\b' -> sb.append("\\b")
                '\u000C' -> sb.append("\\f")
                '\n' -> sb.append("\\n")
                '\r' -> sb.append("\\r")
                '\t' -> sb.append("\\t")
                else -> {
                    if (ch.code < 0x20) {
                        sb.append(String.format(Locale.US, "\\u%04x", ch.code))
                    } else {
                        sb.append(ch)
                    }
                }
            }
        }
        return sb.toString()
    }

    /**
     * Minimal, zero-dependency JSON parser for a JSON array of flat objects
     * (supporting string, integer, boolean, null, and integer-array fields).
     * Returns emptyList on any malformed input instead of throwing.
     */
    private fun parseJsonObjectArray(raw: String?): List<Map<String, Any?>> {
        if (raw.isNullOrBlank()) return emptyList()
        val reader = JsonCursor(raw)
        reader.skipWhitespace()
        if (!reader.consume('[')) return emptyList()
        val result = ArrayList<Map<String, Any?>>()
        reader.skipWhitespace()
        if (reader.peek() == ']') return result
        while (reader.hasNext()) {
            reader.skipWhitespace()
            val obj = reader.readFlatObject() ?: return emptyList()
            result.add(obj)
            reader.skipWhitespace()
            if (reader.consume(',')) {
                continue
            }
            if (reader.consume(']')) {
                return result
            }
            return emptyList()
        }
        return emptyList()
    }

    private class JsonCursor(private val input: String) {
        private var pos = 0

        fun hasNext(): Boolean = pos < input.length

        fun peek(): Char? = if (pos < input.length) input[pos] else null

        fun skipWhitespace() {
            while (pos < input.length && input[pos].isWhitespace()) {
                pos++
            }
        }

        fun consume(expected: Char): Boolean {
            if (pos < input.length && input[pos] == expected) {
                pos++
                return true
            }
            return false
        }

        fun readFlatObject(): Map<String, Any?>? {
            if (!consume('{')) return null
            val map = LinkedHashMap<String, Any?>()
            skipWhitespace()
            if (consume('}')) return map
            while (hasNext()) {
                skipWhitespace()
                val key = readString() ?: return null
                skipWhitespace()
                if (!consume(':')) return null
                skipWhitespace()
                val value = readValue()
                if (value === INVALID_TOKEN) return null
                map[key] = value
                skipWhitespace()
                if (consume(',')) {
                    continue
                }
                if (consume('}')) {
                    return map
                }
                return null
            }
            return null
        }

        private fun readString(): String? {
            if (!consume('"')) return null
            val sb = StringBuilder()
            while (pos < input.length) {
                val ch = input[pos++]
                when (ch) {
                    '"' -> return sb.toString()
                    '\\' -> {
                        if (pos >= input.length) return null
                        when (input[pos++]) {
                            '"' -> sb.append('"')
                            '\\' -> sb.append('\\')
                            '/' -> sb.append('/')
                            'b' -> sb.append('\b')
                            'f' -> sb.append('\u000C')
                            'n' -> sb.append('\n')
                            'r' -> sb.append('\r')
                            't' -> sb.append('\t')
                            'u' -> {
                                if (pos + 4 > input.length) return null
                                val hex = input.substring(pos, pos + 4)
                                val code = hex.toIntOrNull(16) ?: return null
                                sb.append(code.toChar())
                                pos += 4
                            }
                            else -> return null
                        }
                    }
                    else -> sb.append(ch)
                }
            }
            return null
        }

        private fun readIntList(): List<Int>? {
            if (!consume('[')) return null
            val list = ArrayList<Int>()
            skipWhitespace()
            if (consume(']')) return list
            while (hasNext()) {
                skipWhitespace()
                val num = readLong() ?: return null
                list.add(num.toInt())
                skipWhitespace()
                if (consume(',')) continue
                if (consume(']')) return list
                return null
            }
            return null
        }

        private fun readLong(): Long? {
            val start = pos
            if (pos < input.length && input[pos] == '-') pos++
            while (pos < input.length && input[pos].isDigit()) {
                pos++
            }
            if (pos == start) return null
            return input.substring(start, pos).toLongOrNull()
        }

        private fun readValue(): Any? {
            val ch = peek() ?: return INVALID_TOKEN
            return when {
                ch == '"' -> readString() ?: INVALID_TOKEN
                ch == '[' -> readIntList() ?: INVALID_TOKEN
                input.startsWith("true", pos) -> {
                    pos += 4
                    true
                }
                input.startsWith("false", pos) -> {
                    pos += 5
                    false
                }
                input.startsWith("null", pos) -> {
                    pos += 4
                    null
                }
                ch == '-' || ch.isDigit() -> readLong() ?: INVALID_TOKEN
                else -> INVALID_TOKEN
            }
        }

        companion object {
            private val INVALID_TOKEN = Any()
        }
    }
}

/**
 * Android-side coordinator for offline supplement reminder alarms,
 * SharedPreferences state, and notifications with embedded "Mark Taken" and
 * "Snooze 1h" action buttons.
 */
object SupplementReminderManager {
    private val prefsLock = Any()

    @Volatile
    private var liveMarkTakenListener: ((String, String, String, String) -> Unit)? = null

    fun setLiveMarkTakenListener(
        listener: ((supplementId: String, dateKey: String, takenAtIso: String, slotKey: String) -> Unit)?,
    ) {
        liveMarkTakenListener = listener
    }

    private fun prefs(context: Context): SharedPreferences {
        return context.applicationContext.getSharedPreferences(
            SupplementReminderLogic.PREFS_NAME,
            Context.MODE_PRIVATE,
        )
    }

    fun hasNotificationPermission(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            return true
        }
        return context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
    }

    fun ensureNotificationChannel(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            ?: return
        val channel = NotificationChannel(
            SupplementReminderLogic.NOTIFICATION_CHANNEL_ID,
            SupplementReminderLogic.NOTIFICATION_CHANNEL_NAME,
            NotificationManager.IMPORTANCE_HIGH,
        ).apply {
            description = SupplementReminderLogic.NOTIFICATION_CHANNEL_DESC
        }
        manager.createNotificationChannel(channel)
    }

    fun syncReminders(
        context: Context,
        rawReminders: Any?,
        rawTakenTodayMap: Any?,
        rawTodayDateKey: String?,
    ) {
        val appContext = context.applicationContext
        val nowMillis = System.currentTimeMillis()
        val todayDateKey = if (SupplementReminderLogic.isValidDateKey(rawTodayDateKey)) {
            rawTodayDateKey!!.trim()
        } else {
            SupplementReminderLogic.formatDateKey(nowMillis)
        }
        val currentSlotKey = SupplementReminderLogic.formatSlotKey(nowMillis)
        val incoming = SupplementReminderLogic.parseReminderMaps(rawReminders)
        val takenMap = SupplementReminderLogic.parseTakenMap(rawTakenTodayMap)
        val activeIds = incoming.map { it.id }.toSet()
        val incomingById = incoming.associateBy { it.id }

        synchronized(prefsLock) {
            val sharedPrefs = prefs(appContext)
            val previous = SupplementReminderLogic.deserializeRemindersJson(
                sharedPrefs.getString(SupplementReminderLogic.KEY_REMINDERS_JSON, null),
            )
            val pendingCompletions = SupplementReminderLogic.deserializePendingCompletionsJson(
                sharedPrefs.getString(SupplementReminderLogic.KEY_PENDING_COMPLETIONS, null),
            )

            // Cancel alarms & notifications for removed reminders.
            for (old in previous) {
                if (old.id !in activeIds) {
                    cancelAlarmsFor(appContext, old.id)
                    cancelNotification(appContext, old.id)
                }
            }

            val editor = sharedPrefs.edit()
            editor.putString(
                SupplementReminderLogic.KEY_REMINDERS_JSON,
                SupplementReminderLogic.serializeRemindersJson(incoming),
            )

            // Prune stale taken_* keys older than 14 days so SharedPreferences stays bounded.
            val staleKeys = SupplementReminderLogic.findStaleTakenPrefKeys(
                allKeys = sharedPrefs.all.keys,
                todayDateKey = todayDateKey,
            )
            for (staleKey in staleKeys) {
                editor.remove(staleKey)
            }

            for ((id, incomingTaken) in takenMap) {
                val reminder = incomingById[id]
                val scheduleType = reminder?.scheduleType ?: SupplementReminderLogic.SCHEDULE_DAILY
                val hasPendingDay = SupplementReminderLogic.hasPendingCompletionForPeriod(
                    pendingCompletions = pendingCompletions,
                    supplementId = id,
                    scheduleType = SupplementReminderLogic.SCHEDULE_DAILY,
                    todayDateKey = todayDateKey,
                    currentSlotKey = currentSlotKey,
                )
                val effectiveDayTaken = incomingTaken || hasPendingDay
                editor.putBoolean(
                    SupplementReminderLogic.takenPrefKey(id, todayDateKey),
                    effectiveDayTaken,
                )
                if (scheduleType == SupplementReminderLogic.SCHEDULE_HOURLY && !incomingTaken) {
                    val hasPendingSlot = SupplementReminderLogic.hasPendingCompletionForPeriod(
                        pendingCompletions = pendingCompletions,
                        supplementId = id,
                        scheduleType = SupplementReminderLogic.SCHEDULE_HOURLY,
                        todayDateKey = todayDateKey,
                        currentSlotKey = currentSlotKey,
                    )
                    if (!hasPendingSlot) {
                        editor.putBoolean(
                            SupplementReminderLogic.takenPrefKey(id, currentSlotKey),
                            false,
                        )
                    }
                }
            }
            editor.apply()

            for (reminder in incoming) {
                val isHourly = reminder.scheduleType == SupplementReminderLogic.SCHEDULE_HOURLY
                val hasPendingForPeriod = SupplementReminderLogic.hasPendingCompletionForPeriod(
                    pendingCompletions = pendingCompletions,
                    supplementId = reminder.id,
                    scheduleType = reminder.scheduleType,
                    todayDateKey = todayDateKey,
                    currentSlotKey = currentSlotKey,
                )
                val alreadyTakenForPeriod = if (isHourly) {
                    val incomingDayTaken = takenMap[reminder.id]
                    val slotTaken = if (incomingDayTaken == false && !hasPendingForPeriod) {
                        false
                    } else {
                        sharedPrefs.getBoolean(
                            SupplementReminderLogic.takenPrefKey(reminder.id, currentSlotKey),
                            false,
                        )
                    }
                    hasPendingForPeriod || slotTaken
                } else {
                    val dayTaken = takenMap[reminder.id]
                        ?: sharedPrefs.getBoolean(
                            SupplementReminderLogic.takenPrefKey(reminder.id, todayDateKey),
                            false,
                        )
                    hasPendingForPeriod || dayTaken
                }

                if (alreadyTakenForPeriod) {
                    cancelNotification(appContext, reminder.id)
                    cancelSnoozeAlarm(appContext, reminder.id)
                }
                if (reminder.enabled) {
                    val triggerAt = SupplementReminderLogic.computeNextTriggerMillis(
                        reminder = reminder,
                        nowMillis = nowMillis,
                        alreadyTakenForPeriod = alreadyTakenForPeriod,
                    )
                    scheduleNextAlarm(appContext, reminder, triggerAt)
                } else {
                    cancelAlarmsFor(appContext, reminder.id)
                    cancelNotification(appContext, reminder.id)
                }
            }
        }
    }

    fun rescheduleAllFromStorage(context: Context) {
        val appContext = context.applicationContext
        val nowMillis = System.currentTimeMillis()
        synchronized(prefsLock) {
            val sharedPrefs = prefs(appContext)
            val reminders = SupplementReminderLogic.deserializeRemindersJson(
                sharedPrefs.getString(SupplementReminderLogic.KEY_REMINDERS_JSON, null),
            )
            for (reminder in reminders) {
                if (!reminder.enabled) continue
                val periodKey = SupplementReminderLogic.completionPeriodKey(
                    scheduleType = reminder.scheduleType,
                    nowMillis = nowMillis,
                )
                val alreadyTaken = sharedPrefs.getBoolean(
                    SupplementReminderLogic.takenPrefKey(reminder.id, periodKey),
                    false,
                )
                val triggerAt = SupplementReminderLogic.computeNextTriggerMillis(
                    reminder = reminder,
                    nowMillis = nowMillis,
                    alreadyTakenForPeriod = alreadyTaken,
                )
                scheduleNextAlarm(appContext, reminder, triggerAt)
            }
        }
    }

    fun markTakenLocal(
        context: Context,
        rawSupplementId: String?,
        rawDateKey: String?,
        taken: Boolean,
    ): Boolean {
        val supplementId = SupplementReminderLogic.sanitizeId(rawSupplementId) ?: return false
        val nowMillis = System.currentTimeMillis()
        val todayDateKey = SupplementReminderLogic.formatDateKey(nowMillis)
        val currentSlotKey = SupplementReminderLogic.formatSlotKey(nowMillis)
        val isSlotKeyInput = SupplementReminderLogic.isValidSlotKey(rawDateKey)
        val dateKey = when {
            isSlotKeyInput -> rawDateKey!!.trim().substring(0, 10)
            SupplementReminderLogic.isValidDateKey(rawDateKey) -> rawDateKey!!.trim()
            else -> todayDateKey
        }

        val appContext = context.applicationContext
        synchronized(prefsLock) {
            val sharedPrefs = prefs(appContext)
            val reminder = SupplementReminderLogic.deserializeRemindersJson(
                sharedPrefs.getString(SupplementReminderLogic.KEY_REMINDERS_JSON, null),
            ).firstOrNull { it.id == supplementId }

            val editor = sharedPrefs.edit()
            if (isSlotKeyInput) {
                editor.putBoolean(
                    SupplementReminderLogic.takenPrefKey(supplementId, rawDateKey!!.trim()),
                    taken,
                )
            } else {
                editor.putBoolean(
                    SupplementReminderLogic.takenPrefKey(supplementId, dateKey),
                    taken,
                )
                if (reminder?.scheduleType == SupplementReminderLogic.SCHEDULE_HOURLY &&
                    dateKey == todayDateKey
                ) {
                    editor.putBoolean(
                        SupplementReminderLogic.takenPrefKey(supplementId, currentSlotKey),
                        taken,
                    )
                }
            }
            editor.apply()

            if (taken && dateKey == todayDateKey) {
                cancelNotification(appContext, supplementId)
                cancelSnoozeAlarm(appContext, supplementId)
            }

            if (dateKey == todayDateKey && reminder != null && reminder.enabled) {
                val triggerAt = SupplementReminderLogic.computeNextTriggerMillis(
                    reminder = reminder,
                    nowMillis = nowMillis,
                    alreadyTakenForPeriod = taken,
                )
                scheduleNextAlarm(appContext, reminder, triggerAt)
            }
        }
        return true
    }

    fun markTakenFromNotification(
        context: Context,
        rawSupplementId: String?,
        rawDateKey: String?,
        rawSlotKey: String?,
        notificationId: Int?,
    ) {
        val supplementId = SupplementReminderLogic.sanitizeId(rawSupplementId) ?: return
        val nowMillis = System.currentTimeMillis()
        val todayDateKey = SupplementReminderLogic.formatDateKey(nowMillis)
        val currentSlotKey = SupplementReminderLogic.formatSlotKey(nowMillis)
        val dateKey = if (SupplementReminderLogic.isValidDateKey(rawDateKey)) {
            rawDateKey!!.trim()
        } else {
            todayDateKey
        }
        val takenAtIso = SupplementReminderLogic.formatIsoUtc(nowMillis)
        val appContext = context.applicationContext
        var effectiveSlotKey = ""

        synchronized(prefsLock) {
            val sharedPrefs = prefs(appContext)
            val reminder = SupplementReminderLogic.deserializeRemindersJson(
                sharedPrefs.getString(SupplementReminderLogic.KEY_REMINDERS_JSON, null),
            ).firstOrNull { it.id == supplementId }

            val isHourly = reminder?.scheduleType == SupplementReminderLogic.SCHEDULE_HOURLY
            effectiveSlotKey = when {
                isHourly && SupplementReminderLogic.isValidSlotKey(rawSlotKey) -> rawSlotKey!!.trim()
                isHourly -> currentSlotKey
                else -> ""
            }

            val existing = SupplementReminderLogic.deserializePendingCompletionsJson(
                sharedPrefs.getString(SupplementReminderLogic.KEY_PENDING_COMPLETIONS, null),
            )
            val updated = SupplementReminderLogic.appendPendingCompletion(
                existing = existing,
                supplementId = supplementId,
                dateKey = dateKey,
                takenAtIso = takenAtIso,
                slotKey = effectiveSlotKey,
            )

            val editor = sharedPrefs.edit()
                .putBoolean(SupplementReminderLogic.takenPrefKey(supplementId, dateKey), true)
                .putString(
                    SupplementReminderLogic.KEY_PENDING_COMPLETIONS,
                    SupplementReminderLogic.serializePendingCompletionsJson(updated),
                )
            if (effectiveSlotKey.isNotEmpty()) {
                editor.putBoolean(
                    SupplementReminderLogic.takenPrefKey(supplementId, effectiveSlotKey),
                    true,
                )
            }
            editor.commit()

            if (reminder != null && reminder.enabled && dateKey == todayDateKey) {
                val nextTrigger = SupplementReminderLogic.computeNextOccurrenceAfterFire(
                    reminder = reminder,
                    nowMillis = nowMillis,
                )
                scheduleNextAlarm(appContext, reminder, nextTrigger)
            }
        }

        cancelSnoozeAlarm(appContext, supplementId)
        val resolvedNotificationId = notificationId
            ?.takeIf { it > 0 }
            ?: SupplementReminderLogic.notificationIdFor(supplementId)
        cancelNotificationById(appContext, resolvedNotificationId)

        liveMarkTakenListener?.invoke(supplementId, dateKey, takenAtIso, effectiveSlotKey)
    }

    fun drainPendingCompletions(context: Context): List<Map<String, String>> {
        val appContext = context.applicationContext
        synchronized(prefsLock) {
            val sharedPrefs = prefs(appContext)
            val items = SupplementReminderLogic.deserializePendingCompletionsJson(
                sharedPrefs.getString(SupplementReminderLogic.KEY_PENDING_COMPLETIONS, null),
            )
            if (items.isNotEmpty()) {
                sharedPrefs.edit()
                    .remove(SupplementReminderLogic.KEY_PENDING_COMPLETIONS)
                    .commit()
            }
            return items.map { it.toMap() }
        }
    }

    fun handleAlarmFired(
        context: Context,
        rawSupplementId: String?,
        fallbackName: String?,
        fallbackDose: String?,
        isSnooze: Boolean,
    ) {
        val supplementId = SupplementReminderLogic.sanitizeId(rawSupplementId) ?: return
        val appContext = context.applicationContext
        val nowMillis = System.currentTimeMillis()
        val todayDateKey = SupplementReminderLogic.formatDateKey(nowMillis)
        val currentSlotKey = SupplementReminderLogic.formatSlotKey(nowMillis)

        var storedReminder: SupplementReminderLogic.ReminderConfig?
        var alreadyTakenForPeriod: Boolean
        synchronized(prefsLock) {
            val sharedPrefs = prefs(appContext)
            storedReminder = SupplementReminderLogic.deserializeRemindersJson(
                sharedPrefs.getString(SupplementReminderLogic.KEY_REMINDERS_JSON, null),
            ).firstOrNull { it.id == supplementId }

            val scheduleType = storedReminder?.scheduleType ?: SupplementReminderLogic.SCHEDULE_DAILY
            val periodKey = SupplementReminderLogic.completionPeriodKey(
                scheduleType = scheduleType,
                nowMillis = nowMillis,
            )
            alreadyTakenForPeriod = sharedPrefs.getBoolean(
                SupplementReminderLogic.takenPrefKey(supplementId, periodKey),
                false,
            )
        }

        val reminder = storedReminder
        if (reminder == null && !isSnooze) {
            // Deleted reminder: cancel any leftover alarms and suppress ghost notification.
            cancelAlarmsFor(appContext, supplementId)
            return
        }
        if (reminder != null && !reminder.enabled) {
            return
        }

        val name = reminder?.name ?: SupplementReminderLogic.sanitizeLabel(
            fallbackName,
            SupplementReminderLogic.MAX_NAME_LENGTH,
            "Supplement",
        )
        val doseLabel = reminder?.doseLabel ?: SupplementReminderLogic.sanitizeLabel(
            fallbackDose,
            SupplementReminderLogic.MAX_DOSE_LENGTH,
            "",
        )
        val slotKey = if (reminder?.scheduleType == SupplementReminderLogic.SCHEDULE_HOURLY) {
            currentSlotKey
        } else {
            ""
        }

        if (!SupplementReminderLogic.shouldSuppressNotification(alreadyTakenForPeriod)) {
            postSupplementNotification(
                context = appContext,
                supplementId = supplementId,
                name = name,
                doseLabel = doseLabel,
                dateKey = todayDateKey,
                slotKey = slotKey,
            )
        }

        if (reminder != null && reminder.enabled && !isSnooze) {
            val nextTrigger = SupplementReminderLogic.computeNextOccurrenceAfterFire(
                reminder = reminder,
                nowMillis = nowMillis,
            )
            scheduleNextAlarm(appContext, reminder, nextTrigger)
        }
    }

    fun handleSnooze(
        context: Context,
        rawSupplementId: String?,
        rawName: String?,
        rawDoseLabel: String?,
        notificationId: Int?,
    ) {
        val supplementId = SupplementReminderLogic.sanitizeId(rawSupplementId) ?: return
        val appContext = context.applicationContext
        val resolvedNotificationId = notificationId
            ?.takeIf { it > 0 }
            ?: SupplementReminderLogic.notificationIdFor(supplementId)
        cancelNotificationById(appContext, resolvedNotificationId)

        val name = SupplementReminderLogic.sanitizeLabel(
            rawName,
            SupplementReminderLogic.MAX_NAME_LENGTH,
            "Supplement",
        )
        val doseLabel = SupplementReminderLogic.sanitizeLabel(
            rawDoseLabel,
            SupplementReminderLogic.MAX_DOSE_LENGTH,
            "",
        )
        val snoozeAt = System.currentTimeMillis() + SupplementReminderLogic.SNOOZE_DELAY_MS
        val snoozePendingIntent = buildAlarmPendingIntent(
            context = appContext,
            supplementId = supplementId,
            name = name,
            doseLabel = doseLabel,
            isSnooze = true,
            requestCode = SupplementReminderLogic.requestCodeFor(
                supplementId,
                SupplementReminderLogic.REQ_OFFSET_SNOOZE_ALARM,
            ),
        )
        scheduleAlarmAt(appContext, snoozeAt, snoozePendingIntent)
    }

    fun sendTestNotification(
        context: Context,
        rawSupplementId: String?,
        rawName: String?,
        rawDoseLabel: String?,
        rawDateKey: String?,
    ): Boolean {
        val supplementId = SupplementReminderLogic.sanitizeId(rawSupplementId) ?: return false
        val nowMillis = System.currentTimeMillis()
        val name = SupplementReminderLogic.sanitizeLabel(
            rawName,
            SupplementReminderLogic.MAX_NAME_LENGTH,
            "Supplement",
        )
        val doseLabel = SupplementReminderLogic.sanitizeLabel(
            rawDoseLabel,
            SupplementReminderLogic.MAX_DOSE_LENGTH,
            "",
        )
        val dateKey = if (SupplementReminderLogic.isValidDateKey(rawDateKey)) {
            rawDateKey!!.trim()
        } else {
            SupplementReminderLogic.formatDateKey(nowMillis)
        }
        return postSupplementNotification(
            context = context.applicationContext,
            supplementId = supplementId,
            name = name,
            doseLabel = doseLabel,
            dateKey = dateKey,
            slotKey = SupplementReminderLogic.formatSlotKey(nowMillis),
        )
    }

    fun postSupplementNotification(
        context: Context,
        supplementId: String,
        name: String,
        doseLabel: String,
        dateKey: String,
        slotKey: String = "",
    ): Boolean {
        val appContext = context.applicationContext
        if (!hasNotificationPermission(appContext)) {
            return false
        }
        ensureNotificationChannel(appContext)
        val manager = appContext.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            ?: return false

        val notificationId = SupplementReminderLogic.notificationIdFor(supplementId)
        val title = SupplementReminderLogic.buildNotificationTitle(name)
        val body = SupplementReminderLogic.buildNotificationBody(doseLabel)

        val markTakenIntent = Intent(appContext, SupplementReminderReceiver::class.java).apply {
            action = SupplementReminderLogic.ACTION_MARK_TAKEN
            putExtra(SupplementReminderLogic.EXTRA_SUPPLEMENT_ID, supplementId)
            putExtra(SupplementReminderLogic.EXTRA_DATE_KEY, dateKey)
            if (slotKey.isNotEmpty()) {
                putExtra(SupplementReminderLogic.EXTRA_SLOT_KEY, slotKey)
            }
            putExtra(SupplementReminderLogic.EXTRA_NOTIFICATION_ID, notificationId)
        }
        val markTakenPendingIntent = PendingIntent.getBroadcast(
            appContext,
            SupplementReminderLogic.requestCodeFor(
                supplementId,
                SupplementReminderLogic.REQ_OFFSET_MARK_TAKEN,
            ),
            markTakenIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val snoozeIntent = Intent(appContext, SupplementReminderReceiver::class.java).apply {
            action = SupplementReminderLogic.ACTION_SNOOZE
            putExtra(SupplementReminderLogic.EXTRA_SUPPLEMENT_ID, supplementId)
            putExtra(SupplementReminderLogic.EXTRA_NAME, name)
            putExtra(SupplementReminderLogic.EXTRA_DOSE_LABEL, doseLabel)
            putExtra(SupplementReminderLogic.EXTRA_DATE_KEY, dateKey)
            putExtra(SupplementReminderLogic.EXTRA_NOTIFICATION_ID, notificationId)
        }
        val snoozePendingIntent = PendingIntent.getBroadcast(
            appContext,
            SupplementReminderLogic.requestCodeFor(
                supplementId,
                SupplementReminderLogic.REQ_OFFSET_SNOOZE_ACTION,
            ),
            snoozeIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val launchIntent = appContext.packageManager
            .getLaunchIntentForPackage(appContext.packageName)
            ?.apply {
                flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
        val contentPendingIntent = launchIntent?.let {
            PendingIntent.getActivity(
                appContext,
                SupplementReminderLogic.requestCodeFor(
                    supplementId,
                    SupplementReminderLogic.REQ_OFFSET_CONTENT_TAP,
                ),
                it,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(appContext, SupplementReminderLogic.NOTIFICATION_CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(appContext)
                .setPriority(Notification.PRIORITY_HIGH)
        }

        val markTakenAction = Notification.Action.Builder(
            null as Icon?,
            "Mark Taken",
            markTakenPendingIntent,
        ).build()
        val snoozeAction = Notification.Action.Builder(
            null as Icon?,
            "Snooze 1h",
            snoozePendingIntent,
        ).build()

        builder
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setAutoCancel(true)
            .setCategory(Notification.CATEGORY_REMINDER)
            .addAction(markTakenAction)
            .addAction(snoozeAction)
        if (contentPendingIntent != null) {
            builder.setContentIntent(contentPendingIntent)
        }

        return try {
            manager.notify(notificationId, builder.build())
            true
        } catch (_: SecurityException) {
            false
        }
    }

    private fun scheduleNextAlarm(
        context: Context,
        reminder: SupplementReminderLogic.ReminderConfig,
        triggerAtMillis: Long,
    ) {
        val pendingIntent = buildAlarmPendingIntent(
            context = context,
            supplementId = reminder.id,
            name = reminder.name,
            doseLabel = reminder.doseLabel,
            isSnooze = false,
            requestCode = SupplementReminderLogic.requestCodeFor(
                reminder.id,
                SupplementReminderLogic.REQ_OFFSET_DAILY_ALARM,
            ),
        )
        scheduleAlarmAt(context, triggerAtMillis, pendingIntent)
    }

    private fun scheduleAlarmAt(
        context: Context,
        triggerAtMillis: Long,
        pendingIntent: PendingIntent,
    ) {
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
            ?: return
        try {
            // setAndAllowWhileIdle works on API 23+ without requiring the
            // restricted SCHEDULE_EXACT_ALARM permission on Android 12-15.
            alarmManager.setAndAllowWhileIdle(
                AlarmManager.RTC_WAKEUP,
                triggerAtMillis,
                pendingIntent,
            )
        } catch (_: SecurityException) {
            // Safely ignore on exotic OEM policies rather than crashing.
        }
    }

    private fun buildAlarmPendingIntent(
        context: Context,
        supplementId: String,
        name: String,
        doseLabel: String,
        isSnooze: Boolean,
        requestCode: Int,
    ): PendingIntent {
        val intent = Intent(context, SupplementReminderReceiver::class.java).apply {
            action = SupplementReminderLogic.ACTION_FIRE_REMINDER
            putExtra(SupplementReminderLogic.EXTRA_SUPPLEMENT_ID, supplementId)
            putExtra(SupplementReminderLogic.EXTRA_NAME, name)
            putExtra(SupplementReminderLogic.EXTRA_DOSE_LABEL, doseLabel)
            putExtra(SupplementReminderLogic.EXTRA_IS_SNOOZE, isSnooze)
        }
        return PendingIntent.getBroadcast(
            context,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    private fun cancelAlarmsFor(context: Context, supplementId: String) {
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
            ?: return
        val dailyIntent = Intent(context, SupplementReminderReceiver::class.java).apply {
            action = SupplementReminderLogic.ACTION_FIRE_REMINDER
        }
        val dailyPending = PendingIntent.getBroadcast(
            context,
            SupplementReminderLogic.requestCodeFor(
                supplementId,
                SupplementReminderLogic.REQ_OFFSET_DAILY_ALARM,
            ),
            dailyIntent,
            PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE,
        )
        if (dailyPending != null) {
            alarmManager.cancel(dailyPending)
            dailyPending.cancel()
        }
        cancelSnoozeAlarm(context, supplementId)
    }

    private fun cancelSnoozeAlarm(context: Context, supplementId: String) {
        val alarmManager = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
            ?: return
        val snoozeIntent = Intent(context, SupplementReminderReceiver::class.java).apply {
            action = SupplementReminderLogic.ACTION_FIRE_REMINDER
        }
        val snoozePending = PendingIntent.getBroadcast(
            context,
            SupplementReminderLogic.requestCodeFor(
                supplementId,
                SupplementReminderLogic.REQ_OFFSET_SNOOZE_ALARM,
            ),
            snoozeIntent,
            PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE,
        )
        if (snoozePending != null) {
            alarmManager.cancel(snoozePending)
            snoozePending.cancel()
        }
    }

    private fun cancelNotification(context: Context, supplementId: String) {
        cancelNotificationById(context, SupplementReminderLogic.notificationIdFor(supplementId))
    }

    private fun cancelNotificationById(context: Context, notificationId: Int) {
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            ?: return
        manager.cancel(notificationId)
    }
}
