package com.damar.vision.source

import android.content.Context
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbManager
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.Surface
import com.damar.vision.image.RoiConfig
import com.damar.vision.image.RoiCropper
import com.damar.vision.util.FpsMeter
import com.herohan.uvcapp.CameraException
import com.herohan.uvcapp.CameraHelper
import com.herohan.uvcapp.ICameraHelper
import com.serenegiant.usb.IFrameCallback
import com.serenegiant.usb.Size
import com.serenegiant.usb.UVCCamera
import com.serenegiant.usb.UVCParam
import com.serenegiant.utils.UVCUtils
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.nio.ByteBuffer
import kotlin.math.abs

/**
 * A USB Video Class device: an HDMI-to-USB capture card (MS2109/MS2130 and similar) or a webcam, read
 * through UVCAndroid (libusb + libuvc, no root needed).
 *
 * Mode selection prefers MJPEG, because uncompressed YUY2 at 1080p60 needs about 250 MB/s and most
 * cards only offer it at low resolution or frame rate. Among MJPEG modes it picks the one closest to
 * [preferredHeight] that reaches [targetFps]. The library decodes to RGBX in native code and the
 * frame callback crops the ROI straight out of that buffer.
 *
 * All public methods may be called from any thread; work is moved to the main thread, which is where
 * UVCAndroid expects to be driven from and where its callbacks arrive.
 */
