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
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.cancelChildren
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withTimeout
import java.util.concurrent.Executor
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException

/**
 * Makes the phone a Bluetooth HID mouse with `BluetoothHidDevice` (Android 9+).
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
    private val callbackExecutor: Executor = appContext.mainExecutor
    private val transportScope = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)

    private val _state = MutableStateFlow<ConnectionState>(ConnectionState.Idle)
    override val state: StateFlow<ConnectionState> = _state.asStateFlow()

    @Volatile private var hidDevice: BluetoothHidDevice? = null
    @Volatile private var host: BluetoothDevice? = null
    @Volatile private var registered = false
    @Volatile private var bootProtocol = false
    @Volatile private var closing = false
    @Volatile private var lastButtons = 0
    @Volatile private var reregisterAttempts = 0
    @Volatile private var registration: CompletableDeferred<BluetoothDevice?>? = null
    private var reregisterJob: Job? = null

    private val sdpSettings by lazy {
        BluetoothHidDeviceAppSdpSettings(
            options.serviceName,
            options.description,
            options.provider,
            BluetoothHidDevice.SUBCLASS1_MOUSE,
            HidDescriptors.MOUSE_REPORT_DESCRIPTOR,
        )
    }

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
        reregisterAttempts = 0
        reregisterJob?.cancel()
        _state.value = ConnectionState.Connecting("Opening the Bluetooth HID Device profile")
        try {
            val proxy = withTimeout(PROFILE_TIMEOUT_MS) { obtainProxy(adapter) }
            hidDevice = proxy
            registerWithProxy(adapter, proxy)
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

    private suspend fun registerWithProxy(adapter: BluetoothAdapter, proxy: BluetoothHidDevice) {
        _state.update {
            if (it is ConnectionState.Connected) it else ConnectionState.Connecting("Registering as a HID mouse")
        }
        val pending = CompletableDeferred<BluetoothDevice?>()
        registration = pending
        if (!proxy.registerApp(sdpSettings, null, qosOut, callbackExecutor, callback)) {
            throw IllegalStateException("registerApp was rejected; another app may already be a HID device")
        }
        val pluggedHost = withTimeout(REGISTER_TIMEOUT_MS) { pending.await() }
        reregisterAttempts = 0

        val target = options.hostAddress
            ?.takeIf { BluetoothAdapter.checkBluetoothAddress(it) }
            ?.let { adapter.getRemoteDevice(it) }
            ?: pluggedHost
        if (target != null && host == null && registered) {
            _state.update {
                if (it is ConnectionState.Connected) it else ConnectionState.Connecting("Connecting to ${target.displayName()}")
            }
            if (!proxy.connect(target)) {
                Log.w(TAG, "connect(${target.address}) was rejected; waiting for the host")
                _state.update {
                    if (it is ConnectionState.Connected) it else ConnectionState.Connecting(WAITING_FOR_HOST)
                }
            }
        } else {
            _state.update {
                if (it is ConnectionState.Connected) it else ConnectionState.Connecting(WAITING_FOR_HOST)
            }
        }
    }

    private fun scheduleReregister() {
        if (closing) return
        val btAdapter = adapter
        val proxy = hidDevice
        if (btAdapter == null || !btAdapter.isEnabled) {
            fail("Bluetooth is turned off")
            return
        }
        if (reregisterAttempts >= MAX_REREGISTER_ATTEMPTS) {
            fail("The system unregistered the HID mouse (another app may have taken over)")
            return
        }
        reregisterAttempts += 1
        reregisterJob?.cancel()
        _state.update {
            if (it is ConnectionState.Connected) it else ConnectionState.Connecting("Re-registering HID mouse ($reregisterAttempts/$MAX_REREGISTER_ATTEMPTS)")
        }
        reregisterJob = transportScope.launch {
            delay(REREGISTER_DELAY_MS)
            if (closing || registered) return@launch
            try {
                val activeProxy = proxy ?: withTimeout(PROFILE_TIMEOUT_MS) { obtainProxy(btAdapter) }.also { hidDevice = it }
                registerWithProxy(btAdapter, activeProxy)
            } catch (_: CancellationException) {
                // Ignored when cancelled by disconnect/release.
            } catch (e: Exception) {
                Log.w(TAG, "Auto re-register failed", e)
                if (!closing && !registered) {
                    if (reregisterAttempts >= MAX_REREGISTER_ATTEMPTS) {
                        fail("The system unregistered the HID mouse (another app may have taken over)", e)
                    } else {
                        scheduleReregister()
                    }
                }
            }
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
                        adapter.closeProfileProxy(profile, proxy)
                    }
                }

                override fun onServiceDisconnected(profile: Int) {
                    if (profile != BluetoothProfile.HID_DEVICE) return
                    hidDevice = null
                    host = null
                    registered = false
                    if (!closing) scheduleReregister()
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
                reregisterJob?.cancel()
                reregisterAttempts = 0
                registration?.complete(pluggedDevice)
            } else {
                host = null
                registration?.completeExceptionally(IllegalStateException("HID registration was refused"))
                registration = null
                if (!closing) scheduleReregister()
            }
        }

        override fun onConnectionStateChanged(device: BluetoothDevice, state: Int) {
            when (state) {
                BluetoothProfile.STATE_CONNECTED -> {
                    reregisterJob?.cancel()
                    reregisterAttempts = 0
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
                        if (!closing) {
                            if (registered) {
                                _state.value = ConnectionState.Connecting(WAITING_FOR_HOST)
                            } else {
                                scheduleReregister()
                            }
                        }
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
            hidDevice?.reportError(device, BluetoothHidDevice.ERROR_RSP_SUCCESS)
        }

        override fun onSetProtocol(device: BluetoothDevice, protocol: Byte) {
            bootProtocol = protocol == BluetoothHidDevice.PROTOCOL_BOOT_MODE
        }

        override fun onVirtualCableUnplug(device: BluetoothDevice) {
            if (host?.address == device.address) host = null
            if (!closing) {
                if (registered) {
                    _state.value = ConnectionState.Connecting(WAITING_FOR_HOST)
                } else {
                    scheduleReregister()
                }
            }
        }
    }

    private fun release() {
        closing = true
        reregisterJob?.cancel()
        reregisterJob = null
        transportScope.coroutineContext.cancelChildren()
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
        private const val REREGISTER_DELAY_MS = 1_200L
        private const val MAX_REREGISTER_ATTEMPTS = 4
        private const val WAITING_FOR_HOST = "Waiting for a host. Pair this phone from the PC's Bluetooth settings."

        public fun discoverableIntent(durationSeconds: Int = 120): Intent =
            Intent(BluetoothAdapter.ACTION_REQUEST_DISCOVERABLE)
                .putExtra(BluetoothAdapter.EXTRA_DISCOVERABLE_DURATION, durationSeconds.coerceIn(1, 300))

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
