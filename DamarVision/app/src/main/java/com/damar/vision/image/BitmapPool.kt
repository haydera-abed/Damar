package com.damar.vision.image

import android.graphics.Bitmap

/**
 * A small, thread-safe pool of same-sized ARGB_8888 bitmaps.
 *
 * Frames hop from the capture thread to the inference thread, so a bitmap can be in three places at
 * once: being written, waiting in the hand-off slot, and being read by the detector. A capacity of
 * three therefore never stalls the capture thread; [acquire] returns null instead of allocating past
 * [capacity], and the caller drops that frame.
 */
class BitmapPool(
    val size: Int,
    private val capacity: Int = 3,
) {
    private val lock = Any()
    private val free = ArrayDeque<Bitmap>(capacity)
    private var created = 0
    private var closed = false

    fun acquire(): PooledBitmap? = synchronized(lock) {
        if (closed) return null
        val bitmap = free.removeLastOrNull() ?: if (created < capacity) {
            created++
            Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888).apply { setHasAlpha(false) }
        } else {
            return null
        }
        PooledBitmap(bitmap, this)
    }

    internal fun giveBack(bitmap: Bitmap) = synchronized(lock) {
        if (closed) bitmap.recycle() else free.addLast(bitmap)
    }

    /** Frees idle bitmaps now; bitmaps still out on loan are freed when they come back. */
    fun close() = synchronized(lock) {
        closed = true
        free.forEach { it.recycle() }
        free.clear()
    }
}

/** A bitmap on loan from a [BitmapPool]. [release] returns it; calling it twice is a no-op. */
class PooledBitmap internal constructor(
    val bitmap: Bitmap,
    private val pool: BitmapPool,
) {
    @Volatile
    private var released = false

    fun release() {
        if (released) return
        released = true
        pool.giveBack(bitmap)
    }
}
