package com.damar.vision.pipeline

import android.graphics.Rect
import android.util.Log
import com.damar.vision.detector.Accelerator
import com.damar.vision.detector.DetectionOutput
import com.damar.vision.detector.DetectorOptions
import com.damar.vision.detector.ModelRepository
import com.damar.vision.detector.ModelSpec
import com.damar.vision.detector.YoloDetector
import com.damar.vision.source.Frame
import com.damar.vision.source.FrameConsumer
import com.damar.vision.source.SourceType
import com.damar.vision.tactical.MicroMotionDetector
import com.damar.vision.tactical.MotionCluster
import com.damar.vision.util.Ema
import com.damar.vision.util.FpsMeter
import com.damar.vision.util.namedThreadExecutor
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong
import java.util.concurrent.atomic.AtomicReference

/** Where the detector is. */
sealed interface ModelState {
    data object None : ModelState
    data class Loading(val spec: ModelSpec) : ModelState
    data class Ready(
        val spec: ModelSpec,
        val accelerator: Accelerator,
        val inputWidth: Int,
        val inputHeight: Int,
        val numClasses: Int,
        val labels: List<String>,
    ) : ModelState
    data class Failed(val spec: ModelSpec, val message: String) : ModelState
}

/** One processed frame: what was seen, where the ROI was, and how long it took. */
data class PipelineResult(
    val output: DetectionOutput,
    val sourceType: SourceType,
    val sourceWidth: Int,
    val sourceHeight: Int,
    /** ROI position in the display-oriented source frame; detections are relative to its top-left. */
    val roiInSource: Rect,
    val frameTimestampNanos: Long,
    /** Capture to result, in milliseconds. */
    val latencyMs: Float,
    val motionClusters: List<MotionCluster> = emptyList(),
)

/** Rolling numbers for the HUD. */
data class PipelineStats(
    val processedFps: Float = 0f,
    val inferenceMs: Float = 0f,
    val totalMs: Float = 0f,
    val latencyMs: Float = 0f,
    val droppedFrames: Long = 0,
)

/**
 * Connects a frame source to the detector.
 */
class VisionPipeline(private val repository: ModelRepository) : FrameConsumer {

    private val inference = namedThreadExecutor("inference", android.os.Process.THREAD_PRIORITY_URGENT_DISPLAY)
    private val mailbox = AtomicReference<Frame?>(null)
    private val drainScheduled = AtomicBoolean(false)
    private val released = AtomicBoolean(false)

    // Inference-thread state.
    private var detector: YoloDetector? = null

    private val fpsMeter = FpsMeter()
    private val inferenceEma = Ema()
    private val totalEma = Ema()
    private val latencyEma = Ema()
    private val dropped = AtomicLong()

    @Volatile var confidenceThreshold = 0.45f
        set(value) {
            field = value.coerceIn(0.01f, 0.99f)
        }

    @Volatile var iouThreshold = 0.45f
        set(value) {
            field = value.coerceIn(0.05f, 0.95f)
        }

    /** Skip inference and only pass frames through (keeps FPS figures meaningful with no model). */
    @Volatile var detectionEnabled = true

    /** Classes to report (index = class id), or null for all. See [YoloDetector.enabledClasses]. */
    @Volatile var enabledClasses: BooleanArray? = null

    /** Suppress overlapping boxes across classes rather than within each class. */
    @Volatile var classAgnosticNms = false

    // --- إعدادات استبعاد شخصيتك (نسب من 0.0 إلى 1.0 داخل الـ ROI) ---
    @Volatile var excludeSelf = true
    @Volatile var excludeLeftNorm = 0.0f
        set(v) { field = v; microMotionDetector.excludeLeftNorm = v }
    @Volatile var excludeRightNorm = 0.35f
        set(v) { field = v; microMotionDetector.excludeRightNorm = v }
    @Volatile var excludeTopNorm = 0.52f
        set(v) { field = v; microMotionDetector.excludeTopNorm = v }
    @Volatile var excludeBottomNorm = 1.0f
        set(v) { field = v; microMotionDetector.excludeBottomNorm = v }
    // الحد الأقصى للثقة لاعتبار الكشف "ذاتياً" — الأعداء الحقيقيون فوق هذا الحد لا يُفلتَرون
    @Volatile var excludeSelfMaxScore = 0.72f
    @Volatile var maxTargetWidthNorm = 0.55f

