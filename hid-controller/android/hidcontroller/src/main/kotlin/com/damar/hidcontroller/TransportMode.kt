package com.damar.hidcontroller

/** How mouse reports leave the phone. */
public enum class TransportMode {
    /** The phone itself is a Bluetooth HID mouse (`BluetoothHidDevice`, Android 9+). */
    BLUETOOTH_HID,

    /** Binary packets over a USB-serial adapter to an ESP32-S3 / ATmega32U4 that is a USB HID mouse. */
    USB_SERIAL,
}
