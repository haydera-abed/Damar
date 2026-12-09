package com.damar.vision.detector

import org.junit.Assert.assertEquals
import org.junit.Test
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream

class ModelMetadataTest {

    private fun modelWithAppendedZip(text: String, compress: Boolean): ByteBuffer {
        val fakeFlatbuffer = ByteArray(4096) { (it * 31).toByte() }
        val zip = ByteArrayOutputStream()
        ZipOutputStream(zip).use { z ->
            val bytes = text.toByteArray()
            val entry = ZipEntry("metadata.txt")
            if (!compress) {
                entry.method = ZipEntry.STORED
                entry.size = bytes.size.toLong()
                entry.compressedSize = bytes.size.toLong()
                entry.crc = java.util.zip.CRC32().apply { update(bytes) }.value
            }
            z.putNextEntry(entry)
            z.write(bytes)
            z.closeEntry()
        }
        // Offsets inside the ZIP are relative to the ZIP start, not the file: exercises the delta logic.
        return ByteBuffer.wrap(fakeFlatbuffer + zip.toByteArray())
    }

    private val ultralytics =
        "{'description': 'Ultralytics YOLO11n model', 'stride': 32, 'task': 'detect', " +
            "'names': {0: 'person', 1: 'bicycle', 2: \"o'clock\"}, 'imgsz': [320, 320]}"

    @Test
    fun readsStoredPythonDictMetadata() {
        assertEquals(listOf("person", "bicycle", "o'clock"), ModelMetadata.readLabels(modelWithAppendedZip(ultralytics, false)))
    }

    @Test
    fun readsDeflatedMetadata() {
        assertEquals(listOf("person", "bicycle", "o'clock"), ModelMetadata.readLabels(modelWithAppendedZip(ultralytics, true)))
    }

    @Test
    fun parsesJsonAndListForms() {
        assertEquals(listOf("a", "b"), ModelMetadata.parseNames("""{"names": {"0": "a", "1": "b"}}"""))
        assertEquals(listOf("x", "y"), ModelMetadata.parseNames("""{"names": ["x", "y"]}"""))
    }

    @Test
    fun fillsGapsInSparseNames() {
        assertEquals(listOf("a", "class 1", "c"), ModelMetadata.parseNames("{'names': {0: 'a', 2: 'c'}}"))
    }

    @Test
    fun modelWithoutMetadataHasNoLabels() {
        assertEquals(emptyList<String>(), ModelMetadata.readLabels(ByteBuffer.wrap(ByteArray(1000) { 7 })))
    }
}
