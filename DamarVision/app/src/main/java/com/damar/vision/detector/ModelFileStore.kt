package com.damar.vision.detector

import java.io.File
import java.io.IOException
import java.io.InputStream

/**
 * Writes model files (and their `.txt` label sidecars) into one folder, safely: names are reduced to a
 * plain file name and checked against an allow-list, data goes to a `.part` file first and is renamed
 * into place only once complete, and an optional size limit and expected length are enforced.
 *
 * Plain JVM code (no Android types) so the upload server built on it can be tested off-device.
 */
class ModelFileStore(val dir: File, private val maxBytes: Long = DEFAULT_MAX_BYTES) {

    /**
     * Saves [input] as [name], replacing a file of the same name. When [expectedLength] is not negative
     * the stream must hold exactly that many bytes. Returns the saved file.
     */
    @Throws(IOException::class)
    fun save(name: String, input: InputStream, expectedLength: Long = -1): File {
        val safe = validateName(name)
        if (expectedLength > maxBytes) throw IOException("$safe is larger than the ${maxBytes / MB} MB limit")
        if (!dir.isDirectory && !dir.mkdirs()) throw IOException("Cannot create ${dir.path}")

        val tmp = File(dir, "$safe.part")
        try {
            var total = 0L
            tmp.outputStream().use { out ->
                val buf = ByteArray(1 shl 16)
                while (true) {
                    val want = if (expectedLength >= 0) minOf(buf.size.toLong(), expectedLength - total).toInt() else buf.size
                    if (want == 0) break
                    val n = input.read(buf, 0, want)
                    if (n < 0) break
                    total += n
                    if (total > maxBytes) throw IOException("$safe is larger than the ${maxBytes / MB} MB limit")
                    out.write(buf, 0, n)
                }
            }
            if (expectedLength >= 0 && total != expectedLength) {
                throw IOException("Upload of $safe ended early ($total of $expectedLength bytes)")
            }
            if (total == 0L) throw IOException("$safe is empty")
            val target = File(dir, safe)
            if (target.exists() && !target.delete()) throw IOException("Cannot replace $safe")
            if (!tmp.renameTo(target)) throw IOException("Cannot move $safe into place")
            return target
        } finally {
            tmp.delete()
        }
    }

    /** Models and label files in [dir], sorted by name. */
    fun list(): List<File> = dir.listFiles().orEmpty()
        .filter { it.isFile && isAllowed(it.name) }
        .sortedBy { it.name.lowercase() }

    companion object {
        private const val MB = 1024L * 1024L
        /** Generous for mobile detection models (yolo11x float32 is about 220 MB). */
        const val DEFAULT_MAX_BYTES = 512L * MB
        val MODEL_EXTENSIONS = listOf(".tflite", ".lite")
        private const val LABEL_EXTENSION = ".txt"
        private val SAFE_NAME = Regex("""[A-Za-z0-9][A-Za-z0-9._\-+() ]{0,127}""")

        fun isModel(name: String) = MODEL_EXTENSIONS.any { name.endsWith(it, ignoreCase = true) }

        fun isAllowed(name: String) = isModel(name) || name.endsWith(LABEL_EXTENSION, ignoreCase = true)

        /**
         * Returns the plain file name to store [name] under, or throws. Path components are rejected
         * rather than stripped, so `../x.tflite` cannot be mistaken for `x.tflite`.
         */
        @Throws(IOException::class)
        fun validateName(name: String): String {
            val trimmed = name.trim()
            if ('/' in trimmed || '\\' in trimmed || !SAFE_NAME.matches(trimmed) || ".." in trimmed) {
                throw IOException("Invalid file name: $name")
            }
            if (!isAllowed(trimmed)) throw IOException("$trimmed is not a .tflite model or .txt label file")
            return trimmed
        }
    }
}
