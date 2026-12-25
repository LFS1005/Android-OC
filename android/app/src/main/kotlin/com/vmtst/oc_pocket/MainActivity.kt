package com.vmtst.oc_pocket

import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var runtime: LocalRuntime? = null
    private var eventSink: EventChannel.EventSink? = null
    private var terminalSink: EventChannel.EventSink? = null
    private var feel: FeelChannel? = null
    private var access: AccessChannel? = null
    private var pty: LocalPty? = null
    private var ptySink: EventChannel.EventSink? = null
    private var backupSink: EventChannel.EventSink? = null
    private var backup: BackupChannel? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val emit: (String) -> Unit = { line ->
            mainHandler.post { eventSink?.success(line) }
        }
        val emitTerminal: (String) -> Unit = { line ->
            mainHandler.post { terminalSink?.success(line) }
        }
        val emitBackup: (Map<String, Any>) -> Unit = { event ->
            mainHandler.post { backupSink?.success(event) }
        }
        val rt = LocalRuntime(applicationContext, emit, emitTerminal, emitBackup)
        runtime = rt
        backup = BackupChannel(this, flutterEngine.dartExecutor.binaryMessenger)
        feel = FeelChannel(flutterEngine.dartExecutor.binaryMessenger, applicationContext)
        access = AccessChannel(this, flutterEngine.dartExecutor.binaryMessenger)
        pty = LocalPty(applicationContext) { event ->
            mainHandler.post { ptySink?.success(event) }
        }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "oc_pocket/terminal")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    terminalSink = events
                }

                override fun onCancel(arguments: Any?) {
                    terminalSink = null
                }
            })

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "oc_pocket/runtime_logs")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                }

                override fun onCancel(arguments: Any?) {
                    eventSink = null
                }
            })

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "oc_pocket/pty_events")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    ptySink = events
                }

                override fun onCancel(arguments: Any?) {
                    ptySink = null
                }
            })

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "oc_pocket/backup_events")
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    backupSink = events
                }

                override fun onCancel(arguments: Any?) {
                    backupSink = null
                }
            })

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "oc_pocket/pty")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "start" -> {
                        val cols = call.argument<Int>("cols") ?: 80
                        val rows = call.argument<Int>("rows") ?: 24
                        val cwd = call.argument<String>("cwd") ?: "/root"
                        result.success(pty?.start(cols, rows, cwd) ?: false)
                    }
                    "write" -> result.success(pty?.write(call.argument<String>("data") ?: "") ?: false)
                    "resize" -> result.success(
                        pty?.resize(call.argument<Int>("cols") ?: 80, call.argument<Int>("rows") ?: 24) ?: false
                    )
                    "stop" -> {
                        pty?.stop()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "oc_pocket/runtime")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "status" -> result.success(rt.status())
                    "diag" -> result.success(rt.diagnostics())
                    "log" -> {
                        Log.i("OcPocketDart", call.arguments?.toString() ?: "")
                        result.success(null)
                    }
                    "start" -> {
                        rt.start()
                        result.success(null)
                    }
                    "stop" -> {
                        pty?.stop()
                        rt.stop()
                        result.success(null)
                    }
                    "listLocalBackups" -> result.success(rt.listLocalBackups())
                    "backupRootfsLocal" -> {
                        val args = call.arguments as? Map<*, *>
                        val name = args?.get("name")?.toString()?.trim() ?: ""
                        val version = args?.get("opencodeVersion")?.toString() ?: ""
                        if (name.isEmpty()) {
                            result.error("invalid", "Backup file name is missing", null)
                        } else {
                            rt.backupRootfsLocal(name, version) { code ->
                                mainHandler.post {
                                    if (code == null) result.success(null)
                                    else result.error(code, code, null)
                                }
                            }
                        }
                    }
                    "restoreRootfsLocal" -> {
                        val args = call.arguments as? Map<*, *>
                        val name = args?.get("name")?.toString()?.trim() ?: ""
                        if (name.isEmpty()) {
                            result.error("invalid", "Backup file name is missing", null)
                        } else {
                            rt.restoreRootfsLocal(name) { code ->
                                mainHandler.post {
                                    if (code == null) result.success(null)
                                    else result.error(code, code, null)
                                }
                            }
                        }
                    }
                    "restoreRootfs" -> {
                        val uri = call.argument<String>("uri") ?: ""
                        if (uri.isEmpty()) {
                            result.error("invalid", "Backup image URI is missing", null)
                        } else {
                            rt.restoreRootfsUri(Uri.parse(uri)) { code ->
                                mainHandler.post {
                                    if (code == null) result.success(null)
                                    else result.error(code, code, null)
                                }
                            }
                        }
                    }
                    "backupRootfs" -> {
                        val uri = call.argument<String>("uri") ?: ""
                        val version = call.argument<String>("opencodeVersion") ?: ""
                        if (uri.isEmpty()) {
                            result.error("invalid", "Backup image URI is missing", null)
                        } else {
                            rt.backupRootfsUri(Uri.parse(uri), version) { code ->
                                mainHandler.post {
                                    if (code == null) result.success(null)
                                    else result.error(code, code, null)
                                }
                            }
                        }
                    }
                    "restoreRootfsRemote" -> {
                        val args = call.arguments as? Map<*, *>
                        val name = args?.get("name")?.toString()?.trim() ?: ""
                        if (name.isEmpty()) {
                            result.error("remote_config", "Remote file name is missing", null)
                        } else {
                            val config = parseRemoteConfig(call, result)
                            if (config != null) {
                                rt.restoreRootfsRemote(config, name) { code ->
                                    mainHandler.post {
                                        if (code == null) result.success(null)
                                        else result.error(code, code, null)
                                    }
                                }
                            }
                        }
                    }
                    "backupRootfsRemote" -> {
                        val args = call.arguments as? Map<*, *>
                        val name = args?.get("name")?.toString()?.trim() ?: ""
                        val version = args?.get("opencodeVersion")?.toString() ?: ""
                        if (name.isEmpty()) {
                            result.error("remote_config", "Remote file name is missing", null)
                        } else {
                            val config = parseRemoteConfig(call, result)
                            if (config != null) {
                                rt.backupRootfsRemote(config, name, version) { code ->
                                    mainHandler.post {
                                        if (code == null) result.success(null)
                                        else result.error(code, code, null)
                                    }
                                }
                            }
                        }
                    }
                    "listRemoteBackups" -> {
                        val config = parseRemoteConfig(call, result)
                        if (config != null) {
                            rt.listRemoteBackups(config) { files, code, detail ->
                                mainHandler.post {
                                    if (code == null && files != null) result.success(files)
                                    else result.error(code ?: "remote_failed", detail ?: code ?: "remote_failed", null)
                                }
                            }
                        }
                    }
                    "exec" -> {
                        val command = call.arguments?.toString() ?: ""
                        rt.exec(command)
                        result.success(null)
                    }
                    "execStop" -> {
                        rt.stopTerminal()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        backup?.onActivityResult(requestCode, resultCode, data)
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        access?.onRequestPermissionsResult(requestCode, grantResults)
    }

    private fun parseRemoteConfig(call: MethodCall, result: MethodChannel.Result): RemoteBackupConfig? {
        val args = call.arguments as? Map<*, *>
        return try {
            RemoteBackupConfig.fromMap(args?.get("config"))
        } catch (e: RemoteStoreException) {
            result.error(e.code, e.detail ?: e.code, null)
            null
        }
    }

    override fun onDestroy() {
        pty?.stop()
        backup?.dispose()
        runtime?.stop()
        super.onDestroy()
    }
}
