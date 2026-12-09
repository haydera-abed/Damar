package com.damar.vision.ui

import androidx.compose.foundation.Canvas
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.text.TextMeasurer
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.damar.vision.detector.Detection
import com.damar.vision.pipeline.PipelineResult
import com.damar.vision.tactical.AudioRadarState
import com.damar.vision.tactical.MotionCluster
import com.damar.vision.ui.theme.Accent
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.sin
import kotlinx.coroutines.flow.StateFlow

/** Distinct, high-contrast colors for class ids; class 0 uses the app accent. */
private val classColors = listOf(
    Accent,
    Color(0xFF60A5FA),
    Color(0xFFFBBF24),
    Color(0xFFF472B6),
    Color(0xFFA78BFA),
    Color(0xFF22D3EE),
    Color(0xFFFB923C),
    Color(0xFFA3E635),
)

fun colorForClass(classId: Int): Color = classColors[Math.floorMod(classId, classColors.size)]

/** What to draw besides the boxes. */
data class OverlayOptions(
    val showLabels: Boolean = true,
    val showRoi: Boolean = true,
    val showCrosshair: Boolean = true,
    // إزاحة الكروس هير ببكسلات الـ ROI (اجعلها مطابقة للقيم في AimBridge.kt)
    val crosshairOffsetXPx: Float = 0f,
    val crosshairOffsetYPx: Float = 60f,
    // منطقة استبعاد شخصيتك — تُرسم عندما يكون excludeSelf مفعّلاً والبانل مفتوحاً
    val showExclusionZone: Boolean = false,
    val excludeLeftNorm: Float = 0f,
    val excludeRightNorm: Float = 0.6f,
    val excludeTopNorm: Float = 0.62f,
    val excludeBottomNorm: Float = 1f,
    // دائرة FOV — تُرسم عندما يكون الـ aim مفعّلاً
    val showFovCircle: Boolean = false,
    val fovRadiusPx: Float = 150f,
    // تلوين الهدف المثبَّت بالأخضر عند تفعيل الـ aim
    val aimEnabled: Boolean = false,
    // ESP: خطوط + مسافة + ألوان + سهم خارج الشاشة
    val showEsp: Boolean = false,
    // ESP — Tracer: خط من أسفل الشاشة لأقدام العدو
    val espSnapLines: Boolean = true,
    // ESP — تظليل شبه شفاف داخل المربع
    val espBoxFill: Boolean = false,
    // ESP — هيكل عظمي تقريبي
    val espSkeleton: Boolean = false,
    // Tactical: Motion + Audio overlays
    val showMotionClusters: Boolean = false,
    val showAudioRadar: Boolean = false,
)

/**
 * Draws detections, the ROI frame and the center crosshair over the preview.
 */
