package com.damar.hidcontroller.protocol

import com.damar.hidcontroller.protocol.SerialMouseProtocol.Packet
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.random.Random

class SerialMouseProtocolTest {

    // Feeds one contiguous burst (87 us per byte at 115200 baud), then lets the line go idle.
    private fun decodeAll(bytes: ByteArray, decoder: SerialMouseProtocol.Decoder = SerialMouseProtocol.Decoder()): List<Packet> {
        val out = mutableListOf<Packet>()
        var t = 0L
        for (b in bytes) {
            decoder.feed(b, t)?.let(out::add)
            t += 87
        }
        decoder.poll(t + 10_000)?.let(out::add)
        return out
    }

    @Test
    fun `encode lays out header dx dy buttons`() {
        val bytes = SerialMouseProtocol.encode(dx = -5, dy = 100, buttons = 0x03)
        assertArrayEquals(byteArrayOf(0x80.toByte(), (-5).toByte(), 100, 0x03), bytes)
    }

    @Test
    fun `encode never emits the header byte in the payload`() {
        val bytes = SerialMouseProtocol.encode(dx = -128, dy = -1000, buttons = 0xFF)
        assertEquals(-127, bytes[1].toInt())
        assertEquals(-127, bytes[2].toInt())
        assertEquals(0x1F, bytes[3].toInt())
    }

    @Test
    fun `round trip`() {
        val bytes = SerialMouseProtocol.encode(12, -34, 0x05) + SerialMouseProtocol.encode(-127, 127, 0)
        assertEquals(listOf(Packet(12, -34, 0x05), Packet(-127, 127, 0)), decodeAll(bytes))
    }

    @Test
    fun `decoder resynchronises after a lost byte`() {
        val first = SerialMouseProtocol.encode(1, 2, 0)
        val second = SerialMouseProtocol.encode(3, 4, 1)
        val corrupted = first.copyOfRange(0, 3) + second // last byte of first packet lost
        val decoder = SerialMouseProtocol.Decoder()
        assertEquals(listOf(Packet(3, 4, 1)), decodeAll(corrupted, decoder))
        assertEquals(1, decoder.droppedFrames)
    }

    @Test
    fun `reserved button bits invalidate the frame`() {
        val bytes = byteArrayOf(0x80.toByte(), 1, 1, 0x40)
        assertTrue(decodeAll(bytes).isEmpty())
    }

    @Test
    fun `a stalled partial frame is discarded`() {
        val decoder = SerialMouseProtocol.Decoder()
        val bytes = SerialMouseProtocol.encode(5, 5, 0)
        assertNull(decoder.feed(bytes[0], 0))
        assertNull(decoder.feed(bytes[1], 10))
        assertNull(decoder.feed(bytes[2], 200_000)) // too late
        assertNull(decoder.feed(bytes[3], 200_001))
        assertNull(decoder.poll(1_000_000))
        assertEquals(1, decoder.droppedFrames)
    }

    @Test
    fun `a complete frame is confirmed by the next header or an idle line`() {
        val decoder = SerialMouseProtocol.Decoder(commitIdleUs = 500)
        SerialMouseProtocol.encode(9, 8, 1).forEach { assertNull(decoder.feed(it, 0)) }
        assertNull(decoder.poll(499))
        assertEquals(Packet(9, 8, 1), decoder.poll(500))
        assertNull(decoder.poll(10_000)) // only once

        SerialMouseProtocol.encode(1, 1, 0).forEach { assertNull(decoder.feed(it, 20_000)) }
        assertEquals(Packet(1, 1, 0), decoder.feed(SerialMouseProtocol.HEADER.toByte(), 20_001))
    }

    @Test
    fun `a spliced frame from two lost bytes is rejected`() {
        val a = SerialMouseProtocol.encode(-42, -108, 20)
        val b = SerialMouseProtocol.encode(3, 4, 5)
        // dy of the first packet and the header of the second are lost.
        val bytes = byteArrayOf(a[0], a[1], a[3], b[1], b[2], b[3])
        assertTrue(decodeAll(bytes).isEmpty())
    }

    @Test
    fun `commit idle time follows the baud rate`() {
        assertEquals(694, SerialMouseProtocol.commitIdleUs(115_200))
        assertEquals(300, SerialMouseProtocol.commitIdleUs(921_600))
    }

    @Test
    fun `byte loss never produces a packet that was not sent`() {
        val random = Random(42)
        val sent = List(5_000) {
            Packet(random.nextInt(-127, 128), random.nextInt(-127, 128), random.nextInt(0, 32))
        }
        val stream = sent.flatMap { SerialMouseProtocol.encode(it.dx, it.dy, it.buttons).toList() }
            .filter { random.nextFloat() > 0.02f } // drop 2% of bytes
            .toByteArray()
        val received = decodeAll(stream)

        // Every received packet must be one of the sent packets, in order.
        var i = 0
        for (packet in received) {
            while (i < sent.size && sent[i] != packet) i++
            assertTrue("decoded a packet that was never sent: $packet", i < sent.size)
            i++
        }
        assertTrue("most packets should survive: ${received.size}", received.size > sent.size * 0.85)
    }
}
