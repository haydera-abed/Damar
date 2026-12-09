package com.damar.vision.settings

import com.damar.vision.detector.Accelerator
import com.damar.vision.pipeline.AimConfig
import com.damar.vision.source.SourceType

/** Everything the user can set in the control panel. Persisted by [SettingsStore]. */
data class AppSettings(
    /** Input chosen by the user; auto-switching to a USB card does not overwrite it. */
    val source: SourceType = SourceType.CAMERA,
    val frontCamera: Boolean = false,
    /** Switch to a capture card as soon as one is plugged in, and back when it is unplugged. */
    val autoSwitchUsb: Boolean = true,
    /** [com.damar.vision.detector.ModelSpec.id] of the selected model, or null for "first found". */
    val modelId: String? = null,
    val accelerator: Accelerator = Accelerator.AUTO,
    val detectionEnabled: Boolean = true,
    val confidence: Float = 0.25f,
    val iou: Float = 0.35f,
    val classAgnosticNms: Boolean = false,
    val stabilizeDetections: Boolean = true,
    /**
     * Field of view of the ROI as a multiple of the model input size: 1.0 crops input-size pixels 1:1,
     * 2.0 crops twice as wide and downscales. Clamped to the frame's shorter side.
     */
    val cropScale: Float = 1f,
    val showLabels: Boolean = true,
    val showRoi: Boolean = true,
    val showCrosshair: Boolean = true,
    val showHud: Boolean = true,
    /** When false the video texture is hidden (black screen); inference and overlay still run. */
    val showPreview: Boolean = true,
    val panelExpanded: Boolean = true,
    /** Per model ([com.damar.vision.detector.ModelSpec.id]): class ids switched off. Absent = all on. */
    val disabledClasses: Map<String, Set<Int>> = emptyMap(),
    /** Aim-assist parameters, persisted across restarts. */
    val aimConfig: AimConfig = AimConfig(),
    // ── Tactical Suite ───────────────────────────────────────────────────────
    val enableMicroMotion: Boolean = false,
    val microMotionSensitivity: Float = 0.5f,
    val enableAudioRadar: Boolean = false,
    val audioRadarSensitivity: Float = 0.5f,
    val enableRecoilControl: Boolean = false,
    val selectedWeaponProfile: String = "Medium AR",
    val recoilStrength: Float = 1.0f,
    // ── واجهة ─────────────────────────────────────────────────────────────────
    val darkTheme: Boolean = true,
    /** رقم سري لقفل الإعدادات؛ null = غير محدد */
    val settingsPin: String? = null,
) {
    fun disabledFor(modelId: String?): Set<Int> = modelId?.let { disabledClasses[it] }.orEmpty()

    /** Copy with [modelId]'s disabled set replaced; an empty set removes the entry. */
    fun withDisabled(modelId: String, disabled: Set<Int>): AppSettings =
        copy(disabledClasses = if (disabled.isEmpty()) disabledClasses - modelId else disabledClasses + (modelId to disabled))

    companion object {
        const val CROP_SCALE_MIN = 1f
        const val CROP_SCALE_MAX = 4f
    }
}