@Composable
fun DetectionOverlay(
    results: StateFlow<PipelineResult?>,
    visible: Boolean,
    options: OverlayOptions,
    modifier: Modifier = Modifier,
    audioRadarState: StateFlow<AudioRadarState>? = null,
) {
    val result by results.collectAsStateWithLifecycle()
    val radarState by (audioRadarState ?: kotlinx.coroutines.flow.MutableStateFlow(AudioRadarState()))
        .collectAsStateWithLifecycle()
    val textMeasurer = rememberTextMeasurer(cacheSize = 32)
    val labelStyle = TextStyle(
        color = Color.Black,
        fontSize = 11.sp,
        fontFamily = FontFamily.Monospace,
        fontWeight = FontWeight.SemiBold,
    )

    Canvas(modifier) {
        var crosshairCenter = Offset(size.width / 2f, size.height / 2f)
        val r = result?.takeIf { visible }

        if (r != null && r.sourceWidth > 0 && r.sourceHeight > 0) {
            val sx = size.width / r.sourceWidth
            val sy = size.height / r.sourceHeight
            val roi = Rect(
                r.roiInSource.left * sx,
                r.roiInSource.top * sy,
                r.roiInSource.right * sx,
                r.roiInSource.bottom * sy,
            )
            if (options.showRoi) drawRoiFrame(roi)

            if (options.showExclusionZone) drawExclusionZone(roi, options)

            val out = r.output
            if (out.imageWidth > 0 && out.imageHeight > 0) {
                // ROI bitmap pixels -> source pixels -> screen pixels.
                val kx = roi.width / out.imageWidth
                val ky = roi.height / out.imageHeight

                // تحريك علامة الكروس هير لتطابق نقطة اللعبة
                crosshairCenter = Offset(
                    x = roi.center.x + options.crosshairOffsetXPx * kx,
                    y = roi.center.y + options.crosshairOffsetYPx * ky,
                )

                // دائرة FOV تُظهر نطاق الاختيار الأولي للهدف
                if (options.showFovCircle && options.fovRadiusPx > 0f) {
                    drawFovCircle(crosshairCenter, options.fovRadiusPx * kx)
                }

                // Draw farthest first so the nearest detection and its label end up on top.
                for (index in out.detections.indices.reversed()) {
                    val d = out.detections[index]
                    val box = Rect(roi.left + d.left * kx, roi.top + d.top * ky, roi.left + d.right * kx, roi.top + d.bottom * ky)
                    val heightRatio = d.height / out.imageHeight.toFloat()
                    val ec = if (options.showEsp) espColor(heightRatio) else null
                    drawDetection(box, d, nearest = index == 0, options.showLabels, options.aimEnabled, ec, textMeasurer, labelStyle)
                    // Distance % label whenever aim is active (even without full ESP)
                    if (options.aimEnabled && !options.showEsp) {
                        drawDistanceLabel(box, heightRatio, textMeasurer, labelStyle)
                    }
                }

                // ESP overlay — خطوط، مسافة، أسهم
                if (options.showEsp) {
                    for (d in out.detections) {
                        val box = Rect(roi.left + d.left * kx, roi.top + d.top * ky, roi.left + d.right * kx, roi.top + d.bottom * ky)
                        val heightRatio = d.height / out.imageHeight.toFloat()
                        val ec = espColor(heightRatio)
                        val foot = Offset(box.center.x, box.bottom)
                        val aimPt = Offset(box.center.x, box.top + box.height * 0.18f)
                        if (options.espSnapLines) {
                            drawSnapLine(Offset(size.width / 2f, size.height), foot, ec)
                        } else {
                            drawEspLine(crosshairCenter, aimPt, ec)
                        }
                        if (options.espBoxFill) drawBoxFill(box, ec)
                        if (options.espSkeleton) {
                            // تحويل keypoints من إحداثيات ROI-bitmap → إحداثيات الشاشة
                            val screenKp = d.keypoints?.let { kp ->
                                FloatArray(kp.size) { j ->
                                    when (j % 3) {
                                        0 -> roi.left + kp[j] * kx
                                        1 -> roi.top + kp[j] * ky
                                        else -> kp[j]
                                    }
                                }
                            }
                            drawSkeleton(box, screenKp, ec)
                        }
                        drawDistanceLabel(box, heightRatio, textMeasurer, labelStyle)
                        drawOffScreenArrow(crosshairCenter, aimPt, ec)
                    }
                }
            }
        }

        if (options.showCrosshair) drawCrosshair(crosshairCenter)

        // ── Tactical overlays ────────────────────────────────────────────────
        if (options.showMotionClusters && r != null && r.motionClusters.isNotEmpty()) {
            val sx = size.width / r.sourceWidth
            val sy = size.height / r.sourceHeight
            val roi = Rect(
                r.roiInSource.left * sx, r.roiInSource.top * sy,
                r.roiInSource.right * sx, r.roiInSource.bottom * sy,
            )
            for (cluster in r.motionClusters) {
                drawMotionCluster(roi, cluster)
            }
        }
        if (options.showAudioRadar) {
            drawAudioRadar(radarState)
        }
    }
}

