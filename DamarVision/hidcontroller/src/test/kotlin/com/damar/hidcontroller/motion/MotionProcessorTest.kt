package com.damar.hidcontroller.motion

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs

class MotionProcessorTest {

    private fun drain(p: MotionProcessor, maxTicks: Int = 10_000): Pair<Int, Int> {
        var sx = 0
        var sy = 0
        var n = 0
        while (!p.isIdle && n++ < maxTicks) {
            val d = p.tick()
            assertTrue(abs(d.dx) <= 127 && abs(d.dy) <= 127)
            sx += d.dx
            sy += d.dy
        }
        return sx to sy
    }

    @Test
    fun `sensitivity scales each axis`() {
        val p = MotionProcessor(MotionConfig(sensitivityX = 2f, sensitivityY = 0.5f))
        p.submit(10f, 10f)
        assertEquals(MotionDelta(20, 5), p.tick())
    }

    @Test
    fun `inversion flips the axis`() {
        val p = MotionProcessor(MotionConfig(invertX = true, invertY = true))
        p.submit(3f, -4f)
        assertEquals(MotionDelta(-3, 4), p.tick())
    }

    @Test
    fun `sub-count motion accumulates instead of being lost`() {
        val p = MotionProcessor()
        var total = 0
        repeat(10) {
            p.submit(0.3f, 0f)
            total += p.tick().dx
        }
        assertEquals(3, total)
    }

    @Test
    fun `large motion is split into reports of at most 127`() {
        val p = MotionProcessor()
        p.submit(300f, -300f)
        assertEquals(MotionDelta(127, -127), p.tick())
        assertEquals(MotionDelta(127, -127), p.tick())
        assertEquals(MotionDelta(46, -46), p.tick())
        assertTrue(p.isIdle)
    }

    @Test
    fun `backlog is capped`() {
        val p = MotionProcessor(MotionConfig(maxBacklog = 200f))
        p.submit(10_000f, 0f)
        assertEquals(200, drain(p).first)
    }

    @Test
    fun `radial deadzone drops small samples and passes large ones unchanged`() {
        val p = MotionProcessor(MotionConfig(deadzone = 2f, deadzoneMode = DeadzoneMode.RADIAL))
        p.submit(1f, 1f) // length 1.41
        assertEquals(MotionDelta.ZERO, p.tick())
        p.submit(3f, 4f)
        assertEquals(MotionDelta(3, 4), p.tick())
    }

    @Test
    fun `scaled radial deadzone shortens the vector by the deadzone`() {
        val p = MotionProcessor(MotionConfig(deadzone = 5f, deadzoneMode = DeadzoneMode.RADIAL_SCALED))
        p.submit(30f, 40f) // length 50 -> 45, same direction
        assertEquals(MotionDelta(27, 36), p.tick())
    }

    @Test
    fun `axial deadzone works per axis`() {
        val p = MotionProcessor(MotionConfig(deadzone = 2f, deadzoneMode = DeadzoneMode.AXIAL))
        p.submit(1.5f, -10f)
        assertEquals(MotionDelta(0, -8), p.tick())
    }

    @Test
    fun `smoothing delays motion but preserves total distance`() {
        val p = MotionProcessor(MotionConfig(smoothing = 0.8f))
        p.submit(100f, -50f)
        val first = p.tick()
        assertTrue("first tick should be damped: $first", first.dx in 1..30)
        val (rx, ry) = drain(p)
        assertEquals(100, first.dx + rx)
        assertEquals(-50, first.dy + ry)
        assertTrue(p.isIdle)
    }

    @Test
    fun `non finite input is ignored`() {
        val p = MotionProcessor()
        p.submit(Float.NaN, 1f)
        p.submit(Float.POSITIVE_INFINITY, 1f)
        assertTrue(p.isIdle)
    }

    @Test
    fun `reset clears owed motion`() {
        val p = MotionProcessor()
        p.submit(500f, 0f)
        p.tick()
        assertFalse(p.isIdle)
        p.reset()
        assertTrue(p.isIdle)
        assertEquals(MotionDelta.ZERO, p.tick())
    }

    @Test(expected = IllegalArgumentException::class)
    fun `smoothing above the maximum is rejected`() {
        MotionConfig(smoothing = 0.99f)
    }

    @Test(expected = IllegalArgumentException::class)
    fun `negative deadzone is rejected`() {
        MotionConfig(deadzone = -1f)
    }
}
