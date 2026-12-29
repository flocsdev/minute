package dev.flocs.minute

import android.app.Activity
import android.content.Intent
import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.text.SimpleDateFormat
import java.util.Locale
import java.util.TimeZone
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicInteger

/**
 * `dev.flocs.minute/audio_files` — the system picker and files shared from
 * other apps. See docs/eng/10-import-export.md §3.
 *
 * Every file is copied before Dart hears about it. A `content://` grant lasts
 * only as long as the activity that received it, and the import queue has to
 * outlive the process. The copy is written as `<name>.part` and renamed when
 * complete, so a copy cut short by the process dying is recognisable as one.
 *
 * Copies run on one background thread; replies are posted back to the main
 * thread, which is where a plain MethodChannel's `Result` must be answered.
 */
class AudioFilesBridge(
    private val activity: Activity,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {

    private val channel = MethodChannel(messenger, "dev.flocs.minute/audio_files")
    private val io = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    private var pendingPick: Pair<MethodChannel.Result, String>? = null
    private val shared = mutableListOf<Uri>()

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val dest = call.argument<String>("destDir")
        when (call.method) {
            "pick" -> pick(dest, result, AUDIO_AND_VIDEO, several = true)
            // A backup's extension is Minute's own, so no app has a type for
            // it and the picker cannot be asked to show only those.
            "pickBackup" -> pick(dest, result, emptyArray(), several = false)
            "takeShared" -> {
                val uris = shared.toList()
                shared.clear()
                copyAll(uris, dest, result)
            }
            else -> result.notImplemented()
        }
    }

    /**
     * Collects files from a share intent. Returns true when there were any.
     *
     * The intent's action is cleared afterwards. An activity recreated with the
     * same intent — a configuration change the manifest does not absorb —
     * would otherwise import the same files twice.
     */
    fun handleIntent(intent: Intent?): Boolean {
        if (intent == null) return false
        // Reopened from Recents: Android hands back the intent that created
        // the task, which for a shared file is the share itself. That file was
        // taken when it was new. (A relaunch after a crash carries no such
        // flag; the import queue recognises those files by their fingerprint.)
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return false
        val uris = when (intent.action) {
            Intent.ACTION_SEND -> listOfNotNull(streamOf(intent))
            Intent.ACTION_SEND_MULTIPLE -> streamsOf(intent)
            else -> emptyList()
        }
        if (uris.isEmpty()) return false
        shared.addAll(uris)
        intent.action = null
        channel.invokeMethod("sharedAvailable", null)
        return true
    }

    /** Returns true when the result was ours. */
    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_PICK) return false
        val (result, dest) = pendingPick ?: return true
        pendingPick = null
        if (resultCode != Activity.RESULT_OK || data == null) {
            result.success(emptyList<Any>())
            return true
        }
        val uris = mutableListOf<Uri>()
        val clip = data.clipData
        if (clip != null) {
            for (i in 0 until clip.itemCount) uris.add(clip.getItemAt(i).uri)
        } else {
            data.data?.let(uris::add)
        }
        copyAll(uris, dest, result)
        return true
    }

    /** Asks for files of [types], or of any type when there are none. */
    private fun pick(
        dest: String?,
        result: MethodChannel.Result,
        types: Array<String>,
        several: Boolean,
    ) {
        if (dest == null) {
            result.error("io", "no destination", null)
            return
        }
        if (pendingPick != null) {
            result.error("busy", "a picker is already open", null)
            return
        }
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
            if (types.isNotEmpty()) putExtra(Intent.EXTRA_MIME_TYPES, types)
            putExtra(Intent.EXTRA_ALLOW_MULTIPLE, several)
        }
        pendingPick = result to dest
        @Suppress("DEPRECATION")
        activity.startActivityForResult(intent, REQUEST_PICK)
    }

    private fun copyAll(uris: List<Uri>, dest: String?, result: MethodChannel.Result) {
        if (uris.isEmpty() || dest == null) {
            result.success(emptyList<Any>())
            return
        }
        io.execute {
            val copied = uris.map { uri ->
                try {
                    copy(uri, File(dest))
                } catch (e: Exception) {
                    // One unreadable file does not cost the others, and it is
                    // reported rather than dropped: a share that silently does
                    // nothing is the worst answer to "did that work?".
                    // The URI and the exception's message can both hold the
                    // file's name, which the device log may not.
                    android.util.Log.w("minute.import", "copy failed: ${e.javaClass.simpleName}")
                    mapOf("name" to displayNameOf(uri), "failed" to true)
                }
            }
            main.post { result.success(copied) }
        }
    }

    private fun displayNameOf(uri: Uri): String =
        try {
            activity.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                ?.use { if (it.moveToFirst()) it.getString(0) else null }
        } catch (_: Exception) {
            null
        }
            // A content URI's last segment is usually a row id ("205"), which
            // names nothing the user would recognise. Only a segment that
            // looks like a file name is better than saying we do not know.
            ?: uri.lastPathSegment?.substringAfterLast('/')?.takeIf { '.' in it }
            ?: "A shared file"

    private fun copy(uri: Uri, root: File): Map<String, Any?> {
        val resolver = activity.contentResolver
        var name: String? = null
        var modified: Long? = null
        resolver.query(uri, null, null, null, null)?.use { cursor ->
            if (cursor.moveToFirst()) {
                val nameColumn = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (nameColumn >= 0) name = cursor.getString(nameColumn)
                val modifiedColumn =
                    cursor.getColumnIndex(DocumentsContract.Document.COLUMN_LAST_MODIFIED)
                if (modifiedColumn >= 0 && !cursor.isNull(modifiedColumn)) {
                    modified = cursor.getLong(modifiedColumn).takeIf { it > 0 }
                }
            }
        }
        val display = name ?: uri.lastPathSegment?.substringAfterLast('/') ?: "audio"

        val dir = File(root, UUID.randomUUID().toString())
        if (!dir.mkdirs()) throw java.io.IOException("cannot create $dir")
        val target = File(dir, safeFileName(display))
        val part = File(dir, target.name + ".part")
        try {
            val input = resolver.openInputStream(uri)
                ?: throw java.io.IOException("cannot open $uri")
            input.use { source -> part.outputStream().use { source.copyTo(it, 256 * 1024) } }
            if (!part.renameTo(target)) throw java.io.IOException("cannot rename $part")
        } catch (e: Exception) {
            dir.deleteRecursively()
            throw e
        }

        return mapOf(
            "path" to target.absolutePath,
            "name" to display,
            "modifiedAtMs" to modified,
        )
    }

    @Suppress("DEPRECATION")
    private fun streamOf(intent: Intent): Uri? =
        if (Build.VERSION.SDK_INT >= 33) {
            intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
        } else {
            intent.getParcelableExtra(Intent.EXTRA_STREAM)
        }

    @Suppress("DEPRECATION")
    private fun streamsOf(intent: Intent): List<Uri> =
        (if (Build.VERSION.SDK_INT >= 33) {
            intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java)
        } else {
            intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM)
        }) ?: emptyList()

    companion object {
        private const val REQUEST_PICK = 0x4d31

        // A meeting often arrives as a Zoom or Teams .mp4, and its soundtrack
        // is the meeting.
        private val AUDIO_AND_VIDEO = arrayOf("audio/*", "video/*")

        /** The file system's view of a display name: no separators, no dot files. */
        fun safeFileName(name: String): String {
            val cleaned = name.replace(Regex("[/\\\\:*?\"<>|\\u0000-\\u001f]"), "_").trim()
            val safe = if (cleaned.isEmpty() || cleaned.startsWith(".")) "audio$cleaned" else cleaned
            return safe.take(120)
        }
    }
}