private fun DrawScope.drawFovCircle(center: Offset, screenRadius: Float) {
    if (screenRadius <= 0f) return
    drawCircle(
        color = Color(0xFF22C55E).copy(alpha = 0.45f),
        radius = screenRadius,
        center = center,
        style = Stroke(
            width = 1.dp.toPx(),
            pathEffect = PathEffect.dashPathEffect(floatArrayOf(5.dp.toPx(), 4.dp.toPx())),
        ),
    )
}

private fun DrawScope.drawExclusionZone(roi: Rect, options: OverlayOptions) {
    val left = roi.left + options.excludeLeftNorm * roi.width
    val right = roi.left + options.excludeRightNorm * roi.width
    val top = roi.top + options.excludeTopNorm * roi.height
    val bottom = roi.top + options.excludeBottomNorm * roi.height
    if (right <= left || bottom <= top) return
    val zoneTopLeft = Offset(left, top)
    val zoneSize = Size(right - left, bottom - top)
    // Semi-transparent red fill
    drawRect(Color.Red.copy(alpha = 0.12f), zoneTopLeft, zoneSize)
    // Dashed red border
    drawRect(
        color = Color.Red.copy(alpha = 0.70f),
        topLeft = zoneTopLeft,
        size = zoneSize,
        style = Stroke(
            width = 1.5.dp.toPx(),
            pathEffect = PathEffect.dashPathEffect(floatArrayOf(6.dp.toPx(), 4.dp.toPx())),
        ),
    )
}

private fun DrawScope.drawRoiFrame(roi: Rect) {
    val thin = 1.dp.toPx()
    drawRect(
        color = Color.White.copy(alpha = 0.35f),
        topLeft = roi.topLeft,
        size = roi.size,
        style = Stroke(width = thin, pathEffect = PathEffect.dashPathEffect(floatArrayOf(8.dp.toPx(), 6.dp.toPx()))),
    )
    // Solid corner brackets make the ROI readable on busy footage.
    val len = minOf(roi.width, roi.height) * 0.12f
    val w = 2.5.dp.toPx()
    val c = Color.White.copy(alpha = 0.85f)
    fun corner(p: Offset, dx: Float, dy: Float) {
        drawLine(c, p, p + Offset(dx * len, 0f), w)
        drawLine(c, p, p + Offset(0f, dy * len), w)
    }
    corner(roi.topLeft, 1f, 1f)
    corner(roi.topRight, -1f, 1f)
    corner(roi.bottomLeft, 1f, -1f)
    corner(roi.bottomRight, -1f, -1f)
}

/** لون حسب المسافة النسبية (نسبة ارتفاع المربع لارتفاع الصورة). */
private fun espColor(heightRatio: Float): Color = when {
    heightRatio > 0.35f -> Color(0xFFEF4444)  // أحمر = قريب
    heightRatio > 0.15f -> Color(0xFFFBBF24)  // أصفر = متوسط
    else                -> Color(0xFF22C55E)   // أخضر = بعيد
}

private fun DrawScope.drawEspLine(from: Offset, to: Offset, color: Color) {
    drawLine(
        color = color.copy(alpha = 0.55f),
        start = from,
        end = to,
        strokeWidth = 1.dp.toPx(),
        pathEffect = PathEffect.dashPathEffect(floatArrayOf(6.dp.toPx(), 4.dp.toPx())),
    )
}

// COCO 17-keypoint skeleton connections: pairs of keypoint indices
private val COCO_BONES = arrayOf(
    0 to 1, 0 to 2, 1 to 3, 2 to 4,           // face
    5 to 6,                                      // shoulders
    5 to 7, 7 to 9,                              // left arm
    6 to 8, 8 to 10,                             // right arm
    5 to 11, 6 to 12,                            // torso sides
    11 to 12,                                    // hips
    11 to 13, 13 to 15,                          // left leg
    12 to 14, 14 to 16,                          // right leg
)

/**
 * رسم هيكل عظمي.
 * - إذا كان [keypoints] موجوداً (YOLOv8-pose): يستخدم الإحداثيات الحقيقية للمفاصل.
 * - وإلا: يستخدم نسب تقريبية مبنية على أبعاد المربع.
 *
 * كل مجموعة من 3 قيم في [keypoints] هي [x, y, conf] بوحدة بكسل ROI.
 * يرسم المفصل فقط إذا كان conf > 0.3.
 */
