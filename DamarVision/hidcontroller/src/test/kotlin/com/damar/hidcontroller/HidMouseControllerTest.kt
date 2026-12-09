package com.damar.hidcontroller

import com.damar.hidcontroller.transport.MouseReport
import com.damar.hidcontroller.transport.MouseTransport
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class HidMouseControllerTest {

    private class FakeTransport(override val mode: TransportMode, override val supportsWheel: Boolean = true) : MouseTransport {
        val reports = mutableListOf<MouseReport>()
        override val state = MutableStateFlow<ConnectionState>(ConnectionState.Idle)
        var disconnected = false
        override suspend fun connect() {
            state.value = ConnectionState.Connected("fake")
        }
        override suspend fun send(report: MouseReport): Boolean {
            reports += report
            return true
        }
        override suspend fun disconnect() {
            disconnected = true
            state.value = ConnectionState.Idle
        }
    }

    private fun TestScope.newController(
        transports: MutableList<FakeTransport>,
        config: ControllerConfig = ControllerConfig(),
        supportsWheel: Boolean = true,
    ): HidMouseController {
        val dispatcher = StandardTestDispatcher(testScheduler)
        return HidMouseController(
            initialConfig = config,
            transportFactory = { mode, _ -> FakeTransport(mode, supportsWheel).also { transports += it } },
            dispatcher = dispatcher,
            nanoTime = { testScheduler.currentTime * 1_000_000 },
        )
    }

    @Test
    fun `motion is scaled, split and delivered`() = runTest {
        val transports = mutableListOf<FakeTransport>()
        val controller = newController(transports, ControllerConfig(motion = com.damar.hidcontroller.motion.MotionConfig(sensitivityX = 2f)))
        controller.connect(TransportMode.USB_SERIAL)
        runCurrent()
        controller.move(100f, 10f)
        advanceTimeBy(100)
        val reports = transports.single().reports
        assertEquals(200, reports.sumOf { it.dx })
        assertEquals(10, reports.sumOf { it.dy })
        assertTrue(reports.all { it.dx in -127..127 })
        controller.close()
        runCurrent()
    }

    @Test
    fun `click sends press then release after the click duration`() = runTest {
        val transports = mutableListOf<FakeTransport>()
        val controller = newController(transports, ControllerConfig(clickDurationMs = 30))
        controller.connect(TransportMode.BLUETOOTH_HID)
        runCurrent()
        controller.click(MouseButton.RIGHT)
        advanceTimeBy(10)
        assertEquals(listOf(MouseReport(0x02, 0, 0)), transports.single().reports)
        advanceTimeBy(40)
        assertEquals(listOf(MouseReport(0x02, 0, 0), MouseReport(0, 0, 0)), transports.single().reports)
        controller.close()
        runCurrent()
    }

    @Test
    fun `motion submitted before a press is sent before it`() = runTest {
        val transports = mutableListOf<FakeTransport>()
        val controller = newController(transports)
        controller.connect(TransportMode.USB_SERIAL)
        runCurrent()
        controller.move(5f, 5f)
        controller.press(MouseButton.LEFT)
        runCurrent()
        assertEquals(listOf(MouseReport(0, 5, 5), MouseReport(1, 0, 0)), transports.single().reports.take(2))
        controller.close()
        runCurrent()
    }

    @Test
    fun `held buttons are re-sent as a heartbeat and released on disconnect`() = runTest {
        val transports = mutableListOf<FakeTransport>()
        val controller = newController(transports, ControllerConfig(heartbeatIntervalMs = 250))
        controller.connect(TransportMode.USB_SERIAL)
        runCurrent()
        controller.press(MouseButton.LEFT)
        advanceTimeBy(1_000)
        val transport = transports.single()
        val heartbeats = transport.reports.count { it == MouseReport(1, 0, 0) }
        assertTrue("expected the press plus ~4 heartbeats, got $heartbeats", heartbeats in 4..6)

        controller.disconnect()
        runCurrent()
        assertEquals(MouseReport(0, 0, 0), transport.reports.last())
        assertTrue(transport.disconnected)
        controller.close()
        runCurrent()
    }

    @Test
    fun `switching mode tears down the previous transport`() = runTest {
        val transports = mutableListOf<FakeTransport>()
        val controller = newController(transports)
        controller.connect(TransportMode.USB_SERIAL)
        controller.connect(TransportMode.BLUETOOTH_HID)
        runCurrent()
        assertEquals(2, transports.size)
        assertTrue(transports[0].disconnected)
        assertEquals(TransportMode.BLUETOOTH_HID, controller.mode.value)
        assertTrue(controller.connectionState.value is ConnectionState.Connected)
        controller.close()
        runCurrent()
    }

    @Test
    fun `scroll is split into wheel reports and skipped without wheel support`() = runTest {
        val transports = mutableListOf<FakeTransport>()
        val controller = newController(transports)
        controller.connect(TransportMode.BLUETOOTH_HID)
        runCurrent()
        controller.scroll(200)
        runCurrent()
        assertEquals(listOf(127, 73), transports.single().reports.map { it.wheel })
        controller.close()
        runCurrent()

        val serialTransports = mutableListOf<FakeTransport>()
        val serial = newController(serialTransports, supportsWheel = false)
        serial.connect(TransportMode.USB_SERIAL)
        runCurrent()
        serial.scroll(3)
        runCurrent()
        assertTrue(serialTransports.single().reports.isEmpty())
        serial.close()
        runCurrent()
    }

    @Test
    fun `input while disconnected is dropped`() = runTest {
        val transports = mutableListOf<FakeTransport>()
        val controller = newController(transports)
        controller.move(50f, 50f)
        controller.click()
        advanceTimeBy(100)
        controller.connect(TransportMode.USB_SERIAL)
        advanceTimeBy(100)
        assertTrue(transports.single().reports.isEmpty())
        controller.close()
        runCurrent()
    }
}
