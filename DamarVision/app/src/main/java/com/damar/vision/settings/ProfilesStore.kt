package com.damar.vision.settings

import android.content.Context
import androidx.core.content.edit
import com.damar.vision.pipeline.AimConfig
import org.json.JSONObject

/** Saves and loads named AimConfig presets in a dedicated SharedPreferences file. */
class ProfilesStore(context: Context) {
    private val prefs = context.applicationContext
        .getSharedPreferences("aim_profiles", Context.MODE_PRIVATE)

    fun save(name: String, config: AimConfig) {
        prefs.edit { putString(name.trim(), toJson(config)) }
    }

    fun load(name: String): AimConfig? = try {
        prefs.getString(name, null)?.let { fromJson(JSONObject(it)) }
    } catch (_: Exception) { null }

    fun delete(name: String) { prefs.edit { remove(name) } }

    fun listNames(): List<String> = prefs.all.keys.sorted()

    companion object {
        fun toJson(c: AimConfig): String = JSONObject().run {
            put("enabled", c.enabled)
            put("triggerbotEnabled", c.triggerbotEnabled)
            put("aimYOffsetRatio", c.aimYOffsetRatio.toDouble())
            put("aimSpeed", c.aimSpeed.toDouble())
            put("deadzonePx", c.deadzonePx.toDouble())
            put("maxStepPx", c.maxStepPx.toDouble())
            put("crosshairOffsetXPx", c.crosshairOffsetXPx.toDouble())
            put("crosshairOffsetYPx", c.crosshairOffsetYPx.toDouble())
            put("excludeSelf", c.excludeSelf)
            put("excludeLeftNorm", c.excludeLeftNorm.toDouble())
            put("excludeRightNorm", c.excludeRightNorm.toDouble())
            put("excludeTopNorm", c.excludeTopNorm.toDouble())
            put("excludeBottomNorm", c.excludeBottomNorm.toDouble())
            put("excludeSelfMaxScore", c.excludeSelfMaxScore.toDouble())
            put("maxTargetWidthNorm", c.maxTargetWidthNorm.toDouble())
            put("maxLostFrames", c.maxLostFrames)
            put("lockRadiusPx", c.lockRadiusPx.toDouble())
            put("targetSmoothAlpha", c.targetSmoothAlpha.toDouble())
            put("fovRadiusPx", c.fovRadiusPx.toDouble())
            put("velocityScale", c.velocityScale.toDouble())
            put("velocityAlpha", c.velocityAlpha.toDouble())
            put("aimCurve", c.aimCurve.toDouble())
            put("stepRefPx", c.stepRefPx.toDouble())
            put("velGateMinPx", c.velGateMinPx.toDouble())
            put("triggerRadiusPx", c.triggerRadiusPx.toDouble())
            put("recoilCompYPx", c.recoilCompYPx.toDouble())
            put("minTargetHeightPx", c.minTargetHeightPx.toDouble())
            put("pdKD", c.pdKD.toDouble())
            put("triggerCooldownMs", c.triggerCooldownMs)
            put("espEnabled", c.espEnabled)
            put("snapThresholdPx", c.snapThresholdPx.toDouble())
            put("lockHysteresis", c.lockHysteresis.toDouble())
            put("predictionDecay", c.predictionDecay.toDouble())
            put("preferHeadClass", c.preferHeadClass)
            put("espSnapLines", c.espSnapLines)
            put("espBoxFill", c.espBoxFill)
            put("espSkeleton", c.espSkeleton)
            toString()
        }

        fun fromJson(j: JSONObject): AimConfig {
            val d = AimConfig()
            return AimConfig(
                enabled = j.optBoolean("enabled", d.enabled),
                triggerbotEnabled = j.optBoolean("triggerbotEnabled", d.triggerbotEnabled),
                aimYOffsetRatio = j.optDouble("aimYOffsetRatio", d.aimYOffsetRatio.toDouble()).toFloat(),
                aimSpeed = j.optDouble("aimSpeed", d.aimSpeed.toDouble()).toFloat(),
                deadzonePx = j.optDouble("deadzonePx", d.deadzonePx.toDouble()).toFloat(),
                maxStepPx = j.optDouble("maxStepPx", d.maxStepPx.toDouble()).toFloat(),
                crosshairOffsetXPx = j.optDouble("crosshairOffsetXPx", d.crosshairOffsetXPx.toDouble()).toFloat(),
                crosshairOffsetYPx = j.optDouble("crosshairOffsetYPx", d.crosshairOffsetYPx.toDouble()).toFloat(),
                excludeSelf = j.optBoolean("excludeSelf", d.excludeSelf),
                excludeLeftNorm = j.optDouble("excludeLeftNorm", d.excludeLeftNorm.toDouble()).toFloat(),
                excludeRightNorm = j.optDouble("excludeRightNorm", d.excludeRightNorm.toDouble()).toFloat(),
                excludeTopNorm = j.optDouble("excludeTopNorm", d.excludeTopNorm.toDouble()).toFloat(),
                excludeBottomNorm = j.optDouble("excludeBottomNorm", d.excludeBottomNorm.toDouble()).toFloat(),
                excludeSelfMaxScore = j.optDouble("excludeSelfMaxScore", d.excludeSelfMaxScore.toDouble()).toFloat(),
                maxTargetWidthNorm = j.optDouble("maxTargetWidthNorm", d.maxTargetWidthNorm.toDouble()).toFloat(),
                maxLostFrames = j.optInt("maxLostFrames", d.maxLostFrames),
                lockRadiusPx = j.optDouble("lockRadiusPx", d.lockRadiusPx.toDouble()).toFloat(),
                targetSmoothAlpha = j.optDouble("targetSmoothAlpha", d.targetSmoothAlpha.toDouble()).toFloat(),
                fovRadiusPx = j.optDouble("fovRadiusPx", d.fovRadiusPx.toDouble()).toFloat(),
                velocityScale = j.optDouble("velocityScale", d.velocityScale.toDouble()).toFloat(),
                velocityAlpha = j.optDouble("velocityAlpha", d.velocityAlpha.toDouble()).toFloat(),
                aimCurve = j.optDouble("aimCurve", d.aimCurve.toDouble()).toFloat(),
                stepRefPx = j.optDouble("stepRefPx", d.stepRefPx.toDouble()).toFloat(),
                velGateMinPx = j.optDouble("velGateMinPx", d.velGateMinPx.toDouble()).toFloat(),
                triggerRadiusPx = j.optDouble("triggerRadiusPx", d.triggerRadiusPx.toDouble()).toFloat(),
                recoilCompYPx = j.optDouble("recoilCompYPx", d.recoilCompYPx.toDouble()).toFloat(),
                minTargetHeightPx = j.optDouble("minTargetHeightPx", d.minTargetHeightPx.toDouble()).toFloat(),
                pdKD = j.optDouble("pdKD", d.pdKD.toDouble()).toFloat(),
                triggerCooldownMs = j.optLong("triggerCooldownMs", d.triggerCooldownMs),
                espEnabled = j.optBoolean("espEnabled", d.espEnabled),
                snapThresholdPx = j.optDouble("snapThresholdPx", d.snapThresholdPx.toDouble()).toFloat(),
                lockHysteresis = j.optDouble("lockHysteresis", d.lockHysteresis.toDouble()).toFloat(),
                predictionDecay = j.optDouble("predictionDecay", d.predictionDecay.toDouble()).toFloat(),
                preferHeadClass = j.optBoolean("preferHeadClass", d.preferHeadClass),
                espSnapLines = j.optBoolean("espSnapLines", d.espSnapLines),
                espBoxFill = j.optBoolean("espBoxFill", d.espBoxFill),
                espSkeleton = j.optBoolean("espSkeleton", d.espSkeleton),
            )
        }
    }
}
