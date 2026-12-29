package dev.openchamber.openchamber_flutter

import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import androidx.annotation.RequiresApi

/** Keeps the existing Flutter event stream schedulable while its user-started task is visible. */
@RequiresApi(36)
class TaskSyncService : Service() {
    // Calls from the activity, service and notification actions all run on the main thread.
    internal companion object {
        private var current: TaskNotification? = null
        private var generation = 0
        private var hidden = false
        private var instance: TaskSyncService? = null

        fun update(context: Context, next: TaskNotification?) {
            if (next == null) {
                current = null
                hidden = false
                instance?.finish()
                return
            }
            if (hidden) return
            if (current == null) generation++
            if (current == next) return
            current = next
            val running = instance
            if (running != null) {
                running.publish(next)
            } else {
                try {
                    // Start only from a visible activity. Never wake the app for a remote event.
                    context.startService(Intent(context, TaskSyncService::class.java))
                } catch (_: IllegalStateException) {
                    current = null // Android can background the activity during submission.
                } catch (_: SecurityException) {
                    current = null
                }
            }
        }
    }

    private val handler = Handler(Looper.getMainLooper())
    private val expire = Runnable { hide() }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        instance = this
        val next = current
        when {
            next == null || hidden -> finish()
            intent?.action == TaskNotification.HIDE -> {
                if (intent.getIntExtra("generation", -1) == generation) hide()
            }
            else -> publish(next)
        }
        return START_NOT_STICKY
    }

    private fun publish(task: TaskNotification) {
        try {
            startForeground(
                TaskNotification.ID, task.build(this, generation),
                ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC,
            )
            handler.removeCallbacks(expire)
            // A lost stream should never leave a permanent running indicator.
            if (task.stage == TaskStage.reconnecting) handler.postDelayed(expire, 60_000L)
        } catch (_: RuntimeException) {
            // Some builds reject foreground promotion after a permission or visibility change.
            hide()
        }
    }

    private fun hide() {
        hidden = true
        finish()
    }

    private fun finish() {
        handler.removeCallbacks(expire)
        if (instance === this) instance = null
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onTimeout(startId: Int, fgsType: Int) = hide()

    override fun onDestroy() {
        handler.removeCallbacks(expire)
        if (instance === this) instance = null
        super.onDestroy()
    }
}
