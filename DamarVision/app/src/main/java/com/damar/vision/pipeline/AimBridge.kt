package com.damar.vision.pipeline

import com.damar.hidcontroller.HidMouseController
import com.damar.hidcontroller.MouseButton
import com.damar.vision.detector.Detection
import com.damar.vision.detector.DetectionOutput
import kotlin.math.hypot
import kotlin.math.pow

enum class AimLockStatus { IDLE, SEARCHING, LOCKED, PREDICTING }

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
    // دائرة FOV: تقييد الاختيار الأولي للهدف (0 = بلا قيد)
    val fovRadiusPx: Float = 150f,
    // تنبؤ بمسار الهدف عبر تتبع السرعة
    val velocityScale: Float = 0.3f,
    val velocityAlpha: Float = 0.35f,
    // منحنى السرعة: 0.5 = أسرع من بعيد | 1.0 = خطي | 2.0 = أدق من قريب
    val aimCurve: Float = 0.7f,
    // تريجر بوت: نصف قطر نقطة التصويب للضغط (أدق من المربع)
    val triggerRadiusPx: Float = 20f,
    // تعويض ارتداد Y بعد الضغط: موجب = للأسفل، سالب = للأعلى
    val recoilCompYPx: Float = 0f,
    // الحد الأدنى لارتفاع الهدف بالبيكسل — يتجاهل الرؤوس البعيدة الصغيرة (0 = بلا قيد)
    val minTargetHeightPx: Float = 0f,
)

class AimBridge(
    private val hidController: HidMouseController
) {
    @Volatile var config: AimConfig = AimConfig()
    @Volatile var lockStatus: AimLockStatus = AimLockStatus.IDLE
        private set
    @Volatile var aimErrorPx: Float = 0f
        private set

    private var lockedX: Float? = null
    private var lockedY: Float? = null
    private var lostFrames: Int = 0
    private var velX: Float = 0f
    private var velY: Float = 0f
    private var recoilFramesLeft: Int = 0

    fun onDetection(output: DetectionOutput) {
        val cfg = config
        if (!cfg.enabled) {
            lockStatus = AimLockStatus.IDLE
            resetLock()
            return
        }

        val imgW = output.imageWidth.toFloat().coerceAtLeast(1f)
        val imgH = output.imageHeight.toFloat().coerceAtLeast(1f)
        val roiCenterX = (imgW * 0.5f) + cfg.crosshairOffsetXPx
        val roiCenterY = (imgH * 0.5f) + cfg.crosshairOffsetYPx

        // الكشف مُصفَّى مسبقاً من VisionPipeline — نختار الهدف مباشرة
        val chosen = pickTarget(output.detections, roiCenterX, roiCenterY, cfg)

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
                // تتبع سرعة الهدف بـ EMA لتعويض التأخير
                val dv = cfg.velocityAlpha
                velX = velX * (1f - dv) + (aimX - prevX) * dv
                velY = velY * (1f - dv) + (aimY - prevY) * dv
            } else {
                aimX = rawX
                aimY = rawY
                velX = 0f
                velY = 0f
            }
            lockedX = aimX
            lockedY = aimY
            lostFrames = 0
            lockStatus = AimLockStatus.LOCKED
        } else if (lockedX != null && lockedY != null && lostFrames < cfg.maxLostFrames) {
            // تنبؤ بموقع الهدف من سرعته عند فقدانه مؤقتاً
            lostFrames++
            aimX = lockedX!! + velX * lostFrames
            aimY = lockedY!! + velY * lostFrames
            lockStatus = AimLockStatus.PREDICTING
        } else {
            lockStatus = AimLockStatus.SEARCHING
            resetLock()
            return
        }

        // 3. حساب الحركة مع تعويض السرعة وتطبيق منطقة الحياد
        val predX = aimX + velX * cfg.velocityScale
        val predY = aimY + velY * cfg.velocityScale
        val dx = predX - roiCenterX
        val dy = predY - roiCenterY
        val distance = hypot(dx.toDouble(), dy.toDouble()).toFloat()
        aimErrorPx = distance

        // تعويض الارتداد: أضف offset Y بعد الضغط
        val recoilY = if (recoilFramesLeft > 0) { recoilFramesLeft--; cfg.recoilCompYPx } else 0f

        // طبّق الحركة عند الخروج عن الـ deadzone أو عند وجود ارتداد نشط
        if (distance > cfg.deadzonePx || recoilY != 0f) {
            // منحنى السرعة: (distance/fov)^aimCurve × maxStep
            val ref = cfg.fovRadiusPx.coerceAtLeast(1f)
            val curveScale = (distance / ref).coerceAtMost(1f).pow(cfg.aimCurve)
            val step = cfg.maxStepPx * curveScale
            val moveX = if (distance > 0f) (dx / distance * step).coerceIn(-cfg.maxStepPx, cfg.maxStepPx) else 0f
            val moveY = if (distance > 0f) ((dy / distance * step) + recoilY * cfg.aimSpeed).coerceIn(-cfg.maxStepPx, cfg.maxStepPx) else recoilY * cfg.aimSpeed
            hidController.move(moveX, moveY)
        }

        // 4. التريجر بوت — يضغط عند وقوع نقطة الكروس هير ضمن نصف قطر نقطة التصويب
        if (cfg.triggerbotEnabled && chosen != null) {
            val distToAimPt = hypot((aimX - roiCenterX).toDouble(), (aimY - roiCenterY).toDouble()).toFloat()
            if (distToAimPt < cfg.triggerRadiusPx) {
                hidController.click(MouseButton.LEFT)
                if (cfg.recoilCompYPx != 0f) recoilFramesLeft = 3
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

        // إذا كان هناك هدف مثبّت، تابع أقرب هدف إليه ضمن نطاق القفل
        if (prevX != null && prevY != null) {
            val best = targets.minByOrNull { d ->
                val ty = d.top + d.height * cfg.aimYOffsetRatio
                hypot((d.centerX - prevX).toDouble(), (ty - prevY).toDouble())
            }
            if (best != null) {
                val ty = best.top + best.height * cfg.aimYOffsetRatio
                if (hypot((best.centerX - prevX).toDouble(), (ty - prevY).toDouble()).toFloat() <= cfg.lockRadiusPx)
                    return best
            }
        }

        // اختيار أولي: قصر البحث على دائرة FOV + تجاهل الهداف الصغيرة جداً
        val fov = cfg.fovRadiusPx
        val minH = cfg.minTargetHeightPx
        val candidates = targets.filter { d ->
            if (minH > 0f && d.height < minH) return@filter false
            if (fov <= 0f) return@filter true
            val ty = d.top + d.height * cfg.aimYOffsetRatio
            hypot((d.centerX - centerX).toDouble(), (ty - centerY).toDouble()) <= fov
        }

        // الوزن = مسافة ÷ ثقة — يفضل الأقرب والأكثر ثقة معاً
        return candidates.minByOrNull { d ->
            val ty = d.top + d.height * cfg.aimYOffsetRatio
            val dist = hypot((d.centerX - centerX).toDouble(), (ty - centerY).toDouble()).toFloat()
            dist / d.score.coerceAtLeast(0.01f)
        }
    }

    private fun resetLock() {
        lockedX = null
        lockedY = null
        lostFrames = 0
        velX = 0f
        velY = 0f
        recoilFramesLeft = 0
        aimErrorPx = 0f
    }
}
