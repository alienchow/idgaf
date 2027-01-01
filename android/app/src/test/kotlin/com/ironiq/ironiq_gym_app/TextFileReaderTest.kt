package com.ironiq.ironiq_gym_app

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.ByteArrayInputStream
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.io.InterruptedIOException
import java.nio.file.Files

class TextFileReaderTest {
    @Test
    fun clampMaxBytesBoundsValuesSafely() {
        assertEquals(TextFileReader.DEFAULT_MAX_BYTES, TextFileReader.clampMaxBytes(null))
        assertEquals(TextFileReader.DEFAULT_MAX_BYTES, TextFileReader.clampMaxBytes("invalid"))
        assertEquals(1, TextFileReader.clampMaxBytes(0))
        assertEquals(1, TextFileReader.clampMaxBytes(-500))
        assertEquals(4096, TextFileReader.clampMaxBytes(4096))
        assertEquals(TextFileReader.MAX_ALLOWED_BYTES, TextFileReader.clampMaxBytes(50_000_000))
        assertEquals(TextFileReader.MAX_ALLOWED_BYTES, TextFileReader.clampMaxBytes(Long.MAX_VALUE))
    }

    @Test
    fun clampImageMaxBytesBoundsValuesSafely() {
        assertEquals(TextFileReader.DEFAULT_IMAGE_MAX_BYTES, TextFileReader.clampImageMaxBytes(null))
        assertEquals(TextFileReader.DEFAULT_IMAGE_MAX_BYTES, TextFileReader.clampImageMaxBytes("invalid"))
        assertEquals(1, TextFileReader.clampImageMaxBytes(0))
        assertEquals(1, TextFileReader.clampImageMaxBytes(-1024))
        assertEquals(1024 * 1024, TextFileReader.clampImageMaxBytes(1024 * 1024))
        assertEquals(TextFileReader.DEFAULT_IMAGE_MAX_BYTES, TextFileReader.clampImageMaxBytes(TextFileReader.DEFAULT_IMAGE_MAX_BYTES))
        assertEquals(TextFileReader.MAX_IMAGE_ALLOWED_BYTES, TextFileReader.clampImageMaxBytes(100_000_000))
        assertEquals(TextFileReader.MAX_IMAGE_ALLOWED_BYTES, TextFileReader.clampImageMaxBytes(Long.MAX_VALUE))
    }

    @Test
    fun copyBoundedToFileCopiesExactLimitAndEmptyStream() {
        val tempDir = Files.createTempDirectory("ironiq_qr_copy_test").toFile()
        try {
            val payload = ByteArray(8192) { idx -> (idx % 251).toByte() }
            val exactTarget = File(tempDir, "exact.png")
            TextFileReader.copyBoundedToFile(ByteArrayInputStream(payload), exactTarget, 8192)
            assertTrue(exactTarget.exists())
            assertArrayEquals(payload, exactTarget.readBytes())

            val emptyTarget = File(tempDir, "empty.png")
            TextFileReader.copyBoundedToFile(ByteArrayInputStream(ByteArray(0)), emptyTarget, 1024)
            assertTrue(emptyTarget.exists())
            assertEquals(0L, emptyTarget.length())
        } finally {
            tempDir.deleteRecursively()
        }
    }

    @Test
    fun copyBoundedToFileThrowsOnLimitPlusOneAndDeletesPartialFile() {
        val tempDir = Files.createTempDirectory("ironiq_qr_overflow_test").toFile()
        try {
            val oversized = ByteArray(8193) { 0x5A }
            val target = File(tempDir, "oversized.jpg")
            val ex = assertThrows(TextFileReader.FileTooLargeException::class.java) {
                TextFileReader.copyBoundedToFile(ByteArrayInputStream(oversized), target, 8192)
            }
            assertEquals(8192, ex.maxBytes)
            assertFalse("Partial target file must be deleted on overflow", target.exists())
        } finally {
            tempDir.deleteRecursively()
        }
    }

