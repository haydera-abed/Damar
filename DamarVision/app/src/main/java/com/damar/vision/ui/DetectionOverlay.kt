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
import kotlin.math.abs
import com.damar.vision.ui.theme.Accent
import kotlin.math.hypot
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
    // الكشف الذي يتابعه AimBridge حالياً — يُرسم بأقواس خضراء + شارة LOCK
    val lockedDetection: Detection? = null,
    // ESP: خطوط + مسافة + ألوان + سهم خارج الشاشة
    val showEsp: Boolean = false,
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
) {
    val result by results.collectAsStateWithLifecycle()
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

                val ld = options.lockedDetection
                // Draw farthest first so the nearest detection and its label end up on top.
                for (index in out.detections.indices.reversed()) {
                    val d = out.detections[index]
                    val box = Rect(roi.left + d.left * kx, roi.top + d.top * ky, roi.left + d.right * kx, roi.top + d.bottom * ky)
                    val heightRatio = d.height / out.imageHeight.toFloat()
                    val ec = if (options.showEsp) espColor(heightRatio) else null
                    val isLocked = ld != null && isSameDetection(d, ld)
                    drawDetection(box, d, nearest = index == 0, options.showLabels, options.aimEnabled, isLocked, ec, textMeasurer, labelStyle)
                }

                // ESP overlay — خطوط، مسافة، أسهم
                if (options.showEsp) {
                    for (d in out.detections) {
                        val box = Rect(roi.left + d.left * kx, roi.top + d.top * ky, roi.left + d.right * kx, roi.top + d.bottom * ky)
                        val heightRatio = d.height / out.imageHeight.toFloat()
                        val ec = espColor(heightRatio)
                        val aimPt = Offset(box.left + box.width * 0.5f, box.top + box.height * 0.18f)
                        drawEspLine(crosshairCenter, aimPt, ec)
                        drawDistanceLabel(box, heightRatio, textMeasurer, labelStyle)
                        drawOffScreenArrow(crosshairCenter, aimPt, ec)
                    }
                }
            }
        }

        if (options.showCrosshair) drawCrosshair(crosshairCenter)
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

private fun DrawScope.drawDistanceLabel(
    box: Rect,
    heightRatio: Float,
    textMeasurer: TextMeasurer,
    style: TextStyle,
) {
    val label = when {
        heightRatio > 0.35f -> "CLOSE"
        heightRatio > 0.15f -> "MID"
        else                -> "FAR"
    }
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

private fun isSameDetection(a: Detection, b: Detection): Boolean {
    val eps = 2f
    return abs(a.left - b.left) < eps && abs(a.top - b.top) < eps &&
        abs(a.right - b.right) < eps && abs(a.bottom - b.bottom) < eps
}

private fun DrawScope.drawDetection(
    box: Rect,
    d: Detection,
    nearest: Boolean,
    showLabel: Boolean,
    aimActive: Boolean,
    isLocked: Boolean,
    espColor: Color?,
    textMeasurer: TextMeasurer,
    labelStyle: TextStyle,
) {
    if (isLocked) {
        drawLockedTarget(box, d, showLabel, textMeasurer, labelStyle)
        return
    }
    val color = when {
        nearest && aimActive -> Color(0xFF22C55E)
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
    val top = if (box.top - h >= 0f) box.top - h else box.top
    val left = box.left.coerceIn(0f, (size.width - w).coerceAtLeast(0f))
    drawRoundRect(color, Offset(left, top), Size(w, h), CornerRadius(2.dp.toPx()))
    drawText(layout, topLeft = Offset(left + pad, top + pad / 2))
}

/** Renders the actively-tracked target: green corner brackets + center dot + LOCK badge. */
private fun DrawScope.drawLockedTarget(
    box: Rect,
    d: Detection,
    showLabel: Boolean,
    textMeasurer: TextMeasurer,
    labelStyle: TextStyle,
) {
    val lockColor = Color(0xFF00FF88)
    val stroke = 3.dp.toPx()
    val arm = minOf(box.width, box.height) * 0.22f

    // Corner brackets
    fun corner(x: Float, y: Float, dx: Float, dy: Float) {
        drawLine(lockColor, Offset(x, y), Offset(x + dx * arm, y), stroke)
        drawLine(lockColor, Offset(x, y), Offset(x, y + dy * arm), stroke)
    }
    corner(box.left, box.top, 1f, 1f)
    corner(box.right, box.top, -1f, 1f)
    corner(box.left, box.bottom, 1f, -1f)
    corner(box.right, box.bottom, -1f, -1f)

    // Faint box fill so the target stands out
    drawRect(lockColor.copy(alpha = 0.08f), box.topLeft, box.size)

    // Center aim dot
    drawCircle(lockColor, radius = 4.dp.toPx(), center = box.center)
    drawCircle(Color.Black.copy(alpha = 0.6f), radius = 2.dp.toPx(), center = box.center)

    if (!showLabel) return

    // "LOCK" badge above box
    val badge = "LOCK ${(d.score * 100).toInt()}%"
    val layout = textMeasurer.measure(badge, labelStyle.copy(color = Color.Black, fontSize = 10.sp, fontWeight = FontWeight.Bold))
    val pad = 3.dp.toPx()
    val w = layout.size.width + pad * 2
    val h = layout.size.height + pad
    val bTop = if (box.top - h >= 0f) box.top - h else box.top
    val bLeft = box.left.coerceIn(0f, (size.width - w).coerceAtLeast(0f))
    drawRoundRect(lockColor, Offset(bLeft, bTop), Size(w, h), CornerRadius(2.dp.toPx()))
    drawText(layout, topLeft = Offset(bLeft + pad, bTop + pad / 2))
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
