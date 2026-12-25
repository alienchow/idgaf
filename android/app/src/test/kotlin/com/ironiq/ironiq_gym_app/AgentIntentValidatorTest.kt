package com.ironiq.ironiq_gym_app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

class AgentIntentValidatorTest {
    @Before
    fun resetBus() {
        AgentCommandBus.resetForTesting()
    }

    @Test
    fun acceptsValidAllowlistedDeepLinks() {
        val valid = AgentIntentValidator.validateDeepLinkUri(
            "idgaf://agent/apply_adjustment?exerciseId=ex_barbell_bench_press&weightKg=85.0&reps=6",
        )
        assertNotNull(valid)

        val qrLink = AgentIntentValidator.validateDeepLinkUri(
            "idgaf://agent/import_qr_measurement?rawQr=INBODY%7CWT:78.4&dryRun=true",
        )
        assertNotNull(qrLink)

        assertNotNull(
            AgentIntentValidator.validateDeepLinkUri(
                "idgaf://agent/evaluate_routine_evolution?routineId=routine_full_body&minTenureDays=120",
            ),
        )
        assertNotNull(
            AgentIntentValidator.validateDeepLinkUri(
                "idgaf://agent/plan_day_adjustments?dayId=day_fb_1&recentWindowDays=90",
            ),
        )
        assertNotNull(
            AgentIntentValidator.validateDeepLinkUri(
                "idgaf://agent/apply_routine_swap?routineId=routine_full_body&dayId=day_fb_1&fromExerciseId=ex_leg_press&toExerciseId=ex_hack_squat",
            ),
        )
        assertNotNull(
            AgentIntentValidator.validateDeepLinkUri(
                "idgaf://agent/update_settings?weightUnit=lb&themeMode=dark&aiRecommendationsEnabled=false",
            ),
        )
        assertNotNull(
            AgentIntentValidator.validateDeepLinkUri(
                "idgaf://agent/update_routine_exercise?dayId=day_fb_1&exerciseId=ex_leg_press&targetSets=4&targetReps=8&restSeconds=120",
            ),
        )
        assertNotNull(
            AgentIntentValidator.validateDeepLinkUri(
                "idgaf://agent/add_routine_exercise?dayId=day_fb_1&exerciseId=ex_hack_squat&targetSets=3&targetReps=10&position=1",
            ),
        )
        assertNotNull(
            AgentIntentValidator.validateDeepLinkUri(
                "idgaf://agent/remove_routine_exercise?dayId=day_fb_1&exerciseId=ex_lying_leg_curl",
            ),
        )
    }

    @Test
    fun rejectsMaliciousEncodedAndDisallowedDeepLinks() {
        val invalid = listOf(
            null,
            "",
            "https://agent/get_state",
            "idgaf://evil/get_state",
            "idgaf://evil@agent/get_state",
            "idgaf://agent:8080/get_state",
            "idgaf://agent/drop_all",
            "idgaf://agent/get_state/extra",
            "idgaf://agent/get_state?__proto__=polluted",
            "idgaf://agent/get_state?%5F%5Fproto%5F%5F=polluted",
            "idgaf://agent/get_state?foo=bar%00baz",
            "idgaf://agent/get_state?foo=bar\u0000baz",
            "idgaf://agent/get_state?x=" + "a".repeat(AgentIntentValidator.MAX_URI_LENGTH + 1),
        )
        for (uri in invalid) {
            assertNull("Should reject: $uri", AgentIntentValidator.validateDeepLinkUri(uri))
        }
    }

