package com.damar.vision.pipeline

import android.graphics.Rect
import android.util.Log
import com.damar.vision.detector.Accelerator
import com.damar.vision.detector.DetectionOutput
import com.damar.vision.detector.DetectorOptions
import com.damar.vision.detector.ModelRepository
import com.damar.vision.detector.ModelSpec
import com.damar.vision.detector.YoloDetector
import com.damar.vision.source.Frame
import com.damar.vision.source.FrameConsumer
import com.damar.vision.source.SourceType
import com.damar.vision.util.Ema
import com.damar.vision.util.FpsMeter
import com.damar.vision.util.namedThreadExecutor
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicLong
import java.util.concurrent.atomic.AtomicReference

/** Where the detector is. */
sealed interface ModelState {
    data object None : ModelState
    data class Loading(val spec: ModelSpec) : ModelState
    data class Ready(
        val spec: ModelSpec,
        val accelerator: Accelerator,
        val inputWidth: Int,
        val inputHeight: Int,
        val numClasses: Int,
        val labels: List<String>,
    ) : ModelState
    data class Failed(val spec: ModelSpec, val message: String) : ModelState
}

/** One processed frame: what was seen, where the ROI was, and how long it took. */
data class PipelineResult(
    val output: DetectionOutput,
    val sourceType: SourceType,
    val sourceWidth: Int,
    val sourceHeight: Int,
    /** ROI position in the display-oriented source frame; detections are relative to its top-left. */
    val roiInSource: Rect,
    val frameTimestampNanos: Long,
    /** Capture to result, in milliseconds. */
    val latencyMs: Float,
)

/** Rolling numbers for the HUD. */
data class PipelineStats(
    val processedFps: Float = 0f,
    val inferenceMs: Float = 0f,
    val totalMs: Float = 0f,
    val latencyMs: Float = 0f,
    val droppedFrames: Long = 0,
)

/**
 * Connects a frame source to the detector.
 *
 * Capture threads call [onFrame]; the newest frame goes into a one-slot mailbox and any frame still
 * waiting there is dropped, so latency never grows when inference is slower than capture. One
 * dedicated thread owns the [YoloDetector] (as the GPU delegate requires) and runs everything model-
 * related:
