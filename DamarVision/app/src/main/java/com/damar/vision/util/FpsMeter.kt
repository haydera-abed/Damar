package com.damar.vision.util

/**
 * Frames-per-second over a sliding one-second window. [tick] and [fps] may be called from different
 * threads.
 */
class FpsMeter(private val windowNanos: Long = 1_000_000_000L) {
    private val lock = Any()
    private val stamps = LongArray(512)
    private var head = 0
    private var count = 0

    fun tick(nowNanos: Long = System.nanoTime()) = synchronized(lock) {
        stamps[head] = nowNanos
        head = (head + 1) % stamps.size
        if (count < stamps.size) count++
    }

    val fps: Float
        get() = synchronized(lock) {
            if (count < 2) return 0f
            val newest = stamps[(head - 1 + stamps.size) % stamps.size]
            if (System.nanoTime() - newest > windowNanos) return 0f
            var n = 0
            var oldest = newest
            var i = 1
            while (i < count) {
                val t = stamps[(head - 1 - i + 2 * stamps.size) % stamps.size]
                if (newest - t > windowNanos) break
                oldest = t
                n++
                i++
            }
            if (n == 0 || newest == oldest) 0f else n * 1e9f / (newest - oldest)
        }

    fun reset() = synchronized(lock) {
        head = 0
        count = 0
    }
}

/** Exponential moving average, for smoothing per-frame timings shown in the HUD. */
class Ema(private val alpha: Float = 0.1f) {
    @Volatile
    var value: Float = Float.NaN
        private set

    fun add(sample: Float): Float {
        val v = value
        value = if (v.isNaN()) sample else v + alpha * (sample - v)
        return value
    }

    fun reset() {
        value = Float.NaN
    }
}
