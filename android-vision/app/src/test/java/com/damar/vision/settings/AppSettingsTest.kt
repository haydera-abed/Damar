package com.damar.vision.settings

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class AppSettingsTest {

    @Test
    fun disabledClassesArePerModel() {
        val s = AppSettings()
            .withDisabled("asset:models/a.tflite", setOf(1, 3))
            .withDisabled("file:/x/b.tflite", setOf(0))
        assertEquals(setOf(1, 3), s.disabledFor("asset:models/a.tflite"))
        assertEquals(setOf(0), s.disabledFor("file:/x/b.tflite"))
        assertTrue(s.disabledFor("other").isEmpty())
        assertTrue(s.disabledFor(null).isEmpty())
    }

    @Test
    fun enablingEverythingRemovesTheEntry() {
        val s = AppSettings().withDisabled("m", setOf(2)).withDisabled("m", emptySet())
        assertTrue(s.disabledClasses.isEmpty())
    }
}
