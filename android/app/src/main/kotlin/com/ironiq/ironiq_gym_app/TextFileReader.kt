package com.ironiq.ironiq_gym_app

import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.io.InputStream
import java.io.InterruptedIOException

/**
 * Pure-Kotlin helper for bounded UTF-8 text file reading, bounded QR image
 * copying, and argument sanitization for the native Android Storage Access
 * Framework file picker.
 */
object TextFileReader {
    const val CHANNEL_NAME = "com.ironiq.ironiq_gym_app/files"
    const val METHOD_PICK_TEXT_FILE = "pickTextFile"
    const val METHOD_PICK_IMAGE_FILE = "pickImageFile"
    const val MIN_MAX_BYTES = 1
    const val DEFAULT_MAX_BYTES = 5 * 1024 * 1024 // 5 MiB (matches AppStateSnapshot.maxImportBytes)
    const val MAX_ALLOWED_BYTES = 10 * 1024 * 1024 // 10 MiB
    const val DEFAULT_IMAGE_MAX_BYTES = 15 * 1024 * 1024 // 15 MiB for high-res QR photos
    const val MAX_IMAGE_ALLOWED_BYTES = 25 * 1024 * 1024 // 25 MiB
    private const val MAX_MIME_TYPES = 16
    private const val MAX_DISPLAY_NAME_LENGTH = 255
    private const val READ_BUFFER_SIZE = 8192

    private val MIME_TYPE_REGEX = Regex("^(\\*|[a-zA-Z0-9.+_-]+)/(\\*|[a-zA-Z0-9.+_-]+)$")

    class FileTooLargeException(val maxBytes: Int) :
        IOException("Selected file exceeds the ${formatByteLimit(maxBytes)} limit.")

    fun clampMaxBytes(raw: Any?): Int {
        val parsed = when (raw) {
            is Int -> raw
            is Long -> raw.coerceIn(MIN_MAX_BYTES.toLong(), MAX_ALLOWED_BYTES.toLong()).toInt()
            is Number -> raw.toLong().coerceIn(MIN_MAX_BYTES.toLong(), MAX_ALLOWED_BYTES.toLong()).toInt()
            else -> DEFAULT_MAX_BYTES
        }
        return parsed.coerceIn(MIN_MAX_BYTES, MAX_ALLOWED_BYTES)
    }

    fun clampImageMaxBytes(raw: Any?): Int {
        val parsed = when (raw) {
            is Int -> raw
            is Long -> raw.coerceIn(MIN_MAX_BYTES.toLong(), MAX_IMAGE_ALLOWED_BYTES.toLong()).toInt()
            is Number -> raw.toLong().coerceIn(MIN_MAX_BYTES.toLong(), MAX_IMAGE_ALLOWED_BYTES.toLong()).toInt()
            else -> DEFAULT_IMAGE_MAX_BYTES
        }
        return parsed.coerceIn(MIN_MAX_BYTES, MAX_IMAGE_ALLOWED_BYTES)
    }

    /**
     * Copies at most [maxBytes] bytes from [input] into [target]. Throws
     * [FileTooLargeException] and removes [target] if the stream exceeds [maxBytes].
     */
    fun copyBoundedToFile(input: InputStream, target: File, maxBytes: Int) {
        val limit = clampImageMaxBytes(maxBytes)
        val buffer = ByteArray(READ_BUFFER_SIZE)
        var total = 0
        try {
            FileOutputStream(target).use { out ->
                while (true) {
                    if (Thread.currentThread().isInterrupted) {
                        throw InterruptedIOException("Image copy interrupted.")
                    }
                    val read = input.read(buffer)
                    if (read == -1) break
                    total += read
                    if (total > limit) {
                        throw FileTooLargeException(limit)
                    }
                    out.write(buffer, 0, read)
                }
            }
        } catch (e: Exception) {
            target.delete()
            throw e
        }
    }

    fun sanitizeMimeTypes(raw: Any?): List<String> {
        if (raw !is List<*>) return emptyList()
        val seen = LinkedHashSet<String>()
        for (item in raw) {
            if (seen.size >= MAX_MIME_TYPES) break
            val candidate = (item as? String)?.trim() ?: continue
            if (candidate.isEmpty() || candidate.length > 128) continue
            if (MIME_TYPE_REGEX.matches(candidate)) {
                seen.add(candidate)
            }
        }
        return seen.toList()
    }

    fun sanitizeDisplayName(raw: String?, fallback: String = "selected_file"): String {
        val cleaned = (raw ?: "")
            .replace('\u0000', '_')
            .substringAfterLast('/')
            .substringAfterLast('\\')
            .trim()
        if (cleaned.isEmpty()) return fallback
        return if (cleaned.length > MAX_DISPLAY_NAME_LENGTH) {
            cleaned.substring(0, MAX_DISPLAY_NAME_LENGTH)
        } else {
            cleaned
        }
    }

    fun stripUtf8Bom(text: String): String {
        return if (text.isNotEmpty() && text[0] == '\uFEFF') {
            text.substring(1)
        } else {
            text
        }
    }

    fun formatByteLimit(maxBytes: Int): String {
        return when {
            maxBytes >= 1024 * 1024 -> {
                val mb = (maxBytes + 524_288) / (1024 * 1024)
                "$mb MB"
            }
            maxBytes >= 1024 -> {
                val kb = (maxBytes + 512) / 1024
                "$kb KB"
            }
            else -> "$maxBytes bytes"
        }
    }

    /**
     * Reads UTF-8 text from [input] using a streaming byte cap so oversized
     * documents fail fast with [FileTooLargeException] instead of causing OOM.
     */
    @Throws(IOException::class)
    fun readUtf8Bounded(input: InputStream, maxBytes: Int): String {
        val cap = maxBytes.coerceIn(MIN_MAX_BYTES, MAX_ALLOWED_BYTES)
        val out = ByteArrayOutputStream(minOf(cap, READ_BUFFER_SIZE))
        val buffer = ByteArray(READ_BUFFER_SIZE)
        var totalRead = 0L

        while (true) {
            if (Thread.currentThread().isInterrupted) {
                throw InterruptedIOException("File read cancelled")
            }
            val read = input.read(buffer)
            if (read == -1) break
            totalRead += read
            if (totalRead > cap) {
                throw FileTooLargeException(cap)
            }
            out.write(buffer, 0, read)
        }

        return stripUtf8Bom(out.toString(Charsets.UTF_8.name()))
    }
}
