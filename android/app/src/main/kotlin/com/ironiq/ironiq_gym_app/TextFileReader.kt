package com.ironiq.ironiq_gym_app

import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.io.InputStream
import java.io.InterruptedIOException
import java.io.OutputStream

/**
 * Pure-Kotlin helper for bounded UTF-8 text file reading/writing, bounded QR
 * image copying, and argument sanitization for the native Android Storage
 * Access Framework file picker.
 */
object TextFileReader {
    const val CHANNEL_NAME = "com.ironiq.ironiq_gym_app/files"
    const val METHOD_PICK_TEXT_FILE = "pickTextFile"
    const val METHOD_PICK_IMAGE_FILE = "pickImageFile"
    const val METHOD_SAVE_TEXT_FILE = "saveTextFile"
    const val QR_CACHE_PREFIX = "qr_import_"
    const val SAVE_PENDING_PREFIX = "save_pending_"
    const val MIN_MAX_BYTES = 1
    const val DEFAULT_MAX_BYTES = 5 * 1024 * 1024 // 5 MiB (matches AppStateSnapshot.maxImportBytes)
    const val MAX_ALLOWED_BYTES = 10 * 1024 * 1024 // 10 MiB
    const val DEFAULT_IMAGE_MAX_BYTES = 15 * 1024 * 1024 // 15 MiB for high-res QR photos
    const val MAX_IMAGE_ALLOWED_BYTES = 25 * 1024 * 1024 // 25 MiB
    const val MAX_IMAGE_DIMENSION_PX = 12_000
    const val MAX_IMAGE_PIXELS = 64_000_000L // 64 MP ceiling (allows 48-64 MP photos, blocks 400 MP bombs)
    private const val MAX_MIME_TYPES = 16
    private const val MAX_DISPLAY_NAME_LENGTH = 255
    private const val READ_BUFFER_SIZE = 8192

    private val MIME_TYPE_REGEX = Regex("^(\\*|[a-zA-Z0-9.+_-]+)/(\\*|[a-zA-Z0-9.+_-]+)$")
    private val UNSAFE_DISPLAY_CHARS_REGEX =
        Regex("[\\u0000-\\u001F\\u007F\\u202A-\\u202E\\u2066-\\u2069\\u200E\\u200F\\u061C]")
    private val ALLOWED_IMAGE_EXTENSIONS = setOf("png", "jpg", "jpeg", "webp", "heic", "heif", "bmp")

    class FileTooLargeException(val maxBytes: Int) :
        IOException("Selected file exceeds the ${formatByteLimit(maxBytes)} limit.")

    class InvalidImageException(message: String) : IOException(message)

    class EmptyWriteException(message: String) : IOException(message)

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
     * Checks that a `/proc/self/fd/<n>` symlink target from a SAF provider does
     * not point inside this app's private [appDataDir] (confused-deputy guard).
     * Allows non-filesystem descriptors such as `pipe:[...]` or `anon_inode:...`
     * and external storage paths.
     */
    fun isSafeExternalFdTarget(readlinkTarget: String?, appDataDir: String?): Boolean {
        val target = readlinkTarget?.trim() ?: return true
        val dataDir = appDataDir?.trim() ?: return true
        if (target.isEmpty() || dataDir.isEmpty()) return true
        if (!target.startsWith("/")) return true

        val normalizedDataDir = normalizeUnixPath(dataDir)
        val normalizedTarget = normalizeUnixPath(target)
        if (normalizedTarget == normalizedDataDir ||
            normalizedTarget.startsWith("$normalizedDataDir/")
        ) {
            return false
        }
        // Also guard the legacy /data/data/<pkg> alias for /data/user/0/<pkg> and vice versa.
        val altDataDir = when {
            normalizedDataDir.startsWith("/data/user/0/") ->
                "/data/data/" + normalizedDataDir.removePrefix("/data/user/0/")
            normalizedDataDir.startsWith("/data/data/") ->
                "/data/user/0/" + normalizedDataDir.removePrefix("/data/data/")
            else -> null
        }
        if (altDataDir != null &&
            (normalizedTarget == altDataDir || normalizedTarget.startsWith("$altDataDir/"))
        ) {
            return false
        }
        return true
    }

    private fun normalizeUnixPath(path: String): String {
        val parts = ArrayList<String>()
        for (segment in path.split('/')) {
            when (segment) {
                "", "." -> continue
                ".." -> if (parts.isNotEmpty()) parts.removeAt(parts.size - 1)
                else -> parts.add(segment)
            }
        }
        return "/" + parts.joinToString("/")
    }

    /**
     * Validates raster image dimensions decoded with `inJustDecodeBounds = true`
     * to reject non-image files and decompression bombs before ML Kit / UI-thread
     * bitmap decoding.
     */
    fun validateImageDimensions(width: Int, height: Int) {
        if (width <= 0 || height <= 0) {
            throw InvalidImageException("Selected file is not a supported image.")
        }
        if (width > MAX_IMAGE_DIMENSION_PX ||
            height > MAX_IMAGE_DIMENSION_PX ||
            width.toLong() * height.toLong() > MAX_IMAGE_PIXELS
        ) {
            throw InvalidImageException(
                "Selected image resolution is too large. Please crop closer to the QR code.",
            )
        }
    }