    @Test
    fun copyBoundedToFileDeletesPartialFileOnInterruptAndMidStreamIoException() {
        val tempDir = Files.createTempDirectory("ironiq_qr_err_test").toFile()
        try {
            // 1. Thread interruption
            val interruptTarget = File(tempDir, "interrupted.png")
            Thread.currentThread().interrupt()
            try {
                assertThrows(InterruptedIOException::class.java) {
                    TextFileReader.copyBoundedToFile(
                        ByteArrayInputStream(ByteArray(64)),
                        interruptTarget,
                        1024,
                    )
                }
            } finally {
                Thread.interrupted() // clear interrupt flag
            }
            assertFalse("Partial file must be deleted on interrupt", interruptTarget.exists())

            // 2. Mid-stream IOException after first chunk
            val ioErrTarget = File(tempDir, "io_err.png")
            val failingStream = object : InputStream() {
                private var chunks = 0
                override fun read(): Int = throw IOException("boom")
                override fun read(b: ByteArray, off: Int, len: Int): Int {
                    if (chunks == 0) {
                        chunks++
                        b[off] = 0x42
                        return 1
                    }
                    throw IOException("Simulated disk/stream failure")
                }
            }
            assertThrows(IOException::class.java) {
                TextFileReader.copyBoundedToFile(failingStream, ioErrTarget, 1024)
            }
            assertFalse("Partial file must be deleted on IOException", ioErrTarget.exists())
        } finally {
            tempDir.deleteRecursively()
        }
    }

    @Test
    fun validateImageDimensionsAllowsValidPhotosAndRejectsInvalidOrBombs() {
        // Normal & 48 MP smartphone photos succeed
        TextFileReader.validateImageDimensions(1080, 1920)
        TextFileReader.validateImageDimensions(8000, 6000) // 48 MP

        // Non-image / 0 or negative dimensions rejected
        assertThrows(TextFileReader.InvalidImageException::class.java) {
            TextFileReader.validateImageDimensions(0, 100)
        }
        assertThrows(TextFileReader.InvalidImageException::class.java) {
            TextFileReader.validateImageDimensions(-1, -1)
        }
        // Single-side limit (> 12,000 px) rejected
        assertThrows(TextFileReader.InvalidImageException::class.java) {
            TextFileReader.validateImageDimensions(12_001, 100)
        }
        // Decompression bomb (400 MP / 100 MP) rejected
        assertThrows(TextFileReader.InvalidImageException::class.java) {
            TextFileReader.validateImageDimensions(20_000, 20_000)
        }
        assertThrows(TextFileReader.InvalidImageException::class.java) {
            TextFileReader.validateImageDimensions(10_000, 10_000)
        }
    }

    @Test
    fun sanitizeImageExtensionEnforcesAllowlist() {
        assertEquals("png", TextFileReader.sanitizeImageExtension("inbody_570.PNG"))
        assertEquals("jpeg", TextFileReader.sanitizeImageExtension("photo.jpeg"))
        assertEquals("heic", TextFileReader.sanitizeImageExtension("IMG_001.heic"))
        assertEquals("img", TextFileReader.sanitizeImageExtension("no_extension"))
        assertEquals("img", TextFileReader.sanitizeImageExtension("malicious.svg"))
        assertEquals("img", TextFileReader.sanitizeImageExtension("script.sh"))
        assertEquals("img", TextFileReader.sanitizeImageExtension(null))
    }

    @Test
    fun sweepQrCacheFilesRemovesOnlyQrImportFiles() {
        val tempDir = Files.createTempDirectory("ironiq_qr_sweep_test").toFile()
        try {
            val stale1 = File(tempDir, "${TextFileReader.QR_CACHE_PREFIX}111.png").apply { writeText("a") }
            val stale2 = File(tempDir, "${TextFileReader.QR_CACHE_PREFIX}222.jpg").apply { writeText("b") }
            val unrelated = File(tempDir, "other_cache.bin").apply { writeText("keep") }
            val subDir = File(tempDir, "${TextFileReader.QR_CACHE_PREFIX}dir").apply { mkdir() }

            TextFileReader.sweepQrCacheFiles(tempDir)

            assertFalse(stale1.exists())
            assertFalse(stale2.exists())
            assertTrue("Unrelated cache file must be preserved", unrelated.exists())
            assertTrue("Directory must not be deleted", subDir.exists())
        } finally {
            tempDir.deleteRecursively()
        }
    }

