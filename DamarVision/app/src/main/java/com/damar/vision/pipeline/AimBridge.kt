package com.damar.vision.pipeline

import com.damar.hidcontroller.HidMouseController
import com.damar.hidcontroller.MouseButton
import com.damar.vision.detector.Detection
import com.damar.vision.detector.DetectionOutput
import kotlin.math.hypot

data class AimConfig(
    val enabled: Boolean = false,
    val triggerbotEnabled: Boolean = false,
    val aimYOffsetRatio: Float = 0.25f,
    // تنعيم وتثبيت التصويب
    val aimSpeed: Float = 0.25f,
    val deadzonePx: Float = 4.0f,
    val maxStepPx: Float = 40.0f,
    // إزاحة الكروس هير لمطابقة نقطة اللعبة
    val crosshairOffsetXPx: Float = 0f,
    val crosshairOffsetYPx: Float = 60f,
    // استبعاد شخصيتك
    val excludeSelf: Boolean = true,
    val excludeLeftNorm: Float = 0.0f,
    val excludeRightNorm: Float = 0.60f,
    val excludeTopNorm: Float = 0.62f,
    val excludeBottomNorm: Float = 1.0f,
    val maxTargetWidthNorm: Float = 0.55f,
    // تثبيت الهدف ومنع الوميض
    val maxLostFrames: Int = 3,
    val lockRadiusPx: Float = 70f,
    val targetSmoothAlpha: Float = 0.65f,
)

class AimBridge(
    private val hidController: HidMouseController
) {
    @Volatile
    var config: AimConfig = AimConfig()

    private var lockedX: Float? = null
    private var lockedY: Float? = null
    private var lostFrames: Int = 0

    fun onDetection(output: DetectionOutput) {
        val cfg = config
        if (!cfg.enabled) {
            resetLock()
            return
        }

        val imgW = output.imageWidth.toFloat().coerceAtLeast(1f)
        val imgH = output.imageHeight.toFloat().coerceAtLeast(1f)
        val roiCenterX = (imgW * 0.5f) + cfg.crosshairOffsetXPx
        val roiCenterY = (imgH * 0.5f) + cfg.crosshairOffsetYPx

        // 1. فلترة الأهداف الصالحة (استبعاد شخصيتك)
        val validTargets = output.detections.filter { d ->
            if (!cfg.excludeSelf) return@filter true
            val cxNorm = d.centerX / imgW
            val cyNorm = d.centerY / imgH
            val widthNorm = d.width / imgW
            val inSelfZone = cxNorm in cfg.excludeLeftNorm..cfg.excludeRightNorm &&
                             cyNorm in cfg.excludeTopNorm..cfg.excludeBottomNorm
            !inSelfZone && widthNorm <= cfg.maxTargetWidthNorm
        }

        // 2. اختيار الهدف (تفضيل الاستمرار على نفس الهدف المثبّت)
        val chosen = pickTarget(validTargets, roiCenterX, roiCenterY, cfg)

        val aimX: Float
        val aimY: Float

        if (chosen != null) {
            val rawX = chosen.centerX
            val rawY = chosen.top + (chosen.height * cfg.aimYOffsetRatio)
            val prevX = lockedX
            val prevY = lockedY

            if (prevX != null && prevY != null) {
                val a = cfg.targetSmoothAlpha
                aimX = prevX + (rawX - prevX) * a
                aimY = prevY + (rawY - prevY) * a
            } else {
                aimX = rawX
                aimY = rawY
            }
            lockedX = aimX
            lockedY = aimY
            lostFrames = 0
        } else if (lockedX != null && lockedY != null && lostFrames < cfg.maxLostFrames) {
            // الاحتفاظ بآخر موقع للهدف لمنع انقطاع التتبع عند وميض المربع
            lostFrames++
            aimX = lockedX!!
            aimY = lockedY!!
        } else {
            resetLock()
            return
        }

        // 3. حساب الحركة وتطبيق التنعيم ومنطقة الحياد
        val dx = aimX - roiCenterX
        val dy = aimY - roiCenterY
        val distance = hypot(dx.toDouble(), dy.toDouble()).toFloat()

        if (distance > cfg.deadzonePx) {
            val moveX = (dx * cfg.aimSpeed).coerceIn(-cfg.maxStepPx, cfg.maxStepPx)
            val moveY = (dy * cfg.aimSpeed).coerceIn(-cfg.maxStepPx, cfg.maxStepPx)
            hidController.move(moveX, moveY)
        }

        // 4. التريجر بوت (فقط عند وجود كشف فعلي في الإطار الحالي)
        if (cfg.triggerbotEnabled && chosen != null) {
            val isInsideBox = roiCenterX in chosen.left..chosen.right &&
                              roiCenterY in chosen.top..chosen.bottom
            if (isInsideBox) {
                hidController.click(MouseButton.LEFT)
            }
        }
    }

    private fun pickTarget(
        targets: List<Detection>,
        centerX: Float,
        centerY: Float,
        cfg: AimConfig,
    ): Detection? {
        if (targets.isEmpty()) return null
        val prevX = lockedX
        val prevY = lockedY
        if (prevX != null && prevY != null) {
            val closestToLock = targets.minByOrNull { d ->
                val ty = d.top + (d.height * cfg.aimYOffsetRatio)
                hypot((d.centerX - prevX).toDouble(), (ty - prevY).toDouble())
            }
            if (closestToLock != null) {
                val ty = closestToLock.top + (closestToLock.height * cfg.aimYOffsetRatio)
                val dist = hypot((closestToLock.centerX - prevX).toDouble(), (ty - prevY).toDouble()).toFloat()
                if (dist <= cfg.lockRadiusPx) return closestToLock
            }
        }
        // وإلا اختر الأقرب لنقطة الكروس هير
        return targets.minByOrNull { d ->
            val ty = d.top + (d.height * cfg.aimYOffsetRatio)
            hypot((d.centerX - centerX).toDouble(), (ty - centerY).toDouble())
        }
    }

    private fun resetLock() {
        lockedX = null
        lockedY = null
        lostFrames = 0
    }
}
