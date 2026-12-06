package com.damar.hidcontroller.transport.usb

import com.damar.hidcontroller.protocol.SerialMouseProtocol

/** A USB vendor/product ID pair. */
public data class UsbId(val vendorId: Int, val productId: Int)

/** Settings for [UsbSerialMouseTransport]. */
public data class UsbSerialOptions(
    /** Must match `LINK_BAUD` in the firmware. 115200 is enough for ~2800 packets/s. */
    val baudRate: Int = SerialMouseProtocol.DEFAULT_BAUD_RATE,
    /** Only use a device with this vendor ID (null = first supported device). */
    val vendorId: Int? = null,
    /** Only use a device with this product ID (null = any). */
    val productId: Int? = null,
    /** Port index on multi-port adapters. */
    val portIndex: Int = 0,
    val writeTimeoutMs: Int = 100,
    /**
     * DTR / RTS levels to set after opening, or null to leave them alone (the default). Leave them
     * alone for ESP32 dev boards: their auto-reset circuit resets or boot-loops the chip on some
     * DTR/RTS combinations. Some CDC-ACM devices only send/receive with DTR set to true.
     */
    val dtr: Boolean? = null,
    val rts: Boolean? = null,
    /** Wait after opening before the first packet, for boards that reset when the port opens. */
    val startupDelayMs: Long = 0,
    /** Extra CDC-ACM devices that the stock prober does not recognise. */
    val extraCdcAcmDevices: List<UsbId> = emptyList(),
) {
    init {
        require(baudRate > 0) { "baudRate must be > 0" }
        require(portIndex >= 0) { "portIndex must be >= 0" }
        require(writeTimeoutMs > 0) { "writeTimeoutMs must be > 0" }
        require(startupDelayMs >= 0) { "startupDelayMs must be >= 0" }
    }
}