    /** تثبيت الكشوفات بين الإطارات — يمنع الوميض والكشوفات الوهمية قصيرة الأمد. */
    @Volatile var stabilizeDetections: Boolean = true

    /** Inference-thread only — not volatile, accessed only inside drain(). */
    private val stabilizer = DetectionStabilizer()

    /** Optional bridge that forwards the primary detection to the HID mouse controller. */
    @Volatile var aimBridge: AimBridge? = null

    // ── Tactical Suite ───────────────────────────────────────────────────────
    @Volatile var enableMicroMotion = false
        set(v) { field = v; microMotionDetector.enabled = v; if (!v) microMotionDetector.reset() }

    @Volatile var microMotionSensitivity = 0.5f
        set(v) { field = v; microMotionDetector.sensitivity = v }

    private val microMotionDetector = MicroMotionDetector()

    private val _model = MutableStateFlow<ModelState>(ModelState.None)
    val model: StateFlow<ModelState> = _model.asStateFlow()

    private val _results = MutableStateFlow<PipelineResult?>(null)
    val results: StateFlow<PipelineResult?> = _results.asStateFlow()

    private val _stats = MutableStateFlow(PipelineStats())
    val stats: StateFlow<PipelineStats> = _stats.asStateFlow()

    /** Capture thread: hand over a frame. Never blocks. */
    override fun onFrame(frame: Frame) {
        if (released.get()) {
            frame.close()
            return
        }
        mailbox.getAndSet(frame)?.let {
            it.close()
            dropped.incrementAndGet()
        }
        if (drainScheduled.compareAndSet(false, true)) {
            try {
                inference.execute(::drain)
            } catch (e: java.util.concurrent.RejectedExecutionException) {
                mailbox.getAndSet(null)?.close()
            }
        }
    }

    /** Load (or switch to) a model. The previous model keeps running until the new one is ready. */
    fun loadModel(spec: ModelSpec, options: DetectorOptions = DetectorOptions()) {
        _model.value = ModelState.Loading(spec)
        inference.execute {
            val previous = detector
            try {
                val next = YoloDetector.create(repository, spec, options)
                detector = next
                previous?.close()
                stabilizer.reset()
                inferenceEma.reset()
                totalEma.reset()
                _model.value = ModelState.Ready(
                    spec, next.accelerator, next.inputWidth, next.inputHeight, next.numClasses, next.labels,
                )
            } catch (t: Throwable) {
                Log.e(TAG, "Loading ${spec.name} failed", t)
                val reason = t.message ?: t.javaClass.simpleName
                _model.value = ModelState.Failed(
                    spec,
                    if (previous != null) "$reason (still running ${previous.spec.name})" else reason,
                )
            }
        }
    }

    /** Stop detecting and free the model. */
    fun unloadModel() {
        inference.execute {
            detector?.close()
            detector = null
            _model.value = ModelState.None
            _results.value = null
        }
    }

    /** Frees the model and the inference thread. Frames arriving later are closed and ignored. */
    fun release() {
        if (!released.compareAndSet(false, true)) return
        inference.execute {
            mailbox.getAndSet(null)?.close()
            detector?.close()
            detector = null
            microMotionDetector.release()
        }
        inference.shutdown()
        inference.awaitTermination(2, TimeUnit.SECONDS)
    }

    /** Inference thread. */
    private fun drain() {
        while (true) {
            val frame = mailbox.getAndSet(null)
            if (frame == null) {
                drainScheduled.set(false)
                if (mailbox.get() == null || !drainScheduled.compareAndSet(false, true)) return
                continue
            }
            frame.use { process(it) }
        }
    }

