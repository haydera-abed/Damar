package com.damar.vision.detector

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Test

class CandidatesTest {

    @Test
    fun retainClassesDropsDisabledAndKeepsOrder() {
        val c = Candidates(2)
        c.add(0f, 0f, 1f, 1f, 0.9f, 0)
        c.add(1f, 1f, 2f, 2f, 0.8f, 1)
        c.add(2f, 2f, 3f, 3f, 0.7f, 2)
        c.add(3f, 3f, 4f, 4f, 0.6f, 1)
        c.add(4f, 4f, 5f, 5f, 0.5f, 7) // beyond the mask: stays enabled

        c.retainClasses(booleanArrayOf(true, false, true))

        assertEquals(3, c.size)
        assertArrayEquals(intArrayOf(0, 2, 7), c.classId.copyOf(c.size))
        assertArrayEquals(floatArrayOf(0.9f, 0.7f, 0.5f), c.score.copyOf(c.size), 0f)
        assertEquals(2f, c.x1[1], 0f)
        assertEquals(5f, c.y2[2], 0f)
    }

    @Test
    fun retainClassesWithEverythingOffEmptiesTheBuffer() {
        val c = Candidates()
        c.add(0f, 0f, 1f, 1f, 0.9f, 0)
        c.add(0f, 0f, 1f, 1f, 0.9f, 1)
        c.retainClasses(booleanArrayOf(false, false))
        assertEquals(0, c.size)
        assertEquals(0, Nms().run(c).size)
    }
}
