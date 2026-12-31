package com.ironiq.ironiq_gym_app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Calendar
import java.util.TimeZone

class SupplementReminderLogicTest {
    private val utc: TimeZone = TimeZone.getTimeZone("UTC")

    private fun utcMillis(
        year: Int,
        month: Int,
        day: Int,
        hour: Int,
        minute: Int,
        second: Int = 0,
    ): Long {
        return Calendar.getInstance(utc).apply {
            clear()
            set(year, month - 1, day, hour, minute, second)
        }.timeInMillis
    }

    @Test
    fun sanitizeIdRejectsUnsafeAndBlankValues() {
        assertEquals("supp_creatine", SupplementReminderLogic.sanitizeId("  supp_creatine  "))
        assertEquals("vit-d3.5000", SupplementReminderLogic.sanitizeId("vit-d3.5000"))
        assertNull(SupplementReminderLogic.sanitizeId(null))
        assertNull(SupplementReminderLogic.sanitizeId("   "))
        assertNull(SupplementReminderLogic.sanitizeId("../evil"))
        assertNull(SupplementReminderLogic.sanitizeId("id with spaces"))
        assertNull(SupplementReminderLogic.sanitizeId("a".repeat(65)))
    }

    @Test
    fun sanitizeLabelStripsControlAndBidiCharsAndCapsLength() {
        val raw = "Creatine\u202E\u0007  Monohydrate\n5g"
        assertEquals("Creatine Monohydrate 5g", SupplementReminderLogic.sanitizeLabel(raw, 80, "Supplement"))
        assertEquals("Supplement", SupplementReminderLogic.sanitizeLabel("  \u0000 ", 80, "Supplement"))
        assertEquals("12345", SupplementReminderLogic.sanitizeLabel("1234567890", 5, "Supplement"))
    }

    @Test
    fun isValidDateKeyAndSlotKeyValidateCalendarDatesIncludingLeapYears() {
        assertTrue(SupplementReminderLogic.isValidDateKey("2026-12-31"))
        assertTrue(SupplementReminderLogic.isValidDateKey("2024-02-29"))
        assertFalse(SupplementReminderLogic.isValidDateKey("2026-02-29"))
        assertFalse(SupplementReminderLogic.isValidDateKey("2026-04-31"))
        assertFalse(SupplementReminderLogic.isValidDateKey("2026-13-01"))
        assertFalse(SupplementReminderLogic.isValidDateKey("2026-00-10"))
        assertFalse(SupplementReminderLogic.isValidDateKey("not-a-date"))
        assertFalse(SupplementReminderLogic.isValidDateKey(null))

        assertTrue(SupplementReminderLogic.isValidSlotKey("2026-12-31-20"))
        assertTrue(SupplementReminderLogic.isValidSlotKey("2024-02-29-00"))
        assertFalse(SupplementReminderLogic.isValidSlotKey("2026-12-31-24"))
        assertFalse(SupplementReminderLogic.isValidSlotKey("2026-02-29-10"))
        assertFalse(SupplementReminderLogic.isValidSlotKey("2026-12-31"))
    }

    @Test
    fun formatDateKeySlotKeyAndIsoUtcFormatDeterministically() {
        val millis = utcMillis(2026, 12, 31, 20, 5, 9)
        assertEquals("2026-12-31", SupplementReminderLogic.formatDateKey(millis, utc))
        assertEquals("2026-12-31-20", SupplementReminderLogic.formatSlotKey(millis, utc))
        assertEquals("2026-12-31T20:05:09Z", SupplementReminderLogic.formatIsoUtc(millis))
        assertEquals(
            "2026-12-31-20",
            SupplementReminderLogic.completionPeriodKey(SupplementReminderLogic.SCHEDULE_HOURLY, millis, utc),
        )
        assertEquals(
            "2026-12-31",
            SupplementReminderLogic.completionPeriodKey(SupplementReminderLogic.SCHEDULE_DAILY, millis, utc),
        )
        assertEquals(
            "2026-12-31",
            SupplementReminderLogic.completionPeriodKey(SupplementReminderLogic.SCHEDULE_EVERY_N_DAYS, millis, utc),
        )
        assertEquals(
            "2026-12-31",
            SupplementReminderLogic.completionPeriodKey(SupplementReminderLogic.SCHEDULE_WEEKLY, millis, utc),
        )
    }

