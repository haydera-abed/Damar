package com.damar.vision.pipeline

import com.damar.hidcontroller.HidMouseController
import com.damar.hidcontroller.MouseButton
import com.damar.vision.detector.DetectionOutput
import kotlin.math.hypot

data class AimConfig(
    val enabled: Boolean = false,
    val triggerbotEnabled: Boolean = false,
    val aimYOffsetRatio: Float = 0.25f,
    // إعدادات تنعيم وتثبيت التصويب
    val aimSpeed: Float = 0.25f,          // نسبة الحركة في كل إطار (0.15 ناعم جداً .. 0.40 سريع)
    val deadzonePx: Float = 4.0f,         // منطقة حياد حول المركز لمنع الاهتزاز
    val maxStepPx: Float = 40.0f,         // أقصى حركة مسموحة في الإطار الواحد لمنع القفز العشوائي
    // منطقة استبعاد شخصيتك (نسب من 0.0 إلى 1.0 داخل الـ ROI)
    val excludeSelf: Boolean = true,
    val excludeLeftNorm: Float = 0.0f,    // من أقصى اليسار
    val excludeRightNorm: Float = 0.60f,  // حتى 60% من العرض
    val excludeTopNorm: Float = 0.62f,    // من 62% نزولاً إلى الأسفل
    val excludeBottomNorm: Float = 1.0f,  // حتى أسفل الشاشة
    val maxTargetWidthNorm: Float = 0.55f // استبعاد أي مربع أعرض من 55% من الـ ROI (شخصيتك قريبة)
)

class AimBridge(
    private val hidController: HidMouseController
) {
    @Volatile
    var config: AimConfig = AimConfig()

    fun onDetection(output: DetectionOutput) {
        val cfg = config
        if (!cfg.enabled) return

        val target = output.primary ?: return
        val imgW = output.imageWidth.toFloat().coerceAtLeast(1f)
        val imgH = output.imageHeight.toFloat().coerceAtLeast(1f)

        // 1. فحص منطقة الاستبعاد (منع التصويب على شخصيتك)
        if (cfg.excludeSelf) {
            val cxNorm = target.centerX / imgW
            val cyNorm = target.centerY / imgH
            val widthNorm = target.width / imgW

            val inSelfZone = cxNorm in cfg.excludeLeftNorm..cfg.excludeRightNorm &&
                             cyNorm in cfg.excludeTopNorm..cfg.excludeBottomNorm
            val isTooLarge = widthNorm > cfg.maxTargetWidthNorm

            if (inSelfZone || isTooLarge) return
        }

        val roiCenterX = imgW * 0.5f
        val roiCenterY = imgH * 0.5f

        val targetAimY = target.top + (target.height * cfg.aimYOffsetRatio)
        val dx = target.centerX - roiCenterX
        val dy = targetAimY - roiCenterY

        // 2. تطبيق منطقة الحياد والتنعيم وسقف الحركة
        val distance = hypot(dx.toDouble(), dy.toDouble()).toFloat()
        if (distance > cfg.deadzonePx) {
            val moveX = (dx * cfg.aimSpeed).coerceIn(-cfg.maxStepPx, cfg.maxStepPx)
            val moveY = (dy * cfg.aimSpeed).coerceIn(-cfg.maxStepPx, cfg.maxStepPx)
            hidController.move(moveX, moveY)
        }

        if (cfg.triggerbotEnabled) {
            val isInsideBox = roiCenterX in target.left..target.right &&
                              roiCenterY in target.top..target.bottom
            if (isInsideBox) {
                hidController.click(MouseButton.LEFT)
            }
        }
    }
}
