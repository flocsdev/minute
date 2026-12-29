package dev.flocs.minute

import android.app.ActivityManager
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.BatteryManager
import android.os.Debug
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import kotlin.concurrent.thread

/**
 * A `FragmentActivity` because the unlock prompt of App lock is a fragment
 * (`local_auth`). The engine lives in a fragment too, and that one resumes after
 * the activity does: see [onPostResume].
 */
class MainActivity : FlutterFragmentActivity() {

    private var audioFiles: AudioFilesBridge? = null
    private var quickStart: QuickStartBridge? = null
    private var backupFiles: BackupFilesBridge? = null
    private var calendar: CalendarBridge? = null

    /**
     * `dev.flocs.minute/memory` — what `InferenceScheduler` reads before every
     * model load.
     *
     * `MemoryInfo.availMem` is system-wide rather than per-process, which is
     * the honest number on Android: there is no per-app allocation limit the
     * way iOS has one, and the low-memory killer decides by whole-system
     * pressure. `totalMem` excludes the kernel and vendor carve-outs, so a
     * phone sold as 8 GB typically reports around 7.4 — the tier thresholds in
     * `memory_probe.dart` are set below the nominal figures for that reason.
     *
     * Both are field reads on an already-constructed struct, so this stays on
     * the platform thread.
     */
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "dev.flocs.minute/memory",
        ).setMethodCallHandler { call, result ->
            if (call.method == "power") {
                result.success(readPower())
                return@setMethodCallHandler
            }
            if (call.method == "graphics") {
                readGraphicsMemory(result)
                return@setMethodCallHandler
            }
            if (call.method == "storage") {
                // Where the archive lives. The cache, where a backup is
                // written, is on the same volume.
                result.success(filesDir.usableSpace)
                return@setMethodCallHandler
            }
            if (call.method != "read") {
                result.notImplemented()
                return@setMethodCallHandler
            }

            val manager = getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
            val info = ActivityManager.MemoryInfo()
            manager.getMemoryInfo(info)

            result.success(
                mapOf(
                    "totalBytes" to info.totalMem,
                    // `threshold` is where the low-memory killer starts work.
                    // Reporting availability above it would let a model load
                    // that is technically possible and practically fatal.
                    "availableBytes" to (info.availMem - info.threshold).coerceAtLeast(0L),
                ),
            )
        }

        // Import: the picker and share intents on the main thread, decoding on
        // a background task queue (docs/eng/10-import-export.md §3). A share
        // that launched the app is collected here; Dart takes it once it is up.
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        audioFiles = AudioFilesBridge(this, messenger).also { it.handleIntent(intent) }
        backupFiles = BackupFilesBridge(this, messenger)
        calendar = CalendarBridge(this, messenger)
        MethodChannel(
            messenger,
            "dev.flocs.minute/audio_decoder",
            StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue(),
        ).setMethodCallHandler(AudioDecoderBridge())

        // Record from the launcher, the tile and the widget. Not the activity:
        // the widget is told after it is gone.
        quickStart = QuickStartBridge(applicationContext, messenger)
        MethodChannel(messenger, "dev.flocs.minute/app_lock")
            .setMethodCallHandler(AppLockBridge(this))
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        quickStart?.close()
        quickStart = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    /**
     * Not `onResume`: Flutter hears that the app is in front from its fragment,
     * which resumes in here. A request announced before that would reach Dart
     * ahead of it, and be served by an app that still thinks it is away.
     */
    override fun onPostResume() {
        super.onPostResume()
        quickStart?.announce()
    }

    /**
     * Graphics memory this process holds, in bytes, for the model benchmark.
     * `/proc/self` does not show it: a model on the GPU keeps its weights in
     * memory the driver owns.
     *
     * `Debug.getMemoryInfo` walks the whole memory map, so it runs on its own
     * thread rather than stalling the UI.
     */
    private fun readGraphicsMemory(result: MethodChannel.Result) {
        thread(name = "graphics-memory") {
            val info = Debug.MemoryInfo()
            Debug.getMemoryInfo(info)
            val kilobytes = info.getMemoryStat("summary.graphics")?.toLongOrNull()
            runOnUiThread { result.success(kilobytes?.times(1024)) }
        }
    }

    /**
     * Battery level and whether it is plugged in, for the search backfill
     * (docs/eng/11-semantic-search-plan.md §0.9). The sticky
     * `ACTION_BATTERY_CHANGED` intent is a read of the last broadcast — no
     * receiver is registered and no permission is needed.
     */
    private fun readPower(): Map<String, Any> {
        val status = registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        val level = status?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1
        val scale = status?.getIntExtra(BatteryManager.EXTRA_SCALE, -1) ?: -1
        val plugged = status?.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) ?: 0
        return mapOf(
            "level" to if (level >= 0 && scale > 0) level * 100 / scale else -1,
            "charging" to (plugged != 0),
        )
    }

    /** A share while the app is running — `singleTask` routes it here. */
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        audioFiles?.handleIntent(intent)
    }

    @Deprecated("Deprecated in Java")
    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (audioFiles?.onActivityResult(requestCode, resultCode, data) == true) return
        if (backupFiles?.onActivityResult(requestCode, resultCode, data) == true) return
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        if (calendar?.onRequestPermissionsResult(requestCode) == true) return
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }
}
