package dev.flocs.minute

import android.app.Activity
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService
import android.util.SizeF
import android.view.View
import android.widget.RemoteViews
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Record, pressed outside the app: a launcher shortcut, a Quick Settings tile
 * and a home-screen widget. See docs/eng/04-audio-capture.md §7.
 *
 * All three open [RecordActivity], which leaves a request here and brings the
 * app to the front. Dart takes the request and presses Record.
 *
 * Both values belong to the process on purpose. Written to disk, "Recording"
 * would outlive a process that was killed while recording, and a request would
 * wait for whoever opens the app next.
 *
 * Main thread only: activities, services, receivers and plain MethodChannels
 * all run there, so nothing here is locked.
 */
object QuickStart {
    enum class Recorder { IDLE, RECORDING, PAUSED }

    var recorder = Recorder.IDLE
        private set

    /** The tile while the shade is open. At any other time it has no one to tell. */
    var onRecorderChanged: (() -> Unit)? = null

    private var requested = false

    val hasRequest: Boolean get() = requested

    fun request() {
        requested = true
    }

    /** A request is good for one recording. */
    fun takeRequest(): Boolean = requested.also { requested = false }

    fun update(context: Context, recorder: Recorder) {
        this.recorder = recorder
        onRecorderChanged?.invoke()
        RecordWidgetProvider.refresh(context)
    }
}

/**
 * `dev.flocs.minute/quick_start` — requests on their way to Dart, and the
 * recorder's state on its way back.
 */
class QuickStartBridge(
    private val context: Context,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {

    private val channel = MethodChannel(messenger, "dev.flocs.minute/quick_start")

    init {
        channel.setMethodCallHandler(this)
        // A launcher keeps what a widget last showed, also when the process
        // that said "Recording" was killed.
        RecordWidgetProvider.refresh(context)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "takeRequest" -> result.success(QuickStart.takeRequest())
            "report" -> {
                val recorder = when (call.arguments) {
                    "idle" -> QuickStart.Recorder.IDLE
                    "recording" -> QuickStart.Recorder.RECORDING
                    "paused" -> QuickStart.Recorder.PAUSED
                    else -> return result.error("state", "unknown: ${call.arguments}", null)
                }
                QuickStart.update(context, recorder)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    /**
     * Tells Dart about a request. Called when the activity resumes, which
     * follows every request, and not before: the microphone's foreground
     * service only starts for an app that is in front.
     *
     * A request that launched the app usually finds nobody listening yet. It
     * stays until Dart asks for it.
     */
    fun announce() {
        if (QuickStart.hasRequest) channel.invokeMethod("requested", null)
    }

    /**
     * The engine is going, and a recording goes with it, without a word from
     * Dart. A request nobody took goes too: it must not start a recording when
     * the app is next opened for something else.
     */
    fun close() {
        channel.setMethodCallHandler(null)
        QuickStart.takeRequest()
        if (QuickStart.recorder != QuickStart.Recorder.IDLE) {
            QuickStart.update(context, QuickStart.Recorder.IDLE)
        }
    }
}

/**
 * The door all three entry points use. It has no window: it notes the request,
 * opens [MainActivity] and is gone.
 *
 * The request does not travel in [MainActivity]'s own intent, for three
 * reasons:
 * - The launcher starts a static shortcut with `FLAG_ACTIVITY_CLEAR_TASK`,
 *   which cannot be turned off. Pointed at [MainActivity] it would destroy the
 *   activity, its engine and the recording running in it.
 * - Android recreates a killed task from the intent that started it. The app
 *   opened from its icon the next day would start to record.
 * - [MainActivity] is exported, so any app could ask it to record. This one is
 *   not.
 */
class RecordActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Pressed on something that says there is a recording. When there no
        // longer is one, that opens the app and never starts another.
        if (intent.action == ACTION_RECORD || QuickStart.recorder != QuickStart.Recorder.IDLE) {
            QuickStart.request()
        }
        startActivity(
            // The launcher's own intent, so a later tap on the icon finds this
            // task rather than putting a second activity on it. CLEAR_TOP
            // reaches the running activity under a file picker; being
            // `singleTask`, it is handed the intent and not recreated.
            Intent.makeMainActivity(ComponentName(this, MainActivity::class.java))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP),
        )
        finish()
    }

    companion object {
        /** Also written out in `res/xml/shortcuts.xml`. */
        const val ACTION_RECORD = "dev.flocs.minute.action.RECORD"
        private const val ACTION_SHOW = "dev.flocs.minute.action.SHOW_RECORDING"

        /** What a press means to someone reading [recorder] off the thing they press. */
        fun intentFor(context: Context, recorder: QuickStart.Recorder): Intent =
            Intent(context, RecordActivity::class.java)
                .setAction(
                    if (recorder == QuickStart.Recorder.IDLE) ACTION_RECORD else ACTION_SHOW,
                )
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
    }
}

