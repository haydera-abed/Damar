package com.damar.vision.detector

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Paint
import android.os.Build
import android.util.Log
import org.tensorflow.lite.DataType
import org.tensorflow.lite.Delegate
import org.tensorflow.lite.Interpreter
import org.tensorflow.lite.gpu.CompatibilityList
import org.tensorflow.lite.gpu.GpuDelegate
import org.tensorflow.lite.gpu.GpuDelegateFactory
import org.tensorflow.lite.nnapi.NnApiDelegate
import java.io.Closeable
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.min
import kotlin.math.roundToInt

/** Hardware to run the model on. */
enum class Accelerator(val label: String) {
    /** GPU, then NNAPI, then CPU: the first that loads the model and survives a warm-up run. */
    AUTO("Auto"),
    GPU("GPU"),
    NNAPI("NNAPI"),
    CPU("CPU (XNNPACK)"),
}

/** Settings fixed when a detector is created. */
data class DetectorOptions(
    val accelerator: Accelerator = Accelerator.AUTO,
    /** CPU threads, used by the CPU path and by ops a delegate cannot take. */
    val numThreads: Int = 4,
    val outputFormat: YoloOutputFormat = YoloOutputFormat.AUTO,
    val maxDetections: Int = 100,
)

/**
 * A YOLO object detector on LiteRT (TensorFlow Lite).
 *
 * Accepts float32, float16-weights, int8 and uint8 models in NHWC or NCHW input layout, and the output
 * layouts handled by [YoloOutputDecoder]. Images of a different size from the model input are
 * letterboxed (aspect kept, grey padding), and detections are mapped back into the input image's
 * pixels.
 *
 * **Threading:** a detector is confined to the thread that created it. The GPU delegate's OpenGL
 * backend binds its context to that thread, so [create], [detect] and [close] must all run on the same
 * thread. [confidenceThreshold], [iouThreshold] and [classAgnosticNms] may be set from any thread.
 */
