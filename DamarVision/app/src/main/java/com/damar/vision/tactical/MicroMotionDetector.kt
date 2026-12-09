package com.damar.vision.tactical

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.RectF
import kotlin.math.abs

/** A motion region detected in normalized image coordinates (0..1). */
data class MotionCluster(
    val left: Float,
    val top: Float,
    val right: Float,
    val bottom: Float,
    /** 0..1 — fraction of this cluster's area that is actively moving. */
    val intensity: Float,
)

/**
 * Lightweight anti-camper / micro-motion detector.
 *
 * Always downscales the ROI to [W]×[H] (160×160) grayscale, compensates for global
 * camera panning, then clusters per-pixel differences into discrete [MotionCluster]s.
 * All working buffers are pre-allocated at construction time so the hot path is
 * allocation-free on the inference thread.
 */
class MicroMotionDetector {

    @Volatile var enabled = false
    @Volatile var sensitivity = 0.5f

    /** Exclusion zone in normalised ROI coords — mirrors VisionPipeline's self-exclusion zone. */
    @Volatile var excludeLeftNorm = 0.0f
    @Volatile var excludeRightNorm = 0.35f
    @Volatile var excludeTopNorm = 0.52f
    @Volatile var excludeBottomNorm = 1.0f

    private companion object {
        const val W = 160
        const val H = 160
        const val BLOCK = 16   // block-match size for global-motion estimation
        const val SEARCH = 4   // ± search range in pixels
        const val CELL = 8     // grid cell for clustering
        val COLS = (W + CELL - 1) / CELL   // 20
        val ROWS = (H + CELL - 1) / CELL   // 20
    }

    // ── Pre-allocated buffers ─────────────────────────────────────────────────
    private val pixels     = IntArray(W * H)
    private val gray       = IntArray(W * H)
    private var prevGray   = IntArray(W * H)
    private var hasPrev    = false
    private val diffMask   = BooleanArray(W * H)
    private val cellEnergy = FloatArray(COLS * ROWS)
    private val visited    = BooleanArray(COLS * ROWS)

    private val scaledBitmap = Bitmap.createBitmap(W, H, Bitmap.Config.ARGB_8888)
    private val scaledCanvas = Canvas(scaledBitmap)
    private val scaledPaint  = Paint(Paint.FILTER_BITMAP_FLAG)
    private val srcRect      = Rect()
    private val dstRect      = RectF(0f, 0f, W.toFloat(), H.toFloat())

    // ── Public API ────────────────────────────────────────────────────────────

    fun detect(source: Bitmap): List<MotionCluster> {
        if (!enabled) return emptyList()

        // 1. Downscale into pre-allocated 160×160 bitmap
        srcRect.set(0, 0, source.width, source.height)
        scaledCanvas.drawBitmap(source, srcRect, dstRect, scaledPaint)
        scaledBitmap.getPixels(pixels, 0, W, 0, 0, W, H)

        // 2. RGB → grayscale (BT.601 luma)
        for (i in pixels.indices) {
            val c = pixels[i]
            gray[i] = (Color.red(c) * 77 + Color.green(c) * 150 + Color.blue(c) * 29) ushr 8
        }

        if (!hasPrev) {
            System.arraycopy(gray, 0, prevGray, 0, W * H)
            hasPrev = true
            return emptyList()
        }

        // 3. Global camera-motion compensation (coarse block-match at centre)
        val (gx, gy) = estimateGlobalShift()

        // 4. Absolute diff with compensation
        val thr = (20 + (1f - sensitivity.coerceIn(0f, 1f)) * 55).toInt()
        var motionCount = 0
        for (y in 0 until H) {
            for (x in 0 until W) {
                val sx = (x + gx).coerceIn(0, W - 1)
                val sy = (y + gy).coerceIn(0, H - 1)
                val active = abs(gray[y * W + x] - prevGray[sy * W + sx]) > thr
                diffMask[y * W + x] = active
                if (active) motionCount++
            }
        }

        // 5. Advance frame
        System.arraycopy(gray, 0, prevGray, 0, W * H)

        if (motionCount < 4) return emptyList()

        // 6. Grid-cell clustering
        return cluster()
    }

