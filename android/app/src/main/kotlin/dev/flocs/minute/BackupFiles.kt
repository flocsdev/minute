package dev.flocs.minute

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import android.os.SystemClock
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import android.system.ErrnoException
import android.system.OsConstants
import android.util.Log
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.io.SyncFailedException
import java.util.concurrent.Executors

/**
 * `dev.flocs.minute/backup_files` — a backup written to the place the user
 * picked. See docs/eng/10-import-export.md §6.
 *
 * The document exists, empty, from the moment it is picked, and a backup that
 * is not finished must not stay there looking like one. So the bridge remembers
 * which document is unfinished, in preferences and not in memory: a process
 * killed halfway deletes it at the next launch.
 *
 * A document that already held something was picked to be overwritten. It counts
 * as unfinished only once writing has begun, because until then it is still the
 * user's older backup.
 *
 * Writing runs on one background thread; replies are posted back to the main
 * thread. Nothing here logs a URI or an exception's message, which can both hold
 * a file's name.
 */
class BackupFilesBridge(
    private val activity: Activity,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {

    private val channel = MethodChannel(messenger, "dev.flocs.minute/backup_files")
    private val resolver = activity.applicationContext.contentResolver
    private val unfinished =
        activity.getSharedPreferences("backup_files", Context.MODE_PRIVATE)
    private val io = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    private var pendingCreate: MethodChannel.Result? = null

    @Volatile
    private var cancelled = false

    init {
        channel.setMethodCallHandler(this)
        unfinished.getString(UNFINISHED, null)?.let { left ->
            io.execute { discard(Uri.parse(left)) }
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val uri = call.argument<String>("uri")?.let(Uri::parse)
        val path = call.argument<String>("path")
        val name = call.argument<String>("name")
        when {
            call.method == "create" && name != null -> create(name, result)
            call.method == "write" && uri != null && path != null -> {
                cancelled = false
                io.execute { write(uri, File(path), result) }
            }
            call.method == "cancel" -> {
                cancelled = true
                result.success(null)
            }
            call.method == "discard" && uri != null -> io.execute {
                val gone = discard(uri)
                main.post { result.success(gone) }
            }
            else -> result.notImplemented()
        }
    }

    private fun create(name: String, result: MethodChannel.Result) {
        if (pendingCreate != null) {
            result.error("busy", "a picker is already open", null)
            return
        }
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            // The type of a file with no type of its own. Any other would have
            // the provider put that type's extension after ours.
            type = "application/octet-stream"
            putExtra(Intent.EXTRA_TITLE, name)
        }
        @Suppress("DEPRECATION")
        activity.startActivityForResult(intent, REQUEST_CREATE)
        pendingCreate = result
    }

    /** Returns true when the result was ours. */
    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_CREATE) return false
        val result = pendingCreate
        pendingCreate = null
        val uri = data?.data?.takeIf { resultCode == Activity.RESULT_OK }
        if (uri == null) {
            result?.success(null)
            return true
        }
        io.execute {
            // Without this the permission can end with the process, and the next
            // launch could not delete what this one left.
            try {
                resolver.takePersistableUriPermission(uri, READ_WRITE)
            } catch (_: SecurityException) {
                // Not every provider offers it.
            }
            if (sizeOf(uri) == 0L) remember(uri)
            // Null when Android rebuilt the activity while the picker was open:
            // nobody is left to write to it.
            if (result == null) {
                discard(uri)
                return@execute
            }
            val place = mapOf(
                "uri" to uri.toString(),
                "name" to nameOf(uri),
                "onThisPhone" to isOnThisPhone(uri),
            )
            main.post { result.success(place) }
        }
        return true
    }

    private fun write(uri: Uri, file: File, result: MethodChannel.Result) {
        try {
            remember(uri)
            copy(file, uri)
            val written = lengthOf(uri)
            if (written != file.length()) {
                throw IOException("$written bytes arrived of ${file.length()}")
            }
            // The provider may have changed the name to keep two files apart.
            val name = nameOf(uri)
            forget(uri)
            main.post { result.success(name) }
        } catch (e: Exception) {
            val code = when {
                e is CancelledException -> "cancelled"
                (e.cause as? ErrnoException)?.errno == OsConstants.ENOSPC -> "full"
                else -> "io"
            }
            if (code != "cancelled") {
                Log.w(TAG, "not written: ${e.javaClass.simpleName}, $code")
            }
            main.post { result.error(code, null, null) }
        }
    }

    private fun copy(file: File, uri: Uri) {
        // Truncating, or a shorter backup over a longer one would keep the end
        // of the old one.
        val descriptor = resolver.openFileDescriptor(uri, "wt")
            ?: throw IOException("the provider gave nothing to write to")
        ParcelFileDescriptor.AutoCloseOutputStream(descriptor).use { target ->
            file.inputStream().use { source ->
                val buffer = ByteArray(1024 * 1024)
                var done = 0L
                var told = 0L
                while (true) {
                    if (cancelled) throw CancelledException()
                    val read = source.read(buffer)
                    if (read < 0) break
                    target.write(buffer, 0, read)
                    done += read
                    val now = SystemClock.elapsedRealtime()
                    if (now - told >= 100) {
                        told = now
                        val sofar = done
                        main.post { channel.invokeMethod("written", sofar) }
                    }
                }
            }
            try {
                target.fd.sync()
            } catch (_: SyncFailedException) {
                // A provider that takes the bytes through a pipe has no disk to
                // wait for.
            }
        }
    }

    /**
     * How much is there, from the document itself. The size a provider reports
     * can lag behind what it was just given.
     */
    private fun lengthOf(uri: Uri): Long {
        val descriptor = resolver.openFileDescriptor(uri, "r")
            ?: throw IOException("the provider gave nothing to read back")
        return ParcelFileDescriptor.AutoCloseInputStream(descriptor).use { source ->
            if (descriptor.statSize >= 0) return@use descriptor.statSize
            val buffer = ByteArray(1024 * 1024)
            var length = 0L
            while (true) {
                if (cancelled) throw CancelledException()
                val read = source.read(buffer)
                if (read < 0) break
                length += read
            }
            length
        }
    }

    /**
     * Deletes [uri] if it holds an unfinished backup. False when one is still
     * there, because its provider does not delete.
     */
    private fun discard(uri: Uri): Boolean {
        if (unfinished.getString(UNFINISHED, null) != uri.toString()) {
            release(uri)
            return true
        }
        val gone = try {
            DocumentsContract.deleteDocument(resolver, uri)
        } catch (e: Exception) {
            Log.w(TAG, "an unfinished file was not deleted: ${e.javaClass.simpleName}")
            false
        }
        // Whatever came of it: a provider that refused will refuse again.
        forget(uri)
        return gone
    }

    // `commit` and not `apply`: it is there for a process about to be killed.
    private fun remember(uri: Uri) {
        unfinished.edit().putString(UNFINISHED, uri.toString()).commit()
    }

    private fun forget(uri: Uri) {
        unfinished.edit().remove(UNFINISHED).commit()
        release(uri)
    }

    /** An app may hold only so many of these, and this one has served. */
    private fun release(uri: Uri) {
        try {
            resolver.releasePersistableUriPermission(uri, READ_WRITE)
        } catch (_: SecurityException) {
            // It was never given.
        }
    }

    private fun nameOf(uri: Uri): String? =
        query(uri, OpenableColumns.DISPLAY_NAME) { cursor -> cursor.getString(0) }

    private fun sizeOf(uri: Uri): Long? =
        query(uri, OpenableColumns.SIZE) { cursor ->
            if (cursor.isNull(0)) null else cursor.getLong(0)
        }

    private fun <T> query(uri: Uri, column: String, read: (android.database.Cursor) -> T?): T? =
        try {
            resolver.query(uri, arrayOf(column), null, null, null)
                ?.use { if (it.moveToFirst()) read(it) else null }
        } catch (_: Exception) {
            null
        }

    /** Whether the file takes room on this phone, and is lost with it. */
    private fun isOnThisPhone(uri: Uri): Boolean = when (uri.authority) {
        "com.android.providers.downloads.documents" -> true
        // `primary:` is the shared storage. Anything else is a card or a stick.
        "com.android.externalstorage.documents" ->
            DocumentsContract.getDocumentId(uri).startsWith("primary:")
        else -> false
    }

    private class CancelledException : IOException()

    companion object {
        private const val TAG = "minute.backup"
        private const val REQUEST_CREATE = 0x4d32
        private const val UNFINISHED = "unfinished"
        private const val READ_WRITE =
            Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
    }
}