    @Test
    fun validatesExtrasMapIncludingUriActorRawQrAndRejections() {
        val ok = AgentIntentValidator.validateExtrasMap(
            mapOf(
                "command" to "apply_adjustment",
                "exerciseId" to "ex_barbell_bench_press",
                "weightKg" to 85.0,
                "reps" to 6,
                "dryRun" to false,
            ),
        )
        assertNotNull(ok)
        assertEquals("apply_adjustment", ok?.get("command"))
        assertEquals(85.0, ok?.get("weightKg"))

        // uri + actor mode
        val uriMode = AgentIntentValidator.validateExtrasMap(
            mapOf(
                "uri" to "idgaf://agent/get_state",
                "actor" to "trusted-agent",
            ),
        )
        assertNotNull(uriMode)
        assertEquals("idgaf://agent/get_state", uriMode?.get("uri"))
        assertEquals("trusted-agent", uriMode?.get("actor"))

        // rawQr preserves payloads > 256 chars up to 8192 while normal strings cap at 256
        val longQr = "INBODY|WT:78.5|" + "A".repeat(400)
        val longReason = "R".repeat(400)
        val qrExtras = AgentIntentValidator.validateExtrasMap(
            mapOf(
                "command" to "import_qr_measurement",
                "rawQr" to longQr,
                "reason" to longReason,
            ),
        )
        assertNotNull(qrExtras)
        val nonNullQrExtras = qrExtras!!
        assertEquals(longQr.length, (nonNullQrExtras["rawQr"] as String).length)
        assertEquals(AgentIntentValidator.MAX_STRING_LENGTH, (nonNullQrExtras["reason"] as String).length)

        // Rejections: uri + forbidden sibling key, non-String uri, Float.POSITIVE_INFINITY, Double.NaN, unsupported object
        assertNull(
            AgentIntentValidator.validateExtrasMap(
                mapOf("uri" to "idgaf://agent/get_state", "__proto__" to "evil"),
            ),
        )
        assertNull(
            AgentIntentValidator.validateExtrasMap(
                mapOf("uri" to 12345),
            ),
        )
        assertNull(
            AgentIntentValidator.validateExtrasMap(
                mapOf("command" to "apply_adjustment", "weightKg" to Double.NaN),
            ),
        )
        assertNull(
            AgentIntentValidator.validateExtrasMap(
                mapOf("command" to "apply_adjustment", "weightKg" to Float.POSITIVE_INFINITY),
            ),
        )
        assertNull(
            AgentIntentValidator.validateExtrasMap(
                mapOf("command" to "apply_adjustment", "nested" to listOf(1, 2, 3)),
            ),
        )
        assertNull(
            AgentIntentValidator.validateExtrasMap(
                mapOf("command" to "unknown_cmd"),
            ),
        )
    }

    @Test
    fun commandBusQueuesColdStartCommandsInFifoOrderEvictsOver32AndSupportsRequeue() {
        assertFalse(AgentCommandBus.isDartReady())

        // Enqueue 35 commands before Dart is ready: oldest 3 must be evicted (keep #3..#34)
        for (i in 0 until 35) {
            AgentCommandBus.dispatchOrQueue("idgaf://agent/get_state?seq=$i")
        }

        val drained = AgentCommandBus.markDartReadyAndDrain()
        assertTrue(AgentCommandBus.isDartReady())
        assertEquals(AgentCommandBus.MAX_QUEUED, drained.size)
        assertEquals("idgaf://agent/get_state?seq=3", drained.first())
        assertEquals("idgaf://agent/get_state?seq=34", drained.last())

        // requeueFront resets dartReady and puts command back at head of queue
        AgentCommandBus.requeueFront("idgaf://agent/get_state?seq=retry")
        assertFalse(AgentCommandBus.isDartReady())
        val redrained = AgentCommandBus.markDartReadyAndDrain()
        assertEquals(listOf("idgaf://agent/get_state?seq=retry"), redrained)

        // Subsequent drain is empty
        assertTrue(AgentCommandBus.markDartReadyAndDrain().isEmpty())
    }

    @Test
    fun acceptsBulkBatchUriUpTo8192CharsAndIgnoreProposal() {
        assertNotNull(
            AgentIntentValidator.validateDeepLinkUri(
                "idgaf://agent/ignore_proposal?auditId=audit_12345678",
            ),
        )

        // Multi-op batch URI longer than 1024 chars but <= 8192 chars is accepted
        val repeatedOps = (1..20).joinToString(",") {
            """{"command":"update_settings","args":{"trainingPhase":"Phase$it"}}"""
        }
        val encodedOps = java.net.URLEncoder.encode("[$repeatedOps]", "UTF-8")
        val bulkUri = "idgaf://agent/batch?ops=$encodedOps"
        assertTrue(bulkUri.length > 1024)
        assertTrue(bulkUri.length <= AgentIntentValidator.MAX_URI_LENGTH)
        assertEquals(bulkUri, AgentIntentValidator.validateDeepLinkUri(bulkUri))

        // Over 8192 chars is rejected
        val oversized = "idgaf://agent/batch?ops=" + "a".repeat(AgentIntentValidator.MAX_URI_LENGTH)
        assertNull(AgentIntentValidator.validateDeepLinkUri(oversized))

        // ops extra in validateExtrasMap is NOT truncated at 256 chars
        val longOpsJson = "[$repeatedOps]"
        assertTrue(longOpsJson.length > AgentIntentValidator.MAX_STRING_LENGTH)
        val extras = AgentIntentValidator.validateExtrasMap(
            mapOf("command" to "batch", "ops" to longOpsJson),
        )
        assertNotNull(extras)
        assertEquals(longOpsJson.length, (extras!!["ops"] as String).length)

        // ops extra with control chars or >8192 chars is rejected (not truncated/stripped)
        assertNull(
            AgentIntentValidator.validateExtrasMap(
                mapOf("command" to "batch", "ops" to """[{"command":"get_state"}]""" + "\u0000"),
            ),
        )
        assertNull(
            AgentIntentValidator.validateExtrasMap(
                mapOf("command" to "batch", "ops" to "a".repeat(AgentIntentValidator.MAX_URI_LENGTH + 1)),
            ),
        )
    }
}
