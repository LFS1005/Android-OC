package com.vmtst.oc_pocket

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import java.io.File
import java.util.concurrent.Executors

class BackupChannel(
    private val activity: Activity,
    messenger: BinaryMessenger,
    private val filesDir: File,
    private val cacheDir: File,
) : MethodChannel.MethodCallHandler, PluginRegistry.ActivityResultListener {
    private val channel = MethodChannel(messenger, "oc_pocket/backup")
    private val worker = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var pickResult: MethodChannel.Result? = null
    private var exportResult: MethodChannel.Result? = null
    private var exportSource: File? = null
    private var exporting = false

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "paths" -> result.success(mapOf("filesDir" to filesDir.absolutePath, "cacheDir" to cacheDir.absolutePath))
            "pickImage" -> pickImage(result)
            "exportImage" -> exportImage(call, result)
            else -> result.notImplemented()
        }
    }

    private fun pickImage(result: MethodChannel.Result) {
        if (pickResult != null) {
            result.error("busy", "A file picker is already open", null)
            return
        }
        pickResult = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        try {
            activity.startActivityForResult(intent, REQUEST_PICK)
        } catch (e: Exception) {
            pickResult = null
            result.error("unavailable", e.message ?: "No system file picker is available", null)
        }
    }

    private fun exportImage(call: MethodCall, result: MethodChannel.Result) {
        if (exporting || exportResult != null) {
            result.error("busy", "A backup export is already active", null)
            return
        }
        val path = call.argument<String>("path") ?: ""
        val name = call.argument<String>("name") ?: "oc-pocket-backup.img"
        val source = File(path)
        try {
            val cacheRoot = cacheDir.canonicalPath + File.separator
            check(source.isFile && source.canonicalPath.startsWith(cacheRoot)) { "Backup file is not available" }
        } catch (e: Exception) {
            result.error("invalid", e.message ?: "Backup file is not available", null)
            return
        }
        exporting = true
        exportResult = result
        exportSource = source
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "application/octet-stream"
            putExtra(Intent.EXTRA_TITLE, name)
        }
        try {
            activity.startActivityForResult(intent, REQUEST_EXPORT)
        } catch (e: Exception) {
            exporting = false
            exportResult = null
            exportSource = null
            result.error("unavailable", e.message ?: "No system file saver is available", null)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode == REQUEST_PICK) {
            val result = pickResult ?: return true
            pickResult = null
            val uri = if (resultCode == Activity.RESULT_OK) data?.data else null
            result.success(uri?.toString())
            return true
        }
        if (requestCode != REQUEST_EXPORT) return false
        val result = exportResult ?: return true
        exportResult = null
        val source = exportSource
        exportSource = null
        val uri = if (resultCode == Activity.RESULT_OK) data?.data else null
        if (uri == null || source == null) {
            exporting = false
            result.success(null)
            return true
        }
        worker.execute {
            try {
                val resolver = activity.contentResolver
                val output = resolver.openOutputStream(uri, "w") ?: error("Cannot open the selected destination")
                output.use { out ->
                    source.inputStream().use { input -> input.copyTo(out, 1 shl 20) }
                    out.flush()
                }
                var displayName = uri.lastPathSegment ?: source.name
                try {
                    resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
                        if (cursor.moveToFirst()) {
                            val index = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                            if (index >= 0 && !cursor.isNull(index)) displayName = cursor.getString(index)
                        }
                    }
                } catch (_: Exception) {
                }
                main.post {
                    exporting = false
                    result.success(displayName)
                }
            } catch (e: Exception) {
                main.post {
                    exporting = false
                    result.error("export_failed", e.message ?: "Could not write the backup image", null)
                }
            }
        }
        return true
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        pickResult?.success(null)
        pickResult = null
        exportResult?.error("cancelled", "Activity closed", null)
        exportResult = null
        exportSource = null
        worker.shutdown()
    }

    companion object {
        private const val REQUEST_PICK = 0x0C01
        private const val REQUEST_EXPORT = 0x0C02
    }
}
