package com.damar.vision.detector

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.ByteArrayInputStream
import java.io.IOException

class ModelFileStoreTest {

    @get:Rule
    val tmp = TemporaryFolder()

    private fun bytes(n: Int) = ByteArrayInputStream(ByteArray(n) { it.toByte() })

    @Test
    fun savesModelAndLabelFiles() {
        val store = ModelFileStore(tmp.newFolder("models"))
        val model = store.save("yolo11n (1).tflite", bytes(1000), expectedLength = 1000)
        store.save("yolo11n (1).txt", "person\ncar\n".byteInputStream())
        assertEquals(1000L, model.length())
        assertEquals(listOf("yolo11n (1).tflite", "yolo11n (1).txt"), store.list().map { it.name })
        assertFalse(store.dir.listFiles()!!.any { it.name.endsWith(".part") })
    }

    @Test
    fun replacesExistingFile() {
        val store = ModelFileStore(tmp.newFolder())
        store.save("m.tflite", bytes(10))
        store.save("m.tflite", bytes(20))
        assertEquals(20L, store.list().single().length())
    }

    @Test
    fun rejectsUnsafeNames() {
        val bad = listOf("../evil.tflite", "a/b.tflite", "..\\x.tflite", ".hidden.tflite", "notes.pdf", "", "x..tflite")
        for (name in bad) {
            try {
                ModelFileStore.validateName(name)
                fail("accepted $name")
            } catch (e: IOException) {
                // expected
            }
        }
        assertEquals("ok-model_v2.tflite", ModelFileStore.validateName(" ok-model_v2.tflite "))
    }

    @Test
    fun shortUploadIsRejectedAndLeavesNoFile() {
        val store = ModelFileStore(tmp.newFolder())
        try {
            store.save("m.tflite", bytes(10), expectedLength = 50)
            fail("short upload accepted")
        } catch (e: IOException) {
            assertTrue(e.message!!.contains("ended early"))
        }
        assertTrue(store.dir.listFiles()!!.isEmpty())
    }

    @Test
    fun enforcesSizeLimit() {
        val store = ModelFileStore(tmp.newFolder(), maxBytes = 100)
        try {
            store.save("big.tflite", bytes(101))
            fail("oversize file accepted")
        } catch (e: IOException) {
            assertTrue(e.message!!.contains("limit"))
        }
        try {
            store.save("big.tflite", bytes(10), expectedLength = 1000)
            fail("oversize declared length accepted")
        } catch (e: IOException) {
            // expected: refused before reading
        }
        assertTrue(store.list().isEmpty())
    }

    @Test
    fun rejectsEmptyFile() {
        val store = ModelFileStore(tmp.newFolder())
        try {
            store.save("m.tflite", bytes(0))
            fail("empty file accepted")
        } catch (e: IOException) {
            // expected
        }
    }
}
