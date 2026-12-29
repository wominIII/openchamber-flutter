package dev.openchamber.openchamber_flutter

import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Typeface
import android.text.TextPaint
import android.text.TextUtils
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/** A stable device name and a separate, vertically rolling connection state. */
internal class LaunchCaption(private val motion: LaunchMotion, font: Typeface?) {
    private val brand = TextPaint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
        typeface = Typeface.create("sans-serif-medium", Typeface.NORMAL)
        textSize = 25f
        letterSpacing = -.032f
        textAlign = Paint.Align.CENTER
    }
    private val text = TextPaint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
        typeface = font
        textSize = 13.5f
    }
    private var device = ""
    private var pending = ""
    private var linked = ""
    private var delayed = ""
    private var width = 0f
    private var name = ""
    private var slowLabel = ""
    private var start = 0f
    private var mark = 0f
    private var status = 0f
    private var pendingWidth = 0f
    private var linkedWidth = 0f
    private var slowWidth = 0f
    val hasLabel get() = pending.isNotBlank()

    fun setLabels(name: String, connecting: String, connected: String, slow: String) {
        if (device == name && pending == connecting && linked == connected && delayed == slow) return
        device = name
        pending = connecting
        linked = connected
        delayed = slow
        width = 0f
    }

    private fun measure(available: Float) {
        if (width == available) return
        width = available
        pendingWidth = text.measureText(pending)
        linkedWidth = text.measureText(linked)
        val stateWidth = max(pendingWidth, linkedWidth)
        val space = width - stateWidth - 24f
        name = if (device.isBlank() || space < 25f) "" else
            TextUtils.ellipsize(device, text, space, TextUtils.TruncateAt.END).toString()
        val nameWidth = if (name.isEmpty()) 0f else text.measureText(name) + 24f
        start = -(nameWidth + stateWidth) / 2
        mark = start + nameWidth - 12f
        status = start + nameWidth + stateWidth / 2
        slowLabel = TextUtils.ellipsize(delayed, text, width, TextUtils.TruncateAt.END).toString()
        slowWidth = text.measureText(slowLabel)
    }

    fun draw(canvas: Canvas, screenWidth: Float, height: Float, bottom: Float, offset: Float,
             spacious: Boolean, ink: Int, reduced: Boolean) {
        val withBrand = spacious && !reduced
        val end = if (reduced) 0f else motion.exit
        if (end >= .54f || (withBrand && !motion.showWordmark)) return
        val y = if (withBrand) min(170f + offset, height / 2 - bottom - 52f) - 26f * motion.scan
            else min(98f, height / 2 - bottom - 26f) - 13f * motion.scan
        if (withBrand) {
            val rise = ease(motion.age, .50f, .89f)
            val fold = ease(end, .28f, .54f)
            val saved = canvas.save()
            canvas.translate(0f, y + 13f * (1 - rise) - 24f * fold)
            val scale = 1 - .08f * (1 - rise) - .12f * fold
            canvas.scale(scale, scale)
            brand.color = ink
            brand.alpha = (255 * rise * (1 - fold)).roundToInt()
            canvas.drawText("OpenChamber", 0f, 0f, brand)
            canvas.restoreToCount(saved)
        }
        if (!hasLabel) return
        val enter = if (reduced) 1f else motion.captionRise *
            if (withBrand) ease(motion.age, .62f, .97f) else 1f
        val leave = if (reduced) 0f else motion.captionFold
        if (enter <= 0 || leave >= 1) return
        measure(max(1f, screenWidth - 48f))
        val done = if (reduced) (if (motion.phase == "restoring") 1f else 0f) else motion.connected
        val slow = if (reduced) (if (motion.restore >= 10f) 1f else 0f) else motion.slow
        val row = canvas.save()
        val base = y + (if (withBrand) 26f else 0f) + 8f * (1 - enter) - 14f * leave
        canvas.translate(0f, base)
        val scale = 1 - .085f * leave
        canvas.scale(scale, scale)
        val opacity = 255 * enter * (1 - leave)
        val strength = opacity * (1 - slow)
        text.color = ink
        if (name.isNotEmpty()) {
            text.alpha = (strength * .90f).roundToInt()
            canvas.drawText(name, start, -7f * slow, text)
            text.alpha = (strength * .51f).roundToInt()
            canvas.drawCircle(mark, -4.7f - 7f * slow, 1.35f, text)
        }
        canvas.clipRect(-screenWidth / 2, -15f, screenWidth / 2, 5f)
        if (done < 1f) {
            text.alpha = (strength * .72f * (1 - done)).roundToInt()
            canvas.drawText(pending, status - pendingWidth / 2, -17f * done, text)
        }
        if (done > 0f) {
            text.alpha = (strength * .85f * done).roundToInt()
            canvas.drawText(linked, status - linkedWidth / 2, 17f * (1 - done) - 10f * slow, text)
        }
        if (slow > 0f) {
            text.alpha = (opacity * .78f * slow).roundToInt()
            canvas.drawText(slowLabel, -slowWidth / 2, 11f * (1 - slow), text)
        }
        canvas.restoreToCount(row)
    }
}
