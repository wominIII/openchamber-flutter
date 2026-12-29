package dev.openchamber.openchamber_flutter

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.annotation.RequiresApi
import androidx.core.app.NotificationCompat

// Keep the entire notification, including the expanded view, free of host data.
internal enum class TaskStage(val zh: String, val en: String, val label: String) {
    working("处理中", "Active", "Working on your task"),
    thinking("思考中", "Think", "Thinking"),
    tools("执行中", "Tools", "Running tools"),
    writing("生成中", "Writing", "Generating a response"),
    permission("待确认", "Review", "Permission required"),
    question("待回答", "Reply", "Your answer is needed"),
    reconnecting("重连中", "Retry", "Reconnecting to your computer"),
    preview("测试中", "Test", "Live Update test"),
}

@RequiresApi(36)
internal data class TaskNotification(val stage: TaskStage, val chinese: Boolean) {
    companion object {
        const val CHANNEL = "task_activity"
        const val ID = 1801
        const val PREVIEW_ID = 1802
        const val PREVIEW_MS = 8_000L
        const val HIDE = "dev.openchamber.HIDE_ACTIVITY"
    }

    fun createChannel(context: Context) {
        val channel = NotificationChannel(
            CHANNEL, if (chinese) "任务实时活动" else "Live task updates",
            NotificationManager.IMPORTANCE_LOW,
        ).apply {
            setShowBadge(false)
            setSound(null, null)
            enableVibration(false)
        }
        context.getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
    }

    fun build(context: Context, generation: Int = 0): Notification {
        val preview = stage == TaskStage.preview
        val flags = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        val launch = Intent(context, MainActivity::class.java)
            .setAction(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
            .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val description = when (stage) {
            TaskStage.preview -> if (chinese) "8 秒后自动收起" else "Closes automatically in 8 seconds"
            TaskStage.permission -> if (chinese) "点按查看权限请求" else "Tap to review the request"
            TaskStage.question -> if (chinese) "点按返回会话回答问题" else "Tap to answer in the session"
            else -> if (chinese) "点按返回当前会话" else "Tap to return to your session"
        }
        val builder = NotificationCompat.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_task_live)
            .setColor(0xffda702c.toInt())
            .setShortCriticalText(if (chinese) stage.zh else stage.en)
            .setContentTitle(if (chinese) "OpenChamber · ${stage.zh}" else stage.label)
            .setContentText(description)
            .setContentIntent(PendingIntent.getActivity(context, 0, launch, flags))
            .setOngoing(true)
            .setRequestPromotedOngoing(true)
            .setOnlyAlertOnce(true)
            .setLocalOnly(true)
            .setShowWhen(false)
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
        if (stage == TaskStage.permission || stage == TaskStage.question) {
            builder.setStyle(NotificationCompat.BigTextStyle().bigText(description))
        } else {
            // The server doesn't provide a percentage or an ETA.
            builder.setStyle(NotificationCompat.ProgressStyle().setProgressIndeterminate(true))
        }
        if (preview) {
            builder.setTimeoutAfter(PREVIEW_MS)
        } else {
            val intent = Intent(context, TaskSyncService::class.java).setAction(HIDE)
                .putExtra("generation", generation)
            val hide = PendingIntent.getService(context, generation, intent, flags)
            builder.setDeleteIntent(hide)
                .addAction(0, if (chinese) "隐藏本次" else "Hide this task", hide)
        }
        val standard = builder.build()
        // Android 16 QPR1 and later reject colorization. The initial API 36
        // framework instead required it. Consult the local framework before
        // posting and only use the older style if the device accepts it.
        if (Build.VERSION.SDK_INT == 36 && !standard.hasPromotableCharacteristics()) {
            val initial = builder.setColorized(true).build()
            if (initial.hasPromotableCharacteristics()) return initial
        }
        return standard
    }
}
