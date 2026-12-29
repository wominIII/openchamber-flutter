package dev.openchamber.openchamber_flutter

import android.Manifest
import android.app.Activity
import android.app.Notification
import android.app.NotificationManager
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Looper
import androidx.core.app.NotificationCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.StandardMethodCodec
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.Robolectric
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import java.nio.ByteBuffer
import java.time.Duration

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36, 37])
class TaskNotificationTest {
    private val context get() = RuntimeEnvironment.getApplication()
    private val manager get() = context.getSystemService(NotificationManager::class.java)
    private val work = TaskNotification(TaskStage.working, true)

    @After fun reset() = TaskSyncService.update(context, null)

    // Exercise the same codec and request/response path as the Flutter settings page.
    private class TestChannel : BinaryMessenger {
        private var handler: BinaryMessenger.BinaryMessageHandler? = null
        private val codec = StandardMethodCodec.INSTANCE
        var response: Any? = null
        override fun setMessageHandler(channel: String, handler: BinaryMessenger.BinaryMessageHandler?) {
            assertEquals("dev.openchamber/task_capsule", channel)
            this.handler = handler
        }
        override fun send(channel: String, message: ByteBuffer?) = error("Unexpected platform message")
        override fun send(channel: String, message: ByteBuffer?, callback: BinaryMessenger.BinaryReply?) =
            error("Unexpected platform message")

        fun call(name: String, stage: String? = null): Any? {
            response = null
            val request = MethodCall(name, mapOf("zh" to true, "stage" to stage))
            handler!!.onMessage(codec.encodeMethodCall(request).apply { flip() }) { reply ->
                response = codec.decodeEnvelope(reply!!.apply { flip() })
            }
            return response
        }
    }

    @Test fun permissionIsRequestedOnlyByOptInAndDeniedRequestsNeverStartAService() {
        val activity = Robolectric.buildActivity(Activity::class.java).setup().get()
        val messenger = TestChannel()
        val controller = TaskCapsule(activity, messenger)
        shadowOf(context).denyPermissions(Manifest.permission.POST_NOTIFICATIONS)
        shadowOf(manager).setNotificationsEnabled(false)
        assertEquals(false, (messenger.call("status") as Map<*, *>)["enabled"])
        messenger.call("update", "thinking")
        assertNull(shadowOf(activity).lastRequestedPermission)
        assertNull(messenger.call("enable"))
        val requested = shadowOf(activity).lastRequestedPermission!!
        assertEquals(TaskCapsule.REQUEST, requested.requestCode)
        assertEquals(listOf(Manifest.permission.POST_NOTIFICATIONS), requested.requestedPermissions.toList())
        controller.permissionReturned()
        assertEquals(false, (messenger.response as Map<*, *>)["enabled"])
        assertEquals(false, messenger.call("preview"))
        assertNull(shadowOf(context).nextStartedService)
        assertTrue(manager.activeNotifications.isEmpty())
        controller.close()
    }

    @Test fun localPreviewYieldsToARealTaskAndDisablingCleansUp() {
        val activity = Robolectric.buildActivity(Activity::class.java).setup().get()
        val messenger = TestChannel()
        val controller = TaskCapsule(activity, messenger)
        shadowOf(context).grantPermissions(Manifest.permission.POST_NOTIFICATIONS)
        shadowOf(manager).setNotificationsEnabled(true)
        assertEquals(true, (messenger.call("enable") as Map<*, *>)["enabled"])
        assertEquals(true, messenger.call("preview"))
        assertEquals(true, (messenger.call("status") as Map<*, *>)["testing"])
        assertNull(shadowOf(context).nextStartedService)
        messenger.call("update", "tools")
        assertFalse(manager.activeNotifications.any { it.id == TaskNotification.PREVIEW_ID })
        assertEquals(false, messenger.call("preview"))
        val intent = shadowOf(context).nextStartedService!!
        val service = Robolectric.buildService(TaskSyncService::class.java, intent)
            .create().startCommand(0, 1).get()
        assertEquals("执行中", shadowOf(service).lastForegroundNotification.shortCriticalText)
        assertEquals(false, (messenger.call("disable") as Map<*, *>)["enabled"])
        assertTrue(shadowOf(service).isForegroundStopped)
        assertTrue(manager.activeNotifications.isEmpty())
        controller.close()
    }

