package com.rehabform.rehab_form

import android.Manifest
import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Matrix
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.util.Size
import android.view.View
import androidx.camera.core.AspectRatio
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.Preview
import androidx.camera.core.resolutionselector.AspectRatioStrategy
import androidx.camera.core.resolutionselector.ResolutionSelector
import androidx.camera.core.resolutionselector.ResolutionStrategy
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.video.FallbackStrategy
import androidx.camera.video.FileOutputOptions
import androidx.camera.video.Quality
import androidx.camera.video.QualitySelector
import androidx.camera.video.Recorder
import androidx.camera.video.Recording
import androidx.camera.video.VideoCapture
import androidx.camera.video.VideoRecordEvent
import androidx.camera.view.PreviewView
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.lifecycle.LifecycleOwner
import com.google.mediapipe.framework.image.BitmapImageBuilder
import com.google.mediapipe.framework.image.MPImage
import com.google.mediapipe.tasks.core.BaseOptions
import com.google.mediapipe.tasks.core.Delegate
import com.google.mediapipe.tasks.vision.core.RunningMode
import com.google.mediapipe.tasks.vision.poselandmarker.PoseLandmarker
import com.google.mediapipe.tasks.vision.poselandmarker.PoseLandmarkerResult
import io.flutter.embedding.android.FlutterActivity
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicInteger

/**
 * Camera + MediaPipe Pose Landmarker (the same pose_landmarker_full.task model and options as the web app).
 *
 * Frames given to MediaPipe are never mirrored (only the on-screen preview is). Landmarks are normalised to the upright
 * image; Flutter converts them to pixels with the width and height sent alongside. Only landmarks leave the phone; the
 * optional local video stays in the app's cache and is deleted by the app.
 */