/**
 * The Quick Settings tile.
 *
 * Not an *active* tile, although this app knows when it changes: the system
 * keeps the last state of an active tile and shows it without asking, so one
 * that said "Recording" when the process was killed would go on saying it. This
 * one is asked each time the shade opens, and a new process answers "Record".
 */
class RecordTileService : TileService() {

    private val redraw: () -> Unit = ::draw

    override fun onStartListening() {
        draw()
        QuickStart.onRecorderChanged = redraw
    }

    override fun onStopListening() = stopListening()

    override fun onDestroy() {
        stopListening()
        super.onDestroy()
    }

    override fun onClick() {
        // Recording is something the phone's owner does, not whoever holds it.
        if (isLocked) unlockAndRun(::open) else open()
    }

    private fun stopListening() {
        // A new instance may be listening before this one is destroyed.
        if (QuickStart.onRecorderChanged === redraw) QuickStart.onRecorderChanged = null
    }

    private fun draw() {
        val tile = qsTile ?: return
        val says = when (QuickStart.recorder) {
            QuickStart.Recorder.IDLE -> null
            QuickStart.Recorder.RECORDING -> getString(R.string.recording)
            QuickStart.Recorder.PAUSED -> getString(R.string.paused)
        }
        // Lit means the microphone is open, as `live` does in the app.
        tile.state = if (QuickStart.recorder == QuickStart.Recorder.RECORDING) {
            Tile.STATE_ACTIVE
        } else {
            Tile.STATE_INACTIVE
        }
        tile.subtitle = says
        tile.stateDescription = says
        tile.updateTile()
    }

    private fun open() {
        val intent = RecordActivity.intentFor(this, QuickStart.recorder)
        if (Build.VERSION.SDK_INT >= 34) {
            startActivityAndCollapse(
                PendingIntent.getActivity(this, 0, intent, PendingIntent.FLAG_IMMUTABLE),
            )
        } else {
            @Suppress("DEPRECATION", "StartActivityAndCollapseDeprecated")
            startActivityAndCollapse(intent)
        }
    }
}

/**
 * The home-screen widget: the Record control on the `panel` surface.
 *
 * What it shows is handed to the launcher, which keeps it. Everything that can
 * change with the system's theme is therefore a resource, resolved by the
 * launcher, and never a colour read here.
 */
class RecordWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        manager.updateAppWidget(ids, views(context))
    }

    companion object {
        /** Width in dp at which mark and word fit side by side, at normal text size. */
        private const val WIDE_FROM = 130f

        fun refresh(context: Context) {
            // Null on a phone without widgets.
            val manager: AppWidgetManager = AppWidgetManager.getInstance(context) ?: return
            val ids = manager.getAppWidgetIds(ComponentName(context, RecordWidgetProvider::class.java))
            if (ids.isNotEmpty()) manager.updateAppWidget(ids, views(context))
        }

        private fun views(context: Context): RemoteViews {
            val compact = views(context, R.layout.record_widget)
            // Android 11 cannot choose by size. The mark over the word works at
            // any of them.
            if (Build.VERSION.SDK_INT < 31) return compact
            val wideFrom = WIDE_FROM * context.resources.configuration.fontScale
            return RemoteViews(
                mapOf(
                    SizeF(40f, 40f) to compact,
                    SizeF(wideFrom, 40f) to views(context, R.layout.record_widget_wide),
                ),
            )
        }

        private fun views(context: Context, layout: Int): RemoteViews {
            val recorder = QuickStart.recorder
            val live = recorder == QuickStart.Recorder.RECORDING
            val (word, description) = when (recorder) {
                QuickStart.Recorder.IDLE -> R.string.record to R.string.record_description
                QuickStart.Recorder.RECORDING -> R.string.recording to R.string.recording_description
                QuickStart.Recorder.PAUSED -> R.string.paused to R.string.paused_description
            }
            return RemoteViews(context.packageName, layout).apply {
                setInt(
                    android.R.id.background,
                    "setBackgroundResource",
                    if (live) R.drawable.record_widget_live else R.drawable.record_widget_panel,
                )
                setImageViewResource(
                    R.id.mark,
                    if (live) R.drawable.record_mark_live else R.drawable.record_mark,
                )
                // Two words, one shown: a text's colour can only be set to a
                // colour, which would not follow the theme.
                setTextViewText(R.id.word, context.getString(word))
                setTextViewText(R.id.word_live, context.getString(word))
                setViewVisibility(R.id.word, if (live) View.GONE else View.VISIBLE)
                setViewVisibility(R.id.word_live, if (live) View.VISIBLE else View.GONE)
                setContentDescription(android.R.id.background, context.getString(description))
                setOnClickPendingIntent(
                    android.R.id.background,
                    PendingIntent.getActivity(
                        context,
                        0,
                        RecordActivity.intentFor(context, recorder),
                        PendingIntent.FLAG_IMMUTABLE,
                    ),
                )
            }
        }
    }
}
