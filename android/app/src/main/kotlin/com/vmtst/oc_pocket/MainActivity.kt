package com.vmtst.oc_pocket

import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var runtime: LocalRuntime? = null
    private var eventSink: EventChannel.EventSink? = null
    private var terminalSink: EventChannel.EventSink? = null
    private var feel: FeelChannel? = null
    private var access: AccessChannel? = null
    private var pty: LocalPty? = null
    private var ptySink: EventChannel.EventSink? = null
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val emit: (String) -> Unit = { line ->
            mainHandler.post { eventSink?.success(line) }
        }
        val emitTerminal: (String) -> Unit = { line ->
            mainHandler.post { terminalSink?.success(line) }
        }
        val rt = LocalRuntime(applicationContext, emit, emitTerminal)
        runtime = rt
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

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        access?.onRequestPermissionsResult(requestCode, grantResults)
    }

    override fun onDestroy() {
        pty?.stop()
        runtime?.stop()
        super.onDestroy()
    }
}
