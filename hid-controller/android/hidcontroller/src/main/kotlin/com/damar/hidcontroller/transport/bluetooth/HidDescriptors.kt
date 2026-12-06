package com.damar.hidcontroller.transport.bluetooth

/** HID report descriptor for a 5-button mouse with wheel, using report ID [MOUSE_REPORT_ID]. */
internal object HidDescriptors {
    const val MOUSE_REPORT_ID: Int = 1

    /** buttons, x, y, wheel (report ID is passed separately to `sendReport`). */
    const val MOUSE_REPORT_SIZE: Int = 4

    /** Boot protocol mouse report: buttons, x, y. */
    const val BOOT_REPORT_SIZE: Int = 3

    val MOUSE_REPORT_DESCRIPTOR: ByteArray = bytes(
        0x05, 0x01, //       Usage Page (Generic Desktop)
        0x09, 0x02, //       Usage (Mouse)
        0xA1, 0x01, //       Collection (Application)
        0x85, MOUSE_REPORT_ID, //   Report ID
        0x09, 0x01, //         Usage (Pointer)
        0xA1, 0x00, //         Collection (Physical)
        0x05, 0x09, //           Usage Page (Button)
        0x19, 0x01, //           Usage Minimum (Button 1)
        0x29, 0x05, //           Usage Maximum (Button 5)
        0x15, 0x00, //           Logical Minimum (0)
        0x25, 0x01, //           Logical Maximum (1)
        0x95, 0x05, //           Report Count (5)
        0x75, 0x01, //           Report Size (1)
        0x81, 0x02, //           Input (Data, Variable, Absolute)  ; 5 button bits
        0x95, 0x01, //           Report Count (1)
        0x75, 0x03, //           Report Size (3)
        0x81, 0x03, //           Input (Constant, Variable, Absolute) ; 3 bits padding
        0x05, 0x01, //           Usage Page (Generic Desktop)
        0x09, 0x30, //           Usage (X)
        0x09, 0x31, //           Usage (Y)
        0x09, 0x38, //           Usage (Wheel)
        0x15, 0x81, //           Logical Minimum (-127)
        0x25, 0x7F, //           Logical Maximum (127)
        0x75, 0x08, //           Report Size (8)
        0x95, 0x03, //           Report Count (3)
        0x81, 0x06, //           Input (Data, Variable, Relative)  ; X, Y, Wheel
        0xC0, //             End Collection
        0xC0, //           End Collection
    )

    private fun bytes(vararg values: Int): ByteArray = ByteArray(values.size) { values[it].toByte() }
}
