package dev.openchamber.openchamber_flutter

import android.Manifest
import android.app.Activity
import android.app.Notification
import android.app.NotificationManager
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.Settings
import androidx.annotation.RequiresApi
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

@RequiresApi(36)
internal class TaskCapsule(private val activity: Activity, messenger: BinaryMessenger) {
    companion object { const val REQUEST = 1817 }

    private val channel = MethodChannel(messenger, "dev.openchamber/task_capsule")
    private val manager = activity.getSystemService(NotificationManager::class.java)
    private val prefs = activity.getSharedPreferences("task_capsule", Context.MODE_PRIVATE)
    private var permissionResult: MethodChannel.Result? = null
    private var task: TaskNotification? = null
    private var chinese = false
    private val enabled get() = prefs.getBoolean("enabled", false)
    private val channelBlocked get() = manager.getNotificationChannel(TaskNotification.CHANNEL)
        ?.importance == NotificationManager.IMPORTANCE_NONE
    private val allowed get() = manager.areNotificationsEnabled() && !channelBlocked

    init { channel.setMethodCallHandler(::handle) }

    private fun status(): Map<String, Boolean> {
        val test = manager.activeNotifications.firstOrNull { it.id == TaskNotification.PREVIEW_ID }
        return mapOf(
            "enabled" to enabled,
            "allowed" to allowed,
            "promotion" to (allowed && manager.canPostPromotedNotifications()),
            "busy" to (task != null),
            "testing" to (test != null),
            "promoted" to ((test?.notification?.flags ?: 0) and Notification.FLAG_PROMOTED_ONGOING != 0),
        )
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        chinese = call.argument<Boolean>("zh") ?: chinese
        when (call.method) {
            "update" -> {
                val name = call.argument<String>("stage")
                val stage = TaskStage.entries.firstOrNull { it.name == name && it != TaskStage.preview }
                task = stage?.let { TaskNotification(it, chinese) }
                refresh()
                result.success(null)
            }
            "status" -> result.success(status())
            "enable" -> {
                if (permissionResult != null) {
                    result.error("pending", "Notification request in progress", null)
                } else if (activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                    permissionResult = result
                    activity.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQUEST)
                } else {
                    enable(result)
                }
            }
            "disable" -> {
                prefs.edit().putBoolean("enabled", false).apply()
                manager.cancel(TaskNotification.PREVIEW_ID)
                refresh()
                result.success(status())
            }
            "preview" -> {
                if (enabled && allowed && task == null) {
                    val preview = TaskNotification(TaskStage.preview, chinese)
                    preview.createChannel(activity)
                    manager.notify(TaskNotification.PREVIEW_ID, preview.build(activity))
                    result.success(true)
                } else result.success(false)
            }
            "settings" -> result.success(openSettings())
            else -> result.notImplemented()
        }
    }

    fun permissionReturned() {
        val pending = permissionResult ?: return
        permissionResult = null
        enable(pending)
    }

    private fun enable(result: MethodChannel.Result) {
        if (manager.areNotificationsEnabled()) {
            TaskNotification(TaskStage.preview, chinese).createChannel(activity)
            prefs.edit().putBoolean("enabled", true).apply()
            refresh()
        }
        result.success(status())
    }

    fun refresh() {
        val current = task?.takeIf { enabled && allowed }
        if (current != null) manager.cancel(TaskNotification.PREVIEW_ID)
        TaskSyncService.update(activity, current)
    }

    private fun openSettings(): Boolean {
        val packageName = activity.packageName
        val intents = buildList {
            if (allowed) add(Intent(Settings.ACTION_APP_NOTIFICATION_PROMOTION_SETTINGS))
            if (channelBlocked) add(Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_CHANNEL_ID, TaskNotification.CHANNEL))
            add(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS))
            add(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName")))
        }
        for (intent in intents) {
            try {
                activity.startActivity(intent.putExtra(Settings.EXTRA_APP_PACKAGE, packageName))
                return true
            } catch (_: ActivityNotFoundException) {
                // Some ColorOS builds expose only the app's notification settings.
            } catch (_: SecurityException) {
                // The vendor-specific settings screen may not be exported.
            }
        }
        return false
    }

    fun close() {
        channel.setMethodCallHandler(null)
        permissionResult?.success(null)
        permissionResult = null
        TaskSyncService.update(activity, null)
        manager.cancel(TaskNotification.PREVIEW_ID)
    }
}