    @Test
    fun isSafeExternalFdTargetBlocksAppDataDirAndAllowsExternalOrPipes() {
        val appDataDir = "/data/user/0/com.ironiq.ironiq_gym_app"
        assertFalse(
            TextFileReader.isSafeExternalFdTarget(
                "/data/user/0/com.ironiq.ironiq_gym_app/shared_prefs/FlutterSharedPreferences.xml",
                appDataDir,
            ),
        )
        assertFalse(
            TextFileReader.isSafeExternalFdTarget(
                "/data/data/com.ironiq.ironiq_gym_app/databases/app.db",
                appDataDir,
            ),
        )
        assertFalse(
            TextFileReader.isSafeExternalFdTarget(
                "/storage/emulated/0/../../../data/user/0/com.ironiq.ironiq_gym_app/files/secret",
                appDataDir,
            ),
        )
        assertTrue(
            TextFileReader.isSafeExternalFdTarget(
                "/storage/emulated/0/DCIM/Camera/inbody.jpg",
                appDataDir,
            ),
        )
        assertTrue(TextFileReader.isSafeExternalFdTarget("pipe:[123456]", appDataDir))
        assertTrue(TextFileReader.isSafeExternalFdTarget(null, appDataDir))
    }

    @Test
    fun sanitizeMimeTypesFiltersInvalidEntriesAndDeduplicates() {
        val result = TextFileReader.sanitizeMimeTypes(
            listOf(
                "text/csv",
                "text/comma-separated-values",
                "text/x-comma-separated-values",
                "text/csv",
                "text/*",
                "*/*",
                "text/a*b",
                "application/vnd.ms-excel",
                "bad mime type",
                "",
                42,
                "application/octet-stream",
            ),
        )
        assertEquals(
            listOf(
                "text/csv",
                "text/comma-separated-values",
                "text/x-comma-separated-values",
                "text/*",
                "*/*",
                "application/vnd.ms-excel",
                "application/octet-stream",
            ),
            result,
        )
    }

    @Test
    fun sanitizeDisplayNameStripsPathsControlCharsBidiAndDotSegments() {
        assertEquals("FitNotes_Export.csv", TextFileReader.sanitizeDisplayName("primary:Download/FitNotes_Export.csv"))
        assertEquals("backup.json", TextFileReader.sanitizeDisplayName("C:\\Users\\test\\backup.json"))
        assertEquals("sheet.png", TextFileReader.sanitizeDisplayName("sh\u0000\u0007\u202Eeet.png"))
        assertEquals("selected_file", TextFileReader.sanitizeDisplayName(".."))
        assertEquals("selected_file", TextFileReader.sanitizeDisplayName("."))
        assertEquals("selected_file", TextFileReader.sanitizeDisplayName("   "))
        assertEquals("selected_file", TextFileReader.sanitizeDisplayName(null))
    }

    @Test
    fun readUtf8BoundedStripsBomAndPreservesContent() {
        val raw = "\uFEFFDate,Exercise,Weight\n2026-12-20,Squat,100"
        val bytes = raw.toByteArray(Charsets.UTF_8)
        val result = TextFileReader.readUtf8Bounded(ByteArrayInputStream(bytes), 1024)
        assertEquals("Date,Exercise,Weight\n2026-12-20,Squat,100", result)
    }

    @Test
    fun readUtf8BoundedEnforcesExactCapAndThrowsFileTooLarge() {
        val exact = "a".repeat(128).toByteArray(Charsets.UTF_8)
        assertEquals(128, TextFileReader.readUtf8Bounded(ByteArrayInputStream(exact), 128).length)

        val oversized = "a".repeat(129).toByteArray(Charsets.UTF_8)
        assertThrows(TextFileReader.FileTooLargeException::class.java) {
            TextFileReader.readUtf8Bounded(ByteArrayInputStream(oversized), 128)
        }
    }

    @Test
    fun sanitizeMimeTypeAcceptsConcreteTypesAndFallsBackOnWildcardsOrInvalid() {
        assertEquals("application/json", TextFileReader.sanitizeMimeType("application/json"))
        assertEquals("text/plain", TextFileReader.sanitizeMimeType("text/plain"))
        assertEquals("application/json", TextFileReader.sanitizeMimeType("*/*"))
        assertEquals("application/json", TextFileReader.sanitizeMimeType("text/*"))
        assertEquals("application/json", TextFileReader.sanitizeMimeType("bad mime"))
        assertEquals("application/json", TextFileReader.sanitizeMimeType(null))
    }

