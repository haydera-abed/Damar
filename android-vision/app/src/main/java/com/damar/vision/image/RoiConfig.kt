package com.damar.vision.image

/**
 * The centered region of interest that is cut out of every frame before inference.
 *
 * @param outputSize side of the square bitmap handed to the detector. Match it to the model input
 *   (320 or 416 for small YOLO models) so the detector never has to resize.
 * @param cropSize side of the square taken from the source frame, in source pixels. Equal to
 *   [outputSize] means a 1:1 crop with no scaling (fastest, narrowest field of view); larger values
 *   see more of the frame and are downscaled to [outputSize]. Zero or negative means "same as
 *   [outputSize]". Always clamped to the frame's shorter side.
 */
data class RoiConfig(
    val outputSize: Int = 320,
    val cropSize: Int = 0,
) {
    init {
        require(outputSize in 32..2048) { "outputSize must be in 32..2048, was $outputSize" }
    }

    fun effectiveCropSize(frameWidth: Int, frameHeight: Int): Int {
        val wanted = if (cropSize > 0) cropSize else outputSize
        return minOf(wanted, frameWidth, frameHeight)
    }
}