private fun DrawScope.drawSkeleton(box: Rect, keypoints: FloatArray?, color: Color) {
    val bone = color.copy(alpha = 0.80f)
    val w = 1.5.dp.toPx()
    val dotR = 2.dp.toPx()
    val confThresh = 0.3f

    if (keypoints != null && keypoints.size >= 17 * 3) {
        // ── YOLOv8-pose: إحداثيات حقيقية ──────────────────────────────────
        // keypoints already in box-parent coordinate space (ROI pixels → screen via kx/ky applied outside)
        // Here box is already in screen coords, and keypoints were scaled the same way in YoloDetector.
        // We need to map them the same way drawDetection maps the box:
        // The DetectionOverlay applies: screenX = roi.left + kp_x * kx
        // But keypoints are already in ROI-bitmap pixels, same as detection boxes.
        // The caller passes box in screen coords but keypoints are still in ROI-bitmap pixels.
        // We need kx/ky to map them. We derive from box / detection coords.
        // Actually keypoints ARE passed through the same ROI→screen transform as the box in the loop above.
        // The caller (DetectionOverlay loop) holds kx/ky but doesn't pass them here.
        // For now we re-derive from box: since box.width / d.width = kx, but we don't have d here.
        // Solution: pass keypoints already in SCREEN coords from the calling site.
        // → We'll handle the mapping in the calling loop instead.
        fun kj(idx: Int): Offset? {
            val base = idx * 3
            val conf = keypoints[base + 2]
            if (conf < confThresh) return null
            return Offset(keypoints[base], keypoints[base + 1])
        }
        for ((a, b) in COCO_BONES) {
            val pa = kj(a) ?: continue
            val pb = kj(b) ?: continue
            drawLine(bone, pa, pb, w)
        }
        for (k in 0 until 17) {
            kj(k)?.let { drawCircle(bone, dotR, it) }
        }
    } else {
        // ── Fallback: تقريبي من أبعاد المربع ──────────────────────────────
        fun j(rx: Float, ry: Float) = Offset(box.left + rx * box.width, box.top + ry * box.height)

        val head      = j(0.50f, 0.04f)
        val neck      = j(0.50f, 0.13f)
        val lShoulder = j(0.28f, 0.22f)
        val rShoulder = j(0.72f, 0.22f)
        val lElbow    = j(0.18f, 0.40f)
        val rElbow    = j(0.82f, 0.40f)
        val lHand     = j(0.14f, 0.56f)
        val rHand     = j(0.86f, 0.56f)
        val hip       = j(0.50f, 0.55f)
        val lHip      = j(0.38f, 0.55f)
        val rHip      = j(0.62f, 0.55f)
        val lKnee     = j(0.35f, 0.74f)
        val rKnee     = j(0.65f, 0.74f)
        val lAnkle    = j(0.36f, 0.90f)
        val rAnkle    = j(0.64f, 0.90f)

        val approxBones = arrayOf(
            head to neck,
            neck to lShoulder, neck to rShoulder,
            lShoulder to lElbow, lElbow to lHand,
            rShoulder to rElbow, rElbow to rHand,
            neck to hip, hip to lHip, hip to rHip,
            lHip to lKnee, lKnee to lAnkle,
            rHip to rKnee, rKnee to rAnkle,
        )
        for ((a, b) in approxBones) drawLine(bone, a, b, w)
        val joints = arrayOf(head, neck, lShoulder, rShoulder, lElbow, rElbow,
            lHand, rHand, hip, lHip, rHip, lKnee, rKnee, lAnkle, rAnkle)
        for (pt in joints) drawCircle(bone, dotR, pt)
    }
}

private fun DrawScope.drawSnapLine(from: Offset, to: Offset, color: Color) {
    drawLine(color = color.copy(alpha = 0.70f), start = from, end = to, strokeWidth = 1.2.dp.toPx())
}

private fun DrawScope.drawBoxFill(box: Rect, color: Color) {
    drawRect(color.copy(alpha = 0.12f), box.topLeft, box.size)
}

