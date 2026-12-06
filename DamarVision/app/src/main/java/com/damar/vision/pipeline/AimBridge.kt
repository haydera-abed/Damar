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
    // إزاحة نقطة التصويب داخل المربع: 0.18 = عند الرأس / الصدر العلوي
    val aimYOffsetRatio: Float = 0.18f,
    val aimSpeed: Float = 0.25f,
    val deadzonePx: Float = 2.0f,
    val maxStepPx: Float = 30.0f,
    val crosshairOffsetXPx: Float = 0f,
    val crosshairOffsetYPx: Float = 60f,
    val excludeSelf: Boolean = true,
    val excludeLeftNorm: Float = 0.0f,
    val excludeRightNorm: Float = 0.60f,
    val excludeTopNorm: Float = 0.62f,
    val excludeBottomNorm: Float = 1.0f,
    val maxTargetWidthNorm: Float = 0.55f,
    val maxLostFrames: Int = 3,
    val lockRadiusPx: Float = 70f,
    val targetSmoothAlpha: Float = 0.45f,
    val fovRadiusPx: Float = 150f,
    val velocityScale: Float = 0.3f,
    val velocityAlpha: Float = 0.35f,
    // منحنى السرعة: 0.5 أسرع من بعيد | 1.0 خطي | 2.0 أدق من قريب (أعلى = أقل اهتزازاً)
    val aimCurve: Float = 1.5f,
    val triggerRadiusPx: Float = 20f,
    val recoilCompYPx: Float = 0f,
    val minTargetHeightPx: Float = 0f,
    // PD controller: معامل التخميد المشتق — يمنع الإفراط في التصويب والاهتزاز
    val pdKD: Float = 0.50f,
    // الحد الأدنى للفاصل الزمني بين الضغطات بالميلي ثانية (يمنع فيضان النقرات)
    val triggerCooldownMs: Long = 120L,
    // ESP: إظهار الخطوط والألوان والمسافة على الـ overlay بشكل مستقل عن الـ aim
    val espEnabled: Boolean = false,
)

class AimBridge(private val hidController: HidMouseController) {
    @Volatile var config: AimConfig = AimConfig()
    @Volatile var lockStatus: AimLockStatus = AimLockStatus.IDLE
        private set
    @Volatile var aimErrorPx: Float = 0f
        private set
    /** The detection currently being tracked; null when not locked. */
    @Volatile var lockedDetection: Detection? = null
        private set

    private var lockedX: Float? = null
    private var lockedY: Float? = null
    private var lostFrames: Int = 0
    private var velX: Float = 0f
    private var velY: Float = 0f
    private var recoilFramesLeft: Int = 0
    // حالة PD: الخطأ في الإطار السابق لحساب المشتق
    private var prevErrX: Float = 0f
    private var prevErrY: Float = 0f
    // وقت آخر نقرة للتريجر بوت
    private var lastTriggerTimeMs: Long = 0L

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

        val chosen = pickTarget(output.detections, roiCenterX, roiCenterY, cfg)

        val aimX: Float
        val aimY: Float

        if (chosen != null) {
            lockedDetection = chosen
            val rawX = chosen.centerX
            val rawY = chosen.top + (chosen.height * cfg.aimYOffsetRatio)
            val prevX = lockedX; val prevY = lockedY
            if (prevX != null && prevY != null) {
                val a = cfg.targetSmoothAlpha
                aimX = prevX + (rawX - prevX) * a
                aimY = prevY + (rawY - prevY) * a
                val dv = cfg.velocityAlpha
                velX = velX * (1f - dv) + (aimX - prevX) * dv
                velY = velY * (1f - dv) + (aimY - prevY) * dv
            } else {
                aimX = rawX; aimY = rawY; velX = 0f; velY = 0f
            }
            lockedX = aimX; lockedY = aimY; lostFrames = 0
            lockStatus = AimLockStatus.LOCKED
        } else if (lockedX != null && lockedY != null && lostFrames < cfg.maxLostFrames) {
            lostFrames++
            aimX = lockedX!! + velX * lostFrames
            aimY = lockedY!! + velY * lostFrames
            lockStatus = AimLockStatus.PREDICTING
        } else {
            lockStatus = AimLockStatus.SEARCHING
            resetLock()
            return
        }

        val predX = aimX + velX * cfg.velocityScale
        val predY = aimY + velY * cfg.velocityScale
        val dx = predX - roiCenterX
        val dy = predY - roiCenterY
        val distance = hypot(dx.toDouble(), dy.toDouble()).toFloat()
        aimErrorPx = distance

        val recoilY = if (recoilFramesLeft > 0) { recoilFramesLeft--; cfg.recoilCompYPx } else 0f

        if (distance > cfg.deadzonePx || recoilY != 0f) {
            val ref = cfg.fovRadiusPx.coerceAtLeast(1f)
            val curveScale = (distance / ref).coerceAtMost(1f).pow(cfg.aimCurve)
            val step = cfg.maxStepPx * curveScale

            // PD: مشتق الخطأ يخمّد الإفراط في التصحيح عند الاقتراب من الهدف
            val dErrX = dx - prevErrX
            val dErrY = dy - prevErrY
            val moveX = if (distance > 0f) {
                (dx / distance * step - dErrX * cfg.pdKD).coerceIn(-cfg.maxStepPx, cfg.maxStepPx)
            } else 0f
            val moveY = if (distance > 0f) {
                ((dy / distance * step - dErrY * cfg.pdKD) + recoilY * cfg.aimSpeed).coerceIn(-cfg.maxStepPx, cfg.maxStepPx)
            } else recoilY * cfg.aimSpeed
            hidController.move(moveX, moveY)
        }

        prevErrX = dx
        prevErrY = dy

        // التريجر بوت — ينقر فقط عند وقوع الكروس هير في نصف قطر التصويب مع cooldown
        if (cfg.triggerbotEnabled && chosen != null) {
            val distToAimPt = hypot((aimX - roiCenterX).toDouble(), (aimY - roiCenterY).toDouble()).toFloat()
            if (distToAimPt < cfg.triggerRadiusPx) {
                val now = System.currentTimeMillis()
                if (now - lastTriggerTimeMs >= cfg.triggerCooldownMs) {
                    hidController.click(MouseButton.LEFT)
                    lastTriggerTimeMs = now
                    if (cfg.recoilCompYPx != 0f) recoilFramesLeft = 3
                }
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
        val prevX = lockedX; val prevY = lockedY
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
        val fov = cfg.fovRadiusPx
        val minH = cfg.minTargetHeightPx
        val candidates = targets.filter { d ->
            if (minH > 0f && d.height < minH) return@filter false
            if (fov <= 0f) return@filter true
            val ty = d.top + d.height * cfg.aimYOffsetRatio
            hypot((d.centerX - centerX).toDouble(), (ty - centerY).toDouble()) <= fov
        }
        return candidates.minByOrNull { d ->
            val ty = d.top + d.height * cfg.aimYOffsetRatio
            val dist = hypot((d.centerX - centerX).toDouble(), (ty - centerY).toDouble()).toFloat()
            dist / d.score.coerceAtLeast(0.01f)
        }
    }

    private fun resetLock() {
        lockedX = null; lockedY = null; lostFrames = 0
        velX = 0f; velY = 0f; recoilFramesLeft = 0; aimErrorPx = 0f
        prevErrX = 0f; prevErrY = 0f; lockedDetection = null
    }
}
