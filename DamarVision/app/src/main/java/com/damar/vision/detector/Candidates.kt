package com.damar.vision.detector

/**
 * Growable struct-of-arrays holding raw boxes (x1, y1, x2, y2 in model-input pixels), scores, class
 * ids and optional pose keypoints between decoding and NMS. Reused across frames so the hot path
 * does not allocate.
 */
class Candidates(initialCapacity: Int = 256) {
    var x1 = FloatArray(initialCapacity); private set
    var y1 = FloatArray(initialCapacity); private set
    var x2 = FloatArray(initialCapacity); private set
    var y2 = FloatArray(initialCapacity); private set
    var score = FloatArray(initialCapacity); private set
    var classId = IntArray(initialCapacity); private set

    /**
     * Flat keypoint storage: kp[i * kpStride .. i * kpStride + kpStride) holds the raw keypoints
     * for candidate i. 0 when the model is not a pose model.
     */
    var kp = FloatArray(0); private set
    /** numKeypoints * 3 for pose models, 0 otherwise. */
    var kpStride = 0; private set

    var size = 0
        private set

    /** Called once by the decoder when it knows this is a pose model. */
    fun initKpStride(stride: Int) {
        kpStride = stride
        if (kp.size < score.size * stride) kp = FloatArray(score.size * stride)
    }

    fun clear() {
        size = 0
    }

    fun add(x1: Float, y1: Float, x2: Float, y2: Float, score: Float, classId: Int) {
        if (size == this.score.size) grow()
        this.x1[size] = x1
        this.y1[size] = y1
        this.x2[size] = x2
        this.y2[size] = y2
        this.score[size] = score
        this.classId[size] = classId
        size++
    }

    /**
     * Copies [kpStride] floats from [rawOutput] starting at [rawOffset] into the keypoint slot for
     * the last-added candidate. Must be called immediately after [add].
     */
    fun setLastKp(rawOutput: FloatArray, rawOffset: Int) {
        val base = (size - 1) * kpStride
        if (kp.size < base + kpStride) kp = kp.copyOf(maxOf(kp.size * 2, score.size * kpStride))
        rawOutput.copyInto(kp, base, rawOffset, rawOffset + kpStride)
    }

    /** Same as [setLastKp] but from a pre-assembled temporary array (channels-first path). */
    fun setLastKpFromArray(tmp: FloatArray) {
        val base = (size - 1) * kpStride
        if (kp.size < base + kpStride) kp = kp.copyOf(maxOf(kp.size * 2, score.size * kpStride))
        tmp.copyInto(kp, base, 0, kpStride)
    }

    /** Multiplies every coordinate; used when a model turns out to emit normalized boxes. */
    fun scaleCoordinates(sx: Float, sy: Float) {
        for (i in 0 until size) {
            x1[i] *= sx
            x2[i] *= sx
            y1[i] *= sy
            y2[i] *= sy
        }
    }

    /**
     * Also scales keypoints when present. Called after [scaleCoordinates] when the model emits
     * normalized coordinates. Each keypoint group is [x, y, conf]; x and y are scaled, conf is kept.
     */
    fun scaleKeypoints(sx: Float, sy: Float) {
        if (kpStride == 0) return
        var base = 0
        repeat(size) {
            var k = 0
            while (k < kpStride) {
                kp[base + k] *= sx
                kp[base + k + 1] *= sy
                // kp[base + k + 2] = confidence — untouched
                k += 3
            }
            base += kpStride
        }
    }

    /**
     * Drops every candidate whose class is switched off in [enabled] (index = class id; ids beyond its
     * end stay enabled), compacting in place and keeping order.
     */
    fun retainClasses(enabled: BooleanArray) {
        var w = 0
        for (r in 0 until size) {
            val cls = classId[r]
            if (cls < enabled.size && !enabled[cls]) continue
            if (w != r) {
                x1[w] = x1[r]; y1[w] = y1[r]; x2[w] = x2[r]; y2[w] = y2[r]
                score[w] = score[r]; classId[w] = cls
                if (kpStride > 0) {
                    kp.copyInto(kp, w * kpStride, r * kpStride, r * kpStride + kpStride)
                }
            }
            w++
        }
        size = w
    }

    /** Largest absolute coordinate, used to tell normalized (<= ~1) from pixel boxes. */
    fun maxCoordinate(): Float {
        var m = 0f
        for (i in 0 until size) {
            m = maxOf(m, kotlin.math.abs(x1[i]), kotlin.math.abs(y1[i]),
                kotlin.math.abs(x2[i]), kotlin.math.abs(y2[i]))
        }
        return m
    }

    private fun grow() {
        val n = score.size * 2
        x1 = x1.copyOf(n)
        y1 = y1.copyOf(n)
        x2 = x2.copyOf(n)
        y2 = y2.copyOf(n)
        score = score.copyOf(n)
        classId = classId.copyOf(n)
        if (kpStride > 0) kp = kp.copyOf(n * kpStride)
    }
}