private fun DrawScope.drawDistanceLabel(
    box: Rect,
    heightRatio: Float,
    textMeasurer: TextMeasurer,
    style: TextStyle,
) {
    val pct = (heightRatio * 100).toInt().coerceIn(1, 100)
    val label = "${pct}%"
    val color = espColor(heightRatio)
    val layout = textMeasurer.measure(label, style.copy(color = color, fontSize = 9.sp))
    val pad = 2.dp.toPx()
    val w = layout.size.width + pad * 2
    val h = layout.size.height + pad
    val left = (box.center.x - w / 2f).coerceIn(0f, (size.width - w).coerceAtLeast(0f))
    val top = (box.bottom + 2.dp.toPx()).coerceAtMost(size.height - h)
    drawRoundRect(Color.Black.copy(alpha = 0.55f), Offset(left, top), Size(w, h), CornerRadius(2.dp.toPx()))
    drawText(layout, topLeft = Offset(left + pad, top + pad / 2))
}

/** يرسم سهماً على حافة الشاشة يشير نحو هدف خارج حدود الـ canvas. */
private fun DrawScope.drawOffScreenArrow(crosshair: Offset, target: Offset, color: Color) {
    if (target.x in 0f..size.width && target.y in 0f..size.height) return
    val dx = target.x - crosshair.x
    val dy = target.y - crosshair.y
    val dist = hypot(dx.toDouble(), dy.toDouble()).toFloat().coerceAtLeast(1f)
    val nx = dx / dist
    val ny = dy / dist
    val margin = 20.dp.toPx()
    val candidates = listOfNotNull(
        if (nx > 0f) (size.width  - margin - crosshair.x) / nx else null,
        if (nx < 0f) (margin       - crosshair.x) / nx else null,
        if (ny > 0f) (size.height - margin - crosshair.y) / ny else null,
        if (ny < 0f) (margin       - crosshair.y) / ny else null,
    ).filter { it > 0f }
    val t = candidates.minOrNull() ?: return
    val tip = Offset(crosshair.x + nx * t, crosshair.y + ny * t)
    val arm = 14.dp.toPx(); val w = 2.5.dp.toPx()
    drawLine(color, tip, Offset(tip.x - nx * arm + ny * arm * 0.4f, tip.y - ny * arm - nx * arm * 0.4f), w)
    drawLine(color, tip, Offset(tip.x - nx * arm - ny * arm * 0.4f, tip.y - ny * arm + nx * arm * 0.4f), w)
    drawCircle(color.copy(alpha = 0.9f), 4.dp.toPx(), tip)
}

private fun DrawScope.drawDetection(
    box: Rect,
    d: Detection,
    nearest: Boolean,
    showLabel: Boolean,
    aimActive: Boolean,
    espColor: Color?,
    textMeasurer: TextMeasurer,
    labelStyle: TextStyle,
) {
    val color = when {
        nearest && aimActive -> Color(0xFFEF4444)   // أحمر = هدف مقفل
        aimActive            -> Color(0xFFFBBF24)   // أصفر = أهداف أخرى
        espColor != null     -> espColor
        else                 -> colorForClass(d.classId)
    }
    val stroke = (if (nearest) 3.dp else 1.5.dp).toPx()
    drawRect(color, box.topLeft, box.size, style = Stroke(stroke))
    if (nearest) {
        drawCircle(color, radius = 3.dp.toPx(), center = box.center)
    }
    if (!showLabel) return

    val text = "${d.label} ${(d.score * 100).toInt()}%"
    val layout = textMeasurer.measure(text, labelStyle)
    val pad = 3.dp.toPx()
    val w = layout.size.width + pad * 2
    val h = layout.size.height + pad
    // Above the box when there is room, otherwise just inside its top edge.
    val top = if (box.top - h >= 0f) box.top - h else box.top
    val left = box.left.coerceIn(0f, (size.width - w).coerceAtLeast(0f))
    drawRoundRect(color, Offset(left, top), Size(w, h), CornerRadius(2.dp.toPx()))
    drawText(layout, topLeft = Offset(left + pad, top + pad / 2))
}