    /**
     * Returns an allowlisted raster image extension from [displayName], or `"img"`.
     */
    fun sanitizeImageExtension(displayName: String?): String {
        val safeName = sanitizeDisplayName(displayName, fallback = "")
        val dotIdx = safeName.lastIndexOf('.')
        if (dotIdx <= 0 || dotIdx == safeName.length - 1) return "img"
        val candidate = safeName.substring(dotIdx + 1).lowercase()
        return if (candidate in ALLOWED_IMAGE_EXTENSIONS) candidate else "img"
    }

    /**
     * Removes stale `qr_import_*` regular files in [cacheDir] while preserving
     * unrelated cache entries.
     */
    fun sweepQrCacheFiles(cacheDir: File) {
        cacheDir.listFiles { f ->
            f.isFile && f.name.startsWith(QR_CACHE_PREFIX)
        }?.forEach { it.delete() }
    }

    /**
     * Removes stale `save_pending_*` staged save files in [cacheDir],
     * optionally preserving [keepFileName] for an in-flight Activity recreation.
     */
    fun sweepPendingSaveFiles(cacheDir: File, keepFileName: String? = null) {
        cacheDir.listFiles { f ->
            f.isFile &&
                f.name.startsWith(SAVE_PENDING_PREFIX) &&
                (keepFileName == null || f.name != keepFileName)
        }?.forEach { it.delete() }
    }

    /**
     * Copies at most [maxBytes] bytes from [input] into [target]. Throws
     * [FileTooLargeException] and removes [target] if the stream exceeds [maxBytes]
     * or any failure/interruption occurs.
     */
    fun copyBoundedToFile(input: InputStream, target: File, maxBytes: Int) {
        val limit = clampImageMaxBytes(maxBytes)
        val buffer = ByteArray(READ_BUFFER_SIZE)
        var total = 0L
        var ok = false
        try {
            FileOutputStream(target).use { out ->
                while (true) {
                    if (Thread.currentThread().isInterrupted) {
                        throw InterruptedIOException("Image copy interrupted.")
                    }
                    val read = input.read(buffer)
                    if (read == -1) break
                    total += read
                    if (total > limit.toLong()) {
                        throw FileTooLargeException(limit)
                    }
                    out.write(buffer, 0, read)
                }
            }
            ok = true
        } finally {
            if (!ok) {
                target.delete()
            }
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
            .replace(UNSAFE_DISPLAY_CHARS_REGEX, "")
            .substringAfterLast('/')
            .substringAfterLast('\\')
            .trim()
        if (cleaned.isEmpty() || cleaned == "." || cleaned == "..") return fallback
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

    fun sanitizeMimeType(raw: String?, fallback: String = "application/json"): String {
        val candidate = raw?.trim() ?: return fallback
        if (candidate.isEmpty() || candidate.length > 128) return fallback
        if (candidate.contains('*')) return fallback
        return if (MIME_TYPE_REGEX.matches(candidate)) candidate else fallback
    }

    private const val WRITE_CHUNK_SIZE = 16 * 1024

    /**
     * Writes [text] as UTF-8 bytes into [output] in bounded chunks, enforcing
     * [maxBytes] so oversized exports fail fast with [FileTooLargeException].
     */
    @Throws(IOException::class)
    fun writeUtf8Bounded(
        output: OutputStream,
        text: String,
        maxBytes: Int = MAX_ALLOWED_BYTES,
    ): Int {
        val cap = maxBytes.coerceIn(MIN_MAX_BYTES, MAX_ALLOWED_BYTES)
        val bytes = text.toByteArray(Charsets.UTF_8)
        if (bytes.size > cap) {
            throw FileTooLargeException(cap)
        }
        var offset = 0
        while (offset < bytes.size) {
            if (Thread.currentThread().isInterrupted) {
                throw InterruptedIOException("File write cancelled.")
            }
            val len = minOf(WRITE_CHUNK_SIZE, bytes.size - offset)
            output.write(bytes, offset, len)
            offset += len
        }
        output.flush()
        return bytes.size
    }

    /**
     * Verifies that a completed SAF write actually persisted the expected
     * non-zero byte count and did not silently leave a 0-byte file on disk.
     * [observedStatSize] is optional (`ParcelFileDescriptor.statSize`, which is
     * `-1L` for pipes/virtual streams and `>= 0L` for regular seekable files).
     */
    @Throws(EmptyWriteException::class)
    fun verifyWrittenByteCount(
        expectedBytes: Int,
        writtenBytes: Int,
        observedStatSize: Long? = null,
    ) {
        if (expectedBytes <= 0) {
            throw EmptyWriteException("Cannot save an empty file.")
        }
        if (writtenBytes <= 0 || writtenBytes != expectedBytes) {
            throw EmptyWriteException(
                "Incomplete file write ($writtenBytes of $expectedBytes bytes written).",
            )
        }
        if (observedStatSize != null &&
            observedStatSize >= 0L &&
            observedStatSize < expectedBytes.toLong()
        ) {
            throw EmptyWriteException(
                "Destination file size ($observedStatSize bytes) is smaller than expected ($expectedBytes bytes). Please try saving to another folder.",
            )
        }
    }
}