    fun reset() { hasPrev = false }

    fun release() { scaledBitmap.recycle() }

    // ── Internals ─────────────────────────────────────────────────────────────

    private fun estimateGlobalShift(): Pair<Int, Int> {
        var bestDx = 0; var bestDy = 0; var bestSad = Int.MAX_VALUE
        val cx = W / 2; val cy = H / 2; val h2 = BLOCK / 2
        for (dy in -SEARCH..SEARCH) {
            for (dx in -SEARCH..SEARCH) {
                var sad = 0
                for (by in -h2 until h2) {
                    for (bx in -h2 until h2) {
                        val px = (cx + bx).coerceIn(0, W - 1)
                        val py = (cy + by).coerceIn(0, H - 1)
                        val qx = (cx + bx + dx).coerceIn(0, W - 1)
                        val qy = (cy + by + dy).coerceIn(0, H - 1)
                        sad += abs(gray[py * W + px] - prevGray[qy * W + qx])
                    }
                }
                if (sad < bestSad) { bestSad = sad; bestDx = dx; bestDy = dy }
            }
        }
        return Pair(bestDx, bestDy)
    }

    private fun cluster(): List<MotionCluster> {
        cellEnergy.fill(0f)
        for (y in 0 until H) {
            for (x in 0 until W) {
                if (diffMask[y * W + x]) cellEnergy[(y / CELL) * COLS + (x / CELL)] += 1f
            }
        }

        val minEnergy = CELL * CELL * 0.12f
        visited.fill(false)
        val clusters = mutableListOf<MotionCluster>()
        val queue = ArrayDeque<Int>(COLS * ROWS)

        for (startIdx in 0 until COLS * ROWS) {
            if (visited[startIdx] || cellEnergy[startIdx] < minEnergy) continue

            queue.clear(); queue.add(startIdx); visited[startIdx] = true
            var minCx = startIdx % COLS; var maxCx = minCx
            var minCy = startIdx / COLS; var maxCy = minCy
            var totalEnergy = 0f

            while (queue.isNotEmpty()) {
                val cur = queue.removeFirst()
                val qx = cur % COLS; val qy = cur / COLS
                if (qx < minCx) minCx = qx; if (qx > maxCx) maxCx = qx
                if (qy < minCy) minCy = qy; if (qy > maxCy) maxCy = qy
                totalEnergy += cellEnergy[cur]
                addNeighbor(queue, minEnergy, qx - 1, qy)
                addNeighbor(queue, minEnergy, qx + 1, qy)
                addNeighbor(queue, minEnergy, qx, qy - 1)
                addNeighbor(queue, minEnergy, qx, qy + 1)
            }

            val normL = minCx.toFloat() * CELL / W
            val normT = minCy.toFloat() * CELL / H
            val normR = (maxCx + 1).toFloat() * CELL / W
            val normB = (maxCy + 1).toFloat() * CELL / H

            // Skip if fully inside the self-exclusion zone
            if (normL >= excludeLeftNorm && normR <= excludeRightNorm &&
                normT >= excludeTopNorm && normB <= excludeBottomNorm) continue

            val cells = ((maxCx - minCx + 1) * (maxCy - minCy + 1)).toFloat()
            val intensity = (totalEnergy / (cells * CELL * CELL)).coerceIn(0f, 1f)
            if (intensity > 0.05f) clusters.add(MotionCluster(normL, normT, normR, normB, intensity))
        }

        return clusters
    }

    private fun addNeighbor(queue: ArrayDeque<Int>, minEnergy: Float, nx: Int, ny: Int) {
        if (nx < 0 || nx >= COLS || ny < 0 || ny >= ROWS) return
        val idx = ny * COLS + nx
        if (!visited[idx] && cellEnergy[idx] >= minEnergy) { visited[idx] = true; queue.add(idx) }
    }
}
