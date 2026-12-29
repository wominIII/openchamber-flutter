package dev.openchamber.openchamber_flutter

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PointF
import android.graphics.RectF
import android.graphics.Typeface
import androidx.core.graphics.ColorUtils
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.roundToInt
import kotlin.math.sin

/** All geometry is in dp, including the 240-unit vector in the 288 dp system icon. */
internal class LaunchArt(context: Context, labelFont: Typeface? = null) {
    val motion = LaunchMotion()
    var dark = context.getColor(R.color.oc_background) == DARK_BG
    val caption = LaunchCaption(motion, labelFont)
    var bottom = 0f
    var reduced = false
    var handoffScale = 1f
    var handoffX = 0f
    var handoffY = 0f

    private val brush = Paint(Paint.ANTI_ALIAS_FLAG)
    private val pen = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeCap = Paint.Cap.ROUND
        strokeJoin = Paint.Join.ROUND
    }
    private val path = Path()
    private val opening = Path()
    private val clip = Path()
    private val transform = Matrix()
    private val rect = RectF()
    private val rim = Array(4) { PointF() }
    private val shutter = LaunchShutter(rim)
    private val head = PointF()
    private val tail = PointF()
    private val mid = PointF()
    private val marks = markIds.map { id ->
        lazy(LazyThreadSafetyMode.NONE) {
            context.getDrawable(id)!!.mutate().apply { setBounds(-48, -48, 48, 48) }
        }
    }
    private val markTints = IntArray(marks.size)
    private val ink get() = if (dark) DARK_INK else LIGHT_INK
    private val paper get() = if (dark) DARK_BG else LIGHT_BG
    private fun shade(value: Float) = ColorUtils.blendARGB(paper, ink, value.coerceIn(0f, 1f))
    private fun alpha(color: Int, value: Float) = ColorUtils.setAlphaComponent(
        color, (value * 255).roundToInt().coerceIn(0, 255),
    )

    private fun aperture(out: Path, width: Float, height: Float, fraction: Float) {
        val turn = 1 - ease(fraction, .04f, .92f)
        val w = width * fraction
        val h = (height + (width - height) * turn) * fraction
        val radius = min(min(w, h) * .27f, 58 * (1 - fraction * fraction))
        rect.set(-w / 2, -h / 2, w / 2, h / 2)
        out.rewind()
        out.addRoundRect(rect, radius, radius, Path.Direction.CW)
        transform.setRotate(45 * turn)
        transform.postScale(1f, 1 - .423f * turn)
        transform.postTranslate(width / 2, height / 2 - 14 * turn)
        out.transform(transform)
    }

    fun draw(canvas: Canvas, width: Float, height: Float) {
        if (width <= 0 || height <= 0 || motion.complete) return
        val reveal = motion.reveal
        val saved = canvas.save()
        if (reveal > 0) {
            // Punch through to the real Flutter surface. Never scale or snapshot the page.
            aperture(opening, width, height, reveal)
            clip.rewind()
            clip.fillType = Path.FillType.EVEN_ODD
            clip.addRect(0f, 0f, width, height, Path.Direction.CW)
            clip.addPath(opening)
            canvas.clipPath(clip)
        }
        canvas.drawColor(paper)
        if (reveal > 0) {
            // The edges of the closed plates expand into the edge of the screen.
            val spread = min(.33f, (1 - reveal) * .74f) * ease(reveal, 0f, .19f)
            val contrast = pulse(reveal, 0f, .18f, .93f)
            for (i in 8 downTo 1) {
                val q = i / 8f
                aperture(path, width, height, reveal + spread * q)
                pen.strokeWidth = .8f + 3.2f * (1 - q) * contrast
                pen.color = shade(contrast * (1 - q * .91f))
                canvas.drawPath(path, pen)
            }
        }
        canvas.translate(width / 2, height / 2)
        if (reveal < .24f) chamber(canvas, width, height)
        caption.draw(canvas, width, height, bottom, offset(height), hasCaptionRoom(width, height), ink, reduced)
        canvas.restoreToCount(saved)
        if (reveal > 0) {
            pen.strokeWidth = 1f + 3 * (1 - reveal)
            pen.color = alpha(ink, .78f * (1 - reveal))
            canvas.drawPath(opening, pen)
        }
    }

    private fun hasCaptionRoom(width: Float, height: Float) = height - 2 * bottom > 470 && width >= 260

    // Keep the status caption clear of the front wall on taller screens.
    private fun offset(height: Float) = ((height - 2 * bottom - 510f) * .115f).coerceIn(0f, 39f)

    private fun chamber(canvas: Canvas, width: Float, height: Float) {
        val scan = motion.scan
        val handoff = if (reduced) 0f else 1 - ease(motion.age, .36f, .64f)
        val light = if (reduced) 0f else motion.light
        val hit = if (reduced) 0f else motion.impact
        val compact = min(height / 680f, width / 375f).coerceIn(.5f, 1f)
        val breath = .019f * sin(motion.age * 2.2f)
        val size = 1 + (handoffScale - 1) * handoff + ((1.68f + breath) * compact - 1) * light
        val scale = 1.2f * size * (1 - .2f * scan) *
            (1 + .044f * hit) * (1 - .46f * motion.fold) * (1 - ease(motion.reveal, 0f, .24f))
        if (scale <= .001f) return
        val y = -20 * scan + handoffY * handoff + 3f * light * compact + 2.4f * hit
        val saved = canvas.save()
        canvas.translate(handoffX * handoff, y)
        canvas.scale(scale, scale * (1 - .078f * hit))
        val yaw = if (reduced) 0f else motion.yaw
        val c = 41.568f * cos(yaw)
        val s = 41.568f * sin(yaw)
        val pitch = ISO + .105f * light
        rim[0].set(s, -24f - c * pitch)
        rim[1].set(c, -24f + s * pitch)
        rim[2].set(-s, -24f + c * pitch)
        rim[3].set(-c, -24f - s * pitch)
        drawMouth(canvas, light)
        shutter.draw(canvas, motion, ink, paper, reduced)
        if (!reduced && motion.age > .36f && motion.exit < .36f) {
            arrivals(canvas, width / scale, height / scale, scale, y)
            waiting(canvas, width, height, scale, y)
        }
        drawWalls(canvas, light)
        canvas.restoreToCount(saved)
    }

    private fun drawMouth(canvas: Canvas, light: Float) {
        path.rewind()
        path.moveTo(rim[0].x, rim[0].y)
        for (i in 1..3) path.lineTo(rim[i].x, rim[i].y)
        path.close()
        brush.color = shade(.08f + .14f * light)
        canvas.drawPath(path, brush)
        pen.strokeWidth = 2.2f - 1.05f * light
        pen.color = ink
        canvas.drawPath(path, pen)
    }

    // Both front faces occlude the last part of a flight into the box.
    private fun drawWalls(canvas: Canvas, light: Float) {
        val b = rim[2]
        for (i in 0..1) {
            val a = if (i == 0) rim[3] else rim[1]
            path.rewind()
            path.moveTo(a.x, a.y)
            path.lineTo(b.x, b.y)
            path.lineTo(b.x, b.y + 48)
            path.lineTo(a.x, a.y + 48)
            path.close()
            val tone = if (i == 0) .74f + .28f * motion.yaw else .16f - .22f * motion.yaw
            brush.color = shade(tone * light)
            canvas.drawPath(path, brush)
            pen.color = ink
            pen.strokeWidth = 2.2f - 1.1f * light
            canvas.drawPath(path, pen)
            path.rewind()
            path.moveTo(a.x, a.y)
            path.lineTo(b.x, b.y)
            path.lineTo(a.x, a.y + 48)
            path.close()
            brush.color = alpha(ink, .11f + .04f * light)
            canvas.drawPath(path, brush)
            // A folded edge catches the light as the chamber turns.
            if (light > 0f) {
                pen.color = alpha(if (i == 0) paper else ink, .56f * light)
                pen.strokeWidth = .92f
                for (j in 0..2) {
                    val dy = 4.2f + j * 2.65f
                    canvas.drawLine(a.x, a.y + dy, b.x, b.y + dy, pen)
                }
            }
        }
    }

    // Alternate six curved approaches, keeping the lower pair clear of the device name.
    private fun flightPoint(out: PointF, slot: Int, width: Float, height: Float, u: Float) {
        val lane = lanes[slot % 6]
        val bend = sin(slot * 4.1f)
        val x = width / 2
        val y = height / 2
        val reach = min(x * .77f, 202f)
        val s = u + .066f * sin(TAU * u)
        val f = (1 - (s / .54f).coerceIn(0f, 1f)).pow(2.25f)
        val v = ((s - .27f) / .73f).coerceIn(0f, 1f)
        val k = 1 - v
        val startX: Float
        val startY: Float
        val arcX: Float
        val arcY: Float
        when (lane) {
            0 -> {
                startX = x * (.42f + .24f * bend); startY = -y - 27
                arcX = reach * .52f + 7 * bend; arcY = -min(y * .71f, 180f)
            }
            1 -> {
                startX = x + 31; startY = -y * (.18f + .22f * bend)
                arcX = reach + 6; arcY = -min(y * .39f, 105f) + 31 * bend
            }
            else -> {
                startX = x + 28; startY = min(y * .83f, 256f) + 24f * bend
                arcX = reach + 12; arcY = min(y * .36f, 125f)
            }
        }
        val dx = (startX * f + arcX * (1 - f)) * k * k * k + (reach * .86f + 6 * bend) * 3 * k * k * v +
            (17 + 6 * bend) * 3 * k * v * v + (3 + 2 * bend) * v * v * v
        val dy = (startY * f + arcY * (1 - f)) * k * k * k + laneY[lane] * 3 * k * k * v +
            (-94 + 8 * bend) * 3 * k * v * v + 9 * v * v * v
        out.set(if (slot % 2 == 0) -dx else dx, dy)
    }

    private fun arrivals(canvas: Canvas, width: Float, height: Float, scale: Float, offsetY: Float) {
        val top = -height / 2 + (36f - offsetY) / scale
        val bottomEdge = height / 2 - (max(32f, bottom) + offsetY) / scale
        val last = motion.latest
        for (slot in last downTo max(0, last - 9)) {
            val u = motion.flight(slot)
            if (u <= 0f || u >= 1f) continue
            flightPoint(head, slot, width, height, u)
            val inset = min(width / 2 - kotlin.math.abs(head.x), min(head.y - top, bottomEdge - head.y))
            val entry = ease(motion.art, .49f, .8f) * ease(u, 0f, .18f) * ease(inset * scale, 0f, 32f)
            val sink = ease(u, .72f, 1f)
            val radius = (12.2f + 2.3f * sin(slot * 2.1f) + 2 * sin(u * PI.toFloat())) *
                entry * (1 - .74f * sink) * min(1f, 1.36f / scale)
            if (radius < .35f) continue
            val streak = ease(u, .46f, .79f) * (1 - sink) * entry
            if (streak > 0) {
                flightPoint(tail, slot, width, height, u - .13f)
                flightPoint(mid, slot, width, height, u - .06f)
                pen.strokeWidth = 1f
                pen.color = alpha(ink, .26f * streak)
                path.rewind()
                path.moveTo(tail.x, tail.y)
                path.quadTo(mid.x, mid.y, head.x, head.y)
                canvas.drawPath(path, pen)
            }
            val index = slot % marks.size
            val mark = marks[index].value
            if (markTints[index] != ink) {
                mark.setTint(ink)
                markTints[index] = ink
            }
            mark.alpha = (255 * entry * (.83f + .17f * sin(u * PI.toFloat()))).roundToInt()
            val saved = canvas.save()
            if (u > .84f) canvas.clipPath(shutter.aboveFront)
            canvas.translate(head.x, head.y)
            canvas.rotate(7 * sin(5 * u + slot) + (if (slot % 2 == 0) 20 else -20) * sink)
            canvas.scale(radius / 48, radius / 48)
            mark.draw(canvas)
            canvas.restoreToCount(saved)
        }
    }

    private fun waiting(canvas: Canvas, width: Float, height: Float, scale: Float, offsetY: Float) {
        val t = motion.age
        val end = motion.exit
        val fade = motion.light * (1 - ease(end, .29f, .36f))
        if (fade <= 0) return
        val merge = ease(end, .20f, .28f)
        val fly = ease(end, .22f, .35f)
        val k = 1 - fly
        val compact = !hasCaptionRoom(width, height)
        val space = height / 2 - bottom
        if (compact && space < 152 && caption.hasLabel) return
        val y = min(space - 17, (if (compact) 128f else 121f + offset(height)) - 30 * motion.scan)
        val saved = canvas.save()
        canvas.translate(
            3 * k * fly * (k * 105 + fly * 91),
            k * k * k * (y - offsetY) / scale + 3 * k * fly * (k * 71 - fly * 130) + 8 * fly * fly * fly,
        )
        canvas.scale(1 / scale, 1 / scale)
        val check = motion.connected * (1 - motion.slow)
        for (i in 0..6) {
            val a = t * 3.72f + i * TAU / 7
            val z = .5f + .5f * cos(a)
            val weight = ((.24f + .76f * z) * (1 - check) + check) * (1 - ease(check, .68f, .98f) * (1 - merge))
            brush.color = alpha(ink, fade * weight)
            val x0 = (24 * sin(a) * (1 - check) + (i - 3) * 2.8f * check) * (1 - merge)
            val y0 = (5.2f * sin(2 * a) * (1 - check) + (5f - kotlin.math.abs(2 - i) * 2.8f) * check) * (1 - merge)
            val r = (1.5f + 2.4f * z) * (1 - check) + 1.9f * check
            path.rewind()
            path.moveTo(x0 - r, y0)
            path.lineTo(x0, y0 - r * ISO)
            path.lineTo(x0 + r, y0)
            path.lineTo(x0, y0 + r * ISO)
            path.close()
            canvas.drawPath(path, brush)
        }
        if (check > .45f && merge < 1f) {
            val size = 1 - merge
            pen.color = alpha(ink, fade * ease(check, .45f, 1f))
            pen.strokeWidth = 2.35f
            path.rewind()
            path.moveTo(-8.4f * size, -.6f * size)
            path.lineTo(-2.8f * size, 5f * size)
            path.lineTo(8.4f * size, -6.2f * size)
            canvas.drawPath(path, pen)
        }
        canvas.restoreToCount(saved)
    }

    companion object {
        private const val ISO = .577350269f
        private const val TAU = (2 * PI).toFloat()
        private val DARK_BG = Color.rgb(18, 15, 14)
        private val LIGHT_BG = Color.rgb(253, 252, 250)
        private val DARK_INK = Color.rgb(235, 231, 220)
        private val LIGHT_INK = Color.rgb(38, 37, 33)
        private val lanes = intArrayOf(0, 2, 1, 0, 2, 1)
        private val laneY = floatArrayOf(-122f, -94f, -54f)
        val markIds = intArrayOf(
            R.drawable.mark_claude, R.drawable.mark_gemini, R.drawable.mark_deepseek,
            R.drawable.mark_openai, R.drawable.mark_qwen, R.drawable.mark_mistral,
            R.drawable.mark_copilot, R.drawable.mark_cohere, R.drawable.mark_chatglm,
            R.drawable.mark_perplexity, R.drawable.mark_minimax, R.drawable.mark_huggingface,
            R.drawable.mark_meta, R.drawable.mark_spark, R.drawable.mark_stability,
            R.drawable.mark_doubao, R.drawable.mark_cerebras, R.drawable.mark_llamaindex,
            R.drawable.mark_nvidia,
        )
    }
}