/**
 * `dev.flocs.minute/audio_decoder` — PCM out of whatever the phone can decode.
 *
 * Registered on a background task queue, so every call here runs off the main
 * thread and in order. `read` is pulled by the Dart side one block at a time,
 * which is the backpressure (docs/eng/10-import-export.md §2).
 */
class AudioDecoderBridge : MethodChannel.MethodCallHandler {
    private val sessions = ConcurrentHashMap<Int, DecodeSession>()
    private val nextHandle = AtomicInteger(1)

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "open" -> {
                    val path = call.argument<String>("path")
                        ?: throw DecodeException("io", "no path")
                    val session = DecodeSession.open(path)
                    val handle = nextHandle.getAndIncrement()
                    sessions[handle] = session
                    result.success(
                        mapOf(
                            "handle" to handle,
                            "durationMs" to session.durationMs,
                            "createdAtMs" to session.createdAtMs,
                        ),
                    )
                }
                "read" -> {
                    val handle = call.argument<Int>("handle")
                    val session = handle?.let(sessions::get)
                        ?: throw DecodeException("io", "no such handle")
                    val block = session.read()
                    result.success(
                        block?.let {
                            mapOf(
                                "pcm" to it.pcm,
                                "sampleRate" to it.sampleRate,
                                "channels" to it.channels,
                                "positionMs" to it.positionMs,
                            )
                        },
                    )
                }
                "close" -> {
                    call.argument<Int>("handle")?.let { sessions.remove(it)?.close() }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (e: DecodeException) {
            result.error(e.code, e.message, null)
        } catch (e: Exception) {
            result.error("io", e.message, null)
        }
    }
}

