package io.github.mrmdrx.wastash

import android.Manifest
import android.app.Activity
import android.content.ContentUris
import android.content.ContentValues
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.DocumentsContract
import android.provider.MediaStore
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val channelName = "io.github.mrmdrx.wastash/status_files"
    private val requestCodeOpenDirectory = 1001
    private val requestCodeLegacyStorage = 1002
    private val executor = Executors.newFixedThreadPool(3)

    private var pendingAccessResult: MethodChannel.Result? = null
    private var pendingLegacySave: Pair<MethodCall, MethodChannel.Result>? = null

    override fun onDestroy() {
        executor.shutdownNow()
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "requestStatusFolderAccess" -> requestStatusFolderAccess(call, result)
                    "hasStatusFolderAccess" -> {
                        val uri = call.argument<String>("uri")
                        result.success(uri != null && hasPersistedReadAccess(Uri.parse(uri)))
                    }
                    "getStatusFiles" -> runAsync(result) { getStatusFiles(call) }
                    "getSavedStatusFiles" -> runAsync(result) { getSavedStatusFiles() }
                    "getFileBytes" -> runAsync(result) { getFileBytes(call) }
                    "getThumbnail" -> runAsync(result) { getThumbnail(call) }
                    "saveFile" -> saveFile(call, result)
                    "deleteFile" -> runAsync(result) { deleteFile(call) }
                    else -> result.notImplemented()
                }
            }
    }

    private fun runAsync(result: MethodChannel.Result, block: () -> Any?) {
        executor.execute {
            try {
                val value = block()
                runOnUiThread { result.success(value) }
            } catch (e: SecurityException) {
                runOnUiThread { result.error("ACCESS_DENIED", e.message, null) }
            } catch (e: Exception) {
                runOnUiThread { result.error("FILE_ERROR", e.message, null) }
            }
        }
    }

    // --- WhatsApp status folder access (SAF) ---

    private fun initialStatusUri(business: Boolean): Uri {
        val path = if (business) {
            "Android/media/com.whatsapp.w4b/WhatsApp Business/Media/.Statuses"
        } else {
            "Android/media/com.whatsapp/WhatsApp/Media/.Statuses"
        }
        // Raw slashes in the document ID: DocumentsContract encodes them.
        // Pre-encoding (%2F) double-encodes and the picker opens elsewhere.
        return DocumentsContract.buildDocumentUri(
            "com.android.externalstorage.documents",
            "primary:$path"
        )
    }

    private fun requestStatusFolderAccess(call: MethodCall, result: MethodChannel.Result) {
        if (pendingAccessResult != null) {
            result.error("ALREADY_IN_PROGRESS", "Folder selection already in progress", null)
            return
        }
        pendingAccessResult = result
        val business = call.argument<Boolean>("business") ?: false
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE).apply {
            flags = Intent.FLAG_GRANT_READ_URI_PERMISSION or
                Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION or
                Intent.FLAG_GRANT_PREFIX_URI_PERMISSION
            putExtra(DocumentsContract.EXTRA_INITIAL_URI, initialStatusUri(business))
        }
        try {
            startActivityForResult(intent, requestCodeOpenDirectory)
        } catch (e: Exception) {
            pendingAccessResult = null
            result.error("ACCESS_ERROR", e.message, null)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != requestCodeOpenDirectory) return
        val result = pendingAccessResult ?: return
        pendingAccessResult = null

        if (resultCode != Activity.RESULT_OK) {
            result.error("ACCESS_DENIED", "User cancelled folder selection", null)
            return
        }
        val uri = data?.data
        if (uri == null) {
            result.error("ACCESS_ERROR", "No folder was returned", null)
            return
        }
        try {
            val docId = DocumentsContract.getTreeDocumentId(uri)
            if (!isWhatsAppStatusDocId(docId)) {
                result.error(
                    "INVALID_DIRECTORY",
                    "Please select the WhatsApp or WhatsApp Business .Statuses folder",
                    null
                )
                return
            }
            // Persist only the modes actually granted (read-only is enough).
            val granted = (data.flags and Intent.FLAG_GRANT_READ_URI_PERMISSION)
            if (granted == 0) {
                result.error("ACCESS_DENIED", "Read access was not granted", null)
                return
            }
            contentResolver.takePersistableUriPermission(uri, granted)
            // Only now that the new grant is valid, release older ones.
            for (permission in contentResolver.persistedUriPermissions) {
                if (permission.uri != uri) {
                    try {
                        contentResolver.releasePersistableUriPermission(
                            permission.uri, permission.modeFlags
                        )
                    } catch (_: SecurityException) {
                    }
                }
            }
            result.success(uri.toString())
        } catch (e: Exception) {
            result.error("ACCESS_ERROR", e.message, null)
        }
    }

    private fun isWhatsAppStatusDocId(docId: String): Boolean {
        val path = docId.substringAfter(':', docId).trim('/')
        val accepted = setOf(
            "Android/media/com.whatsapp/WhatsApp/Media/.Statuses",
            "Android/media/com.whatsapp.w4b/WhatsApp Business/Media/.Statuses",
            "WhatsApp/Media/.Statuses",
            "WhatsApp Business/Media/.Statuses"
        )
        if (accepted.any { it.equals(path, ignoreCase = true) }) return true
        // Newer multi-account layout: .../WhatsApp/accounts/<id>/Media/.Statuses
        val accountLayout = Regex(
            """Android/media/com\.whatsapp(\.w4b)?/(WhatsApp|WhatsApp Business)/accounts/[^/]+/Media/\.Statuses""",
            RegexOption.IGNORE_CASE
        )
        return accountLayout.matches(path)
    }

    private fun hasPersistedReadAccess(uri: Uri): Boolean =
        contentResolver.persistedUriPermissions.any {
            it.uri == uri && it.isReadPermission
        }

    // --- Listing ---

    private fun mediaMap(uri: String, name: String, mime: String?, modified: Long): Map<String, Any?> =
        mapOf(
            "uri" to uri,
            "name" to name,
            "mimeType" to (mime ?: mimeFromName(name)),
            "lastModified" to modified
        )

    private fun getStatusFiles(call: MethodCall): List<Map<String, Any?>> {
        val uriString = call.argument<String>("uri")
            ?: throw IllegalArgumentException("No directory URI provided")
        val treeUri = Uri.parse(uriString)
        if (!hasPersistedReadAccess(treeUri)) {
            throw SecurityException("Status folder access was revoked; select the folder again")
        }
        val childrenUri = DocumentsContract.buildChildDocumentsUriUsingTree(
            treeUri, DocumentsContract.getTreeDocumentId(treeUri)
        )
        val projection = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
            DocumentsContract.Document.COLUMN_SIZE,
            DocumentsContract.Document.COLUMN_LAST_MODIFIED
        )
        val files = mutableListOf<Map<String, Any?>>()
        contentResolver.query(childrenUri, projection, null, null, null)?.use { cursor ->
            val idIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_DOCUMENT_ID)
            val nameIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_DISPLAY_NAME)
            val mimeIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_MIME_TYPE)
            val sizeIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_SIZE)
            val modifiedIdx = cursor.getColumnIndex(DocumentsContract.Document.COLUMN_LAST_MODIFIED)
            while (cursor.moveToNext()) {
                val name = (if (nameIdx >= 0) cursor.getString(nameIdx) else null) ?: continue
                val mime = if (mimeIdx >= 0) cursor.getString(mimeIdx) else null
                val size = if (sizeIdx >= 0 && !cursor.isNull(sizeIdx)) cursor.getLong(sizeIdx) else 0L
                if (size <= 0 || !isMedia(name, mime)) continue
                val docId = cursor.getString(idIdx) ?: continue
                val fileUri = DocumentsContract.buildDocumentUriUsingTree(treeUri, docId)
                val modified =
                    if (modifiedIdx >= 0 && !cursor.isNull(modifiedIdx)) cursor.getLong(modifiedIdx) else 0L
                files.add(mediaMap(fileUri.toString(), name, mime, modified))
            }
        }
        return files.sortedByDescending { it["lastModified"] as Long }
    }

    private fun getSavedStatusFiles(): List<Map<String, Any?>> {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            val dir = File(
                Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS),
                "WaStash"
            )
            if (!dir.isDirectory) return emptyList()
            return (dir.listFiles() ?: emptyArray())
                .filter { it.isFile && it.length() > 0 && isMedia(it.name, null) }
                .sortedByDescending { it.lastModified() }
                .map { mediaMap(Uri.fromFile(it).toString(), it.name, null, it.lastModified()) }
        }
        val collection = MediaStore.Downloads.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        val projection = arrayOf(
            MediaStore.MediaColumns._ID,
            MediaStore.MediaColumns.DISPLAY_NAME,
            MediaStore.MediaColumns.MIME_TYPE,
            MediaStore.MediaColumns.DATE_MODIFIED,
            MediaStore.MediaColumns.SIZE
        )
        val selection = "${MediaStore.MediaColumns.RELATIVE_PATH} LIKE ?"
        val args = arrayOf("${Environment.DIRECTORY_DOWNLOADS}/WaStash/%")
        val files = mutableListOf<Map<String, Any?>>()
        contentResolver.query(
            collection, projection, selection, args,
            "${MediaStore.MediaColumns.DATE_MODIFIED} DESC"
        )?.use { cursor ->
            val idIdx = cursor.getColumnIndexOrThrow(MediaStore.MediaColumns._ID)
            val nameIdx = cursor.getColumnIndexOrThrow(MediaStore.MediaColumns.DISPLAY_NAME)
            val mimeIdx = cursor.getColumnIndexOrThrow(MediaStore.MediaColumns.MIME_TYPE)
            val modifiedIdx = cursor.getColumnIndexOrThrow(MediaStore.MediaColumns.DATE_MODIFIED)
            val sizeIdx = cursor.getColumnIndexOrThrow(MediaStore.MediaColumns.SIZE)
            while (cursor.moveToNext()) {
                val name = cursor.getString(nameIdx) ?: continue
                val mime = cursor.getString(mimeIdx)
                if (cursor.getLong(sizeIdx) <= 0 || !isMedia(name, mime)) continue
                val uri = ContentUris.withAppendedId(collection, cursor.getLong(idIdx))
                files.add(mediaMap(uri.toString(), name, mime, cursor.getLong(modifiedIdx) * 1000))
            }
        }
        return files
    }

    private fun isMedia(name: String, mime: String?): Boolean {
        if (name.startsWith(".")) return false
        if (mime != null) return mime.startsWith("image/") || mime.startsWith("video/")
        return mimeFromName(name) != null
    }

    private fun mimeFromName(name: String): String? =
        when (name.substringAfterLast('.', "").lowercase(Locale.ROOT)) {
            "jpg", "jpeg" -> "image/jpeg"
            "png" -> "image/png"
            "webp" -> "image/webp"
            "gif" -> "image/gif"
            "mp4" -> "video/mp4"
            "mov" -> "video/quicktime"
            "webm" -> "video/webm"
            "avi" -> "video/x-msvideo"
            "mkv" -> "video/x-matroska"
            "3gp" -> "video/3gpp"
            else -> null
        }

    private fun extensionFor(mime: String, fallbackName: String): String =
        when (mime) {
            "image/jpeg" -> "jpg"
            "image/png" -> "png"
            "image/webp" -> "webp"
            "image/gif" -> "gif"
            "video/mp4" -> "mp4"
            "video/quicktime" -> "mov"
            "video/webm" -> "webm"
            "video/x-msvideo" -> "avi"
            "video/x-matroska" -> "mkv"
            "video/3gpp" -> "3gp"
            else -> fallbackName.substringAfterLast('.', "jpg").take(4)
        }

    // --- Reading / thumbnails ---

    private fun getFileBytes(call: MethodCall): ByteArray {
        val uri = Uri.parse(
            call.argument<String>("uri") ?: throw IllegalArgumentException("No URI provided")
        )
        val input = contentResolver.openInputStream(uri)
            ?: throw IllegalStateException("Could not open file")
        return input.use { it.readBytes() }
    }

    private fun getThumbnail(call: MethodCall): ByteArray? {
        val uri = Uri.parse(
            call.argument<String>("uri") ?: throw IllegalArgumentException("No URI provided")
        )
        val mime = contentResolver.getType(uri)
            ?: mimeFromName(call.argument<String>("name") ?: "")
        val bitmap = if (mime?.startsWith("video/") == true) {
            videoThumbnail(uri)
        } else {
            imageThumbnail(uri)
        } ?: return null
        val out = ByteArrayOutputStream()
        bitmap.compress(Bitmap.CompressFormat.JPEG, 80, out)
        bitmap.recycle()
        return out.toByteArray()
    }

    private fun imageThumbnail(uri: Uri): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        contentResolver.openInputStream(uri)?.use {
            BitmapFactory.decodeStream(it, null, bounds)
        }
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
        var sample = 1
        while (bounds.outWidth / (sample * 2) >= 512 && bounds.outHeight / (sample * 2) >= 512) {
            sample *= 2
        }
        val options = BitmapFactory.Options().apply { inSampleSize = sample }
        return contentResolver.openInputStream(uri)?.use {
            BitmapFactory.decodeStream(it, null, options)
        }
    }

    private fun videoThumbnail(uri: Uri): Bitmap? {
        val retriever = MediaMetadataRetriever()
        return try {
            retriever.setDataSource(this, uri)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
                retriever.getScaledFrameAtTime(0, MediaMetadataRetriever.OPTION_CLOSEST_SYNC, 512, 512)
                    ?: retriever.getFrameAtTime(0, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
            } else {
                retriever.getFrameAtTime(0, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)
            }
        } catch (_: Exception) {
            null
        } finally {
            try {
                retriever.release()
            } catch (_: Exception) {
            }
        }
    }

    // --- Saving / deleting ---

    private fun saveFile(call: MethodCall, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q &&
            ContextCompat.checkSelfPermission(this, Manifest.permission.WRITE_EXTERNAL_STORAGE) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            if (pendingLegacySave != null) {
                result.error("ALREADY_IN_PROGRESS", "Save already in progress", null)
                return
            }
            pendingLegacySave = call to result
            ActivityCompat.requestPermissions(
                this,
                arrayOf(
                    Manifest.permission.WRITE_EXTERNAL_STORAGE,
                    Manifest.permission.READ_EXTERNAL_STORAGE
                ),
                requestCodeLegacyStorage
            )
            return
        }
        runAsync(result) { doSaveFile(call) }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != requestCodeLegacyStorage) return
        val pending = pendingLegacySave ?: return
        pendingLegacySave = null
        if (grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED) {
            runAsync(pending.second) { doSaveFile(pending.first) }
        } else {
            pending.second.error("ACCESS_DENIED", "Storage permission denied", null)
        }
    }

    private fun doSaveFile(call: MethodCall): Boolean {
        val sourceUri = Uri.parse(
            call.argument<String>("uri") ?: throw IllegalArgumentException("No URI provided")
        )
        val originalName = call.argument<String>("fileName") ?: "status"
        val mime = contentResolver.getType(sourceUri)
            ?: call.argument<String>("mimeType")?.takeIf { !it.contains('*') }
            ?: mimeFromName(originalName)
            ?: "image/jpeg"
        val timestamp = SimpleDateFormat("yyyyMMdd_HHmmss_SSS", Locale.ROOT).format(Date())
        val fileName = "whatsapp_status_$timestamp.${extensionFor(mime, originalName)}"

        val input = contentResolver.openInputStream(sourceUri)
            ?: throw IllegalStateException("Could not open the status file")

        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            val dir = File(
                Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS),
                "WaStash"
            )
            if (!dir.exists() && !dir.mkdirs()) {
                input.close()
                throw IllegalStateException("Could not create Downloads/WaStash")
            }
            val dest = File(dir, fileName)
            try {
                input.use { stream ->
                    FileOutputStream(dest).use { stream.copyTo(it) }
                }
            } catch (e: Exception) {
                dest.delete()
                throw e
            }
            return true
        }

        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, fileName)
            put(MediaStore.MediaColumns.MIME_TYPE, mime)
            put(
                MediaStore.MediaColumns.RELATIVE_PATH,
                "${Environment.DIRECTORY_DOWNLOADS}/WaStash"
            )
            put(MediaStore.MediaColumns.IS_PENDING, 1)
        }
        val collection = MediaStore.Downloads.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        val destUri = contentResolver.insert(collection, values)
            ?: run {
                input.close()
                throw IllegalStateException("Could not create the saved file")
            }
        try {
            val output = contentResolver.openOutputStream(destUri)
                ?: throw IllegalStateException("Could not open the saved file for writing")
            input.use { stream -> output.use { stream.copyTo(it) } }
            val done = ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }
            contentResolver.update(destUri, done, null, null)
        } catch (e: Exception) {
            contentResolver.delete(destUri, null, null)
            throw e
        }
        return true
    }

    private fun deleteFile(call: MethodCall): Boolean {
        val uri = Uri.parse(
            call.argument<String>("uri") ?: throw IllegalArgumentException("No URI provided")
        )
        return if (uri.scheme == "file") {
            val file = File(uri.path ?: throw IllegalArgumentException("Invalid file URI"))
            if (!file.exists()) throw IllegalStateException("File not found")
            file.delete()
        } else {
            contentResolver.delete(uri, null, null) > 0
        }
    }
}
