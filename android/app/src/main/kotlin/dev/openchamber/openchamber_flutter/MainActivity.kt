package dev.openchamber.openchamber_flutter

import android.os.Build
import android.os.Bundle
import android.view.ViewGroup
import android.view.ViewGroup.LayoutParams.MATCH_PARENT
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var launch: LaunchView? = null
    private var channel: MethodChannel? = null
    private var capsule: TaskCapsule? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val first = showLaunch()
        if (Build.VERSION.SDK_INT >= 31) {
            splashScreen.setOnExitAnimationListener { splash ->
                // Read the OS clock rather than estimating engine initialization time.
                val start = splash.iconAnimationStart?.toEpochMilli() ?: 0L
                val elapsed = if (start > 0) System.currentTimeMillis() - start else 0L
                if (launch === first) first.takeOver(elapsed, splash.iconView)
                splash.remove()
                splashScreen.clearOnExitAnimationListener()
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        if (Build.VERSION.SDK_INT >= 36) {
            capsule = TaskCapsule(this, flutterEngine.dartExecutor.binaryMessenger)
        }
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dev.openchamber/launch").apply {
            setMethodCallHandler { call, result ->
                val stage = call.argument<String>("stage")
                if (call.method != "stage" || stage == null) {
                    result.notImplemented()
                } else {
                    val view = if (stage == "ready") launch else showLaunch()
                    view?.setStage(
                        stage, call.argument<String>("title").orEmpty(),
                        call.argument<String>("device").orEmpty(), call.argument<Boolean>("dark") == true,
                        call.argument<Boolean>("reduced") == true,
                        call.argument<Number>("bottom")?.toFloat() ?: 0f,
                        call.argument<String>("linked").orEmpty(), call.argument<String>("delayed").orEmpty(),
                    )
                    result.success(null)
                }
            }
        }
    }

    override fun onResume() {
        super.onResume()
        if (Build.VERSION.SDK_INT >= 36) capsule?.refresh()
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        if (Build.VERSION.SDK_INT >= 36 && requestCode == TaskCapsule.REQUEST) {
            capsule?.permissionReturned()
        } else {
            super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        }
    }

    private fun showLaunch(): LaunchView {
        launch?.let { return it }
        val view = LaunchView(this) { finished ->
            if (launch === finished) {
                (finished.parent as? ViewGroup)?.removeView(finished)
                launch = null
            }
        }
        launch = view
        addContentView(view, ViewGroup.LayoutParams(MATCH_PARENT, MATCH_PARENT))
        return view
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        if (Build.VERSION.SDK_INT >= 36) capsule?.close()
        capsule = null
        channel?.setMethodCallHandler(null)
        channel = null
        launch = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
