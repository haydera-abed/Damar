package com.damar.hidcontroller

import com.damar.hidcontroller.motion.MotionConfig
import com.damar.hidcontroller.transport.bluetooth.BluetoothHidOptions
import com.damar.hidcontroller.transport.usb.UsbSerialOptions

/**
 * Everything [HidMouseController] can be tuned with.
 *
 * [motion] and the timing values take effect immediately when the controller's config is replaced;
 * [bluetooth] and [usbSerial] are read when a transport is connected.
 */
public data class ControllerConfig(
    val motion: MotionConfig = MotionConfig(),
    /**
     * How often accumulated motion is flushed as one report while the pointer moves.
     * Bluetooth hosts poll at roughly 90-133 Hz, so 125 is a good default; USB serial at 115200 baud
     * can carry up to ~2800 packets/s, so up to 500-1000 Hz is possible there.
     */
    val reportRateHz: Int = 125,
    /** How long a button is held for [HidMouseController.click]. */
    val clickDurationMs: Long = 30,
    /** Gap between the two clicks of [HidMouseController.doubleClick]. */
    val doubleClickGapMs: Long = 60,
    /**
     * While a button is held and nothing else is sent, the current state is re-sent this often.
     * The firmware releases all buttons if it hears nothing for 1 s, so this must stay well below that.
     */
    val heartbeatIntervalMs: Long = 250,
    val bluetooth: BluetoothHidOptions = BluetoothHidOptions(),
    val usbSerial: UsbSerialOptions = UsbSerialOptions(),
) {
    init {
        require(reportRateHz in 10..1000) { "reportRateHz must be in 10..1000, was $reportRateHz" }
        require(clickDurationMs in 1..1000) { "clickDurationMs must be in 1..1000, was $clickDurationMs" }
        require(doubleClickGapMs in 1..1000) { "doubleClickGapMs must be in 1..1000, was $doubleClickGapMs" }
        require(heartbeatIntervalMs in 50..900) { "heartbeatIntervalMs must be in 50..900, was $heartbeatIntervalMs" }
    }
}