class YoloDetector private constructor(
    val spec: ModelSpec,
    val labels: List<String>,
    /** The accelerator actually in use, after AUTO resolution and fallbacks. */
    val accelerator: Accelerator,
    private val interpreter: Interpreter,
    private val delegate: Delegate?,
    /** Held so the memory-mapped model outlives the interpreter that reads it. */
    @Suppress("unused") private val modelBuffer: ByteBuffer,
    options: DetectorOptions,
) : Closeable {

    @Volatile var confidenceThreshold: Float = 0.35f
    @Volatile var iouThreshold: Float = 0.45f
    @Volatile var classAgnosticNms: Boolean = false

    /**
     * Classes to report. Index = class id; null (the default) enables every class. Applied before NMS,
     * so a disabled class can never suppress an enabled one.
     */
    @Volatile var enabledClasses: BooleanArray? = null

    val inputWidth: Int
    val inputHeight: Int
    private val inputIsNchw: Boolean
    private val inputType: DataType
    private val inputBuffer: ByteBuffer
    /** Maps an 8-bit channel value straight to what the input tensor expects. */
    private val floatLut = FloatArray(256)
    private val byteLut = ByteArray(256)

    private val outputIndex: Int
    private val outputType: DataType
    private val outputScale: Float
    private val outputZeroPoint: Int
    private val outputBuffers: Map<Int, ByteBuffer>
    private val outputFloats: FloatArray

    private val decoder: YoloOutputDecoder
    private val candidates = Candidates()
    private val nms = Nms(maxDetections = options.maxDetections)

    private var pixels = IntArray(0)
    private var floatScratch = FloatArray(0)
    private var byteScratch = ByteArray(0)
    private var letterboxBitmap: Bitmap? = null
    private val letterboxMatrix = Matrix()
    private val letterboxPaint = Paint(Paint.FILTER_BITMAP_FLAG)

    private var closed = false

    init {
        val input = interpreter.getInputTensor(0)
        val inShape = input.shape()
        require(inShape.size == 4 && inShape[0] == 1) {
            "Expected a [1, H, W, 3] or [1, 3, H, W] input, got ${inShape.contentToString()}"
        }
        inputIsNchw = inShape[1] == 3 && inShape[3] != 3
        inputHeight = if (inputIsNchw) inShape[2] else inShape[1]
        inputWidth = if (inputIsNchw) inShape[3] else inShape[2]
        inputType = input.dataType()

        val inQ = input.quantizationParams()
        for (v in 0..255) {
            val normalized = v / 255f
            floatLut[v] = normalized
            byteLut[v] = when (inputType) {
                DataType.UINT8 -> quantize(normalized, inQ.scale, inQ.zeroPoint, 0, 255, raw = v)
                DataType.INT8 -> quantize(normalized, inQ.scale, inQ.zeroPoint, -128, 127, raw = v - 128)
                else -> 0
            }.toByte()
        }
        require(inputType in SUPPORTED_TYPES) { "Unsupported input type $inputType" }
        inputBuffer = ByteBuffer.allocateDirect(input.numBytes()).order(ByteOrder.nativeOrder())

        // The detection tensor is the largest rank-3 output; some exports add small auxiliary outputs.
        outputIndex = (0 until interpreter.outputTensorCount)
            .filter { interpreter.getOutputTensor(it).shape().size in 2..3 }
            .maxByOrNull { interpreter.getOutputTensor(it).numElements() }
            ?: error("Model has no [1, C, N] detection output")
        val output = interpreter.getOutputTensor(outputIndex)
        outputType = output.dataType()
        require(outputType in SUPPORTED_TYPES) { "Unsupported output type $outputType" }
        outputScale = output.quantizationParams().scale
        outputZeroPoint = output.quantizationParams().zeroPoint
        outputBuffers = (0 until interpreter.outputTensorCount).associateWith {
            ByteBuffer.allocateDirect(interpreter.getOutputTensor(it).numBytes()).order(ByteOrder.nativeOrder())
        }
        outputFloats = FloatArray(output.numElements())
        decoder = YoloOutputDecoder(output.shape(), labels.size, options.outputFormat)
        Log.i(TAG, "${spec.name}: input ${inputWidth}x$inputHeight ${if (inputIsNchw) "NCHW" else "NHWC"} " +
            "$inputType, output ${output.shape().contentToString()} $outputType -> $decoder, on ${accelerator.label}")
    }

    /** Number of classes the model predicts. */
    val numClasses: Int get() = decoder.numClasses

    /**
     * Runs detection on [image] (any size; ROI bitmaps that already match the input size skip resizing).
     * Coordinates in the result are pixels of [image].
     */
    fun detect(image: Bitmap): DetectionOutput {
        check(!closed) { "Detector is closed" }
        val t0 = System.nanoTime()

        val (scale, padX, padY) = fillInput(image)
        val t1 = System.nanoTime()

        inputBuffer.rewind()
        outputBuffers.values.forEach { it.clear() }
        if (outputBuffers.size == 1) {
            interpreter.run(inputBuffer, outputBuffers.getValue(outputIndex))
        } else {
            interpreter.runForMultipleInputsOutputs(arrayOf(inputBuffer), outputBuffers)
        }
        val t2 = System.nanoTime()

        readOutput()
        decoder.decode(outputFloats, inputWidth, inputHeight, confidenceThreshold, candidates)
        enabledClasses?.let(candidates::retainClasses)
        nms.iouThreshold = iouThreshold
        nms.classAgnostic = classAgnosticNms
        val keep = nms.run(candidates)

        val w = image.width.toFloat()
        val h = image.height.toFloat()
        val kpStride = candidates.kpStride
        val detections = ArrayList<Detection>(keep.size)
        for (i in keep) {
            val left = ((candidates.x1[i] - padX) / scale).coerceIn(0f, w)
            val top = ((candidates.y1[i] - padY) / scale).coerceIn(0f, h)
            val right = ((candidates.x2[i] - padX) / scale).coerceIn(0f, w)
            val bottom = ((candidates.y2[i] - padY) / scale).coerceIn(0f, h)
            if (right - left < 1f || bottom - top < 1f) continue
            val cls = candidates.classId[i]
            // Scale keypoints from model-input coords to image-bitmap coords
            val kp: FloatArray? = if (kpStride > 0) {
                val base = i * kpStride
                FloatArray(kpStride) { j ->
                    val raw = candidates.kp[base + j]
                    when (j % 3) {
                        0 -> ((raw - padX) / scale).coerceIn(0f, w)  // x
                        1 -> ((raw - padY) / scale).coerceIn(0f, h)  // y
                        else -> raw                                   // confidence
                    }
                }
            } else null
            detections += Detection(cls, labelFor(cls), candidates.score[i], left, top, right, bottom, kp)
        }
        val cx = w / 2f
        val cy = h / 2f
        detections.sortBy { d ->
            val dx = d.centerX - cx
            val dy = d.centerY - cy
            dx * dx + dy * dy
        }
        val t3 = System.nanoTime()

        return DetectionOutput(
            detections = detections,
            imageWidth = image.width,
            imageHeight = image.height,
            preprocessMs = (t1 - t0) / 1e6f,
            inferenceMs = (t2 - t1) / 1e6f,
            postprocessMs = (t3 - t2) / 1e6f,
        )
    }

    fun labelFor(classId: Int): String = labels.getOrNull(classId) ?: "class $classId"

    override fun close() {
        if (closed) return
        closed = true
        interpreter.close()
        (delegate as? Closeable)?.close()
        letterboxBitmap?.recycle()
        letterboxBitmap = null
    }

    /** Writes [image] into the input tensor; returns the letterbox scale and padding. */
    private fun fillInput(image: Bitmap): Triple<Float, Float, Float> {
        val src: Bitmap
        val scale: Float
        val padX: Float
        val padY: Float
        if (image.width == inputWidth && image.height == inputHeight && image.config == Bitmap.Config.ARGB_8888) {
            src = image
            scale = 1f
            padX = 0f
            padY = 0f
        } else {
            scale = min(inputWidth.toFloat() / image.width, inputHeight.toFloat() / image.height)
            val drawnW = image.width * scale
            val drawnH = image.height * scale
            padX = (inputWidth - drawnW) / 2f
            padY = (inputHeight - drawnH) / 2f
            val lb = letterboxBitmap ?: Bitmap.createBitmap(inputWidth, inputHeight, Bitmap.Config.ARGB_8888)
                .also { letterboxBitmap = it }
            val canvas = Canvas(lb)
            canvas.drawColor(LETTERBOX_GREY)
            letterboxMatrix.setScale(scale, scale)
            letterboxMatrix.postTranslate(padX, padY)
            canvas.drawBitmap(image, letterboxMatrix, letterboxPaint)
            src = lb
        }

        val count = inputWidth * inputHeight
        if (pixels.size != count) pixels = IntArray(count)
        src.getPixels(pixels, 0, inputWidth, 0, 0, inputWidth, inputHeight)

        inputBuffer.clear()
        when (inputType) {
            DataType.FLOAT32 -> writeFloatInput(count)
            else -> writeByteInput(count)
        }
        inputBuffer.flip()
        return Triple(scale, padX, padY)
    }

    private fun writeFloatInput(count: Int) {
        val fb = inputBuffer.asFloatBuffer()
        val lut = floatLut
        if (floatScratch.size != count * 3) floatScratch = FloatArray(count * 3)
        val tmp = floatScratch
        if (!inputIsNchw) {
            var j = 0
            for (p in pixels) {
                tmp[j++] = lut[(p shr 16) and 0xFF]
                tmp[j++] = lut[(p shr 8) and 0xFF]
                tmp[j++] = lut[p and 0xFF]
            }
        } else {
            for (i in 0 until count) {
                val p = pixels[i]
                tmp[i] = lut[(p shr 16) and 0xFF]
                tmp[count + i] = lut[(p shr 8) and 0xFF]
                tmp[2 * count + i] = lut[p and 0xFF]
            }
        }
        fb.put(tmp)
        inputBuffer.position(count * 3 * 4)
    }

    private fun writeByteInput(count: Int) {
        val lut = byteLut
        if (byteScratch.size != count * 3) byteScratch = ByteArray(count * 3)
        val tmp = byteScratch
        if (!inputIsNchw) {
            var j = 0
            for (p in pixels) {
                tmp[j++] = lut[(p shr 16) and 0xFF]
                tmp[j++] = lut[(p shr 8) and 0xFF]
                tmp[j++] = lut[p and 0xFF]
            }
        } else {
            for (i in 0 until count) {
                val p = pixels[i]
                tmp[i] = lut[(p shr 16) and 0xFF]
                tmp[count + i] = lut[(p shr 8) and 0xFF]
                tmp[2 * count + i] = lut[p and 0xFF]
            }
        }
        inputBuffer.put(tmp)
    }

    private fun readOutput() {
        val buf = outputBuffers.getValue(outputIndex)
        buf.rewind()
        when (outputType) {
            DataType.FLOAT32 -> buf.asFloatBuffer().get(outputFloats)
            DataType.UINT8 -> for (i in outputFloats.indices) {
                outputFloats[i] = ((buf.get(i).toInt() and 0xFF) - outputZeroPoint) * outputScale
            }
            DataType.INT8 -> for (i in outputFloats.indices) {
                outputFloats[i] = (buf.get(i).toInt() - outputZeroPoint) * outputScale
            }
            else -> error("Unsupported output type $outputType")
        }
    }

    private fun quantize(normalized: Float, scale: Float, zeroPoint: Int, lo: Int, hi: Int, raw: Int): Int =
        if (scale == 0f) raw else (normalized / scale + zeroPoint).roundToInt().coerceIn(lo, hi)

    companion object {
        private const val TAG = "YoloDetector"
        private val LETTERBOX_GREY = Color.rgb(114, 114, 114)
        private val SUPPORTED_TYPES = setOf(DataType.FLOAT32, DataType.UINT8, DataType.INT8)

        /**
         * Loads [spec] and builds an interpreter on the requested accelerator, falling back down the
         * AUTO chain when [DetectorOptions.accelerator] is AUTO. Call on the thread that will run
         * [detect]. Throws when no accelerator can run the model.
         */
        fun create(repository: ModelRepository, spec: ModelSpec, options: DetectorOptions = DetectorOptions()): YoloDetector {
            val buffer = repository.map(spec)
            val labels = repository.readSidecarLabels(spec) ?: ModelMetadata.readLabels(buffer)

            val chain = when (options.accelerator) {
                Accelerator.AUTO -> listOf(Accelerator.GPU, Accelerator.NNAPI, Accelerator.CPU)
                else -> listOf(options.accelerator)
            }
            var lastError: Throwable? = null
            for (acc in chain) {
                if (acc == Accelerator.NNAPI && Build.VERSION.SDK_INT < Build.VERSION_CODES.P) continue
                var delegate: Delegate? = null
                var interpreter: Interpreter? = null
                try {
                    delegate = createDelegate(acc) ?: continue
                    val interpreterOptions = Interpreter.Options().setNumThreads(options.numThreads)
                    if (delegate === CPU_MARKER) {
                        interpreterOptions.setUseXNNPACK(true)
                        delegate = null
                    } else {
                        interpreterOptions.addDelegate(delegate)
                    }
                    interpreter = Interpreter(buffer, interpreterOptions)
                    val detector = YoloDetector(spec, labels, acc, interpreter, delegate, buffer, options)
                    // Some drivers accept the graph and then fail on the first run; find out now.
                    detector.warmUp()
                    return detector
                } catch (t: Throwable) {
                    if (acc == Accelerator.GPU) {
                        Log.e(TAG, "GPU delegate FAILED for ${spec.name} — model likely has unsupported ops " +
                            "(check compat with tflite-gpu; onnx2tf models often fall back). " +
                            "Trying next accelerator.", t)
                    } else {
                        Log.w(TAG, "${spec.name} failed on ${acc.label}: ${t.message}")
                    }
                    lastError = t
                    interpreter?.close()
                    (delegate as? Closeable)?.close()
                }
            }
            throw IllegalStateException(
                "Cannot run ${spec.name} on ${options.accelerator.label}: ${lastError?.message}", lastError,
            )
        }

        /** A sentinel meaning "no delegate, use the built-in XNNPACK CPU path". */
        private val CPU_MARKER = object : Delegate {
            override fun getNativeHandle(): Long = 0L
        }

        private fun createDelegate(acc: Accelerator): Delegate? = when (acc) {
            Accelerator.GPU -> CompatibilityList().use { compat ->
                if (!compat.isDelegateSupportedOnThisDevice) {
                    Log.i(TAG, "GPU delegate is not supported on this device")
                    null
                } else {
                    val opts = compat.bestOptionsForThisDevice
                        .setPrecisionLossAllowed(true) // fp16 math: about 2x faster, negligible accuracy cost
                        .setQuantizedModelsAllowed(true)
                        .setInferencePreference(GpuDelegateFactory.Options.INFERENCE_PREFERENCE_SUSTAINED_SPEED)
                    GpuDelegate(opts)
                }
            }
            Accelerator.NNAPI -> NnApiDelegate(
                NnApiDelegate.Options()
                    .setExecutionPreference(NnApiDelegate.Options.EXECUTION_PREFERENCE_SUSTAINED_SPEED)
                    .setAllowFp16(true)
                    // Without this NNAPI may quietly run on its slow reference CPU implementation.
                    .setUseNnapiCpu(false),
            )
            Accelerator.CPU -> CPU_MARKER
            Accelerator.AUTO -> error("AUTO is resolved by the caller")
        }
    }

    private fun warmUp() {
        inputBuffer.clear()
        inputBuffer.put(ByteArray(inputBuffer.remaining()))
        inputBuffer.flip()
        outputBuffers.values.forEach { it.clear() }
        if (outputBuffers.size == 1) {
            interpreter.run(inputBuffer, outputBuffers.getValue(outputIndex))
        } else {
            interpreter.runForMultipleInputsOutputs(arrayOf(inputBuffer), outputBuffers)
        }
    }
}