    @Test
    fun dailyScheduleComputesTodayOrTomorrowCorrectly() {
        val reminder = SupplementReminderLogic.ReminderConfig(
            id = "supp_creatine",
            name = "Creatine",
            doseLabel = "5 g",
            reminderHour = 20,
            reminderMinute = 0,
            enabled = true,
            scheduleType = SupplementReminderLogic.SCHEDULE_DAILY,
        )
        val beforeTime = utcMillis(2026, 12, 31, 14, 30)
        assertEquals(
            utcMillis(2026, 12, 31, 20, 0),
            SupplementReminderLogic.computeNextTriggerMillis(reminder, beforeTime, false, utc),
        )
        // Already taken today -> tomorrow
        assertEquals(
            utcMillis(2027, 1, 1, 20, 0),
            SupplementReminderLogic.computeNextTriggerMillis(reminder, beforeTime, true, utc),
        )
        // Time already passed -> tomorrow
        val exactTime = utcMillis(2026, 12, 31, 20, 0)
        assertEquals(
            utcMillis(2027, 1, 1, 20, 0),
            SupplementReminderLogic.computeNextTriggerMillis(reminder, exactTime, false, utc),
        )
        // Reschedule after firing even if fired 1s early -> tomorrow
        val firedEarly = utcMillis(2026, 12, 31, 19, 59, 59)
        assertEquals(
            utcMillis(2027, 1, 1, 20, 0),
            SupplementReminderLogic.computeNextOccurrenceAfterFire(reminder, firedEarly, utc),
        )
    }

    @Test
    fun hourlyScheduleStepsFromAnchorAndRespectsSlotSuppression() {
        val reminder = SupplementReminderLogic.ReminderConfig(
            id = "supp_electrolytes",
            name = "Electrolytes",
            doseLabel = "1 scoop",
            reminderHour = 8,
            reminderMinute = 30,
            enabled = true,
            scheduleType = SupplementReminderLogic.SCHEDULE_HOURLY,
            intervalHours = 4,
        )
        // Before anchor -> schedules at anchor 08:30
        val early = utcMillis(2026, 12, 31, 6, 0)
        assertEquals(
            utcMillis(2026, 12, 31, 8, 30),
            SupplementReminderLogic.computeNextTriggerMillis(reminder, early, false, utc),
        )
        // Mid-morning -> next 4h slot is 12:30
        val midMorning = utcMillis(2026, 12, 31, 10, 0)
        assertEquals(
            utcMillis(2026, 12, 31, 12, 30),
            SupplementReminderLogic.computeNextTriggerMillis(reminder, midMorning, false, utc),
        )
        // Inside 12:xx hour before 12:30, if 12:xx slot already marked taken -> skips to 16:30
        val insideSlot = utcMillis(2026, 12, 31, 12, 10)
        assertEquals(
            utcMillis(2026, 12, 31, 12, 30),
            SupplementReminderLogic.computeNextTriggerMillis(reminder, insideSlot, false, utc),
        )
        assertEquals(
            utcMillis(2026, 12, 31, 16, 30),
            SupplementReminderLogic.computeNextTriggerMillis(reminder, insideSlot, true, utc),
        )
        // Late evening rolls cleanly past midnight to 00:30 next day
        val late = utcMillis(2026, 12, 31, 21, 0)
        assertEquals(
            utcMillis(2027, 1, 1, 0, 30),
            SupplementReminderLogic.computeNextTriggerMillis(reminder, late, false, utc),
        )
        // After firing at 12:30 -> next slot is 16:30
        val atFire = utcMillis(2026, 12, 31, 12, 30, 5)
        assertEquals(
            utcMillis(2026, 12, 31, 16, 30),
            SupplementReminderLogic.computeNextOccurrenceAfterFire(reminder, atFire, utc),
        )
        // Post-midnight rewind: anchor 08:30 step 4 at 00:30:05 -> 04:30 (not 08:30!)
        val postMidnight = utcMillis(2027, 1, 1, 0, 30, 5)
        assertEquals(
            utcMillis(2027, 1, 1, 4, 30),
            SupplementReminderLogic.computeNextTriggerMillis(reminder, postMidnight, false, utc),
        )
        // Evening anchor (20:00, step 2) synced at 10:00 -> 12:00, and at 00:05 -> 02:00
        val eveningAnchor = reminder.copy(reminderHour = 20, reminderMinute = 0, intervalHours = 2)
        assertEquals(
            utcMillis(2026, 12, 31, 12, 0),
            SupplementReminderLogic.computeNextTriggerMillis(
                eveningAnchor,
                utcMillis(2026, 12, 31, 10, 0),
                false,
                utc,
            ),
        )
        assertEquals(
            utcMillis(2027, 1, 1, 2, 0),
            SupplementReminderLogic.computeNextTriggerMillis(
                eveningAnchor,
                utcMillis(2027, 1, 1, 0, 5),
                false,
                utc,
            ),
        )
    }

