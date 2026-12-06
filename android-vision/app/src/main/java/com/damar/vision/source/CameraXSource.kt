package com.damar.vision.source

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CaptureRequest
import android.util.Log
import android.util.Range
import android.util.Size
import androidx.annotation.MainThread
import androidx.annotation.OptIn
import androidx.camera.camera2.interop.Camera2CameraInfo
import androidx.camera.camera2.interop.Camera2Interop
import androidx.camera.camera2.interop.ExperimentalCamera2Interop
import androidx.camera.core.CameraInfo
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageProxy
import androidx.camera.core.Preview
import androidx.camera.core.resolutionselector.AspectRatioStrategy
import androidx.camera.core.resolutionselector.ResolutionSelector
import androidx.camera.core.resolutionselector.ResolutionStrategy
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.core.content.ContextCompat
import androidx.lifecycle.LifecycleOwner
import com.damar.vision.image.RoiConfig
import com.damar.vision.image.RoiCropper
import com.damar.vision.util.FpsMeter
import com.damar.vision.util.namedThreadExecutor
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.util.concurrent.ExecutorService

/**
 * The phone's own camera through CameraX.
 *
 * ImageAnalysis runs with [ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST] and RGBA output, so there is no
 * YUV conversion in Kotlin and a slow consumer never builds a backlog. The AE target FPS range is
 * pinned to [targetFps] (60 by default) when the camera advertises it; otherwise the highest range it
 * offers is used and [StreamInfo.targetFps] reports what was actually chosen.
 */
