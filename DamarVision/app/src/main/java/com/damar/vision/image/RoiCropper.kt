package com.damar.vision.image

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Rect
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * Cuts a centered square out of an RGBA frame, rotates it upright and scales it to the model size.
 *
 * Only the ROI rows are copied out of the source buffer (about 400 KB for a 320 px ROI, instead of
 * 8 MB for a full 1080p frame), so the cost does not grow with the capture resolution.
 *
 * Not thread-safe: use one instance per capture thread.
 */
class RoiCropper(initial: RoiConfig = RoiConfig()) {

    /** Result of [crop]: the pooled ROI plus where it sits in the display-oriented full frame. */
    class Result(
        val bitmap: PooledBitmap,
        val roiInSource: Rect,
        val sourceWidth: Int,
        val sourceHeight: Int,
    )

    @Volatile
    var config: RoiConfig = initial

    private var pool: BitmapPool? = null
    private var scratch: ByteBuffer? = null
    private var cropBitmap: Bitmap? = null
    private val matrix = Matrix()
    private val paint = Paint(Paint.FILTER_BITMAP_FLAG)

    /**
     * @param src RGBA_8888 / RGBX_8888 pixels, 4 bytes per pixel. Position and limit are not modified.
     * @param rowStride bytes between the starts of consecutive rows (>= width * 4).
     * @param rotationDegrees clockwise rotation that makes the image upright: 0, 90, 180 or 270.
     * @param mirror flip horizontally after rotating (front camera, so the ROI matches the preview).
     * @return null when every pooled bitmap is in use; the caller drops the frame.
     */
    fun crop(
        src: ByteBuffer,
        width: Int,
        height: Int,
        rowStride: Int,
        rotationDegrees: Int,
        mirror: Boolean = false,
    ): Result? {
        require(rotationDegrees % 90 == 0) { "rotation must be a multiple of 90, was $rotationDegrees" }
        require(rowStride >= width * BYTES_PER_PIXEL) { "rowStride $rowStride < width*4" }
        val cfg = config
        val out = cfg.outputSize
        val pool = poolFor(out)
        val target = pool.acquire() ?: return null

        try {
            val side = cfg.effectiveCropSize(width, height)
            val left = (width - side) / 2
            val top = (height - side) / 2
            val rotation = ((rotationDegrees % 360) + 360) % 360
            val direct = rotation == 0 && !mirror && side == out

            val dst = if (direct) target.bitmap else cropBitmapFor(side)
            copyRows(src, rowStride, left, top, side, dst)

            if (!direct) {
                matrix.reset()
                matrix.postTranslate(-side / 2f, -side / 2f)
                matrix.postRotate(rotation.toFloat())
                val scale = out.toFloat() / side
                matrix.postScale(if (mirror) -scale else scale, scale)
                matrix.postTranslate(out / 2f, out / 2f)
                Canvas(target.bitmap).drawBitmap(dst, matrix, paint)
            }

            val rotated = rotation == 90 || rotation == 270
            val dispW = if (rotated) height else width
            val dispH = if (rotated) width else height
            val dl = (dispW - side) / 2
            val dt = (dispH - side) / 2
            return Result(target, Rect(dl, dt, dl + side, dt + side), dispW, dispH)
        } catch (t: Throwable) {
            target.release()
            throw t
        }
    }

    /** Frees the pool; frames still in flight release their bitmaps when they close. */
    fun release() {
        pool?.close()
        pool = null
        cropBitmap?.recycle()
        cropBitmap = null
        scratch = null
    }

    private fun copyRows(src: ByteBuffer, rowStride: Int, left: Int, top: Int, side: Int, dst: Bitmap) {
        val rowBytes = side * BYTES_PER_PIXEL
        val buf = scratchFor(rowBytes * side)
        buf.clear()
        val view = src.duplicate()
        for (y in top until top + side) {
            val offset = y * rowStride + left * BYTES_PER_PIXEL
            view.clear()
            view.position(offset)
            view.limit(offset + rowBytes)
            buf.put(view)
        }
        buf.flip()
        dst.copyPixelsFromBuffer(buf)
    }

    private fun poolFor(size: Int): BitmapPool {
        val current = pool
        if (current != null && current.size == size) return current
        current?.close()
        return BitmapPool(size).also { pool = it }
    }

    private fun cropBitmapFor(side: Int): Bitmap {
        val current = cropBitmap
        if (current != null && current.width == side) return current
        current?.recycle()
        return Bitmap.createBitmap(side, side, Bitmap.Config.ARGB_8888)
            .apply { setHasAlpha(false) }
            .also { cropBitmap = it }
    }

    private fun scratchFor(bytes: Int): ByteBuffer {
        val current = scratch
        if (current != null && current.capacity() >= bytes) {
            current.limit(bytes)
            return current
        }
        return ByteBuffer.allocateDirect(bytes).order(ByteOrder.nativeOrder()).also { scratch = it }
    }

    private companion object {
        const val BYTES_PER_PIXEL = 4
    }
}
