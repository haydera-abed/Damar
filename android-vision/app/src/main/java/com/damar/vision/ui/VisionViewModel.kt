package com.damar.vision.ui

import android.app.Application
import android.net.Uri
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import com.damar.vision.detector.Accelerator
import com.damar.vision.detector.DetectorOptions
import com.damar.vision.detector.ModelRepository
import com.damar.vision.detector.ModelSpec
import com.damar.vision.image.RoiConfig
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
import kotlin.math.roundToInt

/**
 * Holds what outlives the screen: the inference pipeline, the user's settings and the model list.
 * The frame sources are tied to the activity (CameraX binds to its lifecycle) and are driven from there.
 */
class VisionViewModel(app: Application) : AndroidViewModel(app) {

    val repository = ModelRepository(app)
    val pipeline = VisionPipeline(repository)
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

    init {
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
        pipeline.release()
    }

    private companion object {
        const val DEFAULT_INPUT = 320
    }
}
