package com.damar.vision.source

import android.graphics.Bitmap
import android.graphics.Rect
import android.view.Surface
import androidx.camera.core.Preview
import com.damar.vision.image.PooledBitmap
import kotlinx.coroutines.flow.StateFlow

/** Where frames come from. */
enum class SourceType(val label: String) {
    CAMERA("Internal camera"),
    UVC("USB capture card"),
    PC_STREAM("PC stream"),
}

/** Lifecycle of a [FrameSource]. */
sealed interface SourceState {
    data object Idle : SourceState
    data object Starting : SourceState
    /** Frames are flowing. [info] describes the negotiated stream. */
    data class Streaming(val info: StreamInfo) : SourceState
    /**
     * The source cannot run right now, e.g. no USB device or the camera permission is missing.
     * [needsPermission] is true when granting a runtime permission would fix it.
     */
    data class Unavailable(val reason: String, val needsPermission: Boolean = false) : SourceState
    data class Error(val message: String, val cause: Throwable? = null) : SourceState
}

/**
 * The stream a source actually negotiated, which can differ from what was asked for.
 *
 * [width] and [height] are in display orientation (after rotation), which is the coordinate space of
 * [Frame.roiInSource].
 */
data class StreamInfo(
    val width: Int,
    val height: Int,
    val targetFps: Int,
    val description: String,
)

/**
 * One ROI frame, ready for inference.
 *
 * The bitmap is borrowed from a pool and is recycled as soon as the frame is closed, so a consumer must
 * call [close] exactly once and must not keep a reference to [bitmap] afterwards. Frames are handed
 * from the capture thread to the inference thread, so ownership moves with the object; whoever holds
 * the frame last closes it.
 */
class Frame internal constructor(
    private val pooled: PooledBitmap?,
    /** Capture time in [System.nanoTime] units. */
    val timestampNanos: Long,
    /** Full frame size in display orientation. */
    val sourceWidth: Int,
    val sourceHeight: Int,
    /** The area of the full frame that [bitmap] shows, in display-orientation pixels. */
    val roiInSource: Rect,
    val sourceType: SourceType,
    private val ownedBitmap: Bitmap? = null,
) : AutoCloseable {

    private var closed = false

    /** The ROI, already rotated upright, in ARGB_8888. Square, [RoiConfig.outputSize] on each side. */
    val bitmap: Bitmap
        get() {
            check(!closed) { "Frame already closed" }
            return pooled?.bitmap ?: checkNotNull(ownedBitmap)
        }

    override fun close() {
        if (closed) return
        closed = true
        pooled?.release()
        ownedBitmap?.recycle()
    }
}

/** Receives frames on the source's capture thread. It must return quickly and take ownership of the frame. */
fun interface FrameConsumer {
    fun onFrame(frame: Frame)
}

/** What a source can draw its live preview into. */
sealed interface PreviewTarget {
    /** A CameraX `PreviewView` provider; only [CameraXSource] can use it. */
    data class CameraXSurfaceProvider(val provider: Preview.SurfaceProvider) : PreviewTarget

    /** A plain surface (SurfaceView or TextureView); used by [UvcCaptureSource] and [PcStreamSource]. */
    data class PlainSurface(val surface: Surface, val width: Int, val height: Int) : PreviewTarget
}

/**
 * A video input that turns its native frames into centered, upright ROI bitmaps.
 *
 * Implementations deliver frames on their own background thread and drop frames rather than queue
 * them: if the consumer is busy, the newest frame wins.
 */
interface FrameSource {
    val type: SourceType
    val state: StateFlow<SourceState>

    /** Frames per second actually delivered over the last second. */
    val measuredFps: Float

    /** Begin capture. Safe to call again after [stop]. */
    fun start(consumer: FrameConsumer)

    /** Stop capture and free the device so another source (or another app) can open it. */
    fun stop()

    /** Change the ROI while streaming; takes effect on the next frame. */
    fun updateRoi(config: com.damar.vision.image.RoiConfig)

    /**
     * Attach or detach (null) the live preview. Returns false when this source cannot draw into the
     * given kind of target.
     */
    fun setPreviewTarget(target: PreviewTarget?): Boolean

    /** Release everything; the source cannot be started again. */
    fun release()
}