@OptIn(ExperimentalCamera2Interop::class)
class CameraXSource(
    context: Context,
    private val lifecycleOwner: LifecycleOwner,
    roiConfig: RoiConfig = RoiConfig(),
    lensFacing: Int = CameraSelector.LENS_FACING_BACK,
    private val targetFps: Int = 60,
    private val analysisResolution: Size = Size(1280, 720),
) : FrameSource {

    override val type = SourceType.CAMERA

    private val appContext = context.applicationContext
    private val mainExecutor = ContextCompat.getMainExecutor(appContext)
    private val analysisExecutor: ExecutorService =
        namedThreadExecutor("camerax-analysis", android.os.Process.THREAD_PRIORITY_URGENT_DISPLAY)
    private val cropper = RoiCropper(roiConfig)
    private val fpsMeter = FpsMeter()

    private val _state = MutableStateFlow<SourceState>(SourceState.Idle)
    override val state: StateFlow<SourceState> = _state.asStateFlow()

    @Volatile private var consumer: FrameConsumer? = null
    @Volatile private var mirror = lensFacing == CameraSelector.LENS_FACING_FRONT
    @Volatile private var chosenFps = targetFps
    @Volatile private var streamDescription = ""

    // Main-thread state.
    private var lensFacing = lensFacing
    private var provider: ProcessCameraProvider? = null
    private var preview: Preview? = null
    private var analysis: ImageAnalysis? = null
    private var previewTarget: PreviewTarget.CameraXSurfaceProvider? = null
    private var released = false

    /** Measured delivery rate, frames per second. */
    val measuredFps: Float get() = fpsMeter.fps

    override fun start(consumer: FrameConsumer) {
        mainExecutor.execute { startOnMain(consumer) }
    }

    override fun stop() {
        mainExecutor.execute { stopOnMain(SourceState.Idle) }
    }

    override fun updateRoi(config: RoiConfig) {
        cropper.config = config
    }

    override fun setPreviewTarget(target: PreviewTarget?): Boolean {
        if (target != null && target !is PreviewTarget.CameraXSurfaceProvider) return false
        mainExecutor.execute {
            previewTarget = target as PreviewTarget.CameraXSurfaceProvider?
            preview?.surfaceProvider = previewTarget?.provider
        }
        return true
    }

    /** Switch between back and front camera; restarts the stream if it is running. */
    fun setLensFacing(facing: Int) {
        mainExecutor.execute {
            if (facing == lensFacing) return@execute
            lensFacing = facing
            mirror = facing == CameraSelector.LENS_FACING_FRONT
            val c = consumer ?: return@execute
            stopOnMain(SourceState.Idle)
            startOnMain(c)
        }
    }

    override fun release() {
        mainExecutor.execute {
            stopOnMain(SourceState.Idle)
            released = true
            // The cropper is confined to the analysis thread; free it there, after any frame in progress.
            analysisExecutor.execute { cropper.release() }
            analysisExecutor.shutdown()
        }
    }

    @MainThread
    private fun startOnMain(consumer: FrameConsumer) {
        if (released) return
        if (ContextCompat.checkSelfPermission(appContext, Manifest.permission.CAMERA) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            _state.value = SourceState.Unavailable("Camera permission not granted")
            return
        }
        this.consumer = consumer
        _state.value = SourceState.Starting
        val future = ProcessCameraProvider.getInstance(appContext)
        future.addListener({
            if (this.consumer !== consumer || released) return@addListener
            try {
                bind(future.get())
            } catch (t: Throwable) {
                Log.e(TAG, "CameraX bind failed", t)
                _state.value = SourceState.Error("Camera failed to start: ${t.message}", t)
            }
        }, mainExecutor)
    }

    @MainThread
    private fun bind(cameraProvider: ProcessCameraProvider) {
        provider = cameraProvider
        val selector = CameraSelector.Builder().requireLensFacing(lensFacing).build()
        val cameraInfo = selector.filter(cameraProvider.availableCameraInfos).firstOrNull()
        if (cameraInfo == null) {
            _state.value = SourceState.Unavailable(
                if (lensFacing == CameraSelector.LENS_FACING_FRONT) "No front camera" else "No back camera",
            )
            return
        }

        val fpsRange = chooseFpsRange(cameraInfo, targetFps)
        try {
            bindUseCases(cameraProvider, selector, fpsRange)
        } catch (e: IllegalArgumentException) {
            // Some devices list a 60 FPS range but reject it together with this stream combination.
            if (fpsRange == null) throw e
            Log.w(TAG, "Binding with FPS range $fpsRange failed, retrying with the default range", e)
            bindUseCases(cameraProvider, selector, null)
        }
    }

    @MainThread
    private fun bindUseCases(
        cameraProvider: ProcessCameraProvider,
        selector: CameraSelector,
        fpsRange: Range<Int>?,
    ) {
        cameraProvider.unbindAll()

        val resolutionSelector = ResolutionSelector.Builder()
            .setAspectRatioStrategy(AspectRatioStrategy.RATIO_16_9_FALLBACK_AUTO_STRATEGY)
            .setResolutionStrategy(
                ResolutionStrategy(
                    analysisResolution,
                    ResolutionStrategy.FALLBACK_RULE_CLOSEST_HIGHER_THEN_LOWER,
                ),
            )
            .build()

        val previewBuilder = Preview.Builder().setResolutionSelector(resolutionSelector)
        val analysisBuilder = ImageAnalysis.Builder()
            .setResolutionSelector(resolutionSelector)
            .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
            .setOutputImageFormat(ImageAnalysis.OUTPUT_IMAGE_FORMAT_RGBA_8888)
            // Rotation is applied to the small ROI only, which is far cheaper than rotating the frame.
            .setOutputImageRotationEnabled(false)
        if (fpsRange != null) {
            Camera2Interop.Extender(previewBuilder)
                .setCaptureRequestOption(CaptureRequest.CONTROL_AE_TARGET_FPS_RANGE, fpsRange)
            Camera2Interop.Extender(analysisBuilder)
                .setCaptureRequestOption(CaptureRequest.CONTROL_AE_TARGET_FPS_RANGE, fpsRange)
        }
        chosenFps = fpsRange?.upper ?: DEFAULT_FPS

        val newPreview = previewBuilder.build().also { it.surfaceProvider = previewTarget?.provider }
        val newAnalysis = analysisBuilder.build().also {
            it.setAnalyzer(analysisExecutor, ::analyze)
        }

        cameraProvider.bindToLifecycle(lifecycleOwner, selector, newPreview, newAnalysis)
        preview = newPreview
        analysis = newAnalysis
        fpsMeter.reset()

        val res = newAnalysis.resolutionInfo?.resolution
        val facing = if (lensFacing == CameraSelector.LENS_FACING_FRONT) "Front" else "Back"
        streamDescription = if (res != null) {
            "$facing camera ${res.width}x${res.height} @ ${chosenFps} fps"
        } else {
            "$facing camera @ ${chosenFps} fps"
        }
    }

    /** Runs on [analysisExecutor]. */
    private fun analyze(image: ImageProxy) {
        val consumer = consumer
        val result = try {
            if (consumer == null) return
            val plane = image.planes[0]
            cropper.crop(
                src = plane.buffer,
                width = image.width,
                height = image.height,
                rowStride = plane.rowStride,
                rotationDegrees = image.imageInfo.rotationDegrees,
                mirror = mirror,
            )
        } catch (t: Throwable) {
            Log.e(TAG, "ROI crop failed", t)
            null
        } finally {
            image.close()
        }
        if (result == null || consumer == null) return

        fpsMeter.tick()
        val current = _state.value
        if (current !is SourceState.Streaming ||
            current.info.width != result.sourceWidth ||
            current.info.height != result.sourceHeight
        ) {
            _state.value = SourceState.Streaming(
                StreamInfo(result.sourceWidth, result.sourceHeight, chosenFps, streamDescription),
            )
        }

        consumer.onFrame(
            Frame(
                pooled = result.bitmap,
                timestampNanos = System.nanoTime(),
                sourceWidth = result.sourceWidth,
                sourceHeight = result.sourceHeight,
                roiInSource = result.roiInSource,
                sourceType = type,
            ),
        )
    }

    @MainThread
    private fun stopOnMain(newState: SourceState) {
        consumer = null
        analysis?.clearAnalyzer()
        provider?.let { p ->
            preview?.let { p.unbind(it) }
            analysis?.let { p.unbind(it) }
        }
        preview = null
        analysis = null
        _state.value = newState
    }

    private fun chooseFpsRange(info: CameraInfo, target: Int): Range<Int>? {
        val ranges = Camera2CameraInfo.from(info)
            .getCameraCharacteristic(CameraCharacteristics.CONTROL_AE_AVAILABLE_TARGET_FPS_RANGES)
            ?.toList()
            .orEmpty()
        if (ranges.isEmpty()) return null
        // Prefer a fixed [target, target] range, then any range that reaches the target with the highest
        // floor (fewer exposure-driven slowdowns), then the fastest range the camera has.
        return ranges.firstOrNull { it.lower == target && it.upper == target }
            ?: ranges.filter { it.upper == target }.maxByOrNull { it.lower }
            ?: ranges.filter { it.upper < target }
                .maxWithOrNull(compareBy<Range<Int>> { it.upper }.thenBy { it.lower })
    }

    private companion object {
        const val TAG = "CameraXSource"
        const val DEFAULT_FPS = 30
    }
}