    @Test
    fun writeUtf8BoundedWritesUtf8AndEnforcesCap() {
        val out = java.io.ByteArrayOutputStream()
        val payload = "{\"ok\":true,\"note\":\"café\"}"
        val written = TextFileReader.writeUtf8Bounded(out, payload, 1024)
        assertEquals(payload.toByteArray(Charsets.UTF_8).size, written)
        assertEquals(payload, out.toString(Charsets.UTF_8.name()))

        val oversizedOut = java.io.ByteArrayOutputStream()
        assertThrows(TextFileReader.FileTooLargeException::class.java) {
            TextFileReader.writeUtf8Bounded(oversizedOut, "x".repeat(129), 128)
        }
        assertEquals(0, oversizedOut.size())
    }

    @Test
    fun writeUtf8BoundedRealFileSyncAndReadBackNonAsciiAnd500KbJson() {
        val tempDir = Files.createTempDirectory("ironiq_json_save_test").toFile()
        try {
            // 1. Non-ASCII UTF-8 (accents, CJK, emoji) real FileOutputStream + fd.sync() + read-back
            val unicodePayload = "{\"name\":\"Caffè Latte ☕ 拿铁\",\"kcal\":140,\"emoji\":\"🏋️‍♂️\"}"
            val unicodeFile = File(tempDir, "idgaf-state-unicode.json")
            val unicodeWritten = java.io.FileOutputStream(unicodeFile).use { fos ->
                val count = TextFileReader.writeUtf8Bounded(fos, unicodePayload)
                fos.flush()
                fos.fd.sync()
                count
            }
            val expectedUnicodeBytes = unicodePayload.toByteArray(Charsets.UTF_8).size
            assertEquals(expectedUnicodeBytes, unicodeWritten)
            assertEquals(expectedUnicodeBytes.toLong(), unicodeFile.length())
            TextFileReader.verifyWrittenByteCount(
                expectedBytes = expectedUnicodeBytes,
                writtenBytes = unicodeWritten,
                observedStatSize = unicodeFile.length(),
            )
            val unicodeReadBack = unicodeFile.inputStream().use {
                TextFileReader.readUtf8Bounded(it, TextFileReader.DEFAULT_MAX_BYTES)
            }
            assertEquals(unicodePayload, unicodeReadBack)

            // 2. Large ~500 KB JSON payload round-trip across multiple 16 KB chunks
            val entry = "{\"exercise\":\"Incline Dumbbell Press\",\"weightKg\":32.5,\"reps\":10},"
            val sb = StringBuilder(520_000)
            sb.append("{\"sessions\":[")
            while (sb.length < 500_000) {
                sb.append(entry)
            }
            sb.append("{\"done\":true}]}")
            val largePayload = sb.toString()
            val expectedLargeBytes = largePayload.toByteArray(Charsets.UTF_8).size
            assertTrue("Payload must exceed 500 KB", expectedLargeBytes > 500_000)

            val largeFile = File(tempDir, "idgaf-state-large.json")
            val largeWritten = java.io.FileOutputStream(largeFile).use { fos ->
                val count = TextFileReader.writeUtf8Bounded(fos, largePayload)
                fos.flush()
                fos.fd.sync()
                count
            }
            assertEquals(expectedLargeBytes, largeWritten)
            assertEquals(expectedLargeBytes.toLong(), largeFile.length())
            TextFileReader.verifyWrittenByteCount(
                expectedBytes = expectedLargeBytes,
                writtenBytes = largeWritten,
                observedStatSize = largeFile.length(),
            )
            val largeReadBack = largeFile.inputStream().use {
                TextFileReader.readUtf8Bounded(it, TextFileReader.DEFAULT_MAX_BYTES)
            }
            assertEquals(largePayload, largeReadBack)
        } finally {
            tempDir.deleteRecursively()
        }
    }

