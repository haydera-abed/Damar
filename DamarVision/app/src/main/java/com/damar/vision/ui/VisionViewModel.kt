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
import com.damar.vision.settings.ProfilesStore
import com.damar.vision.settings.SettingsStore
import com.damar.vision.tactical.AudioRadarState
import com.damar.vision.tactical.RecoilController
import com.damar.vision.tactical.SpatialAudioRadar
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
import android.content.Intent
import android.media.AudioAttributes
import android.media.SoundPool
import androidx.core.content.FileProvider
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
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

/** إحصاءات الجلسة الحالية — تتراكم منذ بدء التطبيق أو آخر إعادة تعيين. */
data class SessionStats(
    val totalDetections: Long = 0L,
    val framesProcessed: Long = 0L,
    val avgFps: Float = 0f,
    val sessionStartMs: Long = System.currentTimeMillis(),
) {
    val runtimeSeconds: Long get() = (System.currentTimeMillis() - sessionStartMs) / 1000L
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
    private val profilesStore = ProfilesStore(app)

    // ── Tactical Suite ───────────────────────────────────────────────────────
    val audioRadar = SpatialAudioRadar()
    val recoilController = RecoilController()

    val audioRadarState: StateFlow<AudioRadarState> = audioRadar.state

    private val _sessionStats = MutableStateFlow(SessionStats())
    val sessionStats: StateFlow<SessionStats> = _sessionStats.asStateFlow()

    val settings: StateFlow<AppSettings> = store.settings

    private val _models = MutableStateFlow<List<ModelSpec>>(emptyList())
    val models: StateFlow<List<ModelSpec>> = _models.asStateFlow()

    private val _messages = MutableSharedFlow<String>(extraBufferCapacity = 4)
    /** One-off notices for a snackbar. */
    val messages: SharedFlow<String> = _messages.asSharedFlow()

    private val _profiles = MutableStateFlow(profilesStore.listNames())
    val profiles: StateFlow<List<String>> = _profiles.asStateFlow()

    fun saveProfile(name: String) {
        profilesStore.save(name, aimBridge.config)
        _profiles.value = profilesStore.listNames()
        viewModelScope.launch { _messages.emit("Profile \"$name\" saved") }
    }

    fun loadProfile(name: String) {
        val config = profilesStore.load(name) ?: return
        setAimConfig(config)
        viewModelScope.launch { _messages.emit("Profile \"$name\" loaded") }
    }

    fun deleteProfile(name: String) {
        profilesStore.delete(name)
        _profiles.value = profilesStore.listNames()
        viewModelScope.launch { _messages.emit("Profile \"$name\" deleted") }
    }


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
        aimBridge.recoilController = recoilController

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
                pipeline.excludeSelfMaxScore = s.aimConfig.excludeSelfMaxScore
                pipeline.maxTargetWidthNorm = s.aimConfig.maxTargetWidthNorm
                // Tactical Suite
                pipeline.enableMicroMotion = s.enableMicroMotion
                pipeline.microMotionSensitivity = s.microMotionSensitivity
                audioRadar.sensitivity = s.audioRadarSensitivity
                recoilController.enabled = s.enableRecoilControl
                recoilController.profileName = s.selectedWeaponProfile
                recoilController.strength = s.recoilStrength
                if (s.enableAudioRadar) audioRadar.start() else audioRadar.stop()
            }
        }
        // Forward AudioRadar firing state to RecoilController
        viewModelScope.launch {
            audioRadar.state.collect { state ->
                recoilController.setFiring(state.isFiringDetected)
            }
        }
        // تتبع إحصاءات الجلسة
        viewModelScope.launch {
            pipeline.results.collect { result ->
                if (result == null) return@collect
                _sessionStats.value = _sessionStats.value.let { s ->
                    val newDetections = s.totalDetections + result.output.detections.size
                    val newFrames = s.framesProcessed + 1
                    val fps = pipeline.stats.value.processedFps
                    val newAvg = if (fps > 0f) (s.avgFps * (newFrames - 1) + fps) / newFrames else s.avgFps
                    s.copy(totalDetections = newDetections, framesProcessed = newFrames, avgFps = newAvg)
                }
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
        pipeline.excludeSelfMaxScore = config.excludeSelfMaxScore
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

    fun resetSessionStats() {
        _sessionStats.value = SessionStats()
    }

    // ── تصدير / استيراد الإعدادات ────────────────────────────────────────────

    fun exportSettings() {
        viewModelScope.launch(Dispatchers.IO) {
            try {
                val app = getApplication<Application>()
                val dir = app.getExternalFilesDir(null) ?: return@launch
                val file = File(dir, "DamarSettings.json")
                file.writeText(store.exportToJson())
                val uri = FileProvider.getUriForFile(app, "${app.packageName}.provider", file)
                val intent = Intent(Intent.ACTION_SEND).apply {
                    type = "application/json"
                    putExtra(Intent.EXTRA_STREAM, uri)
                    addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                app.startActivity(Intent.createChooser(intent, "تصدير الإعدادات").also {
                    it.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                })
                _messages.emit("تم تصدير الإعدادات")
            } catch (e: Exception) {
                _messages.emit("فشل التصدير: ${e.message}")
            }
        }
    }

    fun importSettings(uri: Uri) {
        viewModelScope.launch(Dispatchers.IO) {
            try {
                val app = getApplication<Application>()
                val json = app.contentResolver.openInputStream(uri)?.bufferedReader()?.readText()
                    ?: return@launch
                val imported = store.importFromJson(json)
                if (imported != null) {
                    store.update { imported }
                    setAimConfig(imported.aimConfig)
                    _messages.emit("تم استيراد الإعدادات بنجاح")
                } else {
                    _messages.emit("ملف الإعدادات غير صالح")
                }
            } catch (e: Exception) {
                _messages.emit("فشل الاستيراد: ${e.message}")
            }
        }
    }

    private fun saveSessionLog() {
        try {
            val s = _sessionStats.value
            val dir = getApplication<Application>().getExternalFilesDir(null) ?: return
            val file = File(dir, "session_log.txt")
            val fmt = SimpleDateFormat("yyyy-MM-dd HH:mm:ss", Locale.getDefault())
            val line = "${fmt.format(Date(s.sessionStartMs))} | مدة: ${s.runtimeSeconds}ث | " +
                "كشوفات: ${s.totalDetections} | إطارات: ${s.framesProcessed} | " +
                "معدل: ${"%.1f".format(s.avgFps)} fps\n"
            file.appendText(line)
        } catch (_: Exception) {}
    }

    override fun onCleared() {
        saveSessionLog()
        uploadServer.stop()
        pipeline.release()
        hidController.close()
        audioRadar.release()
        recoilController.reset()
    }

    private companion object {
        const val DEFAULT_INPUT = 320
    }
}
