package com.damar.hidcontroller

/** Mouse buttons and their bit in the HID button byte (and the serial packet's click byte). */
public enum class MouseButton(public val mask: Int) {
    LEFT(0x01),
    RIGHT(0x02),
    MIDDLE(0x04),
    BACK(0x08),
    FORWARD(0x10),
}
