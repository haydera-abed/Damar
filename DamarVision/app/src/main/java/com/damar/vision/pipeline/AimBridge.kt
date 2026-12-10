package com.damar.vision.pipeline

import com.damar.hidcontroller.HidMouseController
import com.damar.hidcontroller.MouseButton
import com.damar.vision.detector.Detection
import com.damar.vision.detector.DetectionOutput
import com.damar.vision.tactical.RecoilController
import kotlin.math.hypot
import kotlin.math.pow
import kotlin.math.sqrt

/**
 * فلتر كالمان ثنائي الأبعاد — حالة [x, y, vx, vy].
 * يوازن بين ضجيج القياس (R) وضجيج العملية (Q) لتتبع أنعم من المتوسط المتحرك البسيط.
 */
private class KalmanTracker2D(
    private val processNoise: Float = 0.5f,
    private val measureNoise: Float = 1.5f,
) {
    // الحالة: [x, y, vx, vy]
    private var x = 0f; private var y = 0f
    private var vx = 0f; private var vy = 0f
    // مصفوفة عدم اليقين P (مبسّطة: قطرية فقط)
    private var px = 999f; private var py = 999f
    private var pvx = 999f; private var pvy = 999f

    fun reset() { px = 999f; py = 999f; pvx = 999f; pvy = 999f }

    /** تنبّؤ لإطار واحد dt=1 */
    fun predict(): Pair<Float, Float> {
        x += vx; y += vy
        px += pvx + processNoise
        py += pvy + processNoise
        pvx += processNoise
        pvy += processNoise
        return x to y
    }

    /** تحديث بالقياس (mx, my) ويُعيد الموضع المصحَّح */
    fun update(mx: Float, my: Float): Pair<Float, Float> {
        val kx = px / (px + measureNoise)
        val ky = py / (py + measureNoise)
        val innX = mx - x; val innY = my - y
        x += kx * innX; y += ky * innY
        vx += kx * innX * 0.3f   // تعلّم سريع للسرعة
        vy += ky * innY * 0.3f
        px *= (1f - kx); py *= (1f - ky)
        pvx *= (1f - kx); pvy *= (1f - ky)
        return x to y
    }
}

enum class AimLockStatus { IDLE, SEARCHING, LOCKED, PREDICTING }

data class AimConfig(
    val enabled: Boolean = true,
    val triggerbotEnabled: Boolean = false,
    // إزاحة نقطة التصويب داخل المربع: 0.18 = عند الرأس / الصدر العلوي
    val aimYOffsetRatio: Float = 0.18f,
    // سرعة التصويب: 1.0 = أقصى سرعة، 0.5 = نصف السرعة (يُضرب في maxStepPx فعلياً)
    val aimSpeed: Float = 1.0f,
    val deadzonePx: Float = 3.5f,
    val maxStepPx: Float = 120.0f,
    val crosshairOffsetXPx: Float = 0f,
    val crosshairOffsetYPx: Float = 0f,
    val excludeSelf: Boolean = true,
    val excludeLeftNorm: Float = 0.0f,
    val excludeRightNorm: Float = 0.28f,
    val excludeTopNorm: Float = 0.58f,
    val excludeBottomNorm: Float = 1.0f,
    // فقط الكشوفات بثقة أقل من هذه القيمة تُفلتر في منطقة أسفل-يسار (الأعداء الحقيقيون أعلى ثقة)
    val excludeSelfMaxScore: Float = 0.72f,
    val maxTargetWidthNorm: Float = 0.80f,
    val maxLostFrames: Int = 4,
    val lockRadiusPx: Float = 100f,
    val targetSmoothAlpha: Float = 0.70f,
    val fovRadiusPx: Float = 400f,
    val velocityScale: Float = 0.5f,
    val velocityAlpha: Float = 0.30f,
    // منحنى السرعة: 1.0 خطي (لا تجاوز) | 1.5 أدق قرب الهدف | 2.0 أشد دقة
    val aimCurve: Float = 1.0f,
    // مرجع مستقل لحساب حجم الخطوة (بكسل) — كلما أصغر كلما وصل لأقصى سرعة أسرع
    val stepRefPx: Float = 80f,
    // حد أدنى لسرعة الهدف (بكسل/إطار) — إذا أقل لا تُطبّق التنبؤات (لمنع الاهتزاز على الهدف الثابت)
    val velGateMinPx: Float = 2.5f,
    val triggerRadiusPx: Float = 20f,
    val recoilCompYPx: Float = 0f,
    val minTargetHeightPx: Float = 0f,
    // PD controller: معامل التخميد المشتق — يمنع الإفراط في التصويب والاهتزاز
    val pdKD: Float = 0.0f,
    // الحد الأدنى للفاصل الزمني بين الضغطات بالميلي ثانية (يمنع فيضان النقرات)
    val triggerCooldownMs: Long = 120L,
    // ESP: إظهار الخطوط والألوان والمسافة على الـ overlay بشكل مستقل عن الـ aim
    val espEnabled: Boolean = false,
    // --- تحسينات التصويب ---
    // إذا كان الخطأ أكبر من هذه القيمة (بكسل) ينتقل بأقصى سرعة فوراً (0 = معطّل)
    val snapThresholdPx: Float = 150f,
    // خصم المسافة للهدف المقفل (0.75 = 25% أسهل للحفاظ عليه من تبديله بهدف آخر قريب)
    val lockHysteresis: Float = 0.75f,
    // تلاشي السرعة أثناء التنبؤ لمنع الإفراط في التصحيح عند عودة الهدف (0.0–1.0)
    val predictionDecay: Float = 0.65f,
    // عند وجود كشوفات "head" و"body" (نماذج Head+Body): استهداف الرأس أولاً وتصويب مباشر على مركزه
    val preferHeadClass: Boolean = true,
    // ESP — خطوط Tracer من أسفل الشاشة لأقدام العدو
    val espSnapLines: Boolean = true,
    // ESP — تظليل شبه شفاف داخل مربع كل عدو
    val espBoxFill: Boolean = false,
    // ESP — هيكل عظمي تقريبي مبني على أبعاد المربع
    val espSkeleton: Boolean = false,
)

