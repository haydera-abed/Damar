package com.damar.hidcontroller.motion

import kotlin.math.abs
import kotlin.math.sqrt

/** Integer motion for one report, each axis in -127..127. */
public data class MotionDelta(val dx: Int, val dy: Int) {
    val isZero: Boolean get() = dx == 0 && dy == 0

    public companion object {
        public val ZERO: MotionDelta = MotionDelta(0, 0)
    }
}

/**
 * Turns raw relative motion samples (touch deltas, gyro rates, joystick values...) into integer HID
 * report deltas.
 *
 * Thread-safe: [submit] may be called from any thread (typically the UI or a sensor thread) while
 * [tick] is called from the report loop.
 */
public class MotionProcessor(initialConfig: MotionConfig = MotionConfig()) {

    @Volatile
    public var config: MotionConfig = initialConfig

    private val lock = Any()

    // Scaled input received since the last tick.
    private var pendingX = 0f
    private var pendingY = 0f

    // Output of the smoothing filter (counts per tick).
    private var smoothX = 0f
    private var smoothY = 0f

    // Motion owed to the host: the sub-count fraction plus anything above 127 that did not fit.
    private var remainderX = 0f
    private var remainderY = 0f

    /** Adds a raw relative sample. Non-finite values are ignored. */
    public fun submit(rawDx: Float, rawDy: Float) {
        if (!rawDx.isFinite() || !rawDy.isFinite()) return
        val cfg = config
        var x = if (cfg.invertX) -rawDx else rawDx
        var y = if (cfg.invertY) -rawDy else rawDy

        val dz = cfg.deadzone
        if (dz > 0f) {
            when (cfg.deadzoneMode) {
                DeadzoneMode.AXIAL -> {
                    x = applyAxialDeadzone(x, dz)
                    y = applyAxialDeadzone(y, dz)
                }
                DeadzoneMode.RADIAL -> {
                    if (length(x, y) <= dz) return
                }
                DeadzoneMode.RADIAL_SCALED -> {
                    val len = length(x, y)
                    if (len <= dz) return
                    val scale = (len - dz) / len
                    x *= scale
                    y *= scale
                }
            }
        }

        x *= cfg.sensitivityX
        y *= cfg.sensitivityY
        if (x == 0f && y == 0f) return

        synchronized(lock) {
            pendingX = (pendingX + x).coerceIn(-cfg.maxBacklog, cfg.maxBacklog)
            pendingY = (pendingY + y).coerceIn(-cfg.maxBacklog, cfg.maxBacklog)
        }
    }

    /**
     * Advances one report period and returns the counts to send now. Motion that does not fit in
     * -127..127, and sub-count fractions, are carried to the next tick.
     */
    public fun tick(): MotionDelta = synchronized(lock) {
        val cfg = config
        val inX = pendingX
        val inY = pendingY
        pendingX = 0f
        pendingY = 0f

        var outX = inX
        var outY = inY
        if (cfg.smoothing > 0f) {
            val alpha = 1f - cfg.smoothing
            smoothX += alpha * (inX - smoothX)
            smoothY += alpha * (inY - smoothY)
            outX = smoothX
            outY = smoothY
            // Once the exponential tail is negligible, pay out all of it now (its sum is
            // smooth / alpha) so the processor can go idle without losing distance.
            if (inX == 0f && abs(smoothX) < SNAP_EPSILON) {
                outX = smoothX / alpha
                smoothX = 0f
            }
            if (inY == 0f && abs(smoothY) < SNAP_EPSILON) {
                outY = smoothY / alpha
                smoothY = 0f
            }
        } else {
            smoothX = 0f
            smoothY = 0f
        }

        remainderX = (remainderX + outX).coerceIn(-cfg.maxBacklog, cfg.maxBacklog)
        remainderY = (remainderY + outY).coerceIn(-cfg.maxBacklog, cfg.maxBacklog)

        val dx = wholeCounts(remainderX)
        val dy = wholeCounts(remainderY)
        remainderX -= dx
        remainderY -= dy

        if (dx == 0 && dy == 0) MotionDelta.ZERO else MotionDelta(dx, dy)
    }

    /**
     * True when another [tick] would produce nothing: no input is pending, the smoothing tail has ended
     * and less than one count is owed. A sub-count fraction is kept for the next movement.
     */
    public val isIdle: Boolean
        get() = synchronized(lock) {
            pendingX == 0f && pendingY == 0f &&
                smoothX == 0f && smoothY == 0f &&
                wholeCounts(remainderX) == 0 && wholeCounts(remainderY) == 0
        }

    /** Drops all pending, filtered and owed motion. */
    public fun reset() {
        synchronized(lock) {
            pendingX = 0f
            pendingY = 0f
            smoothX = 0f
            smoothY = 0f
            remainderX = 0f
            remainderY = 0f
        }
    }

    // Truncates toward zero so the remainder keeps the motion's sign; the epsilon absorbs float
    // error such as 2.9999998 that would otherwise leave a whole count owed forever.
    private fun wholeCounts(v: Float): Int {
        val nudged = if (v > 0f) v + COUNT_EPSILON else v - COUNT_EPSILON
        return nudged.toInt().coerceIn(-MAX_REPORT_DELTA, MAX_REPORT_DELTA)
    }

    private fun applyAxialDeadzone(v: Float, dz: Float): Float = when {
        v > dz -> v - dz
        v < -dz -> v + dz
        else -> 0f
    }

    private fun length(x: Float, y: Float): Float = sqrt(x * x + y * y)

    public companion object {
        /** Largest per-axis value in an 8-bit relative HID report (-128 is avoided on purpose). */
        public const val MAX_REPORT_DELTA: Int = 127
        private const val SNAP_EPSILON = 0.01f
        private const val COUNT_EPSILON = 1e-3f
    }
}
