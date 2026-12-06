package com.damar.vision.detector

/**
 * Growable struct-of-arrays holding raw boxes (x1, y1, x2, y2 in model-input pixels), scores and class
 * ids between decoding and NMS. Reused across frames so the hot path does not allocate.
 */
class Candidates(initialCapacity: Int = 256) {
    var x1 = FloatArray(initialCapacity); private set
    var y1 = FloatArray(initialCapacity); private set
    var x2 = FloatArray(initialCapacity); private set
    var y2 = FloatArray(initialCapacity); private set
    var score = FloatArray(initialCapacity); private set
    var classId = IntArray(initialCapacity); private set

    var size = 0
        private set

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
            }
            w++
        }
        size = w
    }

    /** Largest absolute coordinate, used to tell normalized (<= ~1) from pixel boxes. */
    fun maxCoordinate(): Float {
        var m = 0f
        for (i in 0 until size) {
            m = maxOf(m, kotlin.math.abs(x1[i]), kotlin.math.abs(y1[i]), kotlin.math.abs(x2[i]), kotlin.math.abs(y2[i]))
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
    }
}
