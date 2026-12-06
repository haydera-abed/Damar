package com.damar.hidcontroller

import android.content.Context
import com.damar.hidcontroller.transport.TransportFactory
import com.damar.hidcontroller.transport.bluetooth.BluetoothHidMouseTransport
import com.damar.hidcontroller.transport.usb.UsbSerialMouseTransport

/** The transports shipped with the library. */
public class DefaultTransportFactory(context: Context) : TransportFactory {
    private val appContext = context.applicationContext

    override fun create(mode: TransportMode, config: ControllerConfig): com.damar.hidcontroller.transport.MouseTransport =
        when (mode) {
            TransportMode.BLUETOOTH_HID -> BluetoothHidMouseTransport(appContext, config.bluetooth)
            TransportMode.USB_SERIAL -> UsbSerialMouseTransport(appContext, config.usbSerial)
        }
}

/** Creates a controller backed by the Bluetooth HID and USB serial transports. */
public fun HidMouseController(
    context: Context,
    config: ControllerConfig = ControllerConfig(),
): HidMouseController = HidMouseController(config, DefaultTransportFactory(context))
