package dev.openchamber.openchamber_flutter

import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Path
import android.graphics.PointF
import android.graphics.Shader
import androidx.core.graphics.ColorUtils
import kotlin.math.roundToInt
import kotlin.math.sin

/** Four interlocking sliders. All coordinates are on the same plane as the rim. */
internal class LaunchShutter(private val rim: Array<PointF>) {
    private val fill = Paint(Paint.ANTI_ALIAS_FLAG)
    private val line = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeJoin = Paint.Join.ROUND
    }
    private val path = Path()
    private val transform = Matrix()
    private var sheen: LinearGradient? = null
    private var lastInk = 0
    private val tones = floatArrayOf(.57f, .92f, .71f, .43f)
    private val lips = floatArrayOf(.55f, .15f, .38f)
    val sections = FloatArray(3)
    val corners = Array(4) { PointF() }
    val seams = Array(4) { PointF() }
    val ends = Array(4) { PointF() }
    val mouth = Path()
    // Occlude a descending mark only once it reaches the near edge of the hole.
    val aboveFront = Path()

    private fun alpha(color: Int, amount: Float) =
        ColorUtils.setAlphaComponent(color, (255 * amount).roundToInt().coerceIn(0, 255))

    private fun diamond(out: Path, radius: Float) {
        for (i in 0..3) {
            val x = rim[i].x * radius
            val y = (rim[i].y + 24) * radius - 24
            if (i == 0) out.moveTo(x, y) else out.lineTo(x, y)
        }
        out.close()
    }

    fun project(travel: Float) {
        val hole = .75f * travel
        // The nested edges travel progressively farther. Each section slips
        // under the next, leaving a narrow stack along the perimeter.
        sections[0] = .80f + .15f * travel
        sections[1] = .58f + .30f * travel
        sections[2] = .36f + .465f * travel
        val outer = sections[0]
        val a = (outer + hole) * .5f
        val b = (outer - hole) * .5f
        for (i in 0..3) {
            val p = rim[i]
            val q = rim[(i + 1) % 4]
            ends[i].set(p.x * hole, (p.y + 24) * hole - 24)
            corners[i].set(p.x * outer, (p.y + 24) * outer - 24)
            // Each panel ends exactly where its neighbour starts. Sliding the
            // joint along the rail keeps all four panels rectangular in plan.
            seams[i].set(a * p.x + b * q.x, a * (p.y + 24) + b * (q.y + 24) - 24)
        }
        mouth.rewind()
        diamond(mouth, hole)
        aboveFront.rewind()
        aboveFront.moveTo(ends[3].x, -256f)
        aboveFront.lineTo(ends[1].x, -256f)
        for (i in 1..3) aboveFront.lineTo(ends[i].x, ends[i].y)
        aboveFront.close()
    }

    private fun recess(canvas: Canvas, ink: Int, paper: Int, light: Float) {
        val save = canvas.save()
        canvas.clipPath(mouth)
        fill.color = alpha(paper, light)
        canvas.drawPath(mouth, fill)
        val depth = 8f * light
        // Back faces continue down inside the opening. Keep the centre clear.
        for (i in 3..4) {
            val p = ends[i % 4]
            val q = ends[(i + 1) % 4]
            path.rewind()
            path.moveTo(p.x, p.y)
            path.lineTo(q.x, q.y)
            path.lineTo(q.x, q.y + depth)
            path.lineTo(p.x, p.y + depth)
            path.close()
            fill.color = alpha(ink, light * if (i == 3) .16f else .30f)
            canvas.drawPath(path, fill)
        }
        canvas.restoreToCount(save)
    }

    private fun panels(canvas: Canvas, ink: Int, paper: Int, light: Float, motion: LaunchMotion) {
        if (lastInk != ink) {
            lastInk = ink
            sheen = LinearGradient(-24f, -9f, 24f, 9f, intArrayOf(
                alpha(ink, 0f), alpha(ink, .66f), alpha(ink, 0f),
            ), floatArrayOf(0f, .52f, 1f), Shader.TileMode.CLAMP)
        }
        transform.setTranslate(37f * sin(motion.art * 2.4f), -24f)
        sheen?.setLocalMatrix(transform)
        for (i in 0..3) {
            val j = (i + 1) % 4
            path.rewind()
            path.moveTo(ends[i].x, ends[i].y)
            path.lineTo(seams[i].x, seams[i].y)
            path.lineTo(corners[j].x, corners[j].y)
            path.lineTo(seams[j].x, seams[j].y)
            path.lineTo(ends[j].x, ends[j].y)
            path.close()
            fill.color = alpha(ColorUtils.blendARGB(paper, ink, tones[i]), .84f * light)
            canvas.drawPath(path, fill)
            fill.shader = sheen
            fill.alpha = (154 * light).roundToInt()
            canvas.drawPath(path, fill)
            fill.shader = null
        }
        // Paired shadow and catchlight on each sliding lip.
        for (i in 1..2) {
            path.rewind()
            diamond(path, sections[i])
            line.strokeWidth = .74f
            line.color = alpha(paper, .74f * light)
            canvas.drawPath(path, line)
            path.rewind()
            diamond(path, sections[i] - .026f)
            line.strokeWidth = .45f
            line.color = alpha(ink, .83f * light)
            canvas.drawPath(path, line)
        }
        line.strokeWidth = .8f
        line.color = alpha(ink, light)
        canvas.drawPath(mouth, line)
    }

    fun draw(canvas: Canvas, motion: LaunchMotion, ink: Int, paper: Int, reduced: Boolean) {
        val light = if (reduced) 0f else motion.light
        project(if (reduced) 0f else motion.travel)
        if (light > 0f) recess(canvas, ink, paper, light)
        // Same three nested paths as oc_launch.xml during the system handoff.
        for (i in sections.indices) {
            path.rewind()
            diamond(path, sections[i])
            // Wind the inner edge backwards, just like the animated vector.
            // Android resets the fill rule when a path is rewound.
            path.moveTo(ends[0].x, ends[0].y)
            for (j in 3 downTo 1) path.lineTo(ends[j].x, ends[j].y)
            path.close()
            fill.color = alpha(ink, lips[i])
            canvas.drawPath(path, fill)
        }
        if (light > 0f) panels(canvas, ink, paper, light, motion)
        if (reduced || motion.joints <= 0f) return
        line.color = alpha(paper, .8f * motion.joints)
        line.strokeWidth = 1f
        for (i in 0..3) {
            canvas.drawLine(seams[i].x, seams[i].y, ends[i].x, ends[i].y, line)
        }
    }
}