class DecodeException(val code: String, message: String?) : Exception(message)

class PcmBlock(
    val pcm: ByteArray,
    val sampleRate: Int,
    val channels: Int,
    val positionMs: Long,
)

/**
 * One file: `MediaExtractor` feeding `MediaCodec`, synchronous mode.
 *
 * Output is interleaved little-endian PCM16 at whatever rate and channel count
 * the decoder produces. That is only known once it has produced something —
 * HE-AAC declares half its real rate in the container — so a format change
 * ends the current block, and the next one carries the new format.
 */
class DecodeSession private constructor(
    private val extractor: MediaExtractor,
    private val codec: MediaCodec,
    val durationMs: Long,
    val createdAtMs: Long?,
    private var sampleRate: Int,
    private var channels: Int,
) {
    private var encoding = AudioFormat.ENCODING_PCM_16BIT
    private var pendingFormat: MediaFormat? = null
    private var inputDone = false
    private var outputDone = false
    private var positionUs = 0L
    private val info = MediaCodec.BufferInfo()

    fun read(): PcmBlock? {
        pendingFormat?.let(::applyFormat)
        pendingFormat = null
        if (outputDone) return null

        val out = ByteArrayOutputStream(BLOCK_BYTES)
        var idle = 0
        while (out.size() < BLOCK_BYTES && !outputDone) {
            if (!inputDone) feedInput()

            val index = codec.dequeueOutputBuffer(info, TIMEOUT_US)
            when {
                index >= 0 -> {
                    idle = 0
                    if (info.size > 0) {
                        val buffer = codec.getOutputBuffer(index)
                        if (buffer != null) {
                            buffer.position(info.offset)
                            buffer.limit(info.offset + info.size)
                            out.write(toPcm16(buffer))
                        }
                        positionUs = maxOf(positionUs, info.presentationTimeUs)
                    }
                    codec.releaseOutputBuffer(index, false)
                    if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) {
                        outputDone = true
                    }
                }
                index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                    if (out.size() > 0) {
                        // The bytes so far are in the old format. Hand them out
                        // as they are; the new format starts the next block.
                        pendingFormat = codec.outputFormat
                        break
                    }
                    applyFormat(codec.outputFormat)
                }
                else -> {
                    // A decoder that stops producing after its input has ended
                    // has nothing left to give. Without this bound a broken
                    // one would spin here forever.
                    if (inputDone && ++idle > MAX_IDLE) outputDone = true
                }
            }
        }

        if (out.size() == 0) return null
        return PcmBlock(out.toByteArray(), sampleRate, channels, positionUs / 1000)
    }

    fun close() {
        try {
            codec.stop()
        } catch (_: Exception) {
        }
        codec.release()
        extractor.release()
    }

    private fun feedInput() {
        val index = codec.dequeueInputBuffer(TIMEOUT_US)
        if (index < 0) return
        val buffer = codec.getInputBuffer(index) ?: return
        val size = extractor.readSampleData(buffer, 0)
        if (size < 0) {
            codec.queueInputBuffer(index, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
            inputDone = true
        } else {
            codec.queueInputBuffer(index, 0, size, extractor.sampleTime, 0)
            extractor.advance()
        }
    }

    private fun applyFormat(format: MediaFormat) {
        if (format.containsKey(MediaFormat.KEY_SAMPLE_RATE)) {
            sampleRate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
        }
        if (format.containsKey(MediaFormat.KEY_CHANNEL_COUNT)) {
            channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
        }
        encoding = if (format.containsKey(MediaFormat.KEY_PCM_ENCODING)) {
            format.getInteger(MediaFormat.KEY_PCM_ENCODING)
        } else {
            AudioFormat.ENCODING_PCM_16BIT
        }
    }

    /** Whatever the decoder produced, as PCM16 little-endian. */
    private fun toPcm16(buffer: ByteBuffer): ByteArray {
        val source = buffer.order(ByteOrder.LITTLE_ENDIAN)
        return when (encoding) {
            AudioFormat.ENCODING_PCM_16BIT -> ByteArray(source.remaining()).also { source.get(it) }
            AudioFormat.ENCODING_PCM_FLOAT -> {
                val floats = source.asFloatBuffer()
                val out = ByteBuffer.allocate(floats.remaining() * 2).order(ByteOrder.LITTLE_ENDIAN)
                while (floats.hasRemaining()) {
                    val v = floats.get().coerceIn(-1f, 1f)
                    out.putShort((v * 32767f).toInt().toShort())
                }
                out.array()
            }
            AudioFormat.ENCODING_PCM_8BIT -> {
                val out = ByteBuffer.allocate(source.remaining() * 2).order(ByteOrder.LITTLE_ENDIAN)
                while (source.hasRemaining()) {
                    out.putShort((((source.get().toInt() and 0xff) - 128) shl 8).toShort())
                }
                out.array()
            }
            else -> throw DecodeException("unsupported", "this decoder's output")
        }
    }

    companion object {
        /** About half a second of 48 kHz stereo. */
        private const val BLOCK_BYTES = 192 * 1024
        private const val TIMEOUT_US = 10_000L
        private const val MAX_IDLE = 200

        fun open(path: String): DecodeSession {
            val extractor = MediaExtractor()
            try {
                extractor.setDataSource(path)
            } catch (e: Exception) {
                extractor.release()
                throw DecodeException("unsupported", null)
            }

            val track = (0 until extractor.trackCount).firstOrNull {
                extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)
                    ?.startsWith("audio/") == true
            }
            if (track == null) {
                extractor.release()
                throw DecodeException("no_audio", null)
            }
            extractor.selectTrack(track)
            val format = extractor.getTrackFormat(track)
            val mime = format.getString(MediaFormat.KEY_MIME) ?: "audio/unknown"

            val codec = try {
                MediaCodec.createDecoderByType(mime).also {
                    it.configure(format, null, null, 0)
                    it.start()
                }
            } catch (e: Exception) {
                extractor.release()
                throw DecodeException("unsupported", describe(mime))
            }

            val durationUs = if (format.containsKey(MediaFormat.KEY_DURATION)) {
                format.getLong(MediaFormat.KEY_DURATION)
            } else {
                0L
            }

            return DecodeSession(
                extractor = extractor,
                codec = codec,
                durationMs = durationUs / 1000,
                createdAtMs = recordedAt(path),
                sampleRate = format.getIntegerOr(MediaFormat.KEY_SAMPLE_RATE, 44100),
                channels = format.getIntegerOr(MediaFormat.KEY_CHANNEL_COUNT, 1),
            )
        }

        /** The container's recording date. Absent far more often than present. */
        private fun recordedAt(path: String): Long? {
            val retriever = MediaMetadataRetriever()
            return try {
                retriever.setDataSource(path)
                val raw = retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DATE)
                    ?: return null
                val parsed = listOf("yyyyMMdd'T'HHmmss.SSS'Z'", "yyyyMMdd'T'HHmmss'Z'")
                    .firstNotNullOfOrNull { pattern ->
                        try {
                            SimpleDateFormat(pattern, Locale.US)
                                .apply { timeZone = TimeZone.getTimeZone("UTC") }
                                .parse(raw)?.time
                        } catch (_: Exception) {
                            null
                        }
                    }
                // QuickTime's epoch (1904) and zero both mean "never set".
                parsed?.takeIf { it > 31_536_000_000L }
            } catch (_: Exception) {
                null
            } finally {
                retriever.release()
            }
        }

        private fun describe(mime: String): String = when (mime) {
            "audio/opus" -> "Opus"
            "audio/vorbis" -> "Ogg Vorbis"
            "audio/flac" -> "FLAC"
            "audio/ac3" -> "Dolby Digital"
            "audio/eac3", "audio/eac3-joc" -> "Dolby Digital Plus"
            "audio/ac4" -> "Dolby AC-4"
            "audio/vnd.dts", "audio/vnd.dts.hd" -> "DTS"
            "audio/alac" -> "Apple Lossless"
            else -> mime
        }

        private fun MediaFormat.getIntegerOr(key: String, fallback: Int): Int =
            if (containsKey(key)) getInteger(key) else fallback
    }
}
