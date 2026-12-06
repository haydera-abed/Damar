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
 *
 * Capture threads call [onFrame]; the newest frame goes into a one-slot mailbox and any frame still
 * waiting there is dropped, so latency never grows when inference is slower than capture. One
 * dedicated thread owns the [YoloDetector] (as the GPU delegate requires) and runs everything model-
 * related: loading, switching and inference.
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

    @Volatile var confidenceThreshold = 0.35f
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

    /** Optional bridge that forwards the primary detection to the HID mouse controller. */
    @Volatile var aimBridge: AimBridge? = null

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
                inferenceEma.reset()
                totalEma.reset()
                _model.value = ModelState.Ready(
                    spec, next.accelerator, next.inputWidth, next.inputHeight, next.numClasses, next.labels,
                )
            } catch (t: Throwable) {
                Log.e(TAG, "Loading ${spec.name} failed", t)
                val reason = t.message ?: t.javaClass.simpleName
                // The previous detector, if any, keeps running.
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
                // A frame may have landed between the empty read and clearing the flag.
                if (mailbox.get() == null || !drainScheduled.compareAndSet(false, true)) return
                continue
            }
            frame.use { process(it) }
        }
    }

    private fun process(frame: Frame) {
        val bitmap = frame.bitmap
        val det = detector
        val output = if (det != null && detectionEnabled) {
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

        aimBridge?.onDetection(output)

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
        )
        _stats.value = PipelineStats(
            processedFps = fpsMeter.fps,
            inferenceMs = inferenceEma.value.takeUnless { it.isNaN() } ?: 0f,
            totalMs = totalEma.value.takeUnless { it.isNaN() } ?: 0f,
            latencyMs = latencyEma.value,
            droppedFrames = dropped.get(),
        )
    }

    private companion object {
        const val TAG = "VisionPipeline"
    }
}
```[span_0](start_span)[span_0](end_span)

---

### 2. ملف `VisionViewModel.kt` (كامل ومعدّل)
المسار: `DamarVision/app/src/main/java/com/damar/vision/ui/VisionViewModel.kt`

```kotlin
package com.damar.vision.ui

import android.app.Application
import android.net.Uri
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.damar.hidcontroller.HidMouseControllerFactory
import com.damar.hidcontroller.TransportMode
import com.damar.vision.detector.Accelerator
import com.damar.vision.detector.DetectorOptions
import com.damar.vision.detector.ModelRepository
import com.damar.vision.detector.ModelSpec
import com.damar.vision.image.RoiConfig
import com.damar.vision.net.LocalAddresses
import com.damar.vision.net.ModelUploadServer
import com.damar.vision.pipeline.AimBridge
import com.damar.vision.pipeline.AimConfig
import com.damar.vision.pipeline.ModelState
import com.damar.vision.pipeline.VisionPipeline
import com.damar.vision.settings.AppSettings
import com.damar.vision.settings.SettingsStore
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import kotlin.math.roundToInt

/** Classes of the loaded model and which are switched off. */
data class ClassFilterState(
    val modelId: String,
    /** One entry per class id. */
    val labels: List<String>,
    val disabled: Set<Int>,
) {
    val enabledCount: Int get() = labels.size - disabled.count { it in labels.indices }
}

/** Wi-Fi upload server, as the panel shows it. */
data class UploadUiState(
    val running: Boolean = false,
    /** Full addresses to open on a PC, token included; empty when no LAN address was found. */
    val urls: List<String> = emptyList(),
    val error: String? = null,
)

/**
 * Holds what outlives the screen: the inference pipeline, the user's settings and the model list.
 * The frame sources are tied to the activity (CameraX binds to its lifecycle) and are driven from there.
 */
class VisionViewModel(app: Application) : AndroidViewModel(app) {

    val repository = ModelRepository(app)
    val pipeline = VisionPipeline(repository)
    val hidController = HidMouseControllerFactory.create(app)
    val aimBridge = AimBridge(hidController)
    private val store = SettingsStore(app)

    val settings: StateFlow<AppSettings> = store.settings

    private val _models = MutableStateFlow<List<ModelSpec>>(emptyList())
    val models: StateFlow<List<ModelSpec>> = _models.asStateFlow()

    private val _messages = MutableSharedFlow<String>(extraBufferCapacity = 4)
    /** One-off notices for a snackbar. */
    val messages: SharedFlow<String> = _messages.asSharedFlow()

    /** Model input side, kept while a new model loads so the ROI does not jump. */
    private var lastInputSize = DEFAULT_INPUT

    /**
     * ROI to crop from every frame: the model's input size, widened by the field-of-view setting.
     */
    val roiConfig: StateFlow<RoiConfig> = combine(pipeline.model, settings) { model, s ->
        if (model is ModelState.Ready) lastInputSize = minOf(model.inputWidth, model.inputHeight)
        RoiConfig(outputSize = lastInputSize, cropSize = (lastInputSize * s.cropScale).roundToInt())
    }.distinctUntilChanged().stateIn(viewModelScope, SharingStarted.Eagerly, RoiConfig(DEFAULT_INPUT))

    /** Classes of the loaded model with the user's per-model selection; null while no model is ready. */
    val classFilter: StateFlow<ClassFilterState?> = combine(pipeline.model, settings) { model, s ->
        if (model !is ModelState.Ready) return@combine null
        val labels = List(model.numClasses) { model.labels.getOrNull(it) ?: "class $it" }
        ClassFilterState(model.spec.id, labels, s.disabledFor(model.spec.id))
    }.distinctUntilChanged().stateIn(viewModelScope, SharingStarted.Eagerly, null)

