package dev.flocs.minute

import android.Manifest
import android.app.Activity
import android.content.ContentResolver
import android.content.ContentUris
import android.content.pm.PackageManager
import android.database.Cursor
import android.os.Handler
import android.os.Looper
import android.provider.CalendarContract.Attendees
import android.provider.CalendarContract.Instances
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlin.concurrent.thread

/**
 * `dev.flocs.minute/calendar` — the events around the start of a recording, to
 * name it after the meeting it is of. See docs/eng/04-audio-capture.md §8.
 *
 * What is read of an event is its title, its times, and whether it was cancelled
 * or declined. Not who else is coming, not where, not what it says.
 *
 * The permission is asked for here and not by `permission_handler`, which
 * refuses to ask for reading a calendar unless the app also declares that it
 * writes to it.
 */
class CalendarBridge(
    private val activity: Activity,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {

    private val main = Handler(Looper.getMainLooper())

    private var pendingRequest: MethodChannel.Result? = null

    init {
        MethodChannel(messenger, "dev.flocs.minute/calendar").setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "access" -> result.success(if (isGranted()) GRANTED else DENIED)
            "requestAccess" -> requestAccess(result)
            "events" -> {
                val from = call.argument<Number>("fromMs")?.toLong()
                val to = call.argument<Number>("toMs")?.toLong()
                if (from == null || to == null) {
                    result.error("arguments", "no window", null)
                } else {
                    readEvents(from, to, result)
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun isGranted(): Boolean =
        activity.checkSelfPermission(Manifest.permission.READ_CALENDAR) ==
            PackageManager.PERMISSION_GRANTED

    private fun requestAccess(result: MethodChannel.Result) {
        if (isGranted()) {
            result.success(GRANTED)
            return
        }
        if (pendingRequest != null) {
            result.error("busy", "the question is already on the screen", null)
            return
        }
        pendingRequest = result
        activity.requestPermissions(arrayOf(Manifest.permission.READ_CALENDAR), REQUEST_ACCESS)
    }

    /** Returns true when the answer was ours. */
    fun onRequestPermissionsResult(requestCode: Int): Boolean {
        if (requestCode != REQUEST_ACCESS) return false
        val result = pendingRequest ?: return true
        pendingRequest = null
        result.success(
            when {
                isGranted() -> GRANTED
                // Refused once: Android asks a second time.
                activity.shouldShowRequestPermissionRationale(
                    Manifest.permission.READ_CALENDAR,
                ) -> DENIED
                // Refused for good. A question that was closed without an
                // answer looks the same from here, and the way out it is given,
                // the phone's settings, works for both.
                else -> BLOCKED
            },
        )
        return true
    }

    /**
     * Off the main thread, because another app's provider answers, in its own
     * time. On a thread per call, so that one it never answers does not hold up
     * the next.
     */
    private fun readEvents(from: Long, to: Long, result: MethodChannel.Result) {
        val resolver = activity.contentResolver
        thread(name = "calendar") {
            try {
                val events = eventsBetween(resolver, from, to)
                main.post { result.success(events) }
            } catch (e: Exception) {
                // A SecurityException when access was withdrawn. The message
                // can quote what was read, which the device log may not.
                main.post { result.error("calendar", e.javaClass.simpleName, null) }
            }
        }
    }

    companion object {
        private const val REQUEST_ACCESS = 0x4d43

        // The names of Dart's CalendarAccess.
        private const val GRANTED = "granted"
        private const val DENIED = "denied"
        private const val BLOCKED = "blocked"

        private val COLUMNS = arrayOf(
            Instances.TITLE,
            Instances.BEGIN,
            Instances.END,
            Instances.ALL_DAY,
            Instances.SELF_ATTENDEE_STATUS,
            Instances.STATUS,
        )

        /**
         * `Instances` and not `Events`: it has a recurring meeting once for
         * each time it takes place. Only of the calendars their owner has
         * switched on.
         */
        private fun eventsBetween(
            resolver: ContentResolver,
            from: Long,
            to: Long,
        ): List<Map<String, Any?>> {
            val window = Instances.CONTENT_URI.buildUpon()
                .also { ContentUris.appendId(it, from) }
                .also { ContentUris.appendId(it, to) }
                .build()
            val cursor = resolver.query(window, COLUMNS, "${Instances.VISIBLE} = 1", null, null)
                ?: throw IllegalStateException("no calendar provider")
            return cursor.use {
                buildList { while (it.moveToNext()) add(eventAt(it)) }
            }
        }

        private fun eventAt(cursor: Cursor): Map<String, Any?> = mapOf(
            "title" to cursor.getString(0),
            "beginMs" to cursor.getLong(1),
            "endMs" to cursor.getLong(2),
            "allDay" to (cursor.getInt(3) != 0),
            "declined" to (cursor.getInt(4) == Attendees.ATTENDEE_STATUS_DECLINED),
            "cancelled" to (cursor.getInt(5) == Instances.STATUS_CANCELED),
        )
    }
}
