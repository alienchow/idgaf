package com.ironiq.ironiq_gym_app

import android.Manifest
import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.ContentResolver
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import android.provider.OpenableColumns
import android.system.Os
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException

class MainActivity : FlutterActivity() {
    companion object {
        private const val REQUEST_CODE_PICK_TEXT_FILE = 41021
        private const val REQUEST_CODE_PICK_IMAGE_FILE = 41022
        private const val REQUEST_CODE_POST_NOTIFICATIONS = 41023
        private const val REQUEST_CODE_SAVE_TEXT_FILE = 41024
    }

    private data class DocumentMetadata(
        val displayName: String,
        val reportedSizeBytes: Long?,
    )

    private var filesChannel: MethodChannel? = null
    private var supplementsChannel: MethodChannel? = null
    private var pendingFileResult: MethodChannel.Result? = null
    private var pendingNotificationPermissionResult: MethodChannel.Result? = null
    private var pendingMaxBytes: Int = TextFileReader.DEFAULT_MAX_BYTES
    private var pendingSaveContent: String? = null
    private var pendingSaveFileName: String = "idgaf-export.json"
    private val fileIoExecutor: ExecutorService = Executors.newSingleThreadExecutor()

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val cacheDir = applicationContext.cacheDir
        runCacheCleanupAsync { TextFileReader.sweepQrCacheFiles(cacheDir) }
        val fileChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            TextFileReader.CHANNEL_NAME,
        )
        fileChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                TextFileReader.METHOD_PICK_TEXT_FILE -> {
                    val mimeTypes = TextFileReader.sanitizeMimeTypes(call.argument<Any?>("mimeTypes"))
                    val maxBytes = TextFileReader.clampMaxBytes(call.argument<Any?>("maxBytes"))
                    launchTextFilePicker(mimeTypes, maxBytes, result)
                }
                TextFileReader.METHOD_PICK_IMAGE_FILE -> {
                    val maxBytes = TextFileReader.clampImageMaxBytes(call.argument<Any?>("maxBytes"))
                    launchImageFilePicker(maxBytes, result)
                }
                TextFileReader.METHOD_SAVE_TEXT_FILE -> {
                    val fileName = TextFileReader.sanitizeDisplayName(
                        call.argument<Any?>("fileName") as? String,
                        fallback = "idgaf-export.json",
                    )
                    val content = call.argument<Any?>("content") as? String
                    val mimeType = TextFileReader.sanitizeMimeType(
                        call.argument<Any?>("mimeType") as? String,
                        fallback = "application/json",
                    )
                    if (content == null) {
                        result.error("INVALID_ARGS", "Missing file content to save.", null)
                    } else {
                        launchTextFileSaver(fileName, content, mimeType, result)
                    }
                }
                else -> result.notImplemented()
            }
        }
        filesChannel = fileChannel

        val suppChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            SupplementReminderLogic.CHANNEL_NAME,
        )
        suppChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                SupplementReminderLogic.METHOD_REQUEST_PERMISSION -> {
                    requestNotificationPermission(result)
                }
                SupplementReminderLogic.METHOD_SYNC_REMINDERS -> {
                    SupplementReminderManager.syncReminders(
                        context = applicationContext,
                        rawReminders = call.argument<Any?>("reminders"),
                        rawTakenTodayMap = call.argument<Any?>("takenTodayMap"),
                        rawTodayDateKey = call.argument<Any?>("todayDateKey") as? String,
                    )
                    result.success(true)
                }
                SupplementReminderLogic.METHOD_MARK_TAKEN_LOCAL -> {
                    val ok = SupplementReminderManager.markTakenLocal(
                        context = applicationContext,
                        rawSupplementId = call.argument<Any?>("supplementId") as? String,
                        rawDateKey = call.argument<Any?>("dateKey") as? String,
                        taken = (call.argument<Any?>("taken") as? Boolean) ?: false,
                    )
                    result.success(ok)
                }
                SupplementReminderLogic.METHOD_DRAIN_PENDING_COMPLETIONS -> {
                    val completions = SupplementReminderManager.drainPendingCompletions(
                        applicationContext,
                    )
                    result.success(completions)
                }
                SupplementReminderLogic.METHOD_SEND_TEST_NOTIFICATION -> {
                    val posted = SupplementReminderManager.sendTestNotification(
                        context = applicationContext,
                        rawSupplementId = call.argument<Any?>("supplementId") as? String,
                        rawName = call.argument<Any?>("name") as? String,
                        rawDoseLabel = call.argument<Any?>("doseLabel") as? String,
                        rawDateKey = call.argument<Any?>("dateKey") as? String,
                    )
                    result.success(posted)
                }
                else -> result.notImplemented()
            }
        }
        supplementsChannel = suppChannel
        SupplementReminderManager.setLiveMarkTakenListener { supplementId, dateKey, takenAtIso, slotKey ->
            runOnUiThread {
                if (!isDestroyed && !isFinishing) {
                    val payload = buildMap<String, String> {
                        put("supplementId", supplementId)
                        put("dateKey", dateKey)
                        put("takenAtIso", takenAtIso)
                        if (slotKey.isNotEmpty()) {
                            put("slotKey", slotKey)
                        }
                    }
                    supplementsChannel?.invokeMethod(
                        SupplementReminderLogic.CALLBACK_ON_MARKED_TAKEN,
                        payload,
                    )
                }
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        filesChannel?.setMethodCallHandler(null)
        filesChannel = null
        supplementsChannel?.setMethodCallHandler(null)
        supplementsChannel = null
        SupplementReminderManager.setLiveMarkTakenListener(null)
        pendingFileResult = null
        pendingSaveContent = null
        pendingNotificationPermissionResult = null
        val cacheDir = applicationContext.cacheDir
        runCacheCleanupAsync { TextFileReader.sweepQrCacheFiles(cacheDir) }
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onDestroy() {
        pendingFileResult = null
        pendingSaveContent = null
        pendingNotificationPermissionResult = null
        SupplementReminderManager.setLiveMarkTakenListener(null)
        fileIoExecutor.shutdownNow()
        val cacheDir = applicationContext.cacheDir
        runCacheCleanupAsync { TextFileReader.sweepQrCacheFiles(cacheDir) }
        super.onDestroy()
    }

    private fun requestNotificationPermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            result.success(true)
            return
        }
        if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            result.success(true)
            return
        }
        if (pendingNotificationPermissionResult != null) {
            result.error(
                "PERMISSION_BUSY",
                "A notification permission request is already in progress.",
                null,
            )
            return
        }
        pendingNotificationPermissionResult = result
        try {
            requestPermissions(
                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                REQUEST_CODE_POST_NOTIFICATIONS,
            )
        } catch (_: Exception) {
            pendingNotificationPermissionResult = null
            result.success(false)
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        if (requestCode == REQUEST_CODE_POST_NOTIFICATIONS) {
            val callback = pendingNotificationPermissionResult
            pendingNotificationPermissionResult = null
            if (callback != null && !isDestroyed && !isFinishing && supplementsChannel != null) {
                val granted = grantResults.isNotEmpty() &&
                    grantResults[0] == PackageManager.PERMISSION_GRANTED
                callback.success(granted)
            }
            return
        }
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    private fun launchTextFilePicker(
        mimeTypes: List<String>,
        maxBytes: Int,
        result: MethodChannel.Result,
    ) {
        if (pendingFileResult != null) {
            result.error("PICKER_BUSY", "A file picker request is already in progress.", null)
            return
        }

        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            // Always use "*/*" as primary type alongside broad EXTRA_MIME_TYPES
            // so Android file managers never grey out .csv files.
            type = "*/*"
            if (mimeTypes.isNotEmpty()) {
                putExtra(Intent.EXTRA_MIME_TYPES, mimeTypes.toTypedArray())
            }
        }

        pendingFileResult = result
        pendingMaxBytes = maxBytes
        launchPickerIntent(intent, REQUEST_CODE_PICK_TEXT_FILE, result)
    }

    private fun launchImageFilePicker(
        maxBytes: Int,
        result: MethodChannel.Result,
    ) {
        if (pendingFileResult != null) {
            result.error("PICKER_BUSY", "A file picker request is already in progress.", null)
            return
        }

        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "image/*"
            putExtra(
                Intent.EXTRA_MIME_TYPES,
                arrayOf(
                    "image/png",
                    "image/jpeg",
                    "image/webp",
                    "image/heic",
                    "image/heif",
                    "image/bmp",
                ),
            )
        }

        pendingFileResult = result
        pendingMaxBytes = maxBytes
        launchPickerIntent(intent, REQUEST_CODE_PICK_IMAGE_FILE, result)
    }

    private fun launchTextFileSaver(
        fileName: String,
        content: String,
        mimeType: String,
        result: MethodChannel.Result,
    ) {
        if (pendingFileResult != null) {
            result.error("PICKER_BUSY", "A file picker request is already in progress.", null)
            return
        }
        val byteLen = content.toByteArray(Charsets.UTF_8).size
        if (byteLen > TextFileReader.MAX_ALLOWED_BYTES) {
            result.error(
                "FILE_TOO_LARGE",
                "File content exceeds the ${TextFileReader.formatByteLimit(TextFileReader.MAX_ALLOWED_BYTES)} limit.",
                null,
            )
            return
        }

        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = mimeType
            putExtra(Intent.EXTRA_TITLE, fileName)
        }

        pendingFileResult = result
        pendingSaveContent = content
        pendingSaveFileName = fileName
        launchPickerIntent(intent, REQUEST_CODE_SAVE_TEXT_FILE, result)
    }

    private fun launchPickerIntent(
        intent: Intent,
        requestCode: Int,
        result: MethodChannel.Result,
    ) {
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(intent, requestCode)
        } catch (_: ActivityNotFoundException) {
            resolvePendingFileResult(result) {
                it.error(
                    "PICKER_UNAVAILABLE",
                    "No document picker is available on this device.",
                    null,
                )
            }
        } catch (_: SecurityException) {
            resolvePendingFileResult(result) {
                it.error(
                    "PICKER_ERROR",
                    "Unable to open document picker due to permission restrictions.",
                    null,
                )
            }
        } catch (_: Exception) {
            resolvePendingFileResult(result) {
                it.error(
                    "PICKER_ERROR",
                    "Unable to open document picker.",
                    null,
                )
            }
        }
    }

    @Deprecated("Deprecated in Android API; FlutterActivity still routes SAF results here")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != REQUEST_CODE_PICK_TEXT_FILE &&
            requestCode != REQUEST_CODE_PICK_IMAGE_FILE &&
            requestCode != REQUEST_CODE_SAVE_TEXT_FILE
        ) {
            @Suppress("DEPRECATION")
            super.onActivityResult(requestCode, resultCode, data)
            return
        }

        val callback = pendingFileResult ?: return

        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            resolvePendingFileResult(callback) { it.success(null) }
            return
        }

        if (!ContentResolver.SCHEME_CONTENT.equals(uri.scheme, ignoreCase = true)) {
            resolvePendingFileResult(callback) {
                it.error("READ_ERROR", "Unsupported file source.", null)
            }
            return
        }

        if (requestCode == REQUEST_CODE_SAVE_TEXT_FILE) {
            val contentToSave = pendingSaveContent
            val fallbackName = pendingSaveFileName
            if (contentToSave == null) {
                resolvePendingFileResult(callback) {
                    it.error("WRITE_ERROR", "Missing file content to save.", null)
                }
                return
            }
            val resolver = applicationContext.contentResolver
            val appDataDir = applicationContext.applicationInfo.dataDir
            try {
                fileIoExecutor.execute {
                    try {
                        val afd = try {
                            resolver.openAssetFileDescriptor(uri, "wt")
                        } catch (_: Exception) {
                            resolver.openAssetFileDescriptor(uri, "w")
                        }
                        val wrote = afd?.use { descriptor ->
                            verifySafeExternalFd(descriptor.parcelFileDescriptor.fd, appDataDir)
                            descriptor.createOutputStream().use { out ->
                                TextFileReader.writeUtf8Bounded(out, contentToSave)
                            }
                            true
                        } ?: false
                        if (!wrote) {
                            resolvePendingFileResult(callback) {
                                it.error("WRITE_ERROR", "Unable to open destination file for writing.", null)
                            }
                            return@execute
                        }
                        val savedName = queryDocumentMetadata(resolver, uri).displayName
                            .ifBlank { fallbackName }
                        resolvePendingFileResult(callback) {
                            it.success(mapOf("fileName" to savedName))
                        }
                    } catch (e: TextFileReader.FileTooLargeException) {
                        resolvePendingFileResult(callback) {
                            it.error(
                                "FILE_TOO_LARGE",
                                e.message ?: "File content exceeds the maximum allowed size.",
                                null,
                            )
                        }
                    } catch (_: Exception) {
                        resolvePendingFileResult(callback) {
                            it.error("WRITE_ERROR", "Failed to save the JSON file.", null)
                        }
                    }
                }
            } catch (_: RejectedExecutionException) {
                resolvePendingFileResult(callback) {
                    it.error("PICKER_CANCELLED", "File save was interrupted.", null)
                }
            }
            return
        }

        val maxBytes = pendingMaxBytes
        val resolver = applicationContext.contentResolver
        val cacheDir = applicationContext.cacheDir
        val appDataDir = applicationContext.applicationInfo.dataDir
        val isImage = requestCode == REQUEST_CODE_PICK_IMAGE_FILE
        try {
            fileIoExecutor.execute {
                var createdTempFile: File? = null
                try {
                    val metadata = queryDocumentMetadata(resolver, uri)
                    val reportedSize = metadata.reportedSizeBytes
                    if (reportedSize != null && reportedSize > maxBytes.toLong()) {
                        throw TextFileReader.FileTooLargeException(maxBytes)
                    }
                    if (isImage) {
                        TextFileReader.sweepQrCacheFiles(cacheDir)

                        val ext = TextFileReader.sanitizeImageExtension(metadata.displayName)
                        val tempFile = File.createTempFile(
                            TextFileReader.QR_CACHE_PREFIX,
                            ".$ext",
                            cacheDir,
                        )
                        createdTempFile = tempFile
                        if (tempFile.canonicalFile.parentFile != cacheDir.canonicalFile) {
                            tempFile.delete()
                            throw SecurityException("Invalid cache file destination.")
                        }

                        val opened = resolver.openAssetFileDescriptor(uri, "r")?.use { afd ->
                            verifySafeExternalFd(afd.parcelFileDescriptor.fd, appDataDir)
                            afd.createInputStream().use { stream ->
                                TextFileReader.copyBoundedToFile(stream, tempFile, maxBytes)
                            }
                            true
                        } ?: false
                        if (!opened) {
                            tempFile.delete()
                            resolvePendingFileResult(callback) {
                                it.error("READ_ERROR", "Unable to open the selected image.", null)
                            }
                            return@execute
                        }

                        // Validate raster dimensions off the UI thread before passing to
                        // mobile_scanner to prevent non-image crashes and decompression bombs.
                        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                        BitmapFactory.decodeFile(tempFile.absolutePath, bounds)
                        TextFileReader.validateImageDimensions(bounds.outWidth, bounds.outHeight)

                        resolvePendingFileResult(
                            expected = callback,
                            onDropped = { runCacheCleanupAsync { tempFile.delete() } },
                        ) {
                            it.success(
                                mapOf(
                                    "fileName" to metadata.displayName,
                                    "filePath" to tempFile.absolutePath,
                                ),
                            )
                        }
                    } else {
                        val content = resolver.openAssetFileDescriptor(uri, "r")?.use { afd ->
                            verifySafeExternalFd(afd.parcelFileDescriptor.fd, appDataDir)
                            afd.createInputStream().use { stream ->
                                TextFileReader.readUtf8Bounded(stream, maxBytes)
                            }
                        }
                        if (content == null) {
                            resolvePendingFileResult(callback) {
                                it.error("READ_ERROR", "Unable to open the selected file.", null)
                            }
                            return@execute
                        }
                        resolvePendingFileResult(callback) {
                            it.success(
                                mapOf(
                                    "fileName" to metadata.displayName,
                                    "content" to content,
                                ),
                            )
                        }
                    }
                } catch (e: TextFileReader.FileTooLargeException) {
                    createdTempFile?.delete()
                    resolvePendingFileResult(callback) {
                        it.error(
                            "FILE_TOO_LARGE",
                            e.message ?: "Selected file exceeds the maximum allowed size.",
                            null,
                        )
                    }
                } catch (e: TextFileReader.InvalidImageException) {
                    createdTempFile?.delete()
                    resolvePendingFileResult(callback) {
                        it.error(
                            "READ_ERROR",
                            e.message ?: "Selected file is not a supported image.",
                            null,
                        )
                    }
                } catch (_: Exception) {
                    createdTempFile?.delete()
                    resolvePendingFileResult(callback) {
                        it.error(
                            "READ_ERROR",
                            if (isImage) {
                                "Failed to read the selected image."
                            } else {
                                "Failed to read the selected file."
                            },
                            null,
                        )
                    }
                }
            }
        } catch (_: RejectedExecutionException) {
            resolvePendingFileResult(callback) {
                it.error("PICKER_CANCELLED", "File picker was interrupted.", null)
            }
        }
    }

    private fun queryDocumentMetadata(resolver: ContentResolver, uri: Uri): DocumentMetadata {
        var queriedName: String? = null
        var reportedSize: Long? = null
        try {
            resolver.query(
                uri,
                arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE),
                null,
                null,
                null,
            )?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val nameIdx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (nameIdx >= 0 && !cursor.isNull(nameIdx)) {
                        queriedName = cursor.getString(nameIdx)
                    }
                    val sizeIdx = cursor.getColumnIndex(OpenableColumns.SIZE)
                    if (sizeIdx >= 0 && !cursor.isNull(sizeIdx)) {
                        val size = cursor.getLong(sizeIdx)
                        if (size >= 0L) {
                            reportedSize = size
                        }
                    }
                }
            }
        } catch (_: Exception) {
            // Fall back to URI segment and streaming cap if provider rejects metadata query.
        }
        return DocumentMetadata(
            displayName = TextFileReader.sanitizeDisplayName(queriedName ?: uri.lastPathSegment),
            reportedSizeBytes = reportedSize,
        )
    }

    private fun runCacheCleanupAsync(action: () -> Unit) {
        if (!fileIoExecutor.isShutdown) {
            try {
                fileIoExecutor.execute(action)
                return
            } catch (_: RejectedExecutionException) {
                // Fall through to daemon cleanup thread during teardown.
            }
        }
        Thread(action, "ironiq-cache-cleanup").apply {
            isDaemon = true
        }.start()
    }

    private fun verifySafeExternalFd(fd: Int, appDataDir: String?) {
        val target = try {
            Os.readlink("/proc/self/fd/$fd")
        } catch (_: Exception) {
            null
        }
        if (!TextFileReader.isSafeExternalFdTarget(target, appDataDir)) {
            throw SecurityException("Blocked private app file descriptor.")
        }
    }

    private fun resolvePendingFileResult(
        expected: MethodChannel.Result,
        onDropped: (() -> Unit)? = null,
        block: (MethodChannel.Result) -> Unit,
    ) {
        runOnUiThread {
            if (pendingFileResult !== expected) {
                onDropped?.invoke()
                return@runOnUiThread
            }
            pendingFileResult = null
            pendingSaveContent = null
            if (!isDestroyed && !isFinishing && filesChannel != null) {
                block(expected)
            } else {
                onDropped?.invoke()
            }
        }
    }
}
