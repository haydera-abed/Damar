package com.damar.vision.detector

/** How a YOLO model lays out its detection tensor. */
enum class YoloOutputFormat {
    /** Work it out from the tensor shape and the number of labels. */
    AUTO,

    /** YOLOv8 / YOLO11 and other anchor-free heads: cx, cy, w, h, then one score per class. */
    YOLOV8,

    /** YOLOv5 / YOLOv7: cx, cy, w, h, objectness, then one score per class. */
    YOLOV5,

    /** NMS-free end-to-end heads (YOLOv10, YOLO26): x1, y1, x2, y2, score, class id; already final. */
    END_TO_END,
}

/**
 * Turns a raw YOLO output tensor into [Candidates] in model-input pixel coordinates.
 *
 * Handles both tensor orientations: channels-first `[1, C, N]` (Ultralytics TFLite export) and
 * rows-first `[1, N, C]` (YOLOv5, end-to-end heads and some converters). Boxes come out in pixels
 * whether the model emits pixels or 0..1 coordinates.
 */
class YoloOutputDecoder(
    shape: IntArray,
    labelCount: Int,
    requested: YoloOutputFormat = YoloOutputFormat.AUTO,
) {
    val format: YoloOutputFormat
    /** True for `[1, C, N]`, false for `[1, N, C]`. */
    val channelsFirst: Boolean
    val numAnchors: Int
    val numChannels: Int
    val numClasses: Int

    private var bestScore = FloatArray(0)
    private var bestClass = IntArray(0)

    init {
        val dims = shape.dropWhile { it == 1 }.let { if (it.size < 2) shape.takeLast(2) else it }
        require(dims.size == 2) {
            "Expected a detection tensor like [1, C, N] or [1, N, C], got ${shape.contentToString()}"
        }
        val (a, b) = dims
        val rowsFirst = b < a
        val c = if (rowsFirst) b else a

        format = when (requested) {
            YoloOutputFormat.AUTO -> when {
                // End-to-end heads keep at most a few hundred final boxes; raw heads have thousands of
                // anchors (2100 at 320 px), which keeps a 2-class YOLOv8 [N, 6] from matching here.
                rowsFirst && c == 6 && a <= END_TO_END_MAX_ROWS -> YoloOutputFormat.END_TO_END
                labelCount > 0 && c == 4 + labelCount -> YoloOutputFormat.YOLOV8
                labelCount > 0 && c == 5 + labelCount -> YoloOutputFormat.YOLOV5
                rowsFirst && c == 6 -> YoloOutputFormat.END_TO_END
                rowsFirst -> YoloOutputFormat.YOLOV5
                else -> YoloOutputFormat.YOLOV8
            }
            else -> requested
        }
        // End-to-end heads are always rows-first; everything else follows the shape.
        channelsFirst = if (format == YoloOutputFormat.END_TO_END) false else !rowsFirst
        numChannels = if (channelsFirst) a else b
        numAnchors = if (channelsFirst) b else a

        numClasses = when (format) {
            YoloOutputFormat.YOLOV8 -> numChannels - 4
            YoloOutputFormat.YOLOV5 -> numChannels - 5
            YoloOutputFormat.END_TO_END -> labelCount
            YoloOutputFormat.AUTO -> error("unreachable")
        }
        require(format == YoloOutputFormat.END_TO_END || numClasses >= 1) {
            "Output ${shape.contentToString()} has no room for class scores in $format layout"
        }
        require(format != YoloOutputFormat.END_TO_END || numChannels >= 6) {
            "End-to-end output needs at least 6 values per row, got ${shape.contentToString()}"
        }
    }

    /**
     * Appends every box scoring at least [confThreshold] to [out] (which is cleared first).
     * [inputWidth] and [inputHeight] are the model's input size, used to scale normalized boxes.
     */
    fun decode(output: FloatArray, inputWidth: Int, inputHeight: Int, confThreshold: Float, out: Candidates) {
        out.clear()
        require(output.size >= numAnchors * numChannels) {
            "Output has ${output.size} values, expected ${numAnchors * numChannels}"
        }
        when (format) {
            YoloOutputFormat.YOLOV8 -> decodeAnchorFree(output, confThreshold, out)
            YoloOutputFormat.YOLOV5 -> decodeWithObjectness(output, confThreshold, out)
            YoloOutputFormat.END_TO_END -> decodeEndToEnd(output, confThreshold, out)
            YoloOutputFormat.AUTO -> error("unreachable")
        }
        // Ultralytics TFLite exports emit 0..1 coordinates, other exporters emit pixels. A box in pixel
        // space on a >= 32 px input always has some coordinate above 2.
        if (out.size > 0 && out.maxCoordinate() <= NORMALIZED_LIMIT) {
            out.scaleCoordinates(inputWidth.toFloat(), inputHeight.toFloat())
        }
    }

    private fun at(output: FloatArray, anchor: Int, channel: Int): Float =
        if (channelsFirst) output[channel * numAnchors + anchor] else output[anchor * numChannels + channel]

    private fun decodeAnchorFree(output: FloatArray, conf: Float, out: Candidates) {
        val n = numAnchors
        if (channelsFirst) {
            // Class-major sweep: reads each class row contiguously instead of striding by N.
            if (bestScore.size < n) {
                bestScore = FloatArray(n)
                bestClass = IntArray(n)
            }
            bestScore.fill(-1f, 0, n)
            for (cls in 0 until numClasses) {
                val base = (4 + cls) * n
                for (i in 0 until n) {
                    val s = output[base + i]
                    if (s > bestScore[i]) {
                        bestScore[i] = s
                        bestClass[i] = cls
                    }
                }
            }
            for (i in 0 until n) {
                val s = bestScore[i]
                if (s >= conf) addCxCyWh(output, i, s, bestClass[i], out)
            }
        } else {
            for (i in 0 until n) {
                var best = -1f
                var bestCls = 0
                val row = i * numChannels
                for (cls in 0 until numClasses) {
                    val s = output[row + 4 + cls]
                    if (s > best) {
                        best = s
                        bestCls = cls
                    }
                }
                if (best >= conf) addCxCyWh(output, i, best, bestCls, out)
            }
        }
    }

    private fun decodeWithObjectness(output: FloatArray, conf: Float, out: Candidates) {
        for (i in 0 until numAnchors) {
            val objectness = at(output, i, 4)
            if (objectness < conf) continue
            var best = -1f
            var bestCls = 0
            for (cls in 0 until numClasses) {
                val s = at(output, i, 5 + cls)
                if (s > best) {
                    best = s
                    bestCls = cls
                }
            }
            val score = objectness * best
            if (score >= conf) addCxCyWh(output, i, score, bestCls, out)
        }
    }

    private fun decodeEndToEnd(output: FloatArray, conf: Float, out: Candidates) {
        for (i in 0 until numAnchors) {
            val row = i * numChannels
            val score = output[row + 4]
            if (score < conf) continue
            val x1 = output[row]
            val y1 = output[row + 1]
            val x2 = output[row + 2]
            val y2 = output[row + 3]
            if (x2 <= x1 || y2 <= y1) continue
            out.add(x1, y1, x2, y2, score, output[row + 5].toInt().coerceAtLeast(0))
        }
    }

    private fun addCxCyWh(output: FloatArray, anchor: Int, score: Float, cls: Int, out: Candidates) {
        val cx = at(output, anchor, 0)
        val cy = at(output, anchor, 1)
        val hw = at(output, anchor, 2) / 2f
        val hh = at(output, anchor, 3) / 2f
        if (hw <= 0f || hh <= 0f) return
        out.add(cx - hw, cy - hh, cx + hw, cy + hh, score, cls)
    }

    override fun toString(): String =
        "$format ${if (channelsFirst) "[C=$numChannels, N=$numAnchors]" else "[N=$numAnchors, C=$numChannels]"} " +
            "classes=$numClasses"

    private companion object {
        const val NORMALIZED_LIMIT = 2f
        const val END_TO_END_MAX_ROWS = 1000
    }
}
