package com.damar.vision.detector

import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.zip.Inflater

/**
 * Reads the class names Ultralytics embeds in exported models.
 *
 * Ultralytics appends a small ZIP archive to the end of the `.tflite` flatbuffer, holding a single text
 * file with the model's metadata as a Python dict or JSON (`{'names': {0: 'person', ...}, ...}`). The
 * interpreter ignores the trailing bytes. This parser finds the ZIP through its end-of-central-directory
 * record, so it works whether the archive's offsets are relative to the ZIP or to the whole file.
 */
object ModelMetadata {

    /** Class names in index order, or an empty list when the model carries none. */
    fun readLabels(model: ByteBuffer): List<String> {
        val text = readEmbeddedText(model) ?: return emptyList()
        return parseNames(text)
    }

    /** The first file inside the appended ZIP, decoded as UTF-8, or null. */
    fun readEmbeddedText(model: ByteBuffer): String? = try {
        parseZipEntry(model)
    } catch (e: IndexOutOfBoundsException) {
        null
    } catch (e: java.util.zip.DataFormatException) {
        null
    }

    private fun parseZipEntry(model: ByteBuffer): String? {
        val buf = model.duplicate().order(ByteOrder.LITTLE_ENDIAN)
        buf.clear()
        val eocd = findEocd(buf) ?: return null
        val cdSize = buf.getInt(eocd + 12).toLong() and 0xFFFFFFFFL
        val cdOffsetRecorded = buf.getInt(eocd + 16).toLong() and 0xFFFFFFFFL
        val cdStart = eocd - cdSize
        if (cdStart < 0 || buf.getInt(cdStart.toInt()) != CENTRAL_SIG) return null
        // Shift between offsets as recorded and where things really are in this buffer.
        val delta = cdStart - cdOffsetRecorded
        val localRecorded = buf.getInt(cdStart.toInt() + 42).toLong() and 0xFFFFFFFFL
        val local = (localRecorded + delta).toInt()
        if (local < 0 || buf.getInt(local) != LOCAL_SIG) return null

        val method = buf.getShort(local + 8).toInt() and 0xFFFF
        // Sizes come from the central directory: with a data descriptor (flag bit 3, used by streaming
        // writers) the local header holds zeros.
        val compressedSize = buf.getInt(cdStart.toInt() + 20)
        val uncompressedSize = buf.getInt(cdStart.toInt() + 24)
        val nameLen = buf.getShort(local + 26).toInt() and 0xFFFF
        val extraLen = buf.getShort(local + 28).toInt() and 0xFFFF
        val dataStart = local + 30 + nameLen + extraLen
        if (compressedSize < 0 || uncompressedSize < 0 || uncompressedSize > MAX_METADATA_BYTES) return null
        if (dataStart + compressedSize > buf.limit()) return null

        val compressed = ByteArray(compressedSize)
        buf.position(dataStart)
        buf.get(compressed)
        val bytes = when (method) {
            0 -> compressed
            8 -> Inflater(true).run {
                try {
                    setInput(compressed)
                    val out = ByteArray(uncompressedSize)
                    var n = 0
                    while (n < out.size && !finished()) {
                        val r = inflate(out, n, out.size - n)
                        if (r == 0 && (needsInput() || needsDictionary())) break
                        n += r
                    }
                    out.copyOf(n)
                } finally {
                    end()
                }
            }
            else -> return null
        }
        return String(bytes, Charsets.UTF_8)
    }

    /**
     * Pulls the `names` mapping out of a Python-dict or JSON metadata string. Accepts `{0: 'a'}`,
     * `{"0": "a"}` and list form `['a', 'b']`.
     */
    fun parseNames(text: String): List<String> {
        val key = Regex("""['"]names['"]\s*:\s*""").find(text) ?: return emptyList()
        val start = key.range.last + 1
        if (start >= text.length) return emptyList()
        val open = text[start]
        val close = when (open) {
            '{' -> '}'
            '[' -> ']'
            else -> return emptyList()
        }
        val end = matchingBracket(text, start, open, close) ?: return emptyList()
        val body = text.substring(start + 1, end)

        return if (open == '{') {
            val entries = Regex("""['"]?(\d+)['"]?\s*:\s*(['"])((?:\\.|(?!\2).)*)\2""")
                .findAll(body)
                .associate { it.groupValues[1].toInt() to unescape(it.groupValues[3]) }
            if (entries.isEmpty()) return emptyList()
            val max = entries.keys.max()
            List(max + 1) { entries[it] ?: "class $it" }
        } else {
            Regex("""(['"])((?:\\.|(?!\1).)*)\1""").findAll(body).map { unescape(it.groupValues[2]) }.toList()
        }
    }

    private fun matchingBracket(text: String, openAt: Int, open: Char, close: Char): Int? {
        var depth = 0
        var quote: Char? = null
        var i = openAt
        while (i < text.length) {
            val ch = text[i]
            if (quote != null) {
                if (ch == '\\') i++ else if (ch == quote) quote = null
            } else when (ch) {
                '\'', '"' -> quote = ch
                open -> depth++
                close -> if (--depth == 0) return i
            }
            i++
        }
        return null
    }

    private fun unescape(s: String) = s.replace("\\'", "'").replace("\\\"", "\"").replace("\\\\", "\\")

    private fun findEocd(buf: ByteBuffer): Int? {
        val limit = buf.limit()
        val earliest = maxOf(0, limit - EOCD_MIN - 0xFFFF)
        var i = limit - EOCD_MIN
        while (i >= earliest) {
            if (buf.getInt(i) == EOCD_SIG) return i
            i--
        }
        return null
    }

    private const val LOCAL_SIG = 0x04034b50
    private const val CENTRAL_SIG = 0x02014b50
    private const val EOCD_SIG = 0x06054b50
    private const val EOCD_MIN = 22
    private const val MAX_METADATA_BYTES = 1 shl 20
}
