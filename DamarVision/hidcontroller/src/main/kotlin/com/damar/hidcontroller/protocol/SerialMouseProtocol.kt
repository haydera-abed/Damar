package com.damar.hidcontroller.protocol

/**
 * Wire format between the phone and the ESP32-S3 / ATmega32U4 bridge.
 *
 * Every packet is 4 bytes:
 *
 * | byte | meaning                                                         |
 * |------|-----------------------------------------------------------------|
 * | 0    | header, always `0x80`                                           |
 * | 1    | dx, int8 in -127..127                                           |
 * | 2    | dy, int8 in -127..127 (positive = down)                         |
 * | 3    | button state bitmask: bit0 left, 1 right, 2 middle, 3 back, 4 forward; bits 5-7 must be 0 |
 *
 * The packet carries the full button *state*, not a click event, so press-and-hold and drag work and a
 * lost packet is corrected by the next one.
 *
 * Framing needs no escaping or checksum: 0x80 is -128 as int8, which is never sent as dx/dy, and it
 * has bit 7 set, which a valid button byte never has. So 0x80 appears only as a header, and a receiver
 * that lost a byte resynchronises on the next packet.
 *
 * The receiver accepts a complete frame only once it is confirmed, by the next header or by a few
 * idle byte times. Otherwise two lost bytes close together (a dy byte and the next header, say)
 * could splice a valid-looking frame with made-up button bits out of two packets. With the rule, a
 * forgery needs at least four lost bytes in one packet's span. So each packet must be written as one
 * contiguous burst, which [encode] plus a single port write does.
 *
 * The firmware mirror of this file is `firmware/hid_mouse_bridge/mouse_protocol.h`.
 */
public object SerialMouseProtocol {
    public const val HEADER: Int = 0x80
    public const val PACKET_SIZE: Int = 4
    public const val MAX_DELTA: Int = 127
    public const val BUTTON_MASK: Int = 0x1F
    public const val RESERVED_MASK: Int = 0xE0
    public const val DEFAULT_BAUD_RATE: Int = 115_200

    /** Matches `kInterByteTimeoutUs` in the firmware: a partial packet older than this is dropped. */
    public const val INTER_BYTE_TIMEOUT_US: Long = 50_000

    /** Idle time that confirms a frame: 8 byte times at [baudRate], at least 300 us (firmware: `commitIdleUsForBaud`). */
    public fun commitIdleUs(baudRate: Int): Long = maxOf(80_000_000L / baudRate, 300L)

    /**
     * Encodes one packet into [out] at [offset]. Deltas are clamped to -127..127 and unknown button bits
     * are cleared, so the result is always a valid packet.
     */
    public fun encode(
        dx: Int,
        dy: Int,
        buttons: Int,
        out: ByteArray = ByteArray(PACKET_SIZE),
        offset: Int = 0,
    ): ByteArray {
        require(offset >= 0 && out.size - offset >= PACKET_SIZE) { "buffer too small for a packet" }
        out[offset] = HEADER.toByte()
        out[offset + 1] = dx.coerceIn(-MAX_DELTA, MAX_DELTA).toByte()
        out[offset + 2] = dy.coerceIn(-MAX_DELTA, MAX_DELTA).toByte()
        out[offset + 3] = (buttons and BUTTON_MASK).toByte()
        return out
    }

    public data class Packet(val dx: Int, val dy: Int, val buttons: Int)

    /**
     * Byte-at-a-time decoder with the same rules as the firmware parser. Used for tests and for
     * loopback diagnostics. Times are in microseconds from any monotonic origin.
     */
    public class Decoder(
        private val commitIdleUs: Long = commitIdleUs(DEFAULT_BAUD_RATE),
        private val interByteTimeoutUs: Long = INTER_BYTE_TIMEOUT_US,
    ) {
        private enum class State { IDLE, COLLECTING, COMPLETE }

        private val payload = IntArray(PACKET_SIZE - 1)
        private var index = 0
        private var state = State.IDLE
        private var lastByteAtUs = 0L

        /** Frames that were started but not completed, spliced, or had reserved bits set. */
        public var droppedFrames: Long = 0
            private set

        /** Feeds one byte received at [nowUs]; returns the previous frame when this byte confirms it. */
        public fun feed(byte: Byte, nowUs: Long): Packet? {
            val b = byte.toInt() and 0xFF
            if (b == HEADER) {
                val confirmed = if (state == State.COMPLETE) current() else null
                if (state == State.COLLECTING) droppedFrames++
                state = State.COLLECTING
                index = 0
                lastByteAtUs = nowUs
                return confirmed
            }
            when (state) {
                State.IDLE -> return null // stray byte between frames
                State.COMPLETE -> { // a fourth payload byte: the frame was spliced
                    droppedFrames++
                    state = State.IDLE
                    return null
                }
                State.COLLECTING -> Unit
            }
            if (nowUs - lastByteAtUs > interByteTimeoutUs) {
                droppedFrames++
                state = State.IDLE
                return null
            }
            lastByteAtUs = nowUs
            payload[index++] = b
            if (index == payload.size) {
                if (payload[2] and RESERVED_MASK != 0) {
                    droppedFrames++
                    state = State.IDLE
                } else {
                    state = State.COMPLETE
                }
            }
            return null
        }

        /** Call when no byte is waiting: returns a complete frame once the line has been idle long enough. */
        public fun poll(nowUs: Long): Packet? {
            val idle = nowUs - lastByteAtUs
            if (state == State.COMPLETE && idle >= commitIdleUs) {
                state = State.IDLE
                return current()
            }
            if (state == State.COLLECTING && idle > interByteTimeoutUs) {
                droppedFrames++
                state = State.IDLE
            }
            return null
        }

        public fun reset() {
            state = State.IDLE
            index = 0
        }

        private fun current() = Packet(dx = payload[0].toByte().toInt(), dy = payload[1].toByte().toInt(), buttons = payload[2])
    }
}