    @Test
    fun earlyFireBoundaryGuardsPreventDoubleNotificationAcrossHourAndMidnight() {
        // Hourly (anchor 08:00, step 4) firing 5s early at 11:59:55 must advance to 16:00, not 12:00.
        val hourly = SupplementReminderLogic.ReminderConfig(
            id = "supp_h",
            name = "Hydration",
            doseLabel = "1 scoop",
            reminderHour = 8,
            reminderMinute = 0,
            enabled = true,
            scheduleType = SupplementReminderLogic.SCHEDULE_HOURLY,
            intervalHours = 4,
        )
        assertEquals(
            utcMillis(2026, 12, 31, 16, 0),
            SupplementReminderLogic.computeNextOccurrenceAfterFire(
                hourly,
                utcMillis(2026, 12, 31, 11, 59, 55),
                utc,
            ),
        )

        // Daily at 00:00 firing 1s early at 23:59:59 must advance to day-after-tomorrow 00:00.
        val midnightDaily = SupplementReminderLogic.ReminderConfig(
            id = "supp_mid",
            name = "Night Supp",
            doseLabel = "1 cap",
            reminderHour = 0,
            reminderMinute = 0,
            enabled = true,
            scheduleType = SupplementReminderLogic.SCHEDULE_DAILY,
        )
        assertEquals(
            utcMillis(2027, 1, 2, 0, 0),
            SupplementReminderLogic.computeNextOccurrenceAfterFire(
                midnightDaily,
                utcMillis(2026, 12, 31, 23, 59, 59),
                utc,
            ),
        )
    }

    @Test
    fun pendingCompletionMatchingAndStaleTakenKeyPruningWorkCorrectly() {
        val pending = listOf(
            SupplementReminderLogic.PendingCompletion(
                supplementId = "supp_creatine",
                dateKey = "2026-12-31",
                takenAtIso = "2026-12-31T20:00:05Z",
            ),
            SupplementReminderLogic.PendingCompletion(
                supplementId = "supp_elec",
                dateKey = "2026-12-31",
                takenAtIso = "2026-12-31T12:01:00Z",
                slotKey = "2026-12-31-12",
            ),
        )
        assertTrue(
            SupplementReminderLogic.hasPendingCompletionForPeriod(
                pending, "supp_creatine", SupplementReminderLogic.SCHEDULE_DAILY, "2026-12-31", "2026-12-31-20",
            ),
        )
        assertTrue(
            SupplementReminderLogic.hasPendingCompletionForPeriod(
                pending, "supp_elec", SupplementReminderLogic.SCHEDULE_HOURLY, "2026-12-31", "2026-12-31-12",
            ),
        )
        assertFalse(
            SupplementReminderLogic.hasPendingCompletionForPeriod(
                pending, "supp_elec", SupplementReminderLogic.SCHEDULE_HOURLY, "2026-12-31", "2026-12-31-16",
            ),
        )

        val keys = setOf(
            "reminders_json",
            "pending_completions",
            "taken_supp_creatine_2026-12-31",
            "taken_supp_creatine_2026-12-17", // exactly 14 days old -> keep
            "taken_supp_creatine_2026-12-16", // 15 days old -> prune
            "taken_supp_elec_2026-12-10-08",  // 21 days old hourly slot -> prune
            "taken_supp_elec_2026-12-30-20",  // 1 day old hourly slot -> keep
        )
        val stale = SupplementReminderLogic.findStaleTakenPrefKeys(keys, "2026-12-31", maxAgeDays = 14)
        assertEquals(
            setOf("taken_supp_creatine_2026-12-16", "taken_supp_elec_2026-12-10-08"),
            stale.toSet(),
        )
    }

