package com.vmtst.oc_pocket

import android.Manifest
import android.app.Activity
import android.app.NotificationManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** System access status and settings intents for the background permission guide. */
class AccessChannel(
    private val activity: Activity,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {
    private val context: Context get() = activity.applicationContext
    private var pendingNotifications: MethodChannel.Result? = null

    init {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "status" -> result.success(currentStatus())
            "requestNotifications" -> requestNotifications(call.argument<Boolean>("again") == true, result)
            "requestBatteryExempt" -> result.success(requestBatteryExempt())
            "openVendorSettings" -> result.success(
                openVendorSettings(VendorSettings.Switch.parse(call.argument<String>("switch")) ?: VendorSettings.Switch.BACKGROUND)
            )
            "openAppDetails" -> result.success(openAppDetails())
            "openUrl" -> result.success(openUrl(call.argument<String>("url") ?: ""))
            else -> result.notImplemented()
        }
    }

    private fun currentStatus(): Map<String, Any?> {
        val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val pm = context.getSystemService(Context.POWER_SERVICE) as PowerManager
        val notificationPermission = if (Build.VERSION.SDK_INT >= 33) {
            activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
        } else true
        return linkedMapOf(
            "vendor" to VendorSettings.vendorOf(Build.MANUFACTURER, Build.BRAND),
            "manufacturer" to Build.MANUFACTURER,
            "brand" to Build.BRAND,
            "model" to Build.MODEL,
            "sdkInt" to Build.VERSION.SDK_INT,
            "label" to context.applicationInfo.loadLabel(context.packageManager).toString(),
            "notifications" to nm.areNotificationsEnabled(),
            "notificationPermission" to notificationPermission,
            "batteryExempt" to pm.isIgnoringBatteryOptimizations(context.packageName),
        )
    }

    private fun requestNotifications(again: Boolean, result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT >= 33 && !again) {
            if (activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) {
                result.success(true)
                return
            }
            if (pendingNotifications != null) {
                result.success(false)
                return
            }
            pendingNotifications = result
            activity.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQ_NOTIFICATIONS)
            return
        }
        result.success(openNotificationSettings())
    }

    fun onRequestPermissionsResult(requestCode: Int, grantResults: IntArray) {
        if (requestCode != REQ_NOTIFICATIONS) return
        val pending = pendingNotifications ?: return
        pendingNotifications = null
        val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
        pending.success(granted)
    }

    private fun openNotificationSettings(): Boolean {
        val intents = listOf(
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            detailsIntent(),
        )
        return intents.any { launch(it) }
    }

    /** The system's "ignore battery optimizations" dialog, else the closest settings page. */
    private fun requestBatteryExempt(): Boolean {
        val packageUri = Uri.parse("package:${context.packageName}")
        val intents = listOf(
            Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, packageUri),
            Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS),
            detailsIntent(),
        )
        return intents.any { launch(it) }
    }

    private fun openAppDetails(): Boolean = launch(detailsIntent())

    /** Open an http(s)/mailto link with the system's default browser/app. */
    private fun openUrl(raw: String): Boolean {
        var url = raw.trim()
        if (url.isEmpty()) return false
        if (url.startsWith("www.", ignoreCase = true)) url = "https://$url"
        val uri = runCatching { Uri.parse(url) }.getOrNull() ?: return false
        val scheme = uri.scheme?.lowercase()
        if (scheme != "http" && scheme != "https" && scheme != "mailto") return false
        return launch(Intent(Intent.ACTION_VIEW, uri).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
    }

    private fun detailsIntent(): Intent =
        Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:${context.packageName}"))
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)

    private fun openVendorSettings(switch: VendorSettings.Switch): String? {
        val pm = context.packageManager
        val packageName = context.packageName
        val vendor = VendorSettings.vendorOf(Build.MANUFACTURER, Build.BRAND)
        for (page in VendorSettings.pages(vendor, switch)) {
            val cls = page.cls
            val intent = if (cls != null) {
                Intent().setComponent(ComponentName(page.pkg, cls))
            } else {
                val action = page.action ?: continue
                Intent(action).setPackage(page.pkg)
            }
            page.packageExtra?.let { intent.putExtra(it, packageName) }
            page.labelExtra?.let { intent.putExtra(it, context.applicationInfo.loadLabel(pm).toString()) }
            val info = runCatching { intent.resolveActivityInfo(pm, 0) }.getOrNull()
            if (info?.exported != true) continue
            if (cls == null) intent.setClassName(info.packageName, info.name)
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            if (launch(intent)) return "vendor"
        }
        return if (openAppDetails()) "details" else null
    }

    private fun launch(intent: Intent): Boolean = runCatching {
        activity.startActivity(intent)
    }.isSuccess

    companion object {
        private const val CHANNEL = "oc_pocket/access"
        private const val REQ_NOTIFICATIONS = 4098
    }
}
