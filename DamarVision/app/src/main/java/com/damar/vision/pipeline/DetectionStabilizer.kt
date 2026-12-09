package com.damar.vision.pipeline

import com.damar.vision.detector.Detection
import kotlin.math.max
import kotlin.math.min

/**
 * يتتبع الكشوفات بين الإطارات باستخدام IoU ويمنع الوميض:
 * - لا يُظهر كشفاً إلا بعد تأكيده في [minHitFrames] إطارات متتالية
 * - يحتفظ بالكشف لمدة [maxLostFrames] إطارات بعد اختفائه
 */
internal class DetectionStabilizer(
    val minHitFrames: Int = 1,
    val maxLostFrames: Int = 3,
    val iouThreshold: Float = 0.20f,
) {
    private data class Track(
        val det: Detection,
        val hits: Int,
        val lost: Int,
    )

    private var tracks: List<Track> = emptyList()

    fun update(detections: List<Detection>): List<Detection> {
        val matched = BooleanArray(detections.size)
        val updated = mutableListOf<Track>()

        for (track in tracks) {
            var bestIdx = -1
            var bestIou = iouThreshold
            for (i in detections.indices) {
                if (matched[i]) continue
                val iou = iou(track.det, detections[i])
                if (iou > bestIou) { bestIou = iou; bestIdx = i }
            }
            if (bestIdx >= 0) {
                matched[bestIdx] = true
                updated += Track(detections[bestIdx], track.hits + 1, 0)
            } else if (track.lost < maxLostFrames) {
                updated += Track(track.det, track.hits, track.lost + 1)
            }
            // else: تجاهل الـ track القديم
        }

        for (i in detections.indices) {
            if (!matched[i]) updated += Track(detections[i], 1, 0)
        }

        tracks = updated
        // أظهر فقط الكشوفات المؤكدة (hits >= minHitFrames) وغير المفقودة حالياً
        return tracks.filter { it.hits >= minHitFrames && it.lost == 0 }.map { it.det }
    }

    fun reset() { tracks = emptyList() }

    private fun iou(a: Detection, b: Detection): Float {
        val iLeft   = max(a.left,   b.left)
        val iTop    = max(a.top,    b.top)
        val iRight  = min(a.right,  b.right)
        val iBottom = min(a.bottom, b.bottom)
        if (iRight <= iLeft || iBottom <= iTop) return 0f
        val inter = (iRight - iLeft) * (iBottom - iTop)
        val union = a.width * a.height + b.width * b.height - inter
        return if (union <= 0f) 0f else inter / union
    }
}