    @Test
    fun everyNDaysScheduleAlignsToAnchorDateKey() {
        val reminder = SupplementReminderLogic.ReminderConfig(
            id = "supp_vit_d",
            name = "Vitamin D3",
            doseLabel = "5000 IU",
            reminderHour = 9,
            reminderMinute = 0,
            enabled = true,
            scheduleType = SupplementReminderLogic.SCHEDULE_EVERY_N_DAYS,
            intervalDays = 3,
            anchorDateKey = "2026-12-28",
        )
        // Dec 31 is anchor + 3 days -> due today!
        val dec31Morning = utcMillis(2026, 12, 31, 8, 0)
        assertEquals(
            utcMillis(2026, 12, 31, 9, 0),
            SupplementReminderLogic.computeNextTriggerMillis(reminder, dec31Morning, false, utc),
        )
        // Already taken on Dec 31 -> next due is Jan 3
        assertEquals(
            utcMillis(2027, 1, 3, 9, 0),
            SupplementReminderLogic.computeNextTriggerMillis(reminder, dec31Morning, true, utc),
        )
        // Non-due day (Dec 29 = anchor + 1) -> next due is Dec 31
        val dec29 = utcMillis(2026, 12, 29, 8, 0)
        assertEquals(
            utcMillis(2026, 12, 31, 9, 0),
            SupplementReminderLogic.computeNextTriggerMillis(reminder, dec29, false, utc),
        )
        // Anchor in the future (Jan 5) -> schedules on Jan 5
        val futureAnchorReminder = reminder.copy(anchorDateKey = "2027-01-05")
        assertEquals(
            utcMillis(2027, 1, 5, 9, 0),
            SupplementReminderLogic.computeNextTriggerMillis(futureAnchorReminder, dec31Morning, false, utc),
        )
    }

    @Test
    fun weeklySchedulePicksNextMatchingIsoWeekday() {
        // 2026-12-31 is Thursday (ISO weekday 4).
        // Schedule Mon(1), Wed(3), Fri(5) at 08:00.
        val mwf = SupplementReminderLogic.ReminderConfig(
            id = "supp_iron",
            name = "Iron",
            doseLabel = "65 mg",
            reminderHour = 8,
            reminderMinute = 0,
            enabled = true,
            scheduleType = SupplementReminderLogic.SCHEDULE_WEEKLY,
            weekdays = listOf(1, 3, 5),
        )
        val thuMorning = utcMillis(2026, 12, 31, 7, 0)
        // Next matching day after Thu Dec 31 is Fri Jan 1.
        assertEquals(
            utcMillis(2027, 1, 1, 8, 0),
            SupplementReminderLogic.computeNextTriggerMillis(mwf, thuMorning, false, utc),
        )

        // On Fri Jan 1 at 07:00 -> fires today at 08:00 if not taken; Mon Jan 4 if already taken.
        val friMorning = utcMillis(2027, 1, 1, 7, 0)
        assertEquals(
            utcMillis(2027, 1, 1, 8, 0),
            SupplementReminderLogic.computeNextTriggerMillis(mwf, friMorning, false, utc),
        )
        assertEquals(
            utcMillis(2027, 1, 4, 8, 0),
            SupplementReminderLogic.computeNextTriggerMillis(mwf, friMorning, true, utc),
        )

        // Single-day Sunday-only schedule (ISO 7): on Sun Jan 3 after 08:00 -> next Sun Jan 10.
        val sundayOnly = mwf.copy(weekdays = listOf(7))
        val sunLate = utcMillis(2027, 1, 3, 10, 0)
        assertEquals(
            utcMillis(2027, 1, 10, 8, 0),
            SupplementReminderLogic.computeNextTriggerMillis(sundayOnly, sunLate, false, utc),
        )
    }