    private val uploadServer = ModelUploadServer(repository.uploadStore, onUploaded = ::onFileUploaded)
    private val lanAddresses = MutableStateFlow<List<String>>(emptyList())

    val upload: StateFlow<UploadUiState> = combine(uploadServer.state, lanAddresses) { state, ips ->
        when (state) {
            ModelUploadServer.State.Stopped -> UploadUiState()
            is ModelUploadServer.State.Failed -> UploadUiState(error = state.message)
            is ModelUploadServer.State.Running ->
                UploadUiState(running = true, urls = ips.map { "http://$it:${state.port}/?t=${state.token}" })
        }
    }.stateIn(viewModelScope, SharingStarted.Eagerly, UploadUiState())

    init {
        pipeline.aimBridge = aimBridge
        viewModelScope.launch {
            classFilter.collect { f ->
                pipeline.enabledClasses = f?.takeIf { it.disabled.isNotEmpty() }
                    ?.let { BooleanArray(it.labels.size) { id -> id !in f.disabled } }
            }
        }
        viewModelScope.launch {
            settings.collect { s ->
                pipeline.confidenceThreshold = s.confidence
                pipeline.iouThreshold = s.iou
                pipeline.classAgnosticNms = s.classAgnosticNms
                pipeline.detectionEnabled = s.detectionEnabled
            }
        }
        refreshModels(loadSelected = true)
    }

    fun update(transform: (AppSettings) -> AppSettings) = store.update(transform)

    fun setAimConfig(config: AimConfig) {
        aimBridge.config = config
    }

    fun setHidMode(mode: TransportMode) {
        hidController.setMode(mode)
    }

    /** Rescans every model folder. With [loadSelected], also loads the saved model (or the first one). */
    fun refreshModels(loadSelected: Boolean = false) {
        viewModelScope.launch {
            val found = withContext(Dispatchers.IO) { repository.scan() }
            _models.value = found
            if (!loadSelected) return@launch
            val wanted = found.firstOrNull { it.id == settings.value.modelId } ?: found.firstOrNull()
            if (wanted != null) load(wanted)
        }
    }

    fun selectModel(spec: ModelSpec) {
        update { it.copy(modelId = spec.id) }
        load(spec)
    }

    fun setAccelerator(accelerator: Accelerator) {
        update { it.copy(accelerator = accelerator) }
        currentSpec()?.let(::load)
    }

    /** Copies a model picked with the system file picker into app storage and switches to it. */
    fun importModel(uri: Uri) {
        viewModelScope.launch {
            try {
                val spec = withContext(Dispatchers.IO) { repository.import(uri) }
                _models.value = withContext(Dispatchers.IO) { repository.scan() }
                selectModel(spec)
                _messages.tryEmit("Imported ${spec.name}")
            } catch (e: Exception) {
                _messages.tryEmit("Import failed: ${e.message}")
            }
        }
    }

    /** Switch one class of the loaded model on or off. */
    fun toggleClass(classId: Int) {
        val f = classFilter.value ?: return
        val disabled = if (classId in f.disabled) f.disabled - classId else f.disabled + classId
        update { it.withDisabled(f.modelId, disabled) }
    }

    /** Switch every class of the loaded model on ([enabled]) or off. */
    fun setAllClasses(enabled: Boolean) {
        val f = classFilter.value ?: return
        update { it.withDisabled(f.modelId, if (enabled) emptySet() else f.labels.indices.toSet()) }
    }

    /** Start or stop the Wi-Fi upload server. */
    fun setUploadServer(on: Boolean) {
        viewModelScope.launch(Dispatchers.IO) {
            if (on) {
                lanAddresses.value = LocalAddresses.lanIpv4()
                uploadServer.start()
            } else {
                uploadServer.stop()
            }
        }
    }

    /** Server thread: a file arrived. */
    private fun onFileUploaded(file: File) {
        viewModelScope.launch {
            _models.value = withContext(Dispatchers.IO) { repository.scan() }
            _messages.tryEmit("Received ${file.name} over Wi-Fi")
            // New class names for the model in use, or a new copy of it: reload so they take effect.
            val current = (pipeline.model.value as? ModelState.Ready)?.spec ?: return@launch
            val sameModel = file.absolutePath == current.path
            val itsLabels = file.name.endsWith(".txt", ignoreCase = true) &&
                file.absolutePath.substringBeforeLast('.') == current.path.substringBeforeLast('.')
            if (sameModel || itsLabels) load(current)
        }
    }

    private fun currentSpec(): ModelSpec? = when (val m = pipeline.model.value) {
        is ModelState.Ready -> m.spec
        is ModelState.Loading -> m.spec
        is ModelState.Failed -> m.spec
        ModelState.None -> _models.value.firstOrNull { it.id == settings.value.modelId }
    }

    private fun load(spec: ModelSpec) {
        pipeline.loadModel(spec, DetectorOptions(accelerator = settings.value.accelerator))
    }

    override fun onCleared() {
        uploadServer.stop()
        pipeline.release()
        hidController.close()
    }

    private companion object {
        const val DEFAULT_INPUT = 320
    }
}
```[span_1](start_span)[span_1](end_span)

---

بعد حفظ هذين الملفين، أضف ملف **`.github/workflows/build.yml`** (بنفس الكود الذي أرسلته لك سابقاً) وافتح تبويب **Actions** لتحميل ملف الـ APK الجاهز!