class PoseCamera(private val activity: FlutterActivity, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    private val main = Handler(Looper.getMainLooper())
    private val analysisExec = Executors.newSingleThreadExecutor()
    private var sink: EventChannel.EventSink? = null
    @Volatile private var landmarker: PoseLandmarker? = null
    private var delegate = "none"
    private var provider: ProcessCameraProvider? = null
    private var preview: Preview? = null
    private var previewView: PreviewView? = null
    private var videoCapture: VideoCapture<Recorder>? = null
    private var recording: Recording? = null
    private var recFile: File? = null
    private var recStartRt = 0.0
    private var pendingStop: MethodChannel.Result? = null
    private var lastTs = -1L
    private val inFlight = AtomicInteger(0)
    private val frameInfo = ConcurrentHashMap<Long, DoubleArray>() // ts -> [w, h, realtimeMs, startNs]
    private var permResult: MethodChannel.Result? = null

    init {
        MethodChannel(messenger, "rehabform/pose").setMethodCallHandler(this)
        EventChannel(messenger, "rehabform/pose/frames").setStreamHandler(this)
    }

    val viewFactory = object : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
        override fun create(context: Context, viewId: Int, args: Any?): PlatformView {
            val v = PreviewView(context).apply {
                implementationMode = PreviewView.ImplementationMode.COMPATIBLE // a TextureView, so Flutter can draw over it smoothly
                scaleType = PreviewView.ScaleType.FILL_CENTER // fills the stage, centre-cropped; Flutter maps the skeleton with the same rule
            }
            previewView = v
            preview?.surfaceProvider = v.surfaceProvider
            return object : PlatformView {
                override fun getView(): View = v
                override fun dispose() { if (previewView === v) { preview?.surfaceProvider = null; previewView = null } }
            }
        }
    }

    // ---------------------------------------------------------------- Flutter calls
    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "permission" -> permission(call.argument<Boolean>("ask") == true, result)
            "prepare" -> analysisExec.execute {
                val r = runCatching { prepare(call.argument<String>("model")!!) }
                main.post { r.fold({ result.success(mapOf("delegate" to it)) }, { result.error("model", it.message, null) }) }
            }
            "start" -> start(call.argument<String>("facing") ?: "front", result)
            "stop" -> { stopCamera(); result.success(null) }
            "recordStart" -> result.success(recordStart())
            "recordStop" -> recordStop(result)
            "recordCancel" -> { recordCancel(); result.success(null) }
            else -> result.notImplemented()
        }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) { sink = events }
    override fun onCancel(arguments: Any?) { sink = null }

    // ---------------------------------------------------------------- permission
    private fun permission(ask: Boolean, result: MethodChannel.Result) {
        if (ContextCompat.checkSelfPermission(activity, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) return result.success("granted")
        if (!ask) return result.success("unknown")
        permResult = result
        ActivityCompat.requestPermissions(activity, arrayOf(Manifest.permission.CAMERA), REQ)
    }

    fun onPermissionResult(requestCode: Int, grants: IntArray) {
        if (requestCode != REQ) return
        val r = permResult ?: return; permResult = null
        val granted = grants.isNotEmpty() && grants[0] == PackageManager.PERMISSION_GRANTED
        val blocked = !granted && !ActivityCompat.shouldShowRequestPermissionRationale(activity, Manifest.permission.CAMERA)
        r.success(if (granted) "granted" else if (blocked) "blocked" else "denied")
    }

    // ---------------------------------------------------------------- model
    private fun readModel(path: String): ByteBuffer {
        RandomAccessFile(path, "r").use { f ->
            val buf = ByteBuffer.allocateDirect(f.length().toInt()).order(ByteOrder.nativeOrder())
            f.channel.read(buf); buf.rewind(); return buf
        }
    }

    private fun options(model: ByteBuffer, d: Delegate) = PoseLandmarker.PoseLandmarkerOptions.builder()
        .setBaseOptions(BaseOptions.builder().setModelAssetBuffer(model).setDelegate(d).build())
        .setRunningMode(RunningMode.LIVE_STREAM).setNumPoses(1)
        .setMinPoseDetectionConfidence(0.5f).setMinPosePresenceConfidence(0.5f).setMinTrackingConfidence(0.5f)
        .setResultListener { r: PoseLandmarkerResult, _: MPImage -> emit(r) }
        .setErrorListener { e -> main.post { sink?.error("pose", e.message, null) }; inFlight.set(0) }
        .build()

    private fun prepare(path: String): String {
        landmarker?.close(); landmarker = null
        val model = readModel(path)
        landmarker = try {
            PoseLandmarker.createFromOptions(activity, options(model, Delegate.GPU)).also { delegate = "GPU" }
        } catch (e: Throwable) {
            model.rewind()
            PoseLandmarker.createFromOptions(activity, options(model, Delegate.CPU)).also { delegate = "CPU" }
        }
        return delegate
    }

    // ---------------------------------------------------------------- camera
    private fun start(facing: String, result: MethodChannel.Result) {
        val future = ProcessCameraProvider.getInstance(activity)
        future.addListener({
            try {
                val p = future.get(); provider = p; p.unbindAll()
                val ratio = ResolutionSelector.Builder().setAspectRatioStrategy(AspectRatioStrategy(AspectRatio.RATIO_4_3, AspectRatioStrategy.FALLBACK_RULE_AUTO))
                val pv = Preview.Builder().setResolutionSelector(ratio.build()).build()
                preview = pv; previewView?.let { pv.surfaceProvider = it.surfaceProvider }
                val analysis = ImageAnalysis.Builder()
                    .setResolutionSelector(ratio.setResolutionStrategy(ResolutionStrategy(Size(640, 480), ResolutionStrategy.FALLBACK_RULE_CLOSEST_HIGHER_THEN_LOWER)).build())
                    .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
                    .setOutputImageFormat(ImageAnalysis.OUTPUT_IMAGE_FORMAT_RGBA_8888).build()
                analysis.setAnalyzer(analysisExec) { image -> analyse(image) }
                val selector = if (facing == "back") CameraSelector.DEFAULT_BACK_CAMERA else CameraSelector.DEFAULT_FRONT_CAMERA
                val vc = VideoCapture.withOutput(Recorder.Builder().setQualitySelector(
                    QualitySelector.fromOrderedList(listOf(Quality.HD, Quality.SD), FallbackStrategy.lowerQualityOrHigherThan(Quality.SD)))
                    .setAspectRatio(AspectRatio.RATIO_4_3).build())   // the same 4:3 view as the analysed frames, so the skeleton lines up with the video
                val owner = activity as LifecycleOwner
                videoCapture = try { p.bindToLifecycle(owner, selector, pv, analysis, vc); vc } catch (e: Throwable) {
                    p.unbindAll(); p.bindToLifecycle(owner, selector, pv, analysis); null   // some phones cannot record while analysing: no local video then
                }
                lastTs = -1; inFlight.set(0)
                result.success(mapOf("video" to (videoCapture != null), "delegate" to delegate))
            } catch (e: Throwable) {
                result.error("camera", e.message ?: e.javaClass.simpleName, null)
            }
        }, ContextCompat.getMainExecutor(activity))
    }

    @SuppressLint("UnsafeOptInUsageError")
    private fun analyse(image: androidx.camera.core.ImageProxy) {
        val lmk = landmarker
        if (lmk == null || inFlight.get() >= 2) { image.close(); return }
        val ts = image.imageInfo.timestamp / 1_000_000L
        if (ts <= lastTs) { image.close(); return }
        lastTs = ts
        val rot = image.imageInfo.rotationDegrees
        val raw = try { image.toBitmap() } finally { image.close() }
        // turn the frame upright ourselves (as Google's MediaPipe sample does), so the landmarks are in the upright frame
        // by construction; no mirroring: MediaPipe must see the scene as it is
        val bmp = if (rot == 0) raw else Bitmap.createBitmap(raw, 0, 0, raw.width, raw.height, Matrix().apply { postRotate(rot.toFloat()) }, true)
        val w = bmp.width
        val h = bmp.height
        frameInfo[ts] = doubleArrayOf(w.toDouble(), h.toDouble(), SystemClock.elapsedRealtimeNanos() / 1e6, System.nanoTime().toDouble(), rot.toDouble())
        inFlight.incrementAndGet()
        try {
            lmk.detectAsync(BitmapImageBuilder(bmp).build(), ts)
        } catch (e: Throwable) {
            inFlight.decrementAndGet(); frameInfo.remove(ts)
        }
    }

    private fun emit(r: PoseLandmarkerResult) {
        inFlight.decrementAndGet()
        val ts = r.timestampMs()
        val info = frameInfo.remove(ts) ?: return
        if (frameInfo.size > 8) frameInfo.keys.filter { it < ts }.forEach { frameInfo.remove(it) }
        val lm = r.landmarks().firstOrNull()?.let { pts ->
            DoubleArray(99).also { a -> pts.forEachIndexed { i, p -> if (i < 33) { a[i * 3] = p.x().toDouble(); a[i * 3 + 1] = p.y().toDouble(); a[i * 3 + 2] = p.z().toDouble() } } }
        }
        val ms = (System.nanoTime() - info[3]) / 1e6
        val msg = hashMapOf<String, Any?>("t" to ts.toDouble(), "rt" to info[2], "w" to info[0], "h" to info[1], "lm" to lm, "ms" to ms)
        main.post { sink?.success(msg) }
    }

    private fun stopCamera() {
        recordCancel()
        provider?.unbindAll(); preview = null; videoCapture = null
    }

    // ---------------------------------------------------------------- the set's own video, kept on the phone only
    @SuppressLint("MissingPermission")
    private fun recordStart(): Boolean {
        val vc = videoCapture ?: return false
        recordCancel()
        val f = File(activity.cacheDir, "set-${System.currentTimeMillis()}.mp4"); recFile = f; recStartRt = 0.0
        recording = vc.output.prepareRecording(activity, FileOutputOptions.Builder(f).build())
            .start(ContextCompat.getMainExecutor(activity)) { ev ->
                when (ev) {
                    is VideoRecordEvent.Start -> recStartRt = SystemClock.elapsedRealtimeNanos() / 1e6
                    is VideoRecordEvent.Finalize -> {
                        val ok = !ev.hasError() && f.exists() && f.length() > 0
                        pendingStop?.success(if (ok) mapOf("path" to f.absolutePath, "startRt" to recStartRt) else null).also { pendingStop = null }
                        if (!ok) f.delete()
                    }
                }
            }
        return true
    }

    private fun recordStop(result: MethodChannel.Result) {
        val r = recording ?: return result.success(null)
        pendingStop = result; recording = null; recFile = null; r.stop()   // the finished file now belongs to Flutter, which deletes it
    }

    private fun recordCancel() {
        recording?.let { pendingStop = null; it.stop() }; recording = null
        recFile?.let { f -> main.postDelayed({ f.delete() }, 1500) }; recFile = null
    }

    companion object { const val REQ = 4207 }
}