    @Test fun frameworkRecognizesPromotableActivitiesInBothLanguages() {
        for (chinese in listOf(true, false)) {
            for (stage in TaskStage.entries) {
                val n = TaskNotification(stage, chinese).build(context)
                assertTrue("$stage", n.hasPromotableCharacteristics())
                assertTrue(NotificationCompat.isRequestPromotedOngoing(n))
                if (android.os.Build.VERSION.SDK_INT > 36) {
                    assertFalse(n.extras.getBoolean(Notification.EXTRA_COLORIZED))
                }
                assertTrue(n.flags and Notification.FLAG_ONGOING_EVENT != 0)
                assertTrue(n.flags and Notification.FLAG_ONLY_ALERT_ONCE != 0)
                assertTrue(n.flags and Notification.FLAG_LOCAL_ONLY != 0)
                assertEquals(Notification.VISIBILITY_PRIVATE, n.visibility)
                assertEquals(if (chinese) stage.zh else stage.en, n.shortCriticalText)
                assertTrue(n.shortCriticalText!!.length in 1..7)
                assertEquals(R.drawable.ic_task_live, n.smallIcon.resId)
                assertTrue(n.contentIntent!!.isImmutable)
                assertEquals(MainActivity::class.java.name, shadowOf(n.contentIntent).savedIntent.component!!.className)
                assertEquals(TaskNotification.CHANNEL, n.channelId)
            }
        }
    }

    @Test fun taskChannelIsSilentAndPreviewHasAnIndependentExpiry() {
        work.createChannel(context)
        val channel = manager.getNotificationChannel(TaskNotification.CHANNEL)!!
        assertEquals(NotificationManager.IMPORTANCE_LOW, channel.importance)
        assertNull(channel.sound)
        assertFalse(channel.shouldVibrate())
        assertFalse(channel.canShowBadge())
        val preview = work.copy(stage = TaskStage.preview).build(context)
        assertEquals(8_000L, preview.timeoutAfter)
        assertNull(preview.deleteIntent)
        assertTrue(preview.extras.getBoolean(Notification.EXTRA_PROGRESS_INDETERMINATE))
        val working = work.build(context)
        assertEquals(0L, working.timeoutAfter)
        assertNotNull(working.deleteIntent)
        assertEquals(working.deleteIntent, working.actions.single().actionIntent)
        assertTrue(working.deleteIntent!!.isImmutable)
    }

    private fun start(task: TaskNotification = work): TaskSyncService {
        task.createChannel(context)
        TaskSyncService.update(context, task)
        val intent = shadowOf(context).nextStartedService!!
        return Robolectric.buildService(TaskSyncService::class.java, intent)
            .create().startCommand(0, 1).get()
    }

    @Test fun stagesReuseOneServiceAndOneNotificationUntilIdle() {
        val service = start()
        val shadow = shadowOf(service)
        assertEquals(ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC, service.foregroundServiceType)
        for (stage in listOf(TaskStage.thinking, TaskStage.tools, TaskStage.permission, TaskStage.writing)) {
            TaskSyncService.update(context, work.copy(stage = stage))
            assertEquals(stage.zh, shadow.lastForegroundNotification.shortCriticalText)
            assertEquals(TaskNotification.ID, shadow.lastForegroundNotificationId)
            assertNull(shadowOf(context).nextStartedService)
        }
        TaskSyncService.update(context, null)
        assertTrue(shadow.isForegroundStopped)
        assertTrue(shadow.notificationShouldRemoved)
    }

    @Test fun dismissalMutesOnlyThatTaskAndLateActionsCannotStopTheNextOne() {
        val first = start()
        val hide = shadowOf(shadowOf(first).lastForegroundNotification.deleteIntent).savedIntent
        first.onStartCommand(hide, 0, 2)
        assertTrue(shadowOf(first).isForegroundStopped)
        TaskSyncService.update(context, work.copy(stage = TaskStage.writing))
        assertNull(shadowOf(context).nextStartedService)
        TaskSyncService.update(context, null)
        val next = start()
        next.onStartCommand(hide, 0, 3)
        assertFalse(shadowOf(next).isForegroundStopped)
        next.onTimeout(3, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        assertTrue(shadowOf(next).isForegroundStopped)
    }

    @Test fun disconnectExpiresUnlessTheStreamRecovers() {
        val service = start(work.copy(stage = TaskStage.reconnecting))
        val clock = shadowOf(Looper.getMainLooper())
        clock.idleFor(Duration.ofSeconds(45))
        TaskSyncService.update(context, work)
        clock.idleFor(Duration.ofSeconds(20))
        assertFalse(shadowOf(service).isForegroundStopped)
        TaskSyncService.update(context, work.copy(stage = TaskStage.reconnecting))
        clock.idleFor(Duration.ofSeconds(61))
        assertTrue(shadowOf(service).isForegroundStopped)
    }

    @Test fun finishingBeforeServiceCreationCannotResurrectTheNotification() {
        TaskSyncService.update(context, work)
        TaskSyncService.update(context, null)
        val intent = Intent(context, TaskSyncService::class.java)
        val service = Robolectric.buildService(TaskSyncService::class.java, intent)
            .create().startCommand(0, 1).get()
        assertNull(shadowOf(service).lastForegroundNotification)
    }
}
