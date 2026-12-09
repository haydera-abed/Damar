package com.damar.vision.detector

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Test

class NmsTest {

    private fun candidates(vararg boxes: FloatArray) = Candidates(2).apply {
        for (b in boxes) add(b[0], b[1], b[2], b[3], b[4], b[5].toInt())
    }

    @Test
    fun keepsHighestScoringOfOverlappingBoxes() {
        val c = candidates(
            floatArrayOf(10f, 10f, 50f, 50f, 0.6f, 0f),
            floatArrayOf(12f, 12f, 52f, 52f, 0.9f, 0f),
            floatArrayOf(100f, 100f, 140f, 140f, 0.5f, 0f),
        )
        assertArrayEquals(intArrayOf(1, 2), Nms(iouThreshold = 0.5f).run(c))
    }

    @Test
    fun suppressionIsPerClassUnlessAgnostic() {
        val c = candidates(
            floatArrayOf(10f, 10f, 50f, 50f, 0.9f, 0f),
            floatArrayOf(10f, 10f, 50f, 50f, 0.8f, 1f),
        )
        assertEquals(2, Nms(iouThreshold = 0.5f).run(c).size)
        assertArrayEquals(intArrayOf(0), Nms(iouThreshold = 0.5f, classAgnostic = true).run(c))
    }

    @Test
    fun respectsMaxDetections() {
        val c = Candidates()
        for (i in 0 until 50) c.add(i * 20f, 0f, i * 20f + 10f, 10f, i / 100f, 0)
        val kept = Nms(maxDetections = 5).run(c)
        assertArrayEquals(intArrayOf(49, 48, 47, 46, 45), kept)
    }

    @Test
    fun emptyInput() {
        assertEquals(0, Nms().run(Candidates()).size)
    }

    @Test
    fun iouOfIdenticalAndDisjointBoxes() {
        val c = candidates(
            floatArrayOf(0f, 0f, 10f, 10f, 1f, 0f),
            floatArrayOf(0f, 0f, 10f, 10f, 1f, 0f),
            floatArrayOf(20f, 20f, 30f, 30f, 1f, 0f),
            floatArrayOf(5f, 0f, 15f, 10f, 1f, 0f),
        )
        assertEquals(1f, Nms.iou(c, 0, 1), 1e-6f)
        assertEquals(0f, Nms.iou(c, 0, 2), 1e-6f)
        assertEquals(50f / 150f, Nms.iou(c, 0, 3), 1e-6f)
    }
}
