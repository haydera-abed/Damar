package com.damar.hidcontroller.motion

/** How the deadzone treats a raw input sample. */
public enum class DeadzoneMode {
    /**
     * Each axis separately: |v| <= deadzone becomes 0, larger values are shifted toward zero by the
     * deadzone so the output starts from 0 instead of jumping. Good for gyro/joystick axes.
     */
    AXIAL,

    /** The sample is dropped when its length is <= deadzone; larger samples pass unchanged. */
    RADIAL,

    /**
     * The sample is dropped when its length is <= deadzone; larger samples keep their direction and
     * have their length reduced by the deadzone, so there is no jump at the edge. The default.
     */
    RADIAL_SCALED,
}

/**
 * Pointer motion tuning.
 *
 * The pipeline for each raw sample is: invert -> deadzone -> sensitivity -> accumulate. On every report
 * tick the accumulated motion goes through the smoothing filter, then sub-pixel remainders are carried
 * so that slow motion is never lost to rounding.
 */
public data class MotionConfig(
    /** Multiplier applied to raw X after the deadzone. 0 disables the axis. */
    val sensitivityX: Float = 1.0f,
    /** Multiplier applied to raw Y after the deadzone. 0 disables the axis. */
    val sensitivityY: Float = 1.0f,
    /**
     * Exponential smoothing of per-tick motion: 0 = off (lowest latency), up to [MAX_SMOOTHING].
     * Each tick the output moves `(1 - smoothing)` of the way toward the new input, so higher values
     * hide jitter but add lag. The total distance travelled is preserved.
     */
    val smoothing: Float = 0.0f,
    /** Raw-unit threshold below which a sample is treated as noise. 0 = no deadzone. */
    val deadzone: Float = 0.0f,
    val deadzoneMode: DeadzoneMode = DeadzoneMode.RADIAL_SCALED,
    val invertX: Boolean = false,
    val invertY: Boolean = false,
    /**
     * Upper bound (in output counts per axis) on motion waiting to be sent. Each report carries at most
     * 127 counts per axis; anything beyond this backlog is discarded so that a burst of input cannot
     * keep the cursor drifting long after the hand stopped.
     */
    val maxBacklog: Float = 1024f,
) {
    init {
        require(sensitivityX.isFinite() && sensitivityX >= 0f) { "sensitivityX must be finite and >= 0" }
        require(sensitivityY.isFinite() && sensitivityY >= 0f) { "sensitivityY must be finite and >= 0" }
        require(smoothing in 0f..MAX_SMOOTHING) { "smoothing must be in 0..$MAX_SMOOTHING, was $smoothing" }
        require(deadzone.isFinite() && deadzone >= 0f) { "deadzone must be finite and >= 0" }
        require(maxBacklog.isFinite() && maxBacklog >= MotionProcessor.MAX_REPORT_DELTA) {
            "maxBacklog must be >= ${MotionProcessor.MAX_REPORT_DELTA}"
        }
    }

    public companion object {
        public const val MAX_SMOOTHING: Float = 0.95f
    }
}