    private fun process(frame: Frame) {
        val bitmap = frame.bitmap
        val det = detector
        val rawOutput = if (det != null && detectionEnabled) {
            det.confidenceThreshold = confidenceThreshold
            det.iouThreshold = iouThreshold
            det.classAgnosticNms = classAgnosticNms
            det.enabledClasses = enabledClasses
            try {
                det.detect(bitmap)
            } catch (t: Throwable) {
                Log.e(TAG, "Inference failed", t)
                DetectionOutput.empty(bitmap.width, bitmap.height)
            }
        } else {
            DetectionOutput.empty(bitmap.width, bitmap.height)
        }

        val filtered = filterSelfDetections(rawOutput)
        val output = if (stabilizeDetections && filtered.detections.isNotEmpty()) {
            val stable = stabilizer.update(filtered.detections)
            if (stable.size != filtered.detections.size) filtered.copy(detections = stable) else filtered
        } else {
            if (!stabilizeDetections) stabilizer.reset()
            filtered
        }

        aimBridge?.onDetection(output)

        val clusters = microMotionDetector.detect(bitmap)

        val latencyMs = (System.nanoTime() - frame.timestampNanos) / 1e6f
        fpsMeter.tick()
        if (output.inferenceMs > 0f) {
            inferenceEma.add(output.inferenceMs)
            totalEma.add(output.totalMs)
        }
        latencyEma.add(latencyMs)

        _results.value = PipelineResult(
            output = output,
            sourceType = frame.sourceType,
            sourceWidth = frame.sourceWidth,
            sourceHeight = frame.sourceHeight,
            roiInSource = Rect(frame.roiInSource),
            frameTimestampNanos = frame.timestampNanos,
            latencyMs = latencyMs,
            motionClusters = clusters,
        )
        _stats.value = PipelineStats(
            processedFps = fpsMeter.fps,
            inferenceMs = inferenceEma.value.takeUnless { it.isNaN() } ?: 0f,
            totalMs = totalEma.value.takeUnless { it.isNaN() } ?: 0f,
            latencyMs = latencyEma.value,
            droppedFrames = dropped.get(),
        )
    }

    /** يستبعد المربعات التي تتقاطع مع منطقة الشخصية (أسفل-يسار) أو الكبيرة جداً. */
    private fun filterSelfDetections(output: DetectionOutput): DetectionOutput {
        if (!excludeSelf || output.detections.isEmpty()) return output

        val imgW = output.imageWidth.toFloat().coerceAtLeast(1f)
        val imgH = output.imageHeight.toFloat().coerceAtLeast(1f)

        // حدود المنطقة المستبعدة بالبكسل
        val zoneX1 = excludeLeftNorm * imgW
        val zoneX2 = excludeRightNorm * imgW
        val zoneY1 = excludeTopNorm * imgH
        val zoneY2 = excludeBottomNorm * imgH

        val maxScore = excludeSelfMaxScore
        val filtered = output.detections.filter { d ->
            val widthNorm = d.width / imgW
            val overlapsZone = d.left < zoneX2 && d.right > zoneX1 &&
                               d.top < zoneY2 && d.bottom > zoneY1
            // فلترة ذاتية فقط إذا كانت الثقة منخفضة (شخصيتك 31-69%) — الأعداء الحقيقيون (80-86%) يمرون
            val isSelfLike = overlapsZone && d.score < maxScore
            val isTooLarge = widthNorm > maxTargetWidthNorm
            // قاعدة الشخص الثالث: بوكس كبير في الأسفل الأيسر = شخصية اللاعب نفسه
            val isThirdPersonSelf = d.bottom / imgH >= 0.88f &&
                                    d.centerX / imgW <= 0.52f &&
                                    d.height / imgH >= 0.30f
            !isSelfLike && !isTooLarge && !isThirdPersonSelf
        }

        return if (filtered.size == output.detections.size) {
            output
        } else {
            output.copy(detections = filtered)
        }
    }

    private companion object {
        const val TAG = "VisionPipeline"
    }
}
