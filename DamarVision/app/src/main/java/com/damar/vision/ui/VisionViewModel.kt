package com.damar.vision.ui

import android.app.Application
import android.net.Uri
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.damar.hidcontroller.ControllerConfig
import com.damar.hidcontroller.HidMouseController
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
    val hidController = HidMouseController(app, ControllerConfig())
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
                pipeline.stabilizeDetections = s.stabilizeDetections
                aimBridge.config = s.aimConfig
                pipeline.excludeSelf = s.aimConfig.excludeSelf
                pipeline.excludeLeftNorm = s.aimConfig.excludeLeftNorm
                pipeline.excludeRightNorm = s.aimConfig.excludeRightNorm
                pipeline.excludeTopNorm = s.aimConfig.excludeTopNorm
                pipeline.excludeBottomNorm = s.aimConfig.excludeBottomNorm
                pipeline.maxTargetWidthNorm = s.aimConfig.maxTargetWidthNorm
            }
        }
        refreshModels(loadSelected = true)
    }

    fun update(transform: (AppSettings) -> AppSettings) = store.update(transform)

    fun setAimConfig(config: AimConfig) {
        // Eagerly update so the next inference frame sees the new config immediately.
        aimBridge.config = config
        pipeline.excludeSelf = config.excludeSelf
        pipeline.excludeLeftNorm = config.excludeLeftNorm
        pipeline.excludeRightNorm = config.excludeRightNorm
        pipeline.excludeTopNorm = config.excludeTopNorm
        pipeline.excludeBottomNorm = config.excludeBottomNorm
        pipeline.maxTargetWidthNorm = config.maxTargetWidthNorm
        store.update { it.copy(aimConfig = config) }
    }

    fun setHidMode(mode: TransportMode) {
        hidController.connectAsync(mode)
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