    @Test
    fun notificationCopyAndSuppressionBehaveAsExpected() {
        assertTrue(SupplementReminderLogic.shouldSuppressNotification(true))
        assertFalse(SupplementReminderLogic.shouldSuppressNotification(false))
        assertEquals(
            "Supplement Reminder · Creatine Monohydrate",
            SupplementReminderLogic.buildNotificationTitle("Creatine Monohydrate"),
        )
        assertEquals(
            "Time for your 5 g daily dose — tap Mark Taken once done.",
            SupplementReminderLogic.buildNotificationBody("5 g"),
        )
        assertEquals(
            "Time for your daily dose — tap Mark Taken once done.",
            SupplementReminderLogic.buildNotificationBody("   "),
        )
    }

    @Test
    fun requestCodesAndNotificationIdsArePositiveDistinctAndDeterministic() {
        val idA = SupplementReminderLogic.notificationIdFor("supp_creatine")
        val idB = SupplementReminderLogic.notificationIdFor("supp_vitamin_d")
        assertTrue(idA >= 20_000)
        assertTrue(idB >= 20_000)
        assertEquals(idA, SupplementReminderLogic.notificationIdFor("supp_creatine"))
        assertNotEquals(idA, idB)

        val codes = setOf(
            idA,
            SupplementReminderLogic.requestCodeFor("supp_creatine", SupplementReminderLogic.REQ_OFFSET_DAILY_ALARM),
            SupplementReminderLogic.requestCodeFor("supp_creatine", SupplementReminderLogic.REQ_OFFSET_MARK_TAKEN),
            SupplementReminderLogic.requestCodeFor("supp_creatine", SupplementReminderLogic.REQ_OFFSET_SNOOZE_ACTION),
            SupplementReminderLogic.requestCodeFor("supp_creatine", SupplementReminderLogic.REQ_OFFSET_SNOOZE_ALARM),
            SupplementReminderLogic.requestCodeFor("supp_creatine", SupplementReminderLogic.REQ_OFFSET_CONTENT_TAP),
        )
        assertEquals(6, codes.size)
    }

    @Test
    fun remindersJsonRoundTripHandlesAllScheduleFieldsSpecialCharsAndMalformedJson() {
        val reminders = listOf(
            SupplementReminderLogic.ReminderConfig(
                id = "supp_creatine",
                name = "Creatine \"Mono\" \\ Pure",
                doseLabel = "5 g",
                reminderHour = 20,
                reminderMinute = 0,
                enabled = true,
                scheduleType = SupplementReminderLogic.SCHEDULE_DAILY,
            ),
            SupplementReminderLogic.ReminderConfig(
                id = "supp_hydration",
                name = "Electrolytes",
                doseLabel = "1 packet",
                reminderHour = 8,
                reminderMinute = 30,
                enabled = true,
                scheduleType = SupplementReminderLogic.SCHEDULE_HOURLY,
                intervalHours = 3,
            ),
            SupplementReminderLogic.ReminderConfig(
                id = "supp_vit_d",
                name = "Vitamin D3",
                doseLabel = "5000 IU",
                reminderHour = 9,
                reminderMinute = 0,
                enabled = true,
                scheduleType = SupplementReminderLogic.SCHEDULE_EVERY_N_DAYS,
                intervalDays = 3,
                anchorDateKey = "2026-12-28",
            ),
            SupplementReminderLogic.ReminderConfig(
                id = "supp_iron",
                name = "Iron",
                doseLabel = "65 mg",
                reminderHour = 8,
                reminderMinute = 15,
                enabled = false,
                scheduleType = SupplementReminderLogic.SCHEDULE_WEEKLY,
                weekdays = listOf(1, 3, 5, 7),
            ),
        )

        val json = SupplementReminderLogic.serializeRemindersJson(reminders)
        val decoded = SupplementReminderLogic.deserializeRemindersJson(json)
        assertEquals(reminders, decoded)
        assertTrue(SupplementReminderLogic.deserializeRemindersJson(null).isEmpty())
        assertTrue(SupplementReminderLogic.deserializeRemindersJson("not-json").isEmpty())
        assertTrue(SupplementReminderLogic.deserializeRemindersJson("[{").isEmpty())
    }

