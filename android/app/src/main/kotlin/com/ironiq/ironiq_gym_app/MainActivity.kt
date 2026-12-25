package com.ironiq.ironiq_gym_app

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.ContentResolver
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException

class MainActivity : FlutterActivity() {
    companion object {
        private const val REQUEST_CODE_PICK_TEXT_FILE = 41021
    }

    private data class DocumentMetadata(
        val displayName: String,
        val reportedSizeBytes: Long?,
    )

    private var agentChannel: MethodChannel? = null
    private var filesChannel: MethodChannel? = null
    private var pendingFileResult: MethodChannel.Result? = null
    private var pendingMaxBytes: Int = TextFileReader.DEFAULT_MAX_BYTES
    private val fileIoExecutor: ExecutorService = Executors.newSingleThreadExecutor()

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (savedInstanceState == null) {
            handleIncomingDeepLink(intent)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIncomingDeepLink(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            AgentIntentValidator.CHANNEL_NAME,
        )
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "drainPendingAgentCommands" -> {
                    result.success(AgentCommandBus.markDartReadyAndDrain())
                }
                "getInitialAgentCommand" -> {
                    val all = AgentCommandBus.markDartReadyAndDrain()
                    result.success(all.firstOrNull())
                }
                else -> result.notImplemented()
            }
        }
        agentChannel = channel
        AgentCommandBus.attach(this)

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
                else -> result.notImplemented()
            }
        }
        filesChannel = fileChannel
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        AgentCommandBus.detach(this)
        agentChannel?.setMethodCallHandler(null)
        agentChannel = null
        filesChannel?.setMethodCallHandler(null)
        filesChannel = null
        pendingFileResult = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onDestroy() {
        pendingFileResult = null
        fileIoExecutor.shutdownNow()
        super.onDestroy()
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
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(intent, REQUEST_CODE_PICK_TEXT_FILE)
        } catch (_: ActivityNotFoundException) {
            resolvePendingFileResult(result) {
                it.error(
                    "PICKER_UNAVAILABLE",
                    "No document picker is available on this device.",
                    null,
                )
            }
        } catch (e: SecurityException) {
            resolvePendingFileResult(result) {
                it.error(
                    "PICKER_ERROR",
                    e.message ?: "Unable to open document picker.",
                    null,
                )
            }
        } catch (e: Exception) {
            resolvePendingFileResult(result) {
                it.error(
                    "PICKER_ERROR",
                    e.message ?: "Unable to open document picker.",
                    null,
                )
            }
        }
    }

    @Deprecated("Deprecated in Android API; FlutterActivity still routes SAF results here")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != REQUEST_CODE_PICK_TEXT_FILE) {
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

        val maxBytes = pendingMaxBytes
        val resolver = applicationContext.contentResolver
        try {
            fileIoExecutor.execute {
                try {
                    val metadata = queryDocumentMetadata(resolver, uri)
                    val reportedSize = metadata.reportedSizeBytes
                    if (reportedSize != null && reportedSize > maxBytes.toLong()) {
                        throw TextFileReader.FileTooLargeException(maxBytes)
                    }
                    val content = resolver.openInputStream(uri)?.use { stream ->
                        TextFileReader.readUtf8Bounded(stream, maxBytes)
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
                } catch (e: TextFileReader.FileTooLargeException) {
                    resolvePendingFileResult(callback) {
                        it.error(
                            "FILE_TOO_LARGE",
                            e.message ?: "Selected file exceeds the maximum allowed size.",
                            null,
                        )
                    }
                } catch (e: Exception) {
                    resolvePendingFileResult(callback) {
                        it.error(
                            "READ_ERROR",
                            e.message ?: "Failed to read the selected file.",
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

    private fun resolvePendingFileResult(
        expected: MethodChannel.Result,
        block: (MethodChannel.Result) -> Unit,
    ) {
        runOnUiThread {
            if (pendingFileResult !== expected) return@runOnUiThread
            pendingFileResult = null
            if (!isDestroyed && !isFinishing && filesChannel != null) {
                block(expected)
            }
        }
    }

    internal fun deliverAgentPayload(payload: Any) {
        runOnUiThread {
            val channel = agentChannel
            if (channel == null) {
                AgentCommandBus.requeueFront(payload)
                return@runOnUiThread
            }
            val callback = object : MethodChannel.Result {
                override fun success(result: Any?) = Unit
                override fun error(errorCode: String, errorMessage: String?, errorDetails: Any?) = Unit
                override fun notImplemented() {
                    AgentCommandBus.requeueFront(payload)
                }
            }
            when (payload) {
                is String -> channel.invokeMethod("handleDeepLink", payload, callback)
                is Map<*, *> -> channel.invokeMethod("handleIntentCommand", payload, callback)
            }
        }
    }

    /**
     * MainActivity is exported without signature permission for LAUNCHER / BROWSABLE
     * deep links, so it ONLY accepts validated `ACTION_VIEW` (`idgaf://agent/...`)
     * deep links. Signature-protected `ACTION_AGENT_COMMAND` broadcasts are handled
     * exclusively by [AgentIntentReceiver].
     */
    private fun handleIncomingDeepLink(incoming: Intent?) {
        if (incoming == null) return
        if (incoming.action != Intent.ACTION_VIEW) return
        val validUri = AgentIntentValidator.validateDeepLinkUri(incoming.dataString)
        if (validUri != null) {
            AgentCommandBus.dispatchOrQueue(validUri)
        }
    }
}