class UvcCaptureSource(
    context: Context,
    roiConfig: RoiConfig = RoiConfig(),
    private val preferredHeight: Int = 1080,
    private val targetFps: Int = 60,
) : FrameSource {

    override val type = SourceType.UVC

    private val appContext = context.applicationContext
    private val usbManager = appContext.getSystemService(Context.USB_SERVICE) as UsbManager
    private val main = Handler(Looper.getMainLooper())
    private val cropper = RoiCropper(roiConfig)
    private val fpsMeter = FpsMeter()

    init {
        // Give the library its context directly; otherwise it finds one through hidden-API reflection.
        UVCUtils.init(appContext)
    }

    private val _state = MutableStateFlow<SourceState>(SourceState.Idle)
    override val state: StateFlow<SourceState> = _state.asStateFlow()

    /** The mode in use, readable from any thread. */
    @Volatile var activeSize: Size? = null
        private set

    @Volatile private var consumer: FrameConsumer? = null

    // Main-thread state.
    private var helper: ICameraHelper? = null
    private var device: UsbDevice? = null
    private var requestedDevice: UsbDevice? = null
    private var previewTarget: PreviewTarget.PlainSurface? = null
    private var attachedSurface: Surface? = null
    private var description = ""
    private var released = false

    /** Measured delivery rate, frames per second. */
    val measuredFps: Float get() = fpsMeter.fps

    /**
     * Choose which device to open on the next [start]. Null means "the first UVC device on the bus".
     * Restarts the stream when it is running on a different device.
     */
    fun selectDevice(device: UsbDevice?) {
        main.post {
            requestedDevice = device
            val c = consumer ?: return@post
            if (device != null && device.deviceName != this.device?.deviceName) {
                closeOnMain(SourceState.Starting)
                startOnMain(c)
            }
        }
    }

    override fun start(consumer: FrameConsumer) {
        main.post { startOnMain(consumer) }
    }

    override fun stop() {
        main.post { closeOnMain(SourceState.Idle) }
    }

    override fun updateRoi(config: RoiConfig) {
        cropper.config = config
    }

    override fun setPreviewTarget(target: PreviewTarget?): Boolean {
        if (target != null && target !is PreviewTarget.PlainSurface) return false
        main.post {
            previewTarget = target as PreviewTarget.PlainSurface?
            syncPreviewSurface()
        }
        return true
    }

    override fun release() {
        main.post {
            closeOnMain(SourceState.Idle)
            released = true
            // Frame callbacks have stopped once the camera is closed; the pool can go.
            cropper.release()
        }
    }

    private fun startOnMain(consumer: FrameConsumer) {
        if (released) return
        this.consumer = consumer
        val target = requestedDevice?.takeIf { wanted ->
            usbManager.deviceList.values.any { it.deviceName == wanted.deviceName }
        } ?: usbManager.deviceList.values
            .filter(UvcDeviceMonitor::isUvcDevice)
            .minByOrNull { it.deviceId }

        if (target == null) {
            _state.value = SourceState.Unavailable("No USB capture card connected")
            return
        }
        if (helper != null && device?.deviceName == target.deviceName) return

        closeCamera()
        _state.value = SourceState.Starting
        device = target
        description = UvcDeviceMonitor.describe(target)
        val h = CameraHelper()
        helper = h
        h.setStateCallback(StateCallback(h))
        // Asks the user for USB permission when needed, then opens the device -> onDeviceOpen.
        h.selectDevice(target)
    }

    private inner class StateCallback(private val owner: ICameraHelper) : ICameraHelper.StateCallback {
        private fun current() = helper === owner

        override fun onAttach(device: UsbDevice) = Unit

        override fun onDeviceOpen(device: UsbDevice, isFirstOpen: Boolean) {
            if (!current()) return
            val size = chooseSize(owner.supportedSizeList.orEmpty())
            if (size == null) {
                _state.value = SourceState.Error("$description reports no usable video mode")
                closeCamera()
                return
            }
            activeSize = size
            Log.i(TAG, "Opening $description at ${size.width}x${size.height} @ ${size.fps} " +
                "(${if (size.type == UVCCamera.UVC_VS_FRAME_MJPEG) "MJPEG" else "YUY2"})")
            owner.openCamera(UVCParam(size, 0))
        }

        override fun onCameraOpen(device: UsbDevice) {
            if (!current()) return
            owner.startPreview()
            // The library may have adjusted the mode; trust what it reports.
            owner.previewSize?.let { activeSize = it }
            owner.setFrameCallback(frameCallback, UVCCamera.PIXEL_FORMAT_RGBX)
            fpsMeter.reset()
            syncPreviewSurface()
        }

        override fun onCameraClose(device: UsbDevice) {
            if (!current()) return
            attachedSurface = null
        }

        override fun onDeviceClose(device: UsbDevice) = Unit

        override fun onDetach(device: UsbDevice) {
            if (!current() || device.deviceName != this@UvcCaptureSource.device?.deviceName) return
            closeOnMain(SourceState.Unavailable("Capture card disconnected"))
        }

        override fun onCancel(device: UsbDevice) {
            if (!current()) return
            closeOnMain(SourceState.Unavailable("USB permission denied for $description"))
        }

        override fun onError(device: UsbDevice, e: CameraException) {
            if (!current()) return
            Log.e(TAG, "UVC error on $description", e)
            // Keep the consumer so selectDevice() or a later start() can retry.
            closeCamera()
            _state.value = SourceState.Error("$description: ${e.message}", e)
        }
    }

    /** Called by the native capture thread for every decoded frame. */
    private val frameCallback = IFrameCallback { buffer -> onFrame(buffer) }

    private fun onFrame(buffer: ByteBuffer) {
        val consumer = consumer ?: return
        val size = activeSize ?: return
        val width = size.width
        val height = size.height
        val rowStride = width * 4
        if (buffer.capacity() < rowStride * height) return

        val result = try {
            cropper.crop(buffer, width, height, rowStride, rotationDegrees = 0)
        } catch (t: Throwable) {
            Log.e(TAG, "ROI crop failed", t)
            null
        } ?: return

        fpsMeter.tick()
        val current = _state.value
        if (current !is SourceState.Streaming || current.info.width != width || current.info.height != height) {
            _state.value = SourceState.Streaming(
                StreamInfo(width, height, size.fps, "$description ${width}x$height @ ${size.fps} fps"),
            )
        }
        consumer.onFrame(
            Frame(
                pooled = result.bitmap,
                timestampNanos = System.nanoTime(),
                sourceWidth = result.sourceWidth,
                sourceHeight = result.sourceHeight,
                roiInSource = result.roiInSource,
                sourceType = type,
            ),
        )
    }

    private fun syncPreviewSurface() {
        val h = helper ?: return
        if (!h.isCameraOpened) return
        val wanted = previewTarget?.surface?.takeIf { it.isValid }
        if (wanted === attachedSurface) return
        attachedSurface?.let { h.removeSurface(it) }
        attachedSurface = null
        if (wanted != null) {
            h.addSurface(wanted, false)
            attachedSurface = wanted
        }
    }

    private fun closeOnMain(newState: SourceState) {
        consumer = null
        closeCamera()
        _state.value = newState
    }

    private fun closeCamera() {
        val h = helper ?: return
        helper = null
        try {
            h.setFrameCallback(null, UVCCamera.PIXEL_FORMAT_RGBX)
            attachedSurface?.let { h.removeSurface(it) }
            if (h.isCameraOpened) {
                h.stopPreview()
                h.closeCamera()
            }
        } catch (t: Throwable) {
            Log.w(TAG, "Error while closing $description", t)
        } finally {
            attachedSurface = null
            activeSize = null
            device = null
            h.release()
        }
    }

    /**
     * Picks the video mode. Score, best first: reaches [targetFps]; MJPEG over YUY2; height closest to
     * [preferredHeight]; higher frame rate.
     */
    internal fun chooseSize(sizes: List<Size>): Size? {
        val candidates = sizes.flatMap { s ->
            val rates = s.fpsList?.takeIf { it.isNotEmpty() } ?: listOf(s.fps)
            rates.filter { it > 0 }.map { fps -> s to fps }
        }
        if (candidates.isEmpty()) return null
        val best = candidates.minWithOrNull(
            compareBy<Pair<Size, Int>> { (_, fps) -> if (fps >= targetFps) 0 else 1 }
                .thenBy { (s, _) -> if (s.type == UVCCamera.UVC_VS_FRAME_MJPEG) 0 else 1 }
                .thenBy { (s, _) -> abs(s.height - preferredHeight) }
                .thenByDescending { (_, fps) -> minOf(fps, targetFps) }
                .thenBy { (_, fps) -> fps },
        ) ?: return null
        val (size, fps) = best
        return size.clone().apply { this.fps = fps }
    }

    private companion object {
        const val TAG = "UvcCaptureSource"
    }
}
