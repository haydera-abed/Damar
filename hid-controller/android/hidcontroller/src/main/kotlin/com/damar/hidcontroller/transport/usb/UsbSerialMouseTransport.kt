package com.damar.hidcontroller.transport.usb

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbManager
import android.util.Log
import androidx.core.content.ContextCompat
import androidx.core.content.IntentCompat
import com.damar.hidcontroller.ConnectionState
import com.damar.hidcontroller.TransportMode
import com.damar.hidcontroller.protocol.SerialMouseProtocol
import com.damar.hidcontroller.transport.MouseReport
import com.damar.hidcontroller.transport.MouseTransport
import com.hoho.android.usbserial.driver.CdcAcmSerialDriver
import com.hoho.android.usbserial.driver.SerialTimeoutException
import com.hoho.android.usbserial.driver.UsbSerialDriver
import com.hoho.android.usbserial.driver.UsbSerialPort
import com.hoho.android.usbserial.driver.UsbSerialProber
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.withContext
import java.io.IOException

/**
 * Sends [SerialMouseProtocol] packets through a USB-serial adapter (CP210x, CH34x, FTDI, PL2303,
 * CDC-ACM) using usb-serial-for-android. The microcontroller on the other side is the USB mouse.
 *
 * Wiring: phone (USB-C OTG) -> adapter/bridge -> MCU UART; MCU native USB -> PC.
 * On an ESP32-S3-DevKitC that is simply: phone -> "UART" port, PC -> "USB" port.
 */
