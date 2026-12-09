package com.damar.vision.source

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.hardware.usb.UsbConstants
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbManager
import androidx.core.content.ContextCompat
import androidx.core.content.IntentCompat
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.flow.asStateFlow

/**
 * Watches the USB bus for video-class devices (webcams and HDMI capture cards).
 *
 * [devices] always holds the UVC devices that are plugged in now; [events] reports each plug and unplug
 * so the UI can switch inputs automatically. Call [start] and [stop] from the main thread, matching the
 * activity's lifecycle.
 */
class UvcDeviceMonitor(context: Context) {

    sealed interface Event {
        val device: UsbDevice
        data class Attached(override val device: UsbDevice) : Event
        data class Detached(override val device: UsbDevice) : Event
    }

    private val appContext = context.applicationContext
    private val usbManager = appContext.getSystemService(Context.USB_SERVICE) as UsbManager

    private val _devices = MutableStateFlow<List<UsbDevice>>(emptyList())
    val devices: StateFlow<List<UsbDevice>> = _devices.asStateFlow()

    private val _events = MutableSharedFlow<Event>(extraBufferCapacity = 8)
    val events: SharedFlow<Event> = _events.asSharedFlow()

    private var registered = false

    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            val device = IntentCompat.getParcelableExtra(intent, UsbManager.EXTRA_DEVICE, UsbDevice::class.java)
                ?: return
            if (!isUvcDevice(device)) return
            refresh()
            when (intent.action) {
                UsbManager.ACTION_USB_DEVICE_ATTACHED -> _events.tryEmit(Event.Attached(device))
                UsbManager.ACTION_USB_DEVICE_DETACHED -> _events.tryEmit(Event.Detached(device))
            }
        }
    }

    fun start() {
        if (registered) return
        val filter = IntentFilter().apply {
            addAction(UsbManager.ACTION_USB_DEVICE_ATTACHED)
            addAction(UsbManager.ACTION_USB_DEVICE_DETACHED)
        }
        // USB attach/detach are protected system broadcasts, which reach non-exported receivers.
        ContextCompat.registerReceiver(appContext, receiver, filter, ContextCompat.RECEIVER_NOT_EXPORTED)
        registered = true
        refresh()
    }

    fun stop() {
        if (!registered) return
        appContext.unregisterReceiver(receiver)
        registered = false
    }

    /** Re-reads the bus. Also call this when the activity is opened by a USB_DEVICE_ATTACHED intent. */
    fun refresh() {
        _devices.value = usbManager.deviceList.values.filter(::isUvcDevice).sortedBy { it.deviceId }
    }

    fun hasPermission(device: UsbDevice): Boolean = usbManager.hasPermission(device)

    companion object {
        /** True when any interface of the device is USB Video Class (0x0E). */
        fun isUvcDevice(device: UsbDevice): Boolean {
            if (device.deviceClass == UsbConstants.USB_CLASS_VIDEO) return true
            for (i in 0 until device.interfaceCount) {
                if (device.getInterface(i).interfaceClass == UsbConstants.USB_CLASS_VIDEO) return true
            }
            return false
        }

        /** A short human-readable name, e.g. "USB3 Video (534d:2130)". */
        fun describe(device: UsbDevice): String {
            val name = device.productName?.takeIf { it.isNotBlank() }
                ?: device.manufacturerName?.takeIf { it.isNotBlank() }
                ?: "UVC device"
            return "%s (%04x:%04x)".format(name, device.vendorId, device.productId)
        }
    }
}
