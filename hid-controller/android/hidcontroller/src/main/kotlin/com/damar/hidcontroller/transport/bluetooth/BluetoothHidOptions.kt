package com.damar.hidcontroller.transport.bluetooth

/** Settings for [BluetoothHidMouseTransport]. */
public data class BluetoothHidOptions(
    /** Name the host shows for the HID service (the device list shows the phone's Bluetooth name). */
    val serviceName: String = "Damar HID Mouse",
    val description: String = "Relative pointer controller",
    val provider: String = "Damar",
    /**
     * MAC address of a previously paired host to reconnect to automatically, e.g. from
     * [BluetoothHidMouseTransport.bondedDevices]. When null the transport reconnects to the host the
     * system reports as last plugged in, or waits for a host to connect.
     */
    val hostAddress: String? = null,
)
