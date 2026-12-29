package dev.openchamber.openchamber_flutter

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.PointF
import android.graphics.Typeface
import android.graphics.drawable.AnimatedVectorDrawable
import android.view.View
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import java.io.File
import kotlin.math.abs

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], qualifiers = "night-xxhdpi")
@GraphicsMode(GraphicsMode.Mode.NATIVE)
class LaunchTest {
    private val context get() = RuntimeEnvironment.getApplication()

    @Test fun systemSplashIsAnimatedAndUsesTheBoxArtwork() {
        val intro = context.getDrawable(R.drawable.oc_launch_intro)!!
        assertTrue(intro is AnimatedVectorDrawable)
        val frame = Bitmap.createBitmap(288, 288, Bitmap.Config.ARGB_8888)
        intro.setBounds(0, 0, 288, 288)
        intro.draw(Canvas(frame))
        assertTrue(frame.getPixel(144, 115) ushr 24 > 100)
        val view = Bitmap.createBitmap(288, 288, Bitmap.Config.ARGB_8888)
        LaunchArt(context).draw(Canvas(view), 288f, 288f)
        val bg = context.getColor(R.color.oc_background)
        val expected = Bitmap.createBitmap(288, 288, Bitmap.Config.ARGB_8888)
        Canvas(expected).apply {
            drawColor(bg)
            drawBitmap(frame, 0f, 0f, null)
        }
        var difference = 0L
        for (x in 80..208) for (y in 80..208) {
            difference += abs(Color.red(view.getPixel(x, y)) - Color.red(expected.getPixel(x, y)))
        }
        assertTrue("OS and native logo differ by $difference", difference < 129 * 129 * 4)
    }

