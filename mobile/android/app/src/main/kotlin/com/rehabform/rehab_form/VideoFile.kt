package com.rehabform.rehab_form

import android.app.Activity
import android.content.Intent
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.os.Handler
import android.os.Looper
import android.provider.OpenableColumns
import com.google.mediapipe.framework.image.BitmapImageBuilder
import com.google.mediapipe.tasks.core.BaseOptions
import com.google.mediapipe.tasks.core.Delegate
import com.google.mediapipe.tasks.vision.core.RunningMode
import com.google.mediapipe.tasks.vision.poselandmarker.PoseLandmarker
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

/**
 * An existing video instead of the camera: pick it, then read its body landmarks with the same Pose Landmarker model
 * (VIDEO mode). The video never leaves the phone; only landmarks are sent on, exactly like a live set.
 */
class VideoFile(private val activity: Activity, messenger: BinaryMessenger) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler {
    private val main = Handler(Looper.getMainLooper())
    private val exec = Executors.newSingleThreadExecutor()
    private var sink: EventChannel.EventSink? = null
    private var pickResult: MethodChannel.Result? = null
    private val cancelled = AtomicBoolean(false)

    init {
        MethodChannel(messenger, "rehabform/video").setMethodCallHandler(this)
        EventChannel(messenger, "rehabform/video/progress").setStreamHandler(this)
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) { sink = events }
    override fun onCancel(arguments: Any?) { sink = null }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "pick" -> pick(result)
            "analyse" -> analyse(call, result)
            "cancel" -> { cancelled.set(true); result.success(null) }
            else -> result.notImplemented()
        }
    }

    // ---------------------------------------------------------------- pick (the system file picker; no storage permission needed)
    private fun pick(result: MethodChannel.Result) {
        pickResult?.success(null)
        pickResult = result
        val i = Intent(Intent.ACTION_OPEN_DOCUMENT).apply { addCategory(Intent.CATEGORY_OPENABLE); type = "video/*" }
        activity.startActivityForResult(i, REQ)
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQ) return false
        val r = pickResult ?: return true
        pickResult = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) { r.success(null); return true }
        exec.execute { // copy into the app's cache so it can be read and played back; deleted by the app when no longer needed
            try {
                var name = "video"
                activity.contentResolver.query(uri, null, null, null, null)?.use { c -> if (c.moveToFirst()) { val k = c.getColumnIndex(OpenableColumns.DISPLAY_NAME); if (k >= 0) name = c.getString(k) } }
                val f = File(activity.cacheDir, "file-${System.currentTimeMillis()}.mp4")
                activity.contentResolver.openInputStream(uri)!!.use { i -> f.outputStream().use { o -> i.copyTo(o) } }
                main.post { r.success(mapOf("path" to f.absolutePath, "name" to name)) }
            } catch (e: Throwable) { main.post { r.error("pick", e.message, null) } }
        }
        return true
    }

    // ---------------------------------------------------------------- landmarks from the video
    private fun analyse(call: MethodCall, result: MethodChannel.Result) {
        val path = call.argument<String>("path")!!
        val model = call.argument<String>("model")!!
        val maxS = call.argument<Double>("maxS") ?: 90.0
        val fps = call.argument<Double>("fps") ?: 12.0
        cancelled.set(false)
        exec.execute {
            var lmk: PoseLandmarker? = null
            val mmr = MediaMetadataRetriever()
            try {
                mmr.setDataSource(path)
                val durMs = mmr.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)!!.toLong()
                var vw = mmr.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH)!!.toInt()
                var vh = mmr.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT)!!.toInt()
                val rot = mmr.extractMetadata(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION)?.toIntOrNull() ?: 0
                if (rot % 180 != 0) { val t = vw; vw = vh; vh = t } // upright size: frames come back already rotated
                val scale = 640.0 / maxOf(vw, vh)
                val w = (vw * scale).toInt().coerceAtLeast(2) and 1.inv(); val h = (vh * scale).toInt().coerceAtLeast(2) and 1.inv()
                lmk = open(model)
                val total = (minOf(durMs / 1000.0, maxS) * fps).toInt().coerceAtLeast(1)
                val frames = ArrayList<Map<String, Any?>>(total)
                var lastTs = -1L
                for (i in 0 until total) {
                    if (cancelled.get()) { main.post { result.success(null) }; return@execute }
                    val tUs = (i * 1_000_000.0 / fps).toLong()
                    var bmp: Bitmap? = mmr.getScaledFrameAtTime(tUs, MediaMetadataRetriever.OPTION_CLOSEST, w, h)
                    var lm: DoubleArray? = null
                    if (bmp != null) {
                        if (bmp.config != Bitmap.Config.ARGB_8888) bmp = bmp.copy(Bitmap.Config.ARGB_8888, false)
                        val ts = maxOf(lastTs + 1, tUs / 1000); lastTs = ts
                        val r = lmk.detectForVideo(BitmapImageBuilder(bmp).build(), ts)
                        lm = r.landmarks().firstOrNull()?.let { pts -> DoubleArray(99).also { a -> pts.forEachIndexed { k, p -> if (k < 33) { a[k * 3] = p.x().toDouble(); a[k * 3 + 1] = p.y().toDouble(); a[k * 3 + 2] = p.z().toDouble() } } } }
                    }
                    frames.add(hashMapOf("t" to tUs / 1000.0, "lm" to lm))
                    if (i % 4 == 0) main.post { sink?.success(mapOf("p" to (i + 1).toDouble() / total)) }
                }
                main.post { result.success(mapOf("w" to w.toDouble(), "h" to h.toDouble(), "durationS" to durMs / 1000.0, "frames" to frames)) }
            } catch (e: Throwable) {
                main.post { result.error("video", e.message ?: e.javaClass.simpleName, null) }
            } finally { try { lmk?.close() } catch (_: Throwable) {}; try { mmr.release() } catch (_: Throwable) {} }
        }
    }

    private fun open(path: String): PoseLandmarker {
        val buf = RandomAccessFile(path, "r").use { f -> ByteBuffer.allocateDirect(f.length().toInt()).order(ByteOrder.nativeOrder()).also { f.channel.read(it); it.rewind() } }
        fun opts(d: Delegate) = PoseLandmarker.PoseLandmarkerOptions.builder()
            .setBaseOptions(BaseOptions.builder().setModelAssetBuffer(buf).setDelegate(d).build())
            .setRunningMode(RunningMode.VIDEO).setNumPoses(1)
            .setMinPoseDetectionConfidence(0.5f).setMinPosePresenceConfidence(0.5f).setMinTrackingConfidence(0.5f).build()
        return try { PoseLandmarker.createFromOptions(activity, opts(Delegate.GPU)) } catch (e: Throwable) { buf.rewind(); PoseLandmarker.createFromOptions(activity, opts(Delegate.CPU)) }
    }

    companion object { const val REQ = 4208 }
}
