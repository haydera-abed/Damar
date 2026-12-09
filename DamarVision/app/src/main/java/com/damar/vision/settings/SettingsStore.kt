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
import org.json.JSONObject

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
            darkTheme = prefs.getBoolean(K_DARK_THEME, d.darkTheme),
            settingsPin = prefs.getString(K_SETTINGS_PIN, null)?.ifEmpty { null },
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
        putBoolean(K_DARK_THEME, s.darkTheme)
        putString(K_SETTINGS_PIN, s.settingsPin ?: "")
        // One key per model; drop keys of models whose classes are all enabled again.
        prefs.all.keys.filter { it.startsWith(K_DISABLED_PREFIX) }
            .filter { it.removePrefix(K_DISABLED_PREFIX) !in s.disabledClasses }
            .forEach { remove(it) }
        s.disabledClasses.forEach { (model, ids) -> putString(K_DISABLED_PREFIX + model, ids.sorted().joinToString(",")) }
    }

    // ── JSON Export / Import ──────────────────────────────────────────────────

    fun exportToJson(s: AppSettings = _settings.value): String {
        val j = JSONObject()
        j.put("source", s.source.name)
        j.put("frontCamera", s.frontCamera)
        j.put("autoSwitchUsb", s.autoSwitchUsb)
        j.put("modelId", s.modelId ?: "")
        j.put("accelerator", s.accelerator.name)
        j.put("detectionEnabled", s.detectionEnabled)
        j.put("confidence", s.confidence.toDouble())
        j.put("iou", s.iou.toDouble())
        j.put("classAgnosticNms", s.classAgnosticNms)
        j.put("stabilizeDetections", s.stabilizeDetections)
        j.put("cropScale", s.cropScale.toDouble())
        j.put("showLabels", s.showLabels)
        j.put("showRoi", s.showRoi)
        j.put("showCrosshair", s.showCrosshair)
        j.put("showHud", s.showHud)
        j.put("showPreview", s.showPreview)
        j.put("enableMicroMotion", s.enableMicroMotion)
        j.put("microMotionSensitivity", s.microMotionSensitivity.toDouble())
        j.put("enableAudioRadar", s.enableAudioRadar)
        j.put("audioRadarSensitivity", s.audioRadarSensitivity.toDouble())
        j.put("enableRecoilControl", s.enableRecoilControl)
        j.put("selectedWeaponProfile", s.selectedWeaponProfile)
        j.put("recoilStrength", s.recoilStrength.toDouble())
        j.put("darkTheme", s.darkTheme)
        j.put("settingsPin", s.settingsPin ?: "")
        // aimConfig
        val aim = JSONObject()
        val c = s.aimConfig
        aim.put("enabled", c.enabled); aim.put("triggerbotEnabled", c.triggerbotEnabled)
        aim.put("aimYOffsetRatio", c.aimYOffsetRatio.toDouble()); aim.put("aimSpeed", c.aimSpeed.toDouble())
        aim.put("deadzonePx", c.deadzonePx.toDouble()); aim.put("maxStepPx", c.maxStepPx.toDouble())
        aim.put("crosshairOffsetXPx", c.crosshairOffsetXPx.toDouble()); aim.put("crosshairOffsetYPx", c.crosshairOffsetYPx.toDouble())
        aim.put("excludeSelf", c.excludeSelf); aim.put("excludeLeftNorm", c.excludeLeftNorm.toDouble())
        aim.put("excludeRightNorm", c.excludeRightNorm.toDouble()); aim.put("excludeTopNorm", c.excludeTopNorm.toDouble())
        aim.put("excludeBottomNorm", c.excludeBottomNorm.toDouble()); aim.put("excludeSelfMaxScore", c.excludeSelfMaxScore.toDouble())
        aim.put("maxTargetWidthNorm", c.maxTargetWidthNorm.toDouble()); aim.put("maxLostFrames", c.maxLostFrames)
        aim.put("lockRadiusPx", c.lockRadiusPx.toDouble()); aim.put("targetSmoothAlpha", c.targetSmoothAlpha.toDouble())
        aim.put("fovRadiusPx", c.fovRadiusPx.toDouble()); aim.put("velocityScale", c.velocityScale.toDouble())
        aim.put("velocityAlpha", c.velocityAlpha.toDouble()); aim.put("aimCurve", c.aimCurve.toDouble())
        aim.put("stepRefPx", c.stepRefPx.toDouble()); aim.put("velGateMinPx", c.velGateMinPx.toDouble())
        aim.put("triggerRadiusPx", c.triggerRadiusPx.toDouble()); aim.put("recoilCompYPx", c.recoilCompYPx.toDouble())
        aim.put("minTargetHeightPx", c.minTargetHeightPx.toDouble()); aim.put("pdKD", c.pdKD.toDouble())
        aim.put("triggerCooldownMs", c.triggerCooldownMs); aim.put("espEnabled", c.espEnabled)
        aim.put("snapThresholdPx", c.snapThresholdPx.toDouble()); aim.put("lockHysteresis", c.lockHysteresis.toDouble())
        aim.put("predictionDecay", c.predictionDecay.toDouble()); aim.put("preferHeadClass", c.preferHeadClass)
        aim.put("espSnapLines", c.espSnapLines); aim.put("espBoxFill", c.espBoxFill); aim.put("espSkeleton", c.espSkeleton)
        j.put("aimConfig", aim)
        return j.toString(2)
    }

    fun importFromJson(json: String): AppSettings? = try {
        val j = JSONObject(json)
        val d = AppSettings()
        fun js(key: String, def: String) = if (j.has(key)) j.getString(key) else def
        fun jb(key: String, def: Boolean) = if (j.has(key)) j.getBoolean(key) else def
        fun jf(key: String, def: Float) = if (j.has(key)) j.getDouble(key).toFloat() else def
        fun ji(key: String, def: Int) = if (j.has(key)) j.getInt(key) else def
        fun jl(key: String, def: Long) = if (j.has(key)) j.getLong(key) else def
        val aim = if (j.has("aimConfig")) j.getJSONObject("aimConfig") else JSONObject()
        fun ab(key: String, def: Boolean) = if (aim.has(key)) aim.getBoolean(key) else def
        fun af(key: String, def: Float) = if (aim.has(key)) aim.getDouble(key).toFloat() else def
        fun ai(key: String, def: Int) = if (aim.has(key)) aim.getInt(key) else def
        fun al(key: String, def: Long) = if (aim.has(key)) aim.getLong(key) else def
        d.copy(
            source = enumOr(js("source", ""), d.source),
            frontCamera = jb("frontCamera", d.frontCamera),
            autoSwitchUsb = jb("autoSwitchUsb", d.autoSwitchUsb),
            modelId = js("modelId", "").ifEmpty { null },
            accelerator = enumOr(js("accelerator", ""), d.accelerator),
            detectionEnabled = jb("detectionEnabled", d.detectionEnabled),
            confidence = jf("confidence", d.confidence),
            iou = jf("iou", d.iou),
            classAgnosticNms = jb("classAgnosticNms", d.classAgnosticNms),
            stabilizeDetections = jb("stabilizeDetections", d.stabilizeDetections),
            cropScale = jf("cropScale", d.cropScale).coerceIn(AppSettings.CROP_SCALE_MIN, AppSettings.CROP_SCALE_MAX),
            showLabels = jb("showLabels", d.showLabels),
            showRoi = jb("showRoi", d.showRoi),
            showCrosshair = jb("showCrosshair", d.showCrosshair),
            showHud = jb("showHud", d.showHud),
            showPreview = jb("showPreview", d.showPreview),
            enableMicroMotion = jb("enableMicroMotion", d.enableMicroMotion),
            microMotionSensitivity = jf("microMotionSensitivity", d.microMotionSensitivity),
            enableAudioRadar = jb("enableAudioRadar", d.enableAudioRadar),
            audioRadarSensitivity = jf("audioRadarSensitivity", d.audioRadarSensitivity),
            enableRecoilControl = jb("enableRecoilControl", d.enableRecoilControl),
            selectedWeaponProfile = js("selectedWeaponProfile", d.selectedWeaponProfile),
            recoilStrength = jf("recoilStrength", d.recoilStrength),
            darkTheme = jb("darkTheme", d.darkTheme),
            settingsPin = js("settingsPin", "").ifEmpty { null },
            aimConfig = AimConfig(
                enabled = ab("enabled", d.aimConfig.enabled),
                triggerbotEnabled = ab("triggerbotEnabled", d.aimConfig.triggerbotEnabled),
                aimYOffsetRatio = af("aimYOffsetRatio", d.aimConfig.aimYOffsetRatio),
                aimSpeed = af("aimSpeed", d.aimConfig.aimSpeed),
                deadzonePx = af("deadzonePx", d.aimConfig.deadzonePx),
                maxStepPx = af("maxStepPx", d.aimConfig.maxStepPx),
                crosshairOffsetXPx = af("crosshairOffsetXPx", d.aimConfig.crosshairOffsetXPx),
                crosshairOffsetYPx = af("crosshairOffsetYPx", d.aimConfig.crosshairOffsetYPx),
                excludeSelf = ab("excludeSelf", d.aimConfig.excludeSelf),
                excludeLeftNorm = af("excludeLeftNorm", d.aimConfig.excludeLeftNorm),
                excludeRightNorm = af("excludeRightNorm", d.aimConfig.excludeRightNorm),
                excludeTopNorm = af("excludeTopNorm", d.aimConfig.excludeTopNorm),
                excludeBottomNorm = af("excludeBottomNorm", d.aimConfig.excludeBottomNorm),
                excludeSelfMaxScore = af("excludeSelfMaxScore", d.aimConfig.excludeSelfMaxScore),
                maxTargetWidthNorm = af("maxTargetWidthNorm", d.aimConfig.maxTargetWidthNorm),
                maxLostFrames = ai("maxLostFrames", d.aimConfig.maxLostFrames),
                lockRadiusPx = af("lockRadiusPx", d.aimConfig.lockRadiusPx),
                targetSmoothAlpha = af("targetSmoothAlpha", d.aimConfig.targetSmoothAlpha),
                fovRadiusPx = af("fovRadiusPx", d.aimConfig.fovRadiusPx),
                velocityScale = af("velocityScale", d.aimConfig.velocityScale),
                velocityAlpha = af("velocityAlpha", d.aimConfig.velocityAlpha),
                aimCurve = af("aimCurve", d.aimConfig.aimCurve),
                stepRefPx = af("stepRefPx", d.aimConfig.stepRefPx),
                velGateMinPx = af("velGateMinPx", d.aimConfig.velGateMinPx),
                triggerRadiusPx = af("triggerRadiusPx", d.aimConfig.triggerRadiusPx),
                recoilCompYPx = af("recoilCompYPx", d.aimConfig.recoilCompYPx),
                minTargetHeightPx = af("minTargetHeightPx", d.aimConfig.minTargetHeightPx),
                pdKD = af("pdKD", d.aimConfig.pdKD),
                triggerCooldownMs = al("triggerCooldownMs", d.aimConfig.triggerCooldownMs),
                espEnabled = ab("espEnabled", d.aimConfig.espEnabled),
                snapThresholdPx = af("snapThresholdPx", d.aimConfig.snapThresholdPx),
                lockHysteresis = af("lockHysteresis", d.aimConfig.lockHysteresis),
                predictionDecay = af("predictionDecay", d.aimConfig.predictionDecay),
                preferHeadClass = ab("preferHeadClass", d.aimConfig.preferHeadClass),
                espSnapLines = ab("espSnapLines", d.aimConfig.espSnapLines),
                espBoxFill = ab("espBoxFill", d.aimConfig.espBoxFill),
                espSkeleton = ab("espSkeleton", d.aimConfig.espSkeleton),
            ),
        )
    } catch (_: Exception) { null }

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
        const val K_DARK_THEME = "dark_theme"
        const val K_SETTINGS_PIN = "settings_pin"
    }
}