    @Test fun systemAnimationEndsWhereNativeViewTakesOver() {
        val icon = context.getDrawable(R.drawable.oc_launch_intro) as AnimatedVectorDrawable
        val side = (288 * context.resources.displayMetrics.density).toInt()
        val iconView = View(context).apply { layout(0, 0, side, side) }
        val fromOs = Bitmap.createBitmap(side, side, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(fromOs)
        icon.setBounds(0, 0, side, side)
        icon.draw(canvas)
        icon.start()
        icon.stop()
        canvas.drawColor(context.getColor(R.color.oc_background))
        icon.draw(canvas)
        val view = LaunchView(context) { error("Unexpected dismissal") }
        view.layout(0, 0, side, side)
        val after = Bitmap.createBitmap(side, side, Bitmap.Config.ARGB_8888)
        view.takeOver(950L, iconView)
        view.draw(Canvas(after))
        val x = side / 2
        val y = side * 96 / 240
        val bg = context.getColor(R.color.oc_background)
        for ((name, image) in listOf("system" to fromOs, "native" to after)) {
            System.getenv("OC_PREVIEW_DIR")?.let { dir ->
                File(dir, "handoff-$name.png").outputStream().buffered().use {
                    image.compress(Bitmap.CompressFormat.PNG, 100, it)
                }
            }
            assertEquals("Nothing should lift above the box", bg, image.getPixel(x, side * 63 / 240))
            val centre = Color.red(image.getPixel(x, y))
            assertTrue("$name hole is closed ($centre)", centre < 55)
            assertTrue("Sliding edge is missing", Color.red(image.getPixel(x + side * 19 / 240, y)) > 105)
        }
        var delta = 0L
        for (ix in side / 4 until side * 3 / 4) for (iy in side / 4 until side / 2) {
            delta += abs(Color.red(fromOs.getPixel(ix, iy)) - Color.red(after.getPixel(ix, iy)))
        }
        assertTrue("Handoff difference $delta", delta < side * side / 8 * 4)
        assertTrue(view.isClickable)
        view.setStage("ready", "", "", true, true, 0f)
        after.eraseColor(Color.TRANSPARENT)
        view.draw(Canvas(after))
        assertEquals(Color.TRANSPARENT, after.getPixel(x, y))
        fromOs.recycle()
        after.recycle()
    }

    @Test fun shutterRetractsAlongTheRimThenMeetsAtTheCentre() {
        val m = LaunchMotion()
        m.update(0f, "boot")
        assertEquals(0f, m.travel, 0f)
        m.update(.18f, "boot")
        assertEquals(1f / 6f, m.travel, .0001f)
        m.update(.36f, "connecting")
        assertEquals(1f / 3f, m.travel, .0001f)
        m.update(.64f, "connecting")
        assertEquals(2f / 3f, m.travel, .0001f)
        m.update(1.04f, "ready")
        assertEquals(1f, m.travel, 0f)
        m.update(1.04f + .42f * 1.24f, "ready")
        assertTrue(m.travel in .4f..0.7f)
        m.update(1.04f + .565f * 1.24f, "ready")
        assertEquals(0f, m.travel, .0001f)
        assertEquals(1f, m.joints, .001f)
        assertEquals(0f, m.reveal, 0f)
        m.update(1.04f + .65f * 1.24f, "ready")
        assertEquals(0f, m.joints, 0f)
    }

    @Test fun allNineteenMonochromeMarksAreDrawable() {
        assertEquals(19, LaunchArt.markIds.toSet().size)
        assertEquals(R.drawable.mark_openai, LaunchArt.markIds[3])
        LaunchArt.markIds.forEach { id ->
            val drawable = context.getDrawable(id)!!
            drawable.setBounds(0, 0, 96, 96)
            val image = Bitmap.createBitmap(96, 96, Bitmap.Config.ARGB_8888)
            drawable.draw(Canvas(image))
            val pixels = IntArray(96 * 96)
            image.getPixels(pixels, 0, 96, 0, 0, 96, 96)
            assertTrue(context.resources.getResourceEntryName(id), pixels.count { Color.alpha(it) > 64 } in 400..8300)
            image.recycle()
        }
    }

    @Test fun rapidAndSlowReadinessFinishInOrderWithoutReopening() {
        for (ready in listOf(0f, .01f, .35f, .415f, .6f, 1.837f, 2.05f, 10f, 600f)) {
            val m = LaunchMotion()
            m.update(ready, "ready")
            val last = m.latest
            var previous = 0f
            for (step in 0..96) {
                m.update(ready + step / 60f, "ready")
                assertEquals(last, m.latest)
                if (m.exit >= .33f) assertEquals(1f, m.flight(last), .001f)
                if (m.exit >= .565f) {
                    assertEquals(0f, m.travel, .001f)
                    assertEquals(0f, m.yaw, .001f)
                }
                if (m.reveal > 0) {
                    assertEquals(0f, m.joints, .001f)
                    assertEquals(0f, m.impact, .001f)
                }
                assertTrue(m.reveal >= previous)
                previous = m.reveal
            }
            assertTrue(m.complete)
        }
    }

    @Test fun longWaitsKeepTheCentreOpenUntilTheLastMarkHasCleared() {
        val m = LaunchMotion()
        for (frame in 0..7200) {
            m.update(frame / 120f, "connecting")
            if (frame >= 111) assertEquals(1f, m.travel, .0001f)
        }
        for (ready in listOf(0f, .38f, .53f, .70f, .92f, 1.16f, 1.42f, 2.3f, 4.1f, 12f, 600f)) {
            m.update(ready, "restoring")
            for (frame in 0..180) {
                m.update(ready + frame / 120f, "ready")
                if (m.exit in .25f..0.33f) assertEquals(1f, m.travel, .0001f)
                if (m.exit > .33f && m.travel < 1f) assertEquals(1f, m.flight(m.latest), .0001f)
            }
        }
    }

    @Test fun readinessNeverReversesTheShutterBeforeItsFullStroke() {
        for (ready in listOf(.46f, .57f, .68f, .83f, 1.04f, 1.91f, 2.81f, 12.71f)) {
            val m = LaunchMotion()
            m.update(ready, "restoring")
            var previous = m.travel
            m.update(ready, "ready")
            assertEquals(previous, m.travel, 0f)
            var full = false
            for (frame in 1..160) {
                m.update(ready + frame / 120f, "ready")
                if (full) assertTrue(m.travel <= previous) else assertTrue(m.travel >= previous)
                if (m.travel == 1f) full = true
                previous = m.travel
            }
            assertTrue(full)
            assertEquals(0f, m.travel, 0f)
        }
    }

    private fun shutter() = LaunchShutter(arrayOf(
        PointF(0f, -48f), PointF(42f, -24f), PointF(0f, 0f), PointF(-42f, -24f),
    ))

    @Test fun allFourPanelsStayInsideTheLidAndTileTheAreaAroundTheOpening() {
        val shutter = shutter()
        fun area(vararg points: PointF): Float {
            var sum = 0f
            for (i in points.indices) {
                val p = points[i]; val q = points[(i + 1) % points.size]
                sum += p.x * q.y - p.y * q.x
            }
            return sum * .5f
        }
        for (step in 0..240) {
            val t = step / 240f
            shutter.project(t)
            val (outer, middle, inner) = shutter.sections
            assertTrue(outer < 1 && outer > middle && middle > inner && inner > .75f * t)
            val hole = area(*shutter.ends)
            assertEquals(42f * 48f * .75f * t * .75f * t, hole, .001f)
            val panel = (area(*shutter.corners) - hole) / 4
            for (i in 0..3) {
                val j = (i + 1) % 4
                val points = arrayOf(shutter.ends[i], shutter.seams[i], shutter.corners[j],
                    shutter.seams[j], shutter.ends[j])
                for (p in points) assertTrue(abs(p.x) / 42f + abs(p.y + 24f) / 24f <= 1f)
                assertEquals(panel, area(*points), .001f)
            }
        }
    }

    @Test fun markIsVisibleOverTheOpeningAndHiddenByBothFrontEdges() {
        val shutter = shutter()
        shutter.project(1f)
        val frame = Bitmap.createBitmap(100, 80, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(frame)
        canvas.translate(50f, 60f)
        canvas.clipPath(shutter.aboveFront)
        canvas.drawColor(Color.WHITE)
        assertEquals(Color.WHITE, frame.getPixel(50, 36))
        assertEquals(Color.WHITE, frame.getPixel(50, 52))
        assertEquals(Color.TRANSPARENT, frame.getPixel(50, 56))
        for (x in listOf(30, 70)) {
            assertEquals(Color.WHITE, frame.getPixel(x, 40))
            assertEquals(Color.TRANSPARENT, frame.getPixel(x, 45))
        }
        frame.recycle()
    }

    @Test fun centreIsClearWhileWaitingAndSealedBeforeTheRevealInBothThemes() {
        val shutter = shutter()
        val frame = Bitmap.createBitmap(400, 320, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(frame).apply { scale(4f, 4f); translate(50f, 60f) }
        for (ink in listOf(Color.WHITE, Color.BLACK)) {
            val paper = if (ink == Color.WHITE) Color.BLACK else Color.WHITE
            val m = LaunchMotion()
            fun draw() {
                canvas.drawColor(paper)
                shutter.draw(canvas, m, ink, paper, false)
            }
            m.update(2f, "connecting")
            draw()
            for (x in 186..214) for (y in 136..152) {
                assertEquals("Opening covered at $x, $y", paper, frame.getPixel(x, y))
            }
            assertTrue("Rail missing", frame.getPixel(346, 144) != paper)
            m.update(2f, "ready")
            m.update(2f + 1.24f * .64f, "ready")
            draw()
            assertEquals(0f, m.reveal, 0f)
            assertTrue(abs(Color.red(frame.getPixel(200, 144)) - Color.red(paper)) > 150)
        }
        frame.recycle()
    }

    @Test fun cachedConnectionStillShowsAFullOpeningThenClosesWithoutDelay() {
        for (hz in listOf(30, 60, 90, 120)) {
            val quick = LaunchMotion()
            var open = 0
            var closed = 0
            var light = 0f
            for (i in 0..hz * 3 / 2) {
                val t = i.toFloat() / hz
                quick.update(t, if (t < .12f) "boot" else "ready")
                assertTrue("Abrupt zoom at $hz Hz frame $i", (quick.light - light) * hz < 6.5f)
                light = quick.light
                if (quick.travel == 1f) open++
                if (open > 0 && quick.travel == 0f && quick.reveal == 0f) closed++
                if (t > .38f) assertFalse(quick.showWordmark)
                if (t >= 1.415f) assertTrue(quick.complete)
            }
            assertTrue("No clear opening at $hz Hz", open >= hz / 10)
            assertTrue("No closed lid at $hz Hz", closed >= hz / 15)
        }
    }

    @Test fun reducedMotionKeepsTheOriginalStaticMark() {
        val first = Bitmap.createBitmap(390, 844, Bitmap.Config.ARGB_8888)
        val later = first.copy(Bitmap.Config.ARGB_8888, true)
        val art = LaunchArt(context).apply { reduced = true }
        art.motion.update(0f, "boot")
        art.draw(Canvas(first), 390f, 844f)
        art.motion.update(.7f, "boot")
        art.draw(Canvas(later), 390f, 844f)
        assertTrue(first.sameAs(later))
        first.recycle()
        later.recycle()
    }

    @Test fun successfulConnectionRollsTheStatusWithoutDroppingTheDevice() {
        val scene = LaunchArt(context)
        scene.caption.setLabels("Studio", "Connecting", "Connected", "Still restoring the session…")
        val before = Bitmap.createBitmap(780, 1688, Bitmap.Config.ARGB_8888)
        val after = before.copy(Bitmap.Config.ARGB_8888, true)
        val m = scene.motion
        fun draw(time: Float, stage: String, bitmap: Bitmap) {
            m.update(time, stage)
            val canvas = Canvas(bitmap)
            canvas.scale(2f, 2f)
            scene.draw(canvas, 390f, 844f)
        }
        draw(.36f, "connecting", before)
        draw(2f, "connecting", before)
        draw(2f, "restoring", after)
        assertTrue("first restoration frame replaces the caption", before.sameAs(after))
        draw(2.15f, "restoring", after)
        assertEquals(.5f, m.connected, .001f)
        draw(2.35f, "restoring", after)
        var devicePixels = 0
        var statusChange = 0
        for (y in 1284..1324) for (x in 200..580) {
            val a = before.getPixel(x, y)
            val b = after.getPixel(x, y)
            if (x < 354) {
                assertEquals(a, b)
                if (Color.red(a) > 110) devicePixels++
            }
            if (a != b) statusChange++
        }
        assertTrue("device label is absent", devicePixels > 30)
        assertTrue("status did not change", statusChange > 100)
        draw(2.35f, "ready", before)
        assertTrue("first ready frame flickers", before.sameAs(after))
        assertEquals(0f, m.captionFold, .001f)
        m.update(2.8f, "ready")
        assertTrue(m.captionFold in 0.1f..0.9f)
        m.update(3f, "ready")
        assertEquals(1f, m.captionFold, .001f)
        before.recycle()
        after.recycle()
    }

    @Test fun passwordOrFailureDoesNotAnimateAConnectionSuccess() {
        val m = LaunchMotion()
        m.update(0f, "connecting")
        m.update(2f, "ready")
        m.update(2.23f, "ready")
        assertEquals(0f, m.connected, 0f)
        m.update(2.31f, "scanning")
        assertEquals(0f, m.exit, 0f)
        assertEquals(0f, m.connected, 0f)
        m.update(3f, "restoring")
        m.update(3.01f, "ready")
        m.update(3.24f, "ready")
        assertEquals(1f, m.connected, .001f)
        assertEquals(0f, m.captionFold, 0f)
    }

    @Test fun shutterAndCaptionStayClearOfTheSystemBars() {
        val dir = System.getenv("OC_PREVIEW_DIR")?.let(::File)
        val font = System.getenv("OC_PREVIEW_FONT")?.let { Typeface.createFromFile(it) }
        for ((w, h) in listOf(320 to 568, 360 to 784, 740 to 360, 1024 to 768)) {
            val art = LaunchArt(context, font).apply {
                dark = false
                bottom = 32f
                caption.setLabels("Studio — Design Workstation 04", "连接中", "已连接", "仍在恢复会话…")
            }
            val image = Bitmap.createBitmap(w * 2, h * 2, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(image).apply { scale(2f, 2f) }
            for (i in listOf(22, 37, 41, 43, 53, 77, 116, 134)) {
                art.motion.update(i / 60f, "connecting")
                art.draw(canvas, w.toFloat(), h.toFloat())
                for (x in w / 2..3 * w / 2 step 2) {
                    assertEquals("Top $w x $h frame $i", Color.rgb(253, 252, 250), image.getPixel(x, 56))
                    assertEquals("Bottom $w x $h frame $i", Color.rgb(253, 252, 250), image.getPixel(x, 2 * (h - 24)))
                }
                if (dir != null && (i == 43 || i == 77)) {
                    dir.mkdirs()
                    File(dir, "layout-$w-$i.png").outputStream().buffered().use {
                        image.compress(Bitmap.CompressFormat.PNG, 100, it)
                    }
                }
            }
            image.recycle()
        }
    }

    @Test fun retryScanRotationAndSlowConnection() {
        val art = LaunchArt(context).apply { dark = false }
        val m = art.motion
        m.update(0f, "scanning")
        m.update(.7f, "restoring")
        assertEquals(1f, m.scan, .001f)
        m.update(.93f, "restoring")
        assertEquals(.5f, m.scan, .001f)
        m.update(1.4f, "restoring")
        assertEquals(1f, m.connected, .001f)
        assertEquals(0f, m.slow, .001f)
        m.update(10.81f, "restoring")
        assertEquals(1f, m.slow, .001f)
        m.update(11f, "ready")
        m.update(11.9f, "ready")
        assertTrue(m.reveal in 0.01f..0.99f)
        val frame = Bitmap.createBitmap(2354, 1080, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(frame)
        canvas.scale(3f, 3f)
        art.draw(canvas, 2354f / 3, 360f)
        assertEquals(0, frame.getPixel(1177, 540))
        m.update(12f, "connecting")
        assertEquals(0f, m.reveal, .001f)
        assertFalse(m.complete)
        art.reduced = true
        art.draw(canvas, 2354f / 3, 360f)
        assertEquals(Color.rgb(253, 252, 250), frame.getPixel(0, 0))
        frame.recycle()
    }

    @Test fun renderNativePreview() {
        val dir = System.getenv("OC_PREVIEW_DIR")?.let(::File) ?: return
        dir.mkdirs()
        val all = System.getenv("OC_PREVIEW_VIDEO") == "1"
        val both = System.getenv("OC_PREVIEW_LIGHT") == "1"
        val backdrop = BitmapFactory.decodeFile(File(dir, "ready.png").path)
        val lightBackdrop = BitmapFactory.decodeFile(File(dir, "ready-light.png").path)
        val frame = Bitmap.createBitmap(780, 1688, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(frame)
        val font = System.getenv("OC_PREVIEW_FONT")?.let { Typeface.createFromFile(it) }
        val art = LaunchArt(context, font)
        val fast = LaunchArt(context, font)
        for (i in 0..359) {
            if (i < 108) fast.motion.update(i / 60f, if (i < 22) "boot" else "ready")
            val phase = when {
                i < 22 -> "boot"
                i < 194 -> "connecting"
                i < 246 -> "restoring"
                else -> "ready"
            }
            if (i == 22) {
                art.caption.setLabels("Studio", "连接中", "已连接", "仍在恢复会话…")
            }
            art.motion.update(i / 60f, phase)
            if (!all && i !in listOf(0, 9, 18, 21, 22, 25, 29, 32, 36, 38, 40, 42, 44, 46, 49, 53, 60, 68, 75, 83, 90, 100, 114, 118, 133, 140, 148, 158, 174, 185, 193, 194, 198, 202, 207, 212, 216, 230, 245, 254, 265, 272, 276, 283, 294, 296, 298, 299, 301, 304, 312, 323, 359)) continue
            fun draw(name: String, dark: Boolean, scene: LaunchArt = art) {
                canvas.drawColor(Color.BLACK)
                val page = if (dark) backdrop else lightBackdrop
                if (page != null) canvas.drawBitmap(page, 0f, 0f, null)
                canvas.save()
                canvas.scale(2f, 2f)
                scene.dark = dark
                scene.draw(canvas, 390f, 844f)
                canvas.restore()
                File(dir, "$name.png").outputStream().buffered().use {
                    frame.compress(Bitmap.CompressFormat.PNG, 100, it)
                }
            }
            draw(i.toString().padStart(4, '0'), true)
            if (both || i == 42 || i == 53 || i == 75 || i == 118 || i == 299) draw("light-$i", false)
            if (i < 108) draw("fast-$i", true, fast)
        }
        frame.recycle()
        backdrop?.recycle()
        lightBackdrop?.recycle()
    }
}
