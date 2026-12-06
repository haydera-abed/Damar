package com.damar.hidcontroller.transport.bluetooth

import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothHidDevice
import android.bluetooth.BluetoothHidDeviceAppQosSettings
import android.bluetooth.BluetoothHidDeviceAppSdpSettings
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.content.Context
import android.content.Intent
import android.util.Log
import com.damar.hidcontroller.ConnectionState
import com.damar.hidcontroller.HidPermissions
import com.damar.hidcontroller.TransportMode
import com.damar.hidcontroller.transport.MouseReport
import com.damar.hidcontroller.transport.MouseTransport
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withTimeout
import java.util.concurrent.Executor
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

/**
 * Makes the phone a Bluetooth HID mouse with `BluetoothHidDevice` (Android 9+).
 *
 * First use: make the phone discoverable ([discoverableIntent]) and pair it from the PC's Bluetooth
 * settings; the PC then sees a mouse. Later connects reconnect to that host automatically, or the
 * host reconnects by itself.
 *
 * Only one app on the phone can be registered as a HID device at a time, and the registration ends
 * with the process, so keep the controller in a foreground service for long sessions.
 * Some vendor ROMs ship without the HID Device profile; [connect] then ends in [ConnectionState.Error].
 */
@SuppressLint("MissingPermission") // Checked in connect() via HidPermissions.canConnectBluetooth.
public class BluetoothHidMouseTransport(
    context: Context,
    private val options: BluetoothHidOptions = BluetoothHidOptions(),
) : MouseTransport {

    override val mode: TransportMode = TransportMode.BLUETOOTH_HID
    override val supportsWheel: Boolean = true

    private val appContext = context.applicationContext
    private val adapter: BluetoothAdapter? = appContext.getSystemService(BluetoothManager::class.java)?.adapter

    // Callbacks are light (state updates, small replies), so the main thread is fine and avoids
    // owning a thread whose lifetime would have to be managed.
    private val callbackExecutor: Executor = appContext.mainExecutor

    private val _state = MutableStateFlow<ConnectionState>(ConnectionState.Idle)
    override val state: StateFlow<ConnectionState> = _state.asStateFlow()

    @Volatile private var hidDevice: BluetoothHidDevice? = null
    @Volatile private var host: BluetoothDevice? = null
    @Volatile private var registered = false
    @Volatile private var bootProtocol = false
    @Volatile private var closing = false
    @Volatile private var lastButtons = 0
    @Volatile private var registration: CompletableDeferred<BluetoothDevice?>? = null

    private val sdpSettings by lazy {
        BluetoothHidDeviceAppSdpSettings(
            options.serviceName,
            options.description,
            options.provider,
            BluetoothHidDevice.SUBCLASS1_MOUSE,
            HidDescriptors.MOUSE_REPORT_DESCRIPTOR,
        )
    }

    // Values commonly used for HID mice: best effort, ~11 ms latency.
    private val qosOut by lazy {
        BluetoothHidDeviceAppQosSettings(
            BluetoothHidDeviceAppQosSettings.SERVICE_BEST_EFFORT,
            800,
            9,
            0,
            11250,
            BluetoothHidDeviceAppQosSettings.MAX,
        )
    }

    override suspend fun connect() {
        val current = _state.value
        if (current is ConnectionState.Connected || current is ConnectionState.Connecting) return

        val adapter = adapter ?: return fail("Bluetooth is not available on this device")
        if (!HidPermissions.canConnectBluetooth(appContext)) {
            return fail("BLUETOOTH_CONNECT permission has not been granted")
        }
        if (!adapter.isEnabled) return fail("Bluetooth is turned off")

        closing = false
        _state.value = ConnectionState.Connecting("Opening the Bluetooth HID Device profile")
        try {
            val proxy = withTimeout(PROFILE_TIMEOUT_MS) { obtainProxy(adapter) }
            hidDevice = proxy

            _state.value = ConnectionState.Connecting("Registering as a HID mouse")
            val pending = CompletableDeferred<BluetoothDevice?>()
            registration = pending
            if (!proxy.registerApp(sdpSettings, null, qosOut, callbackExecutor, callback)) {
                throw IllegalStateException("registerApp was rejected; another app may already be a HID device")
            }
            val pluggedHost = withTimeout(REGISTER_TIMEOUT_MS) { pending.await() }

            val target = options.hostAddress
                ?.takeIf { BluetoothAdapter.checkBluetoothAddress(it) }
                ?.let { adapter.getRemoteDevice(it) }
                ?: pluggedHost
            if (target != null && host == null) {
                _state.update {
                    if (it is ConnectionState.Connected) it else ConnectionState.Connecting("Connecting to ${target.displayName()}")
                }
                if (!proxy.connect(target)) Log.w(TAG, "connect(${target.address}) was rejected; waiting for the host")
            } else {
                _state.update {
                    if (it is ConnectionState.Connected) it else ConnectionState.Connecting(WAITING_FOR_HOST)
                }
            }
        } catch (e: TimeoutCancellationException) {
            release()
            fail("The Bluetooth HID Device profile did not respond; this device may not support it", e)
        } catch (e: CancellationException) {
            release()
            _state.value = ConnectionState.Idle
            throw e
        } catch (e: SecurityException) {
            release()
            fail("Bluetooth permission was revoked", e)
        } catch (e: Exception) {
            release()
            fail(e.message ?: "Bluetooth HID setup failed", e)
        }
    }

    override suspend fun send(report: MouseReport): Boolean {
        val hid = hidDevice ?: return false
        val device = host ?: return false
        val buttons = (report.buttons and 0x1F).toByte()
        val dx = report.dx.coerceIn(-127, 127).toByte()
        val dy = report.dy.coerceIn(-127, 127).toByte()
        lastButtons = report.buttons and 0x1F
        return try {
            if (bootProtocol) {
                // Boot protocol reports have no report ID, no wheel, and only 3 buttons.
                hid.sendReport(device, 0, byteArrayOf((buttons.toInt() and 0x07).toByte(), dx, dy))
            } else {
                val wheel = report.wheel.coerceIn(-127, 127).toByte()
                hid.sendReport(device, HidDescriptors.MOUSE_REPORT_ID, byteArrayOf(buttons, dx, dy, wheel))
            }
        } catch (e: SecurityException) {
            release()
            fail("Bluetooth permission was revoked", e)
            false
        }
    }

    override suspend fun disconnect() {
        release()
        _state.value = ConnectionState.Idle
    }

    private suspend fun obtainProxy(adapter: BluetoothAdapter): BluetoothHidDevice =
        suspendCancellableCoroutine { cont ->
            val listener = object : BluetoothProfile.ServiceListener {
                override fun onServiceConnected(profile: Int, proxy: BluetoothProfile) {
                    if (profile != BluetoothProfile.HID_DEVICE) return
                    if (cont.isActive) {
                        cont.resume(proxy as BluetoothHidDevice)
                    } else {
                        adapter.closeProfileProxy(profile, proxy) // arrived after timeout/cancel
                    }
                }

                override fun onServiceDisconnected(profile: Int) {
                    if (profile != BluetoothProfile.HID_DEVICE) return
                    hidDevice = null
                    host = null
                    registered = false
                    if (!closing) fail("The Bluetooth HID service stopped")
                }
            }
            if (!adapter.getProfileProxy(appContext, listener, BluetoothProfile.HID_DEVICE)) {
                cont.resumeWithException(IllegalStateException("This device does not support the Bluetooth HID Device profile"))
            }
        }

    private val callback = object : BluetoothHidDevice.Callback() {
        override fun onAppStatusChanged(pluggedDevice: BluetoothDevice?, registered: Boolean) {
            this@BluetoothHidMouseTransport.registered = registered
            if (registered) {
                registration?.complete(pluggedDevice)
            } else {
                host = null
                registration?.completeExceptionally(IllegalStateException("HID registration was refused"))
                if (!closing) fail("The system unregistered the HID mouse (another app may have taken over)")
            }
        }

        override fun onConnectionStateChanged(device: BluetoothDevice, state: Int) {
            when (state) {
                BluetoothProfile.STATE_CONNECTED -> {
                    host = device
                    bootProtocol = false
                    _state.value = ConnectionState.Connected(device.displayName())
                }
                BluetoothProfile.STATE_CONNECTING -> _state.update {
                    if (it is ConnectionState.Connected) it else ConnectionState.Connecting("Connecting to ${device.displayName()}")
                }
                BluetoothProfile.STATE_DISCONNECTED -> {
                    val current = host
                    if (current == null || current.address == device.address) {
                        host = null
                        if (!closing && registered) _state.value = ConnectionState.Connecting(WAITING_FOR_HOST)
                    }
                }
            }
        }

        override fun onGetReport(device: BluetoothDevice, type: Byte, id: Byte, bufferSize: Int) {
            val hid = hidDevice ?: return
            if (type != BluetoothHidDevice.REPORT_TYPE_INPUT) {
                hid.reportError(device, BluetoothHidDevice.ERROR_RSP_UNSUPPORTED_REQ)
                return
            }
            when (id.toInt()) {
                HidDescriptors.MOUSE_REPORT_ID ->
                    hid.replyReport(device, type, id, byteArrayOf(lastButtons.toByte(), 0, 0, 0))
                0 -> hid.replyReport(device, type, id, byteArrayOf((lastButtons and 0x07).toByte(), 0, 0))
                else -> hid.reportError(device, BluetoothHidDevice.ERROR_RSP_INVALID_RPT_ID)
            }
        }

        override fun onSetReport(device: BluetoothDevice, type: Byte, id: Byte, data: ByteArray) {
            // A mouse has no output/feature reports; acknowledge so hosts don't stall.
            hidDevice?.reportError(device, BluetoothHidDevice.ERROR_RSP_SUCCESS)
        }

        override fun onSetProtocol(device: BluetoothDevice, protocol: Byte) {
            bootProtocol = protocol == BluetoothHidDevice.PROTOCOL_BOOT_MODE
        }

        override fun onVirtualCableUnplug(device: BluetoothDevice) {
            if (host?.address == device.address) host = null
            if (!closing && registered) _state.value = ConnectionState.Connecting(WAITING_FOR_HOST)
        }
    }

    private fun release() {
        closing = true
        registration?.cancel()
        registration = null
        val hid = hidDevice
        hidDevice = null
        val device = host
        host = null
        if (hid != null) {
            try {
                if (device != null) hid.disconnect(device)
                if (registered) hid.unregisterApp()
            } catch (e: Exception) {
                Log.w(TAG, "Error while unregistering the HID app", e)
            }
            try {
                adapter?.closeProfileProxy(BluetoothProfile.HID_DEVICE, hid)
            } catch (e: Exception) {
                Log.w(TAG, "Error while closing the HID profile proxy", e)
            }
        }
        registered = false
    }

    private fun fail(message: String, cause: Throwable? = null) {
        Log.w(TAG, message, cause)
        _state.value = ConnectionState.Error(message, cause)
    }

    private fun BluetoothDevice.displayName(): String =
        try {
            name?.takeIf { it.isNotBlank() } ?: address
        } catch (e: SecurityException) {
            address
        }

    public companion object {
        private const val TAG = "BtHidMouse"
        private const val PROFILE_TIMEOUT_MS = 5_000L
        private const val REGISTER_TIMEOUT_MS = 5_000L
        private const val WAITING_FOR_HOST = "Waiting for a host. Pair this phone from the PC's Bluetooth settings."

        /**
         * Intent asking the user to make the phone discoverable so a PC can find and pair with it.
         * Start it with `startActivity` (needs BLUETOOTH_ADVERTISE on Android 12+).
         */
        public fun discoverableIntent(durationSeconds: Int = 120): Intent =
            Intent(BluetoothAdapter.ACTION_REQUEST_DISCOVERABLE)
                .putExtra(BluetoothAdapter.EXTRA_DISCOVERABLE_DURATION, durationSeconds.coerceIn(1, 300))

        /** Paired devices, to let the user pick a host for [BluetoothHidOptions.hostAddress]. */
        @SuppressLint("MissingPermission")
        public fun bondedDevices(context: Context): List<BluetoothDevice> {
            if (!HidPermissions.canConnectBluetooth(context)) return emptyList()
            val adapter = context.getSystemService(BluetoothManager::class.java)?.adapter ?: return emptyList()
            return try {
                adapter.bondedDevices?.toList().orEmpty()
            } catch (e: SecurityException) {
                emptyList()
            }
        }
    }
}