    @Test
    fun pendingCompletionsDeduplicatePerSlotAndBoundQueueSize() {
        var queue = emptyList<SupplementReminderLogic.PendingCompletion>()
        queue = SupplementReminderLogic.appendPendingCompletion(
            queue,
            "supp_creatine",
            "2026-12-31",
            "2026-12-31T20:00:05Z",
        )
        // Duplicate tap on the same supplement + day overwrites, does not duplicate.
        queue = SupplementReminderLogic.appendPendingCompletion(
            queue,
            "supp_creatine",
            "2026-12-31",
            "2026-12-31T20:00:12Z",
        )
        assertEquals(1, queue.size)
        assertEquals("2026-12-31T20:00:12Z", queue.first().takenAtIso)

        // Two distinct hourly slots on the same day are both preserved.
        queue = SupplementReminderLogic.appendPendingCompletion(
            queue,
            "supp_elec",
            "2026-12-31",
            "2026-12-31T08:01:00Z",
            slotKey = "2026-12-31-08",
        )
        queue = SupplementReminderLogic.appendPendingCompletion(
            queue,
            "supp_elec",
            "2026-12-31",
            "2026-12-31T12:01:00Z",
            slotKey = "2026-12-31-12",
        )
        assertEquals(3, queue.size)

        val serialized = SupplementReminderLogic.serializePendingCompletionsJson(queue)
        val deserialized = SupplementReminderLogic.deserializePendingCompletionsJson(serialized)
        assertEquals(queue, deserialized)

        // Invalid supplement ID or invalid dateKey must be ignored.
        val unchanged = SupplementReminderLogic.appendPendingCompletion(
            queue,
            "../bad",
            "2026-12-31",
            "2026-12-31T20:01:00Z",
        )
        assertEquals(queue, unchanged)
        val unchangedBadDate = SupplementReminderLogic.appendPendingCompletion(
            queue,
            "supp_creatine",
            "2026-02-30",
            "2026-12-31T20:01:00Z",
        )
        assertEquals(queue, unchangedBadDate)
    }

    @Test
    fun parseReminderMapsClampsAllFieldsAndDeduplicates() {
        val parsed = SupplementReminderLogic.parseReminderMaps(
            listOf(
                mapOf(
                    "id" to "supp_creatine",
                    "name" to "Creatine",
                    "doseLabel" to "5 g",
                    "reminderHour" to 99,
                    "reminderMinute" to -5,
                    "enabled" to true,
                    "scheduleType" to "weekly",
                    "intervalHours" to 99,
                    "intervalDays" to 1,
                    "weekdays" to listOf(7, 1, 9, 1, 0),
                    "anchorDateKey" to "2026-12-31",
                ),
                mapOf(
                    "id" to "bad id with spaces",
                    "name" to "Ignored",
                    "doseLabel" to "1 g",
                    "reminderHour" to 9,
                    "reminderMinute" to 0,
                    "enabled" to true,
                ),
            ),
        )
        assertEquals(1, parsed.size)
        assertEquals("supp_creatine", parsed[0].id)
        assertEquals(23, parsed[0].reminderHour)
        assertEquals(0, parsed[0].reminderMinute)
        assertEquals("weekly", parsed[0].scheduleType)
        assertEquals(12, parsed[0].intervalHours)
        assertEquals(2, parsed[0].intervalDays)
        assertEquals(listOf(1, 7), parsed[0].weekdays)
        assertEquals("2026-12-31", parsed[0].anchorDateKey)
        assertEquals("taken_supp_creatine_2026-12-31", SupplementReminderLogic.takenPrefKey("supp_creatine", "2026-12-31"))
    }
}