    @Test
    fun writeUtf8BoundedThrowsOnThreadInterrupt() {
        val out = java.io.ByteArrayOutputStream()
        Thread.currentThread().interrupt()
        try {
            assertThrows(InterruptedIOException::class.java) {
                TextFileReader.writeUtf8Bounded(out, "{\"a\":1}")
            }
        } finally {
            Thread.interrupted()
        }
    }

    @Test
    fun verifyWrittenByteCountAcceptsValidAndPipeAndRejectsZeroOrPartialWrites() {
        // Valid regular file
        TextFileReader.verifyWrittenByteCount(expectedBytes = 256, writtenBytes = 256, observedStatSize = 256L)
        // Valid pipe/virtual stream (statSize == -1L)
        TextFileReader.verifyWrittenByteCount(expectedBytes = 256, writtenBytes = 256, observedStatSize = -1L)
        // Valid fallback stream (observedStatSize == null)
        TextFileReader.verifyWrittenByteCount(expectedBytes = 256, writtenBytes = 256, observedStatSize = null)

        // Empty expected bytes rejected
        assertThrows(TextFileReader.EmptyWriteException::class.java) {
            TextFileReader.verifyWrittenByteCount(expectedBytes = 0, writtenBytes = 0)
        }
        // 0 bytes written rejected
        assertThrows(TextFileReader.EmptyWriteException::class.java) {
            TextFileReader.verifyWrittenByteCount(expectedBytes = 128, writtenBytes = 0)
        }
        // Partial write rejected
        assertThrows(TextFileReader.EmptyWriteException::class.java) {
            TextFileReader.verifyWrittenByteCount(expectedBytes = 128, writtenBytes = 64)
        }
        // Regular file reporting 0 statSize after write rejected
        assertThrows(TextFileReader.EmptyWriteException::class.java) {
            TextFileReader.verifyWrittenByteCount(expectedBytes = 128, writtenBytes = 128, observedStatSize = 0L)
        }
        // Truncated regular file (0 < statSize < expectedBytes, e.g. ENOSPC/quota) rejected
        assertThrows(TextFileReader.EmptyWriteException::class.java) {
            TextFileReader.verifyWrittenByteCount(expectedBytes = 128, writtenBytes = 128, observedStatSize = 64L)
        }
    }

    @Test
    fun overwriteLargerFileWithSmallerJsonTruncatesTrailingBytes() {
        val tempDir = Files.createTempDirectory("ironiq_overwrite_test").toFile()
        try {
            val target = File(tempDir, "export.json")
            val initialLarger = "{\"data\":\"" + "A".repeat(2048) + "\"}"
            target.writeText(initialLarger, Charsets.UTF_8)
            assertTrue(target.length() > 2000L)

            val smallerReplacement = "{\"ok\":true}"
            val expectedBytes = smallerReplacement.toByteArray(Charsets.UTF_8).size
            java.io.RandomAccessFile(target, "rw").use { raf ->
                val out = java.io.FileOutputStream(raf.fd)
                val written = TextFileReader.writeUtf8Bounded(out, smallerReplacement)
                out.channel.truncate(written.toLong())
                out.flush()
                raf.fd.sync()
                assertEquals(expectedBytes, written)
            }
            assertEquals(expectedBytes.toLong(), target.length())
            assertEquals(smallerReplacement, target.readText(Charsets.UTF_8))
        } finally {
            tempDir.deleteRecursively()
        }
    }

    @Test
    fun sweepPendingSaveFilesRemovesStaleAndPreservesActiveAndUnrelated() {
        val tempDir = Files.createTempDirectory("ironiq_pending_save_sweep").toFile()
        try {
            val stale = File(tempDir, "${TextFileReader.SAVE_PENDING_PREFIX}old.tmp").apply { writeText("old") }
            val active = File(tempDir, "${TextFileReader.SAVE_PENDING_PREFIX}active.tmp").apply { writeText("keep") }
            val unrelated = File(tempDir, "other.tmp").apply { writeText("other") }

            TextFileReader.sweepPendingSaveFiles(tempDir, keepFileName = active.name)

            assertFalse(stale.exists())
            assertTrue(active.exists())
            assertTrue(unrelated.exists())

            TextFileReader.sweepPendingSaveFiles(tempDir)
            assertFalse(active.exists())
            assertTrue(unrelated.exists())
        } finally {
            tempDir.deleteRecursively()
        }
    }
}
