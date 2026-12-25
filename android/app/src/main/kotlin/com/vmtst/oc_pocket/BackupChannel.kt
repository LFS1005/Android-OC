package com.vmtst.oc_pocket

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry

class BackupChannel(
    private val activity: Activity,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler, PluginRegistry.ActivityResultListener {
    private val channel = MethodChannel(messenger, "oc_pocket/backup")
    private var pickResult: MethodChannel.Result? = null
    private var saveResult: MethodChannel.Result? = null
    @Volatile private var receiveServer: BackupFtpServer? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "pickImage" -> pickImage(result)
            "pickSaveTarget" -> pickSaveTarget(call, result)
            "startReceiveServer" -> startReceiveServer(result)
            "stopReceiveServer" -> {
                stopReceiveServer()
                result.success(null)
            }
            "selectReceiveEndpoint" -> selectReceiveEndpoint(call, result)
            "deviceInfo" -> result.success(deviceInfo())
            else -> result.notImplemented()
        }
    }

    private fun pickImage(result: MethodChannel.Result) {
        if (pickResult != null || saveResult != null) {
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

    private fun pickSaveTarget(call: MethodCall, result: MethodChannel.Result) {
        if (pickResult != null || saveResult != null) {
            result.error("busy", "A file picker is already open", null)
            return
        }
        val name = call.argument<String>("name") ?: "oc-pocket-linux.img"
        saveResult = result
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "application/octet-stream"
            putExtra(Intent.EXTRA_TITLE, name)
        }
        try {
            activity.startActivityForResult(intent, REQUEST_SAVE)
        } catch (e: Exception) {
            saveResult = null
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
        if (requestCode != REQUEST_SAVE) return false
        val result = saveResult ?: return true
        saveResult = null
        val uri = if (resultCode == Activity.RESULT_OK) data?.data else null
        if (uri == null) {
            result.success(null)
            return true
        }
        result.success(mapOf("uri" to uri.toString(), "name" to displayName(uri)))
        return true
    }

    private fun deviceInfo(): Map<String, String> {
        val resolver = activity.contentResolver
        val deviceName = try {
            Settings.Global.getString(resolver, Settings.Global.DEVICE_NAME)
        } catch (_: Throwable) {
            null
        }?.trim().orEmpty()
        val device = deviceName.ifEmpty {
            Build.MODEL.trim().ifEmpty { Build.DEVICE.trim().ifEmpty { "Android" } }
        }
        val androidId = try {
            Settings.Secure.getString(resolver, Settings.Secure.ANDROID_ID) ?: ""
        } catch (_: Throwable) {
            ""
        }
        val suffix = androidId.trim().takeLast(4)
        return mapOf(
            "device" to device,
            "androidIdSuffix" to suffix,
        )
    }

    private fun startReceiveServer(result: MethodChannel.Result) {
        Thread({
            try {
                stopReceiveServer()
                val server = BackupFtpServer(BackupPaths.localDir(activity))
                val port = server.start()
                receiveServer = server
                val payload = mapOf(
                    "port" to port,
                    "token" to server.token,
                    "username" to server.username,
                    "endpoints" to BackupFtpServer.endpoints(port),
                )
                mainHandler.post { result.success(payload) }
            } catch (t: Throwable) {
                mainHandler.post { result.error("receive_start_failed", t.message ?: t.javaClass.simpleName, null) }
            }
        }, "andoc-ftp-start").start()
    }

    private fun stopReceiveServer() {
        try {
            receiveServer?.stop()
        } catch (_: Throwable) {
        }
        receiveServer = null
    }

    private fun selectReceiveEndpoint(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *>
        val endpoints = (args?.get("endpoints") as? List<*>)?.mapNotNull { it?.toString() } ?: emptyList()
        val username = args?.get("username")?.toString()?.ifBlank { "andoc" } ?: "andoc"
        val password = args?.get("password")?.toString() ?: ""
        Thread({
            try {
                val selected = RemoteBackupStore.selectFastestEndpoint(endpoints, username, password)
                mainHandler.post { result.success(selected) }
            } catch (e: RemoteStoreException) {
                mainHandler.post { result.error(e.code, e.detail ?: e.code, null) }
            } catch (t: Throwable) {
                mainHandler.post { result.error("remote_failed", t.message ?: t.javaClass.simpleName, null) }
            }
        }, "andoc-ftp-select").start()
    }

    private fun displayName(uri: Uri): String {
        var name = uri.lastPathSegment ?: "oc-pocket-linux.img"
        try {
            activity.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val index = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (index >= 0 && !cursor.isNull(index)) name = cursor.getString(index)
                }
            }
        } catch (_: Exception) {
        }
        return name
    }

    fun dispose() {
        stopReceiveServer()
        channel.setMethodCallHandler(null)
        pickResult?.success(null)
        pickResult = null
        saveResult?.success(null)
        saveResult = null
    }

    companion object {
        private const val REQUEST_PICK = 0x0C01
        private const val REQUEST_SAVE = 0x0C02
    }
}
