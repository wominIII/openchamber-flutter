package dev.openchamber.openchamber_flutter

import android.animation.ValueAnimator
import android.content.Context
import android.graphics.Canvas
import android.os.Build
import android.os.SystemClock
import android.provider.Settings
import android.view.View

/** A sibling of Flutter's SurfaceView, never a second activity or a web surface. */
internal class LaunchView(context: Context, private val onDone: (LaunchView) -> Unit) : View(context) {
    private val art = LaunchArt(context)
    private val density = resources.displayMetrics.density
    private var stage = "boot"
    private var authenticated = false
    private var start: Long? = null
    private val speed = Settings.Global.getFloat(
        context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f,
    )
    private val finish = Runnable { if (stage == "ready" && isAttachedToWindow) onDone(this) }

    init {
        isClickable = true
        importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_YES
        contentDescription = "OpenChamber"
        art.reduced = speed == 0f
        if (Build.VERSION.SDK_INT >= 29) isForceDarkAllowed = false
    }

    fun takeOver(elapsed: Long, icon: View?) {
        val played = (elapsed / speed.coerceAtLeast(.1f)).toLong().coerceIn(0, LaunchMotion.INTRO_MS)
        start = SystemClock.uptimeMillis() - played
        if (icon != null && icon.width > 0 && width > 0) {
            val system = IntArray(2)
            val local = IntArray(2)
            icon.getLocationOnScreen(system)
            getLocationOnScreen(local)
            art.handoffX = (system[0] - local[0] + (icon.width - width) / 2f) / density
            art.handoffY = (system[1] - local[1] + (icon.height - height) / 2f) / density
            art.handoffScale = (icon.width / (288f * density)).coerceIn(.6f, 1.5f)
        }
        invalidate()
    }

    fun setStage(
        next: String, title: String, device: String, dark: Boolean, reduced: Boolean, bottom: Float,
        linked: String = "", delayed: String = "",
    ) {
        removeCallbacks(finish)
        stage = next
        art.dark = dark
        art.bottom = bottom
        art.reduced = reduced || if (Build.VERSION.SDK_INT >= 26) !ValueAnimator.areAnimatorsEnabled() else speed == 0f
        if (next != "ready") {
            authenticated = next == "restoring"
            art.caption.setLabels(device, title, linked, delayed)
            val status = if (next == "restoring") linked else title
            contentDescription = if (status.isBlank()) "OpenChamber" else "$status $device".trim()
            isClickable = true
        }
        invalidate()
    }

    override fun onDraw(canvas: Canvas) {
        val now = SystemClock.uptimeMillis()
        val origin = start ?: now.also { start = it }
        val seconds = (now - origin).coerceAtLeast(0) * .001f
        // A cached session can finish restoring between two display frames.
        if (authenticated && stage == "ready" && art.motion.phase != "restoring") {
            art.motion.update(seconds, "restoring")
        }
        art.motion.update(seconds, stage)
        if (art.motion.complete || (art.reduced && stage == "ready")) {
            post(finish)
            return
        }
        isClickable = art.motion.reveal < .9f
        val saved = canvas.save()
        canvas.scale(density, density)
        art.draw(canvas, width / density, height / density)
        canvas.restoreToCount(saved)
        if (!art.reduced) {
            postInvalidateOnAnimation()
        } else if (stage == "restoring" && art.motion.restore < 10) {
            postInvalidateDelayed(((10 - art.motion.restore) * 1000).toLong() + 1)
        }
    }

    override fun onDetachedFromWindow() {
        removeCallbacks(finish)
        super.onDetachedFromWindow()
    }
}
