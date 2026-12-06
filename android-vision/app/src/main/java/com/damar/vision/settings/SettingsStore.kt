package com.damar.vision.settings

import android.content.Context
import androidx.core.content.edit
import com.damar.vision.detector.Accelerator
import com.damar.vision.source.SourceType
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update

/** [AppSettings] backed by SharedPreferences. Reads once at creation; every [update] is written through. */
class SettingsStore(context: Context) {

    private val prefs = context.applicationContext.getSharedPreferences("vision_settings", Context.MODE_PRIVATE)
    private val _settings = MutableStateFlow(load())
    val settings: StateFlow<AppSettings> = _settings.asStateFlow()

    fun update(transform: (AppSettings) -> AppSettings) {
        _settings.update(transform)
        save(_settings.value)
    }

    private fun load(): AppSettings {
        val d = AppSettings()
        return AppSettings(
            source = enumOr(prefs.getString(K_SOURCE, null), d.source),
            frontCamera = prefs.getBoolean(K_FRONT, d.frontCamera),
            autoSwitchUsb = prefs.getBoolean(K_AUTO_USB, d.autoSwitchUsb),
            modelId = prefs.getString(K_MODEL, d.modelId),
            accelerator = enumOr(prefs.getString(K_ACCEL, null), d.accelerator),
            detectionEnabled = prefs.getBoolean(K_DETECT, d.detectionEnabled),
            confidence = prefs.getFloat(K_CONF, d.confidence),
            iou = prefs.getFloat(K_IOU, d.iou),
            classAgnosticNms = prefs.getBoolean(K_AGNOSTIC, d.classAgnosticNms),
            cropScale = prefs.getFloat(K_CROP, d.cropScale)
                .coerceIn(AppSettings.CROP_SCALE_MIN, AppSettings.CROP_SCALE_MAX),
            showLabels = prefs.getBoolean(K_LABELS, d.showLabels),
            showRoi = prefs.getBoolean(K_ROI, d.showRoi),
            showCrosshair = prefs.getBoolean(K_CROSSHAIR, d.showCrosshair),
            showHud = prefs.getBoolean(K_HUD, d.showHud),
            panelExpanded = prefs.getBoolean(K_PANEL, d.panelExpanded),
        )
    }

    private fun save(s: AppSettings) = prefs.edit {
        putString(K_SOURCE, s.source.name)
        putBoolean(K_FRONT, s.frontCamera)
        putBoolean(K_AUTO_USB, s.autoSwitchUsb)
        putString(K_MODEL, s.modelId)
        putString(K_ACCEL, s.accelerator.name)
        putBoolean(K_DETECT, s.detectionEnabled)
        putFloat(K_CONF, s.confidence)
        putFloat(K_IOU, s.iou)
        putBoolean(K_AGNOSTIC, s.classAgnosticNms)
        putFloat(K_CROP, s.cropScale)
        putBoolean(K_LABELS, s.showLabels)
        putBoolean(K_ROI, s.showRoi)
        putBoolean(K_CROSSHAIR, s.showCrosshair)
        putBoolean(K_HUD, s.showHud)
        putBoolean(K_PANEL, s.panelExpanded)
    }

    private inline fun <reified E : Enum<E>> enumOr(name: String?, default: E): E =
        name?.let { n -> enumValues<E>().firstOrNull { it.name == n } } ?: default

    private companion object {
        const val K_SOURCE = "source"
        const val K_FRONT = "front_camera"
        const val K_AUTO_USB = "auto_switch_usb"
        const val K_MODEL = "model_id"
        const val K_ACCEL = "accelerator"
        const val K_DETECT = "detection_enabled"
        const val K_CONF = "confidence"
        const val K_IOU = "iou"
        const val K_AGNOSTIC = "class_agnostic_nms"
        const val K_CROP = "crop_scale"
        const val K_LABELS = "show_labels"
        const val K_ROI = "show_roi"
        const val K_CROSSHAIR = "show_crosshair"
        const val K_HUD = "show_hud"
        const val K_PANEL = "panel_expanded"
    }
}
