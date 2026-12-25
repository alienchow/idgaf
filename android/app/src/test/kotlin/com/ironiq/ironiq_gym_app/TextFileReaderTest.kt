package com.ironiq.ironiq_gym_app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Test
import java.io.ByteArrayInputStream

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
    fun sanitizeDisplayNameStripsPathsAndFallbacks() {
        assertEquals("FitNotes_Export.csv", TextFileReader.sanitizeDisplayName("primary:Download/FitNotes_Export.csv"))
        assertEquals("backup.json", TextFileReader.sanitizeDisplayName("C:\\Users\\test\\backup.json"))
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
}