public class UsbSerialMouseTransport(
    context: Context,
    private val options: UsbSerialOptions = UsbSerialOptions(),
) : MouseTransport {

    override val mode: TransportMode = TransportMode.USB_SERIAL
    override val supportsWheel: Boolean = false

    private val appContext = context.applicationContext
    private val usbManager: UsbManager? = appContext.getSystemService(UsbManager::class.java)

    private val _state = MutableStateFlow<ConnectionState>(ConnectionState.Idle)
    override val state: StateFlow<ConnectionState> = _state.asStateFlow()

    @Volatile private var port: UsbSerialPort? = null
    private var detachReceiver: BroadcastReceiver? = null
    private val portLock = Any()

    override suspend fun connect() {
        val current = _state.value
        if (current is ConnectionState.Connected || current is ConnectionState.Connecting) return
        val manager = usbManager ?: return fail("This device does not support USB host mode")

        _state.value = ConnectionState.Connecting("Looking for a USB serial adapter")
        try {
            val driver = findDriver(manager)
                ?: return fail("No supported USB serial adapter is connected (CP210x, CH34x, FTDI, PL2303, CDC-ACM)")
            val device = driver.device

            if (!manager.hasPermission(device)) {
                _state.value = ConnectionState.Connecting("Waiting for USB permission")
                if (!UsbPermission.request(appContext, manager, device)) return fail("USB permission was denied")
            }

            _state.value = ConnectionState.Connecting("Opening ${device.displayName()}")
            val opened = withContext(Dispatchers.IO) { openPort(manager, driver) }
            synchronized(portLock) { port = opened }
            registerDetachReceiver(device)

            if (options.startupDelayMs > 0) delay(options.startupDelayMs)
            // Start from a known state: no buttons held. Also gives the receiver a header to sync on.
            withContext(Dispatchers.IO) {
                opened.write(SerialMouseProtocol.encode(0, 0, 0), options.writeTimeoutMs)
            }
            _state.value = ConnectionState.Connected(device.displayName())
        } catch (e: CancellationException) {
            closePort()
            _state.value = ConnectionState.Idle
            throw e
        } catch (e: Exception) {
            closePort()
            fail("Could not open the USB serial adapter: ${e.message}", e)
        }
    }

    override suspend fun send(report: MouseReport): Boolean {
        val p = port ?: return false
        val packet = SerialMouseProtocol.encode(report.dx, report.dy, report.buttons)
        return try {
            withContext(Dispatchers.IO) { p.write(packet, options.writeTimeoutMs) }
            true
        } catch (e: SerialTimeoutException) {
            // The MCU is not draining the UART fast enough. The packet may be partial, which the
            // receiver discards on the next header, so keep the link up.
            Log.w(TAG, "USB serial write timed out")
            false
        } catch (e: IOException) {
            closePort()
            fail("USB serial write failed: ${e.message}", e)
            false
        }
    }

    override suspend fun disconnect() {
        closePort()
        _state.value = ConnectionState.Idle
    }

    private fun findDriver(manager: UsbManager): UsbSerialDriver? {
        val table = UsbSerialProber.getDefaultProbeTable().apply {
            (KNOWN_CDC_ACM + options.extraCdcAcmDevices).forEach {
                addProduct(it.vendorId, it.productId, CdcAcmSerialDriver::class.java)
            }
        }
        return UsbSerialProber(table).findAllDrivers(manager).firstOrNull { driver ->
            (options.vendorId == null || driver.device.vendorId == options.vendorId) &&
                (options.productId == null || driver.device.productId == options.productId)
        }
    }

    private fun openPort(manager: UsbManager, driver: UsbSerialDriver): UsbSerialPort {
        val connection = manager.openDevice(driver.device)
            ?: throw IOException("the system refused to open the device")
        val p = driver.ports.getOrNull(options.portIndex)
        if (p == null) {
            connection.close()
            throw IOException("the adapter has no port ${options.portIndex}")
        }
        try {
            p.open(connection)
            p.setParameters(options.baudRate, 8, UsbSerialPort.STOPBITS_1, UsbSerialPort.PARITY_NONE)
            options.dtr?.let { p.setDTR(it) }
            options.rts?.let { p.setRTS(it) }
        } catch (e: Exception) {
            try {
                p.close()
            } catch (ignored: IOException) {
                // Not open.
            }
            connection.close()
            throw e
        }
        return p
    }

    private fun registerDetachReceiver(device: UsbDevice) {
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                val detached = IntentCompat.getParcelableExtra(intent, UsbManager.EXTRA_DEVICE, UsbDevice::class.java)
                if (detached?.deviceName == device.deviceName) {
                    closePort()
                    fail("The USB serial adapter was unplugged")
                }
            }
        }
        synchronized(portLock) { detachReceiver = receiver }
        ContextCompat.registerReceiver(
            appContext,
            receiver,
            IntentFilter(UsbManager.ACTION_USB_DEVICE_DETACHED),
            ContextCompat.RECEIVER_NOT_EXPORTED,
        )
    }

    private fun closePort() {
        val (p, receiver) = synchronized(portLock) {
            val pair = port to detachReceiver
            port = null
            detachReceiver = null
            pair
        }
        if (receiver != null) {
            try {
                appContext.unregisterReceiver(receiver)
            } catch (e: IllegalArgumentException) {
                // Already unregistered.
            }
        }
        if (p != null) {
            try {
                p.close() // also closes the UsbDeviceConnection
            } catch (e: IOException) {
                Log.w(TAG, "Error while closing the serial port", e)
            }
        }
    }

    private fun fail(message: String, cause: Throwable? = null) {
        Log.w(TAG, message, cause)
        _state.value = ConnectionState.Error(message, cause)
    }

    private fun UsbDevice.displayName(): String =
        productName?.takeIf { it.isNotBlank() } ?: "USB %04X:%04X".format(vendorId, productId)

    private companion object {
        const val TAG = "UsbSerialMouse"

        /** CDC-ACM devices missing from older stock probe tables. */
        val KNOWN_CDC_ACM = listOf(
            UsbId(0x303A, 0x1001), // Espressif USB-Serial/JTAG (ESP32-S3/C3)
            UsbId(0x303A, 0x4001), // Espressif TinyUSB CDC
            UsbId(0x2341, 0x8036), // Arduino Leonardo
            UsbId(0x2341, 0x8037), // Arduino Micro
            UsbId(0x1B4F, 0x9206), // SparkFun Pro Micro
        )
    }
}
