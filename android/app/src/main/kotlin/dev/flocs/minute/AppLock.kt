package dev.flocs.minute

import android.app.Activity
import android.os.Build
import android.view.WindowManager
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * `dev.flocs.minute/app_lock` — what App lock needs of the window. The lock
 * itself is in Dart (`lib/features/app_lock/`), and the unlock prompt is
 * `local_auth`'s.
 */
class AppLockBridge(private val activity: Activity) : MethodChannel.MethodCallHandler {

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "conceal" -> {
                conceal(call.arguments == true)
                result.success(null)
            }
            // Never `finish()`: the engine goes with the activity, and a
            // recording with the engine.
            "leave" -> {
                activity.moveTaskToBack(true)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    /**
     * Keeps the page that was open out of the list of recent apps. Before
     * Android 13 the only way to do that is to have the whole window treated as
     * secret, which stops screenshots of it as well.
     */
    private fun conceal(on: Boolean) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            activity.setRecentsScreenshotEnabled(!on)
        } else {
            val secure = WindowManager.LayoutParams.FLAG_SECURE
            activity.window.setFlags(if (on) secure else 0, secure)
        }
    }
}
