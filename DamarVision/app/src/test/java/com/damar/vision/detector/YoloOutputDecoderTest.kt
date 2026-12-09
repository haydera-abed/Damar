package com.damar.vision.detector

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class YoloOutputDecoderTest {

    /** Builds a channels-first [1, 4 + classes, n] tensor with one box at anchor [at]. */
    private fun v8ChannelsFirst(n: Int, classes: Int, at: Int, box: FloatArray, cls: Int, score: Float): FloatArray {
        val c = 4 + classes
        val out = FloatArray(c * n)
        for (k in 0 until 4) out[k * n + at] = box[k]
        out[(4 + cls) * n + at] = score
        return out
    }

    @Test
    fun yolov8ChannelsFirstNormalizedBoxesAreScaledToPixels() {
        val d = YoloOutputDecoder(intArrayOf(1, 6, 2100), labelCount = 2)
        assertEquals(YoloOutputFormat.YOLOV8, d.format)
        assertTrue(d.channelsFirst)
        assertEquals(2, d.numClasses)

        val out = v8ChannelsFirst(2100, 2, at = 7, box = floatArrayOf(0.5f, 0.5f, 0.25f, 0.5f), cls = 1, score = 0.8f)
        val c = Candidates()
        d.decode(out, 320, 320, 0.3f, c)
        assertEquals(1, c.size)
        assertEquals(1, c.classId[0])
        assertEquals(0.8f, c.score[0], 1e-6f)
        assertEquals(120f, c.x1[0], 1e-3f)
        assertEquals(80f, c.y1[0], 1e-3f)
        assertEquals(200f, c.x2[0], 1e-3f)
        assertEquals(240f, c.y2[0], 1e-3f)
    }

    @Test
    fun yolov8PixelBoxesAreLeftAlone() {
        val d = YoloOutputDecoder(intArrayOf(1, 84, 8400), labelCount = 0)
        assertEquals(80, d.numClasses)
        val out = v8ChannelsFirst(8400, 80, at = 100, box = floatArrayOf(320f, 240f, 64f, 32f), cls = 5, score = 0.9f)
        val c = Candidates()
        d.decode(out, 640, 640, 0.25f, c)
        assertEquals(1, c.size)
        assertEquals(288f, c.x1[0], 1e-3f)
        assertEquals(352f, c.x2[0], 1e-3f)
        assertEquals(5, c.classId[0])
    }

    @Test
    fun belowThresholdIsDropped() {
        val d = YoloOutputDecoder(intArrayOf(1, 6, 2100), labelCount = 2)
        val out = v8ChannelsFirst(2100, 2, at = 0, box = floatArrayOf(0.5f, 0.5f, 0.1f, 0.1f), cls = 0, score = 0.2f)
        val c = Candidates()
        d.decode(out, 320, 320, 0.3f, c)
        assertEquals(0, c.size)
    }

    @Test
    fun yolov5RowsFirstMultipliesObjectness() {
        val n = 6300
        val classes = 3
        val ch = 5 + classes
        val d = YoloOutputDecoder(intArrayOf(1, n, ch), labelCount = classes)
        assertEquals(YoloOutputFormat.YOLOV5, d.format)
        assertFalse(d.channelsFirst)
        val out = FloatArray(n * ch)
        val row = 42 * ch
        out[row] = 100f; out[row + 1] = 100f; out[row + 2] = 20f; out[row + 3] = 40f
        out[row + 4] = 0.9f
        out[row + 5 + 2] = 0.5f
        val c = Candidates()
        d.decode(out, 320, 320, 0.4f, c)
        assertEquals(1, c.size)
        assertEquals(0.45f, c.score[0], 1e-6f)
        assertEquals(2, c.classId[0])
        assertEquals(90f, c.x1[0], 1e-3f)
        assertEquals(80f, c.y1[0], 1e-3f)
    }

    @Test
    fun endToEndIsDetectedEvenWithTwoLabels() {
        val d = YoloOutputDecoder(intArrayOf(1, 300, 6), labelCount = 2)
        assertEquals(YoloOutputFormat.END_TO_END, d.format)
        val out = FloatArray(300 * 6)
        out[0] = 0.1f; out[1] = 0.2f; out[2] = 0.3f; out[3] = 0.6f; out[4] = 0.7f; out[5] = 1f
        val c = Candidates()
        d.decode(out, 320, 320, 0.5f, c)
        assertEquals(1, c.size)
        assertEquals(1, c.classId[0])
        assertEquals(32f, c.x1[0], 1e-3f)
        assertEquals(192f, c.y2[0], 1e-3f)
    }

    @Test
    fun twoClassYolov8RowsFirstIsNotMistakenForEndToEnd() {
        val d = YoloOutputDecoder(intArrayOf(1, 2100, 6), labelCount = 2)
        assertEquals(YoloOutputFormat.YOLOV8, d.format)
        assertFalse(d.channelsFirst)
    }

    @Test(expected = IllegalArgumentException::class)
    fun rejectsNonDetectionShapes() {
        YoloOutputDecoder(intArrayOf(1, 2, 3, 4), labelCount = 0)
    }
}