/** Amber pulsing bracket for a motion cluster (normalized ROI coords → screen). */
private fun DrawScope.drawMotionCluster(roi: Rect, cluster: MotionCluster) {
    val left   = roi.left + cluster.left   * roi.width
    val top    = roi.top  + cluster.top    * roi.height
    val right  = roi.left + cluster.right  * roi.width
    val bottom = roi.top  + cluster.bottom * roi.height
    if (right <= left || bottom <= top) return

    val alpha = (0.5f + cluster.intensity * 0.5f).coerceIn(0.3f, 1.0f)
    val color = Color(0xFFFB923C).copy(alpha = alpha)   // amber
    val w = (1.5f + cluster.intensity * 2f).dp.toPx()
    val arm = minOf((right - left), (bottom - top)) * 0.25f

    // Corner brackets
    fun corner(px: Float, py: Float, dx: Float, dy: Float) {
        drawLine(color, Offset(px, py), Offset(px + dx * arm, py), w, cap = StrokeCap.Round)
        drawLine(color, Offset(px, py), Offset(px, py + dy * arm), w, cap = StrokeCap.Round)
    }
    corner(left,  top,    1f,  1f)
    corner(right, top,   -1f,  1f)
    corner(left,  bottom, 1f, -1f)
    corner(right, bottom,-1f, -1f)
}

/** Semi-transparent directional arc showing audio blips around screen centre. */
private fun DrawScope.drawAudioRadar(state: AudioRadarState) {
    if (state.blips.isEmpty()) return
    val cx = size.width / 2f
    val cy = size.height * 0.78f   // bottom area
    val radius = size.width * 0.18f
    val now = System.currentTimeMillis()

    for (blip in state.blips) {
        val age = (now - blip.timestampMs).coerceAtLeast(0L)
        val decay = (1f - age / 1500f).coerceIn(0f, 1f)
        val alpha = decay * blip.intensity * 0.85f
        val color = if (blip.isGunshot) Color(0xFFEF4444).copy(alpha = alpha)
                    else Color(0xFF22D3EE).copy(alpha = alpha)

        // Map azimuth (-90°..+90°) to screen angle (270°..90° going clockwise)
        val angleDeg = -blip.azimuthDeg + 270f
        val angleRad = Math.toRadians(angleDeg.toDouble()).toFloat()
        val dotX = cx + cos(angleRad) * radius
        val dotY = cy + sin(angleRad) * radius
        drawCircle(color, radius = (4f + blip.intensity * 6f).dp.toPx(), center = Offset(dotX, dotY))
        drawLine(color.copy(alpha = alpha * 0.5f), Offset(cx, cy), Offset(dotX, dotY),
            strokeWidth = 1.dp.toPx())
    }

    // Ring
    val ringColor = if (state.isFiringDetected) Color(0xFFEF4444).copy(alpha = 0.4f)
                    else Color(0xFF22D3EE).copy(alpha = 0.2f)
    drawCircle(ringColor, radius, Offset(cx, cy), style = Stroke(1.dp.toPx()))
}

private fun DrawScope.drawCrosshair(c: Offset) {
    val gap = 4.dp.toPx()
    val arm = 12.dp.toPx()
    val w = 1.5.dp.toPx()
    val shadow = Color.Black.copy(alpha = 0.6f)
    val color = Color.White
    for ((col, width) in listOf(shadow to w + 2.dp.toPx(), color to w)) {
        drawLine(col, Offset(c.x - gap - arm, c.y), Offset(c.x - gap, c.y), width)
        drawLine(col, Offset(c.x + gap, c.y), Offset(c.x + gap + arm, c.y), width)
        drawLine(col, Offset(c.x, c.y - gap - arm), Offset(c.x, c.y - gap), width)
        drawLine(col, Offset(c.x, c.y + gap), Offset(c.x, c.y + gap + arm), width)
    }
    drawCircle(color, radius = 1.5.dp.toPx(), center = c)
}