class AimBridge(private val hidController: HidMouseController) {
    @Volatile var config: AimConfig = AimConfig()
    @Volatile var recoilController: RecoilController? = null
    @Volatile var lockStatus: AimLockStatus = AimLockStatus.IDLE
        private set
    @Volatile var aimErrorPx: Float = 0f
        private set
    /** حركة الهدف: 0=ثابت، 1=يتحرك، 2=يركض */
    @Volatile var targetMotion: Int = 0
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
    // فلتر كالمان للتتبع الأنعم
    private val kalman = KalmanTracker2D(processNoise = 1.0f, measureNoise = 1.5f)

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
            val rawX = chosen.centerX
            val rawY = aimPointY(chosen, cfg)
            if (lockedX == null) {
                // تهيئة الكالمان عند أول تثبيت
                kalman.reset()
                kalman.update(rawX, rawY)
            }
            kalman.predict()
            val (kx, ky) = kalman.update(rawX, rawY)
            val prevX = lockedX; val prevY = lockedY
            aimX = kx; aimY = ky
            if (prevX != null && prevY != null) {
                val dv = cfg.velocityAlpha
                velX = velX * (1f - dv) + (aimX - prevX) * dv
                velY = velY * (1f - dv) + (aimY - prevY) * dv
            } else {
                velX = 0f; velY = 0f
            }
            lockedX = aimX; lockedY = aimY; lostFrames = 0
            lockStatus = AimLockStatus.LOCKED
            val velMagNow = sqrt((velX * velX + velY * velY).toDouble()).toFloat()
            targetMotion = when { velMagNow < 1.5f -> 0; velMagNow < 8f -> 1; else -> 2 }
        } else if (lockedX != null && lockedY != null && lostFrames < cfg.maxLostFrames) {
            lostFrames++
            // استخدم تنبّؤ كالمان أثناء فقدان الهدف
            val (kpx, kpy) = kalman.predict()
            val decay = cfg.predictionDecay.pow(lostFrames.toFloat())
            aimX = kpx * decay + lockedX!! * (1f - decay)
            aimY = kpy * decay + lockedY!! * (1f - decay)
            lockStatus = AimLockStatus.PREDICTING
        } else {
            lockStatus = AimLockStatus.SEARCHING
            resetLock()
            // Apply recoil-only compensation even when no target is visible
            val (rcDx, rcDy) = recoilController?.tick() ?: Pair(0f, 0f)
            if (rcDx != 0f || rcDy != 0f) hidController.move(rcDx, rcDy)
            return
        }

        // velocity gate: لا تُطبّق التنبؤ إذا كان الهدف شبه ثابت (يمنع الاهتزاز)
        val velMag = sqrt((velX * velX + velY * velY).toDouble()).toFloat()
        val activeVelScale = if (velMag >= cfg.velGateMinPx) cfg.velocityScale else 0f
        val predX = aimX + velX * activeVelScale
        val predY = aimY + velY * activeVelScale
        val dx = predX - roiCenterX
        val dy = predY - roiCenterY
        val distance = hypot(dx.toDouble(), dy.toDouble()).toFloat()
        aimErrorPx = distance

        val recoilY = if (recoilFramesLeft > 0) { recoilFramesLeft--; cfg.recoilCompYPx } else 0f
        val (rcDx, rcDy) = recoilController?.tick() ?: Pair(0f, 0f)

        if (distance > cfg.deadzonePx || recoilY != 0f || rcDx != 0f || rcDy != 0f) {
            // stepRefPx مستقل عن fovRadiusPx — يضمن خطوات كافية في جميع الاتجاهات
            val ref = cfg.stepRefPx.coerceAtLeast(1f)
            val snap = cfg.snapThresholdPx > 0f && distance > cfg.snapThresholdPx
            val curveScale = if (snap) 1f else (distance / ref).coerceAtMost(1f).pow(cfg.aimCurve)
            // aimSpeed يتحكم بالسرعة الكلية (1.0 = كامل، 0.5 = نصف)
            val step = cfg.maxStepPx * cfg.aimSpeed.coerceIn(0.01f, 2.0f) * curveScale

            val dErrX = dx - prevErrX
            val dErrY = dy - prevErrY
            val moveX = if (distance > 0f) {
                (dx / distance * step - dErrX * cfg.pdKD).coerceIn(-cfg.maxStepPx, cfg.maxStepPx)
            } else 0f
            val moveY = if (distance > 0f) {
                ((dy / distance * step - dErrY * cfg.pdKD) + recoilY * cfg.aimSpeed).coerceIn(-cfg.maxStepPx, cfg.maxStepPx)
            } else recoilY * cfg.aimSpeed
            hidController.move(moveX + rcDx, moveY + rcDy)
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

    private fun aimPointY(d: Detection, cfg: AimConfig): Float {
        val isHead = cfg.preferHeadClass && d.label.contains("head", ignoreCase = true)
        return if (isHead) d.centerY else d.top + d.height * cfg.aimYOffsetRatio
    }

    private fun pickTarget(
        targets: List<Detection>,
        centerX: Float,
        centerY: Float,
        cfg: AimConfig,
    ): Detection? {
        if (targets.isEmpty()) return null
        val prevX = lockedX; val prevY = lockedY
        val fov = cfg.fovRadiusPx
        val minH = cfg.minTargetHeightPx
        // عند تفعيل preferHeadClass: استهداف كشوفات الرأس أولاً إذا وُجدت في مجال الرؤية
        val pool = if (cfg.preferHeadClass) {
            val heads = targets.filter { it.label.contains("head", ignoreCase = true) }
            heads.ifEmpty { targets }
        } else targets
        val candidates = pool.filter { d ->
            if (minH > 0f && d.height < minH) return@filter false
            if (fov <= 0f) return@filter true
            val ty = aimPointY(d, cfg)
            hypot((d.centerX - centerX).toDouble(), (ty - centerY).toDouble()) <= fov
        }
        // أولوية الأقرب: المسافة فقط × Hysteresis (بدون قسمة على الثقة)
        // الهدف المقفل يحصل على خصم مسافة (lockHysteresis) ليصعب فقدانه بهدف قريب آخر
        return candidates.minByOrNull { d ->
            val ty = aimPointY(d, cfg)
            val dist = hypot((d.centerX - centerX).toDouble(), (ty - centerY).toDouble()).toFloat()
            val isLocked = prevX != null && prevY != null &&
                hypot((d.centerX - prevX).toDouble(), (ty - prevY).toDouble()) <= cfg.lockRadiusPx
            val hysteresisFactor = if (isLocked) cfg.lockHysteresis else 1f
            dist * hysteresisFactor
        }
    }

    private fun resetLock() {
        lockedX = null; lockedY = null; lostFrames = 0
        velX = 0f; velY = 0f; recoilFramesLeft = 0; aimErrorPx = 0f
        prevErrX = 0f; prevErrY = 0f
        kalman.reset()
    }
}
