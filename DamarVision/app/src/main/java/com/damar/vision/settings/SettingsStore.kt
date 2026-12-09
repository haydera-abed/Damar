package com.damar.vision.settings

import android.content.Context
import androidx.core.content.edit
import com.damar.vision.detector.Accelerator
import com.damar.vision.pipeline.AimConfig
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
            stabilizeDetections = prefs.getBoolean(K_STABILIZE, d.stabilizeDetections),
            cropScale = prefs.getFloat(K_CROP, d.cropScale)
                .coerceIn(AppSettings.CROP_SCALE_MIN, AppSettings.CROP_SCALE_MAX),
            showLabels = prefs.getBoolean(K_LABELS, d.showLabels),
            showRoi = prefs.getBoolean(K_ROI, d.showRoi),
            showCrosshair = prefs.getBoolean(K_CROSSHAIR, d.showCrosshair),
            showHud = prefs.getBoolean(K_HUD, d.showHud),
            showPreview = prefs.getBoolean(K_SHOW_PREVIEW, d.showPreview),
            panelExpanded = prefs.getBoolean(K_PANEL, d.panelExpanded),
            disabledClasses = prefs.all.entries
                .filter { it.key.startsWith(K_DISABLED_PREFIX) }
                .associate { (key, value) ->
                    key.removePrefix(K_DISABLED_PREFIX) to decodeIds(value as? String)
                }
                .filterValues { it.isNotEmpty() },
            enableMicroMotion = prefs.getBoolean(K_TACT_MICRO_MOTION, d.enableMicroMotion),
            microMotionSensitivity = prefs.getFloat(K_TACT_MICRO_SENS, d.microMotionSensitivity),
            enableAudioRadar = prefs.getBoolean(K_TACT_AUDIO_RADAR, d.enableAudioRadar),
            audioRadarSensitivity = prefs.getFloat(K_TACT_AUDIO_SENS, d.audioRadarSensitivity),
            enableRecoilControl = prefs.getBoolean(K_TACT_RECOIL, d.enableRecoilControl),
            selectedWeaponProfile = prefs.getString(K_TACT_WEAPON_PROFILE, d.selectedWeaponProfile) ?: d.selectedWeaponProfile,
            recoilStrength = prefs.getFloat(K_TACT_RECOIL_STR, d.recoilStrength),
            aimConfig = AimConfig(
                enabled = prefs.getBoolean(K_AIM_ENABLED, d.aimConfig.enabled),
                triggerbotEnabled = prefs.getBoolean(K_AIM_TRIGGERBOT, d.aimConfig.triggerbotEnabled),
                aimYOffsetRatio = prefs.getFloat(K_AIM_Y_OFFSET, d.aimConfig.aimYOffsetRatio),
                aimSpeed = prefs.getFloat(K_AIM_SPEED, d.aimConfig.aimSpeed),
                deadzonePx = prefs.getFloat(K_AIM_DEADZONE, d.aimConfig.deadzonePx),
                maxStepPx = prefs.getFloat(K_AIM_MAX_STEP, d.aimConfig.maxStepPx),
                crosshairOffsetXPx = prefs.getFloat(K_AIM_CH_X, d.aimConfig.crosshairOffsetXPx),
                crosshairOffsetYPx = prefs.getFloat(K_AIM_CH_Y, d.aimConfig.crosshairOffsetYPx),
                excludeSelf = prefs.getBoolean(K_AIM_EXCL_SELF, d.aimConfig.excludeSelf),
                excludeLeftNorm = prefs.getFloat(K_AIM_EXCL_LEFT, d.aimConfig.excludeLeftNorm),
                excludeRightNorm = prefs.getFloat(K_AIM_EXCL_RIGHT, d.aimConfig.excludeRightNorm),
                excludeTopNorm = prefs.getFloat(K_AIM_EXCL_TOP, d.aimConfig.excludeTopNorm),
                excludeBottomNorm = prefs.getFloat(K_AIM_EXCL_BTM, d.aimConfig.excludeBottomNorm),
                excludeSelfMaxScore = prefs.getFloat(K_AIM_EXCL_SCORE, d.aimConfig.excludeSelfMaxScore),
                maxTargetWidthNorm = prefs.getFloat(K_AIM_MAX_W, d.aimConfig.maxTargetWidthNorm),
                maxLostFrames = prefs.getInt(K_AIM_LOST_FRAMES, d.aimConfig.maxLostFrames),
                lockRadiusPx = prefs.getFloat(K_AIM_LOCK_RADIUS, d.aimConfig.lockRadiusPx),
                targetSmoothAlpha = prefs.getFloat(K_AIM_SMOOTH, d.aimConfig.targetSmoothAlpha),
                fovRadiusPx = prefs.getFloat(K_AIM_FOV, d.aimConfig.fovRadiusPx),
                velocityScale = prefs.getFloat(K_AIM_VEL_SCALE, d.aimConfig.velocityScale),
                velocityAlpha = prefs.getFloat(K_AIM_VEL_ALPHA, d.aimConfig.velocityAlpha),
                aimCurve = prefs.getFloat(K_AIM_CURVE, d.aimConfig.aimCurve),
                triggerRadiusPx = prefs.getFloat(K_AIM_TRIGGER_RADIUS, d.aimConfig.triggerRadiusPx),
                recoilCompYPx = prefs.getFloat(K_AIM_RECOIL, d.aimConfig.recoilCompYPx),
                minTargetHeightPx = prefs.getFloat(K_AIM_MIN_HEIGHT, d.aimConfig.minTargetHeightPx),
                pdKD = prefs.getFloat(K_AIM_PD_KD, d.aimConfig.pdKD),
                triggerCooldownMs = prefs.getLong(K_AIM_TRIGGER_COOLDOWN, d.aimConfig.triggerCooldownMs),
                espEnabled = prefs.getBoolean(K_AIM_ESP, d.aimConfig.espEnabled),
                snapThresholdPx = prefs.getFloat(K_AIM_SNAP_THRESHOLD, d.aimConfig.snapThresholdPx),
                lockHysteresis = prefs.getFloat(K_AIM_LOCK_HYSTERESIS, d.aimConfig.lockHysteresis),
                predictionDecay = prefs.getFloat(K_AIM_PRED_DECAY, d.aimConfig.predictionDecay),
                stepRefPx = prefs.getFloat(K_AIM_STEP_REF, d.aimConfig.stepRefPx),
                velGateMinPx = prefs.getFloat(K_AIM_VEL_GATE, d.aimConfig.velGateMinPx),
                preferHeadClass = prefs.getBoolean(K_AIM_PREFER_HEAD, d.aimConfig.preferHeadClass),
                espSnapLines = prefs.getBoolean(K_AIM_ESP_SNAP, d.aimConfig.espSnapLines),
                espBoxFill = prefs.getBoolean(K_AIM_ESP_FILL, d.aimConfig.espBoxFill),
                espSkeleton = prefs.getBoolean(K_AIM_ESP_SKEL, d.aimConfig.espSkeleton),
            ),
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
        putBoolean(K_STABILIZE, s.stabilizeDetections)
        putFloat(K_CROP, s.cropScale)
        putBoolean(K_LABELS, s.showLabels)
        putBoolean(K_ROI, s.showRoi)
        putBoolean(K_CROSSHAIR, s.showCrosshair)
        putBoolean(K_HUD, s.showHud)
        putBoolean(K_SHOW_PREVIEW, s.showPreview)
        putBoolean(K_PANEL, s.panelExpanded)
        putBoolean(K_AIM_ENABLED, s.aimConfig.enabled)
        putBoolean(K_AIM_TRIGGERBOT, s.aimConfig.triggerbotEnabled)
        putFloat(K_AIM_Y_OFFSET, s.aimConfig.aimYOffsetRatio)
        putFloat(K_AIM_SPEED, s.aimConfig.aimSpeed)
        putFloat(K_AIM_DEADZONE, s.aimConfig.deadzonePx)
        putFloat(K_AIM_MAX_STEP, s.aimConfig.maxStepPx)
        putFloat(K_AIM_CH_X, s.aimConfig.crosshairOffsetXPx)
        putFloat(K_AIM_CH_Y, s.aimConfig.crosshairOffsetYPx)
        putBoolean(K_AIM_EXCL_SELF, s.aimConfig.excludeSelf)
        putFloat(K_AIM_EXCL_LEFT, s.aimConfig.excludeLeftNorm)
        putFloat(K_AIM_EXCL_RIGHT, s.aimConfig.excludeRightNorm)
        putFloat(K_AIM_EXCL_TOP, s.aimConfig.excludeTopNorm)
        putFloat(K_AIM_EXCL_BTM, s.aimConfig.excludeBottomNorm)
        putFloat(K_AIM_EXCL_SCORE, s.aimConfig.excludeSelfMaxScore)
        putFloat(K_AIM_MAX_W, s.aimConfig.maxTargetWidthNorm)
        putInt(K_AIM_LOST_FRAMES, s.aimConfig.maxLostFrames)
        putFloat(K_AIM_LOCK_RADIUS, s.aimConfig.lockRadiusPx)
        putFloat(K_AIM_SMOOTH, s.aimConfig.targetSmoothAlpha)
        putFloat(K_AIM_FOV, s.aimConfig.fovRadiusPx)
        putFloat(K_AIM_VEL_SCALE, s.aimConfig.velocityScale)
        putFloat(K_AIM_VEL_ALPHA, s.aimConfig.velocityAlpha)
        putFloat(K_AIM_CURVE, s.aimConfig.aimCurve)
        putFloat(K_AIM_TRIGGER_RADIUS, s.aimConfig.triggerRadiusPx)
        putFloat(K_AIM_RECOIL, s.aimConfig.recoilCompYPx)
        putFloat(K_AIM_MIN_HEIGHT, s.aimConfig.minTargetHeightPx)
        putFloat(K_AIM_PD_KD, s.aimConfig.pdKD)
        putLong(K_AIM_TRIGGER_COOLDOWN, s.aimConfig.triggerCooldownMs)
        putBoolean(K_AIM_ESP, s.aimConfig.espEnabled)
        putFloat(K_AIM_SNAP_THRESHOLD, s.aimConfig.snapThresholdPx)
        putFloat(K_AIM_LOCK_HYSTERESIS, s.aimConfig.lockHysteresis)
        putFloat(K_AIM_PRED_DECAY, s.aimConfig.predictionDecay)
        putFloat(K_AIM_STEP_REF, s.aimConfig.stepRefPx)
        putFloat(K_AIM_VEL_GATE, s.aimConfig.velGateMinPx)
        putBoolean(K_AIM_PREFER_HEAD, s.aimConfig.preferHeadClass)
        putBoolean(K_AIM_ESP_SNAP, s.aimConfig.espSnapLines)
        putBoolean(K_AIM_ESP_FILL, s.aimConfig.espBoxFill)
        putBoolean(K_AIM_ESP_SKEL, s.aimConfig.espSkeleton)
        putBoolean(K_TACT_MICRO_MOTION, s.enableMicroMotion)
        putFloat(K_TACT_MICRO_SENS, s.microMotionSensitivity)
        putBoolean(K_TACT_AUDIO_RADAR, s.enableAudioRadar)
        putFloat(K_TACT_AUDIO_SENS, s.audioRadarSensitivity)
        putBoolean(K_TACT_RECOIL, s.enableRecoilControl)
        putString(K_TACT_WEAPON_PROFILE, s.selectedWeaponProfile)
        putFloat(K_TACT_RECOIL_STR, s.recoilStrength)
        // One key per model; drop keys of models whose classes are all enabled again.
        prefs.all.keys.filter { it.startsWith(K_DISABLED_PREFIX) }
            .filter { it.removePrefix(K_DISABLED_PREFIX) !in s.disabledClasses }
            .forEach { remove(it) }
        s.disabledClasses.forEach { (model, ids) -> putString(K_DISABLED_PREFIX + model, ids.sorted().joinToString(",")) }
    }

    private fun decodeIds(text: String?): Set<Int> =
        text.orEmpty().split(',').mapNotNull { it.trim().toIntOrNull() }.filter { it >= 0 }.toSet()

    private inline fun <reified E : Enum<E>> enumOr(name: String?, default: E): E =
        name?.let { n -> enumValues<E>().firstOrNull { it.name == n } } ?: default

    private companion object {
        const val K_SOURCE = "source"
        const val K_FRONT = "front_camera"
        const val K_AUTO_USB = "auto_switch_usb"
        const val K_MODEL = "model_id"
        const val K_ACCEL = "accelerator"
        const val K_DETECT = "detection_enabled"
        const val K_STABILIZE = "stabilize_detections"
        const val K_CONF = "confidence"
        const val K_IOU = "iou"
        const val K_AGNOSTIC = "class_agnostic_nms"
        const val K_CROP = "crop_scale"
        const val K_LABELS = "show_labels"
        const val K_ROI = "show_roi"
        const val K_CROSSHAIR = "show_crosshair"
        const val K_HUD = "show_hud"
        const val K_PANEL = "panel_expanded"
        const val K_DISABLED_PREFIX = "disabled_classes:"
        const val K_AIM_ENABLED = "aim_enabled"
        const val K_AIM_TRIGGERBOT = "aim_triggerbot"
        const val K_AIM_Y_OFFSET = "aim_y_offset"
        const val K_AIM_SPEED = "aim_speed"
        const val K_AIM_DEADZONE = "aim_deadzone"
        const val K_AIM_MAX_STEP = "aim_max_step"
        const val K_AIM_CH_X = "aim_ch_x"
        const val K_AIM_CH_Y = "aim_ch_y"
        const val K_AIM_EXCL_SELF = "aim_excl_self"
        const val K_AIM_EXCL_LEFT = "aim_excl_left"
        const val K_AIM_EXCL_RIGHT = "aim_excl_right"
        const val K_AIM_EXCL_TOP = "aim_excl_top"
        const val K_AIM_EXCL_BTM = "aim_excl_btm"
        const val K_AIM_MAX_W = "aim_max_w"
        const val K_AIM_LOST_FRAMES = "aim_lost_frames"
        const val K_AIM_LOCK_RADIUS = "aim_lock_radius"
        const val K_AIM_SMOOTH = "aim_smooth"
        const val K_AIM_FOV = "aim_fov"
        const val K_AIM_VEL_SCALE = "aim_vel_scale"
        const val K_AIM_VEL_ALPHA = "aim_vel_alpha"
        const val K_AIM_CURVE = "aim_curve"
        const val K_AIM_TRIGGER_RADIUS = "aim_trigger_radius"
        const val K_AIM_RECOIL = "aim_recoil"
        const val K_AIM_MIN_HEIGHT = "aim_min_height"
        const val K_AIM_PD_KD = "aim_pd_kd"
        const val K_AIM_TRIGGER_COOLDOWN = "aim_trigger_cooldown"
        const val K_AIM_ESP = "aim_esp"
        const val K_AIM_SNAP_THRESHOLD = "aim_snap_threshold"
        const val K_AIM_LOCK_HYSTERESIS = "aim_lock_hysteresis"
        const val K_AIM_PRED_DECAY = "aim_pred_decay"
        const val K_AIM_STEP_REF = "aim_step_ref"
        const val K_AIM_VEL_GATE = "aim_vel_gate"
        const val K_AIM_EXCL_SCORE = "aim_excl_score"
        const val K_SHOW_PREVIEW = "show_preview"
        const val K_AIM_PREFER_HEAD = "aim_prefer_head"
        const val K_AIM_ESP_SNAP = "aim_esp_snap"
        const val K_AIM_ESP_FILL = "aim_esp_fill"
        const val K_AIM_ESP_SKEL = "aim_esp_skel"
        const val K_TACT_MICRO_MOTION = "tact_micro_motion"
        const val K_TACT_MICRO_SENS = "tact_micro_sens"
        const val K_TACT_AUDIO_RADAR = "tact_audio_radar"
        const val K_TACT_AUDIO_SENS = "tact_audio_sens"
        const val K_TACT_RECOIL = "tact_recoil"
        const val K_TACT_WEAPON_PROFILE = "tact_weapon_profile"
        const val K_TACT_RECOIL_STR = "tact_recoil_str"
    }
}
