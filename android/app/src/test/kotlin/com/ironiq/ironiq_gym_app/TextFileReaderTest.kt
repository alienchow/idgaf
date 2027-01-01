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
}
