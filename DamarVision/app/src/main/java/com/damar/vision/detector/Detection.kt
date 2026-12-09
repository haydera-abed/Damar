package com.damar.vision.detector

/**
 * One detected object. Coordinates are pixels in the ROI bitmap that was passed to
 * [YoloDetector.detect] (left/top inclusive, right/bottom exclusive).
 */
data class Detection(
    val classId: Int,
    val label: String,
    val score: Float,
    val left: Float,
    val top: Float,
    val right: Float,
    val bottom: Float,
    /**
     * YOLOv8-pose keypoints: FloatArray of size numKeypoints*3.
     * Each group of 3 is [x, y, confidence] in ROI-bitmap pixels.
     * Null for regular detection models.
     */
    val keypoints: FloatArray? = null,
) {
    val width: Float get() = right - left
    val height: Float get() = bottom - top
    val centerX: Float get() = (left + right) / 2f
    val centerY: Float get() = (top + bottom) / 2f
}

/** Everything one [YoloDetector.detect] call produced, with timings in milliseconds. */
data class DetectionOutput(
    /** Sorted by distance from the ROI center, nearest first. */
    val detections: List<Detection>,
    /** Side lengths of the image the detections refer to (the ROI bitmap). */
    val imageWidth: Int,
    val imageHeight: Int,
    val preprocessMs: Float,
    val inferenceMs: Float,
    val postprocessMs: Float,
) {
    /** The detection nearest the ROI center, or null when nothing was found. */
    val primary: Detection? get() = detections.firstOrNull()

    val totalMs: Float get() = preprocessMs + inferenceMs + postprocessMs

    companion object {
        fun empty(width: Int, height: Int) = DetectionOutput(emptyList(), width, height, 0f, 0f, 0f)
    }
}
