package dev.openchamber.openchamber_flutter

import android.view.animation.PathInterpolator
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.sin

internal fun ease(t: Float, from: Float, to: Float): Float {
    val x = ((t - from) / (to - from)).coerceIn(0f, 1f)
    return x * x * (3 - 2 * x)
}

internal fun pulse(t: Float, from: Float, peak: Float, to: Float) =
    ease(t, from, peak) - ease(t, peak, to)

/** One monotonic clock. The launcher, network and renderer never wait for each other. */
internal class LaunchMotion {
    companion object {
        const val INTRO_MS = 360L
        private const val CADENCE = .208f
        private val revealCurve = PathInterpolator(.34f, .04f, .16f, 1f)
    }

    var age = 0f
        private set
    var phase = "boot"
        private set
    private var stageAt = 0f
    private var statusAt = 0f
    private var readyAt: Float? = null
    private var quick = 0f
    private var fromScan = false
    var exit = 0f
        private set
    var reveal = 0f
        private set
    var art = 0f
        private set
    var travel = 0f
        private set
    var joints = 0f
        private set
    var yaw = 0f
        private set
    var impact = 0f
        private set
    val complete get() = exit >= 1f
    val showWordmark get() = (readyAt ?: age) >= .5f
    val phaseAge get() = (age - stageAt).coerceAtLeast(0f)
    val restore get() = if (phase == "restoring") phaseAge else 0f
    val scan get() = if (fromScan) 1 - ease(restore, 0f, .46f) else 0f
    // A fast connection can accelerate the sliders more than the whole box.
    // Spread the scale and lighting change across the available opening time.
    val light get() = ease(age + .18f * quick * ease(exit, 0f, .25f), .36f, .86f) *
        (1 - ease(exit, .50f, .64f))
    val fold get() = ease(exit, .60f, .735f)
    val connected get() = if (phase == "restoring") ease(restore + .11f * ease(exit, 0f, .16f), 0f, .30f) else 0f
    val slow get() = ease(restore, 9.8f, 10.1f)
    val captionFold get() = ease(exit, .24f, .49f)
    val captionRise get() = ease(age, statusAt, statusAt + .24f)

    fun update(seconds: Float, stage: String) {
        age = seconds
        if (stage == "ready") {
            // Preserve the last label while closing. Never replay an earlier phase.
            if (readyAt == null) readyAt = max(.38f, age)
        } else {
            readyAt = null
            if (phase != stage) {
                if (stage != "restoring" || phase == "boot") statusAt = age
                phase = stage
                stageAt = age
                if (phase != "restoring") fromScan = phase == "scanning"
            }
        }
        val ready = readyAt
        quick = 1 - ease(ready ?: 1f, .38f, .95f)
        exit = if (ready == null) 0f else ((age - ready) / (1.24f - .21f * quick)).coerceIn(0f, 1f)
        art = age + .42f * quick * ease(exit, 0f, .22f)
        reveal = revealCurve.getInterpolation(((exit - .65f) / .35f).coerceIn(0f, 1f))

        // Match the vector's first third of the stroke, including a handoff
        // halfway through its AccelerateDecelerateInterpolator.
        val intro = .5f - .5f * cos(PI.toFloat() * (age * 1000 / INTRO_MS).coerceIn(0f, 1f))
        val retract = (intro + 2 * ease(art, .36f, .92f)) / 3
        // Let the final mark clear the rim, then seat the four edges together.
        val close = .76f * ease(exit, .33f, .495f) + .24f * ease(exit, .478f, .565f)
        travel = retract * (1 - close)
        joints = intro * (1 - ease(exit, .565f, .64f))
        yaw = .095f * sin((art - 1.04f) * 1.33f + .8f) * light * (1 - ease(exit, .30f, .565f))
        impact = pulse(exit, .533f, .575f, .64f)
    }

    val latest get() = floor(((readyAt ?: age) + .33f) / CADENCE).toInt()
    fun flight(slot: Int): Float {
        val u = ((age + .33f - slot * CADENCE) / 1.57f).coerceIn(0f, 1f)
        val end = .329f - (latest - slot).coerceIn(0, 8) * .011f
        return u + (1 - u) * ease(exit, 0f, end)
    }
}
