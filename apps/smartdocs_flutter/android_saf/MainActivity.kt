package com.freebangla.smartdocs

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.DocumentsContract
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicInteger

/**
 * Android Storage Access Framework (SAF) folder scanner for RAR SmartDocs.
 *
 * Uses ACTION_OPEN_DOCUMENT_TREE + DocumentsContract to recursively discover
 * supported images and PDFs inside any user-selected phone folder (Downloads,
 * Documents, WhatsApp Media, SD card) without MANAGE_EXTERNAL_STORAGE.
 * Files are staged by URI and streamed to Dart one at a time on demand.
 */
class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "com.freebangla.smartdocs/saf"
        private const val REQ_OPEN_TREE = 4107
        private const val MAX_DEPTH = 32
        private const val MAX_FILE_BYTES = 50L * 1024L * 1024L
        private const val MAX_BATCH_FILES = 500
        private const val MAX_BATCH_BYTES = 512L * 1024L * 1024L

        private val ALLOWED_EXT_MIME = mapOf(
            "pdf" to "application/pdf",
            "png" to "image/png",
            "jpg" to "image/jpeg",
            "jpeg" to "image/jpeg",
            "webp" to "image/webp",
            "vcf" to "text/vcard",
        )

        private val BLOCKED_SEGMENTS = setOf(
            "android",
            "windows",
            "program files",
            "program files (x86)",
            "programdata",
            "system volume information",
            "appdata",
            "recovery",
            "perflogs",
        )
    }

    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private val nextToken = AtomicInteger(1)
    private val stagedTrees = ConcurrentHashMap<String, MutableList<Uri?>>()
    private var pendingResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "pickTree" -> startPickTree(result)
                "readTreeFile" -> {
                    val token = call.argument<String>("token") ?: ""
                    val index = call.argument<Int>("index") ?: -1
                    readTreeFile(token, index, result)
                }
                "clearTree" -> {
                    val token = call.argument<String>("token") ?: ""
                    stagedTrees.remove(token)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun startPickTree(result: MethodChannel.Result) {
        if (pendingResult != null) {
            result.error("BUSY", "Another folder picker is already open.", null)
            return
        }
        pendingResult = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            addFlags(Intent.FLAG_GRANT_PREFIX_URI_PERMISSION)
        }
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(intent, REQ_OPEN_TREE)
        } catch (e: Exception) {
            pendingResult = null
            result.error("UNAVAILABLE", e.message ?: "Unable to open folder picker", null)
        }
    }

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != REQ_OPEN_TREE) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val callback = pendingResult ?: return
        pendingResult = null
        val treeUri = if (resultCode == Activity.RESULT_OK) data?.data else null
        if (treeUri == null) {
            callback.success(null)
            return
        }
        executor.execute {
            try {
                val payload = scanDocumentTree(treeUri)
                mainHandler.post { callback.success(payload) }
            } catch (e: Exception) {
                mainHandler.post { callback.error("SCAN_FAILED", e.message ?: "Folder scan failed", null) }
            }
        }
    }

    private fun isBlocked(name: String): Boolean {
        val trimmed = name.trim()
        return trimmed.isEmpty() ||
            trimmed.startsWith(".") ||
            trimmed.startsWith("$") ||
            BLOCKED_SEGMENTS.contains(trimmed.lowercase())
    }

    private fun mimeFor(name: String, rawMime: String?): String? {
        val dot = name.lastIndexOf('.')
        if (dot > 0 && dot < name.length - 1) {
            val ext = name.substring(dot + 1).lowercase()
            ALLOWED_EXT_MIME[ext]?.let { return it }
        }
        val m = rawMime?.lowercase() ?: return null
        return when {
            m == "application/pdf" -> "application/pdf"
            m == "image/jpeg" || m == "image/png" || m == "image/webp" -> m
            m == "text/vcard" || m == "text/x-vcard" -> "text/vcard"
            else -> null
        }
    }

    private fun scanDocumentTree(treeUri: Uri): Map<String, Any> {
        val rootDocId = DocumentsContract.getTreeDocumentId(treeUri)
        val uris = mutableListOf<Uri?>()
        val files = mutableListOf<Map<String, Any>>()
        var totalBytes = 0L

        val projection = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
            DocumentsContract.Document.COLUMN_SIZE,
        )

        fun walk(parentDocId: String, relPrefix: String, depth: Int) {
            if (depth > MAX_DEPTH || files.size >= MAX_BATCH_FILES || totalBytes >= MAX_BATCH_BYTES) return
            val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(treeUri, parentDocId)
            contentResolver.query(childrenUri, projection, null, null, null)?.use { cursor ->
                val idCol = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_DOCUMENT_ID)
                val nameCol = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_DISPLAY_NAME)
                val mimeCol = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_MIME_TYPE)
                val sizeCol = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_SIZE)
                while (cursor.moveToNext()) {
                    if (files.size >= MAX_BATCH_FILES || totalBytes >= MAX_BATCH_BYTES) break
                    if (idCol < 0 || nameCol < 0) continue
                    val docId = cursor.getString(idCol) ?: continue
                    val displayName = cursor.getString(nameCol) ?: continue
                    val rawMime = if (mimeCol >= 0) cursor.getString(mimeCol) else null
                    val size = if (sizeCol >= 0 && !cursor.isNull(sizeCol)) cursor.getLong(sizeCol) else 0L

                    if (rawMime == DocumentsContract.Document.MIME_TYPE_DIR) {
                        if (isBlocked(displayName)) continue
                        val nextPrefix = if (relPrefix.isEmpty()) displayName else "$relPrefix/$displayName"
                        walk(docId, nextPrefix, depth + 1)
                        continue
                    }

                    if (displayName.startsWith(".")) continue
                    val resolvedMime = mimeFor(displayName, rawMime) ?: continue
                    if (size < 0L || size > MAX_FILE_BYTES) continue
                    if (size > 0L && totalBytes + size > MAX_BATCH_BYTES) continue

                    val docUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, docId)
                    val idx = uris.size
                    uris.add(docUri)
                    if (size > 0L) totalBytes += size
                    val relPath = if (relPrefix.isEmpty()) displayName else "$relPrefix/$displayName"
                    files.add(
                        mapOf(
                            "index" to idx,
                            "name" to displayName,
                            "path" to relPath,
                            "mime" to resolvedMime,
                            "size" to size,
                        )
                    )
                }
            }
        }

        walk(rootDocId, "", 0)
        val token = "saf_${nextToken.getAndIncrement()}"
        if (uris.isNotEmpty()) {
            stagedTrees[token] = uris
        }
        return mapOf("token" to token, "files" to files)
    }

    private fun readTreeFile(token: String, index: Int, result: MethodChannel.Result) {
        executor.execute {
            val list = stagedTrees[token]
            val uri = if (list != null && index >= 0 && index < list.size) {
                val target = list[index]
                list[index] = null
                target
            } else {
                null
            }
            if (uri == null) {
                mainHandler.post { result.success(null) }
                return@execute
            }
            try {
                val bytes = contentResolver.openInputStream(uri)?.use { input ->
                    val out = ByteArrayOutputStream()
                    val buf = ByteArray(64 * 1024)
                    var total = 0L
                    while (true) {
                        val n = input.read(buf)
                        if (n <= 0) break
                        total += n
                        if (total > MAX_FILE_BYTES) {
                            throw IllegalStateException("File exceeds 50 MiB limit")
                        }
                        out.write(buf, 0, n)
                    }
                    out.toByteArray()
                }
                mainHandler.post { result.success(bytes) }
            } catch (e: Exception) {
                mainHandler.post { result.error("READ_FAILED", e.message ?: "Unable to read document", null) }
            }
        }
    }

    override fun onDestroy() {
        stagedTrees.clear()
        executor.shutdownNow()
        super.onDestroy()
    }
}
