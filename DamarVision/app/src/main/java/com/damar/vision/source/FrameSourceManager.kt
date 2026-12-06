package com.damar.vision.source

import android.content.Context
import android.hardware.usb.UsbDevice
import androidx.annotation.MainThread
import androidx.camera.core.CameraSelector
import androidx.lifecycle.LifecycleOwner
import com.damar.vision.image.RoiConfig
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.launchIn
import kotlinx.coroutines.flow.onEach
import kotlinx.coroutines.flow.stateIn

/**
 * Owns all inputs and keeps exactly one of them running, feeding [consumer].
 */
class FrameSourceManager(
    context: Context,
    lifecycleOwner: LifecycleOwner,
    private val scope: CoroutineScope,
    private val consumer: FrameConsumer,
    initialRoi: RoiConfig = RoiConfig(),
) {
    val usbMonitor = UvcDeviceMonitor(context)
    val camera = CameraXSource(context, lifecycleOwner, initialRoi)
    val uvc = UvcCaptureSource(context, initialRoi)
    val pcStream = PcStreamSource(initialRoi)

    private val _active = MutableStateFlow<SourceType?>(null)
    /** The input that is running, or null when stopped. */
    val active: StateFlow<SourceType?> = _active.asStateFlow()

    /** State of whichever input is active. */
    val activeState: StateFlow<SourceState> = _active
        .flatMapLatest { type -> sourceFor(type ?: SourceType.CAMERA).state }
        .stateIn(scope, SharingStarted.Eagerly, SourceState.Idle)

    var autoSwitchToUsb: Boolean = true

    private var roi = initialRoi
    private var cameraPreview: PreviewTarget.CameraXSurfaceProvider? = null
    private var uvcPreview: PreviewTarget.PlainSurface? = null
    private var pcStreamPreview: PreviewTarget.PlainSurface? = null
    private var started = false
    /** Which input to return to when it is not the user's explicit choice. */
    private var preferred = SourceType.CAMERA

    init {
        usbMonitor.events.onEach { event ->
            if (!started || !autoSwitchToUsb) return@onEach
            when (event) {
                is UvcDeviceMonitor.Event.Attached -> {
                    uvc.selectDevice(event.device)
                    if (_active.value != SourceType.UVC) startSource(SourceType.UVC)
                }
                is UvcDeviceMonitor.Event.Detached -> {
                    val remaining = usbMonitor.devices.value
                    if (_active.value == SourceType.UVC) {
                        if (remaining.isNotEmpty()) {
                            uvc.selectDevice(remaining.first())
                        } else {
                            startSource(SourceType.CAMERA)
                        }
                    }
                }
            }
        }.launchIn(scope)
    }

    /**
     * Start capturing. Uses the USB capture card if one is plugged in and [autoSwitchToUsb] is on,
     * else the last chosen input.
     */
    @MainThread
    fun start() {
        started = true
        usbMonitor.start()
        val type = if (autoSwitchToUsb && usbMonitor.devices.value.isNotEmpty()) SourceType.UVC else preferred
        startSource(type)
    }

    /** Stop capturing (call from onStop). The chosen input is remembered for the next [start]. */
    @MainThread
    fun stop() {
        started = false
        usbMonitor.stop()
        _active.value?.let { sourceFor(it).stop() }
        _active.value = null
    }

    /** Stop and start the active input again, e.g. after the camera permission was granted. */
    @MainThread
    fun restartActive() {
        val type = _active.value ?: return
        sourceFor(type).stop()
        _active.value = null
        startSource(type)
    }

    /** Delivery rate of the active input. */
    val activeMeasuredFps: Float get() = _active.value?.let { sourceFor(it).measuredFps } ?: 0f

    /** User choice of input. */
    @MainThread
    fun switchTo(type: SourceType) {
        preferred = type
        if (started) startSource(type)
    }

    /** Open a specific capture card (when several are connected) and switch to it. */
    @MainThread
    fun useUsbDevice(device: UsbDevice) {
        uvc.selectDevice(device)
        switchTo(SourceType.UVC)
    }

    /** Call when the activity receives a USB_DEVICE_ATTACHED intent (permission is already granted then). */
    @MainThread
    fun onUsbDeviceAttachedIntent(device: UsbDevice) {
        usbMonitor.refresh()
        if (!UvcDeviceMonitor.isUvcDevice(device)) return
        uvc.selectDevice(device)
        if (started && autoSwitchToUsb) startSource(SourceType.UVC)
    }

    @MainThread
    fun setLensFacing(facing: Int) {
        require(facing == CameraSelector.LENS_FACING_BACK || facing == CameraSelector.LENS_FACING_FRONT)
        camera.setLensFacing(facing)
    }

    @MainThread
    fun updateRoi(config: RoiConfig) {
        roi = config
        camera.updateRoi(config)
        uvc.updateRoi(config)
        pcStream.updateRoi(config)
    }

    val currentRoi: RoiConfig get() = roi

    @MainThread
    fun setCameraPreview(target: PreviewTarget.CameraXSurfaceProvider?) {
        cameraPreview = target
        camera.setPreviewTarget(target)
    }

    @MainThread
    fun setUvcPreview(target: PreviewTarget.PlainSurface?) {
        uvcPreview = target
        uvc.setPreviewTarget(target)
    }

    @MainThread
    fun setPcStreamPreview(target: PreviewTarget.PlainSurface?) {
        pcStreamPreview = target
        pcStream.setPreviewTarget(target)
    }

    /** Stops everything and frees all inputs. The manager cannot be used afterwards. */
    @MainThread
    fun release() {
        stop()
        camera.release()
        uvc.release()
        pcStream.release()
    }

    private fun sourceFor(type: SourceType): FrameSource = when (type) {
        SourceType.CAMERA -> camera
        SourceType.UVC -> uvc
        SourceType.PC_STREAM -> pcStream
    }

    @MainThread
    private fun startSource(type: SourceType) {
        val current = _active.value
        if (current == type) return
        current?.let { sourceFor(it).stop() }
        val next = sourceFor(type)
        next.updateRoi(roi)
        when (type) {
            SourceType.CAMERA -> camera.setPreviewTarget(cameraPreview)
            SourceType.UVC -> uvc.setPreviewTarget(uvcPreview)
            SourceType.PC_STREAM -> pcStream.setPreviewTarget(pcStreamPreview)
        }
        _active.value = type
        next.start(consumer)
    }
}
