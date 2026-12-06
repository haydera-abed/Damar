package com.damar.vision.detector

import android.content.Context
import android.net.Uri
import android.provider.OpenableColumns
import java.io.File
import java.io.FileInputStream
import java.io.IOException
import java.nio.MappedByteBuffer
import java.nio.channels.FileChannel

/** A model file the user can pick. [id] is stable across scans and safe to persist. */
data class ModelSpec(
    val name: String,
    val location: Location,
    /** Asset path (`models/x.tflite`) or absolute file path. */
    val path: String,
    val sizeBytes: Long,
) {
    enum class Location { ASSET, FILE }

    val id: String get() = "${location.name.lowercase()}:$path"

    /** File name without extension, e.g. `yolo11n_float16`. */
    val baseName: String get() = name.substringBeforeLast('.')
}

/**
 * Finds `.tflite` models in three places, so profiles can be added without rebuilding the app:
 *
 * 1. `assets/models/` inside the APK;
 * 2. the app's private `files/models/`, where [import] copies models picked with the system file picker;
 * 3. the app-specific external folder `Android/data/<package>/files/models/`, reachable over USB (MTP)
 *    from a PC on most devices.
 *
 * Labels for a model come from a sidecar `<name>.txt` next to it, else from metadata embedded in the
 * model (see [ModelMetadata]).
 */
class ModelRepository(context: Context) {

    private val appContext = context.applicationContext

    /** Private folder for imported models. */
    val importDir: File = File(appContext.filesDir, MODELS_DIR)

    /** Shared, user-visible folder, or null when external storage is unavailable. */
    val externalDir: File? = appContext.getExternalFilesDir(MODELS_DIR)

    /** Every model found, assets first, each group sorted by name. Does disk I/O; call off the main thread. */
    fun scan(): List<ModelSpec> {
        val assets = runCatching { appContext.assets.list(MODELS_DIR).orEmpty() }.getOrDefault(emptyArray())
            .filter(::isModelFile)
            .sorted()
            .map { name ->
                val path = "$MODELS_DIR/$name"
                val size = runCatching { appContext.assets.openFd(path).use { it.length } }.getOrDefault(-1L)
                ModelSpec(name, ModelSpec.Location.ASSET, path, size)
            }
        val files = listOfNotNull(importDir, externalDir)
            .flatMap { dir -> dir.listFiles().orEmpty().filter { it.isFile && isModelFile(it.name) } }
            .sortedBy { it.name.lowercase() }
            .map { ModelSpec(it.name, ModelSpec.Location.FILE, it.absolutePath, it.length()) }
        return assets + files
    }

    /** Memory-maps the model. The mapping stays valid after the file is closed. */
    @Throws(IOException::class)
    fun map(spec: ModelSpec): MappedByteBuffer = when (spec.location) {
        ModelSpec.Location.ASSET -> appContext.assets.openFd(spec.path).use { fd ->
            FileInputStream(fd.fileDescriptor).channel.use { ch ->
                ch.map(FileChannel.MapMode.READ_ONLY, fd.startOffset, fd.declaredLength)
            }
        }
        ModelSpec.Location.FILE -> FileInputStream(spec.path).channel.use { ch ->
            ch.map(FileChannel.MapMode.READ_ONLY, 0, ch.size())
        }
    }

    /** Class names from `<model>.txt` (one per line), or null when there is no sidecar file. */
    fun readSidecarLabels(spec: ModelSpec): List<String>? {
        val labelPath = spec.path.substringBeforeLast('.') + ".txt"
        val text = when (spec.location) {
            ModelSpec.Location.ASSET ->
                runCatching { appContext.assets.open(labelPath).bufferedReader().use { it.readText() } }.getOrNull()
            ModelSpec.Location.FILE -> File(labelPath).takeIf { it.isFile }?.readText()
        } ?: return null
        return text.lineSequence().map { it.trim() }.filter { it.isNotEmpty() }.toList().ifEmpty { null }
    }

    /**
     * Copies a model chosen with the system file picker (ACTION_OPEN_DOCUMENT) into [importDir] and
     * returns its spec. A file with the same name is replaced. Does disk I/O; call off the main thread.
     */
    @Throws(IOException::class)
    fun import(uri: Uri): ModelSpec {
        val resolver = appContext.contentResolver
        val displayName = resolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { c -> if (c.moveToFirst()) c.getString(0) else null }
            ?: uri.lastPathSegment?.substringAfterLast('/')
            ?: throw IOException("Cannot determine the file name of $uri")
        val name = File(displayName).name // strips any path components
        if (!isModelFile(name)) throw IOException("$name is not a .tflite model")

        importDir.mkdirs()
        val target = File(importDir, name)
        val tmp = File(importDir, "$name.part")
        resolver.openInputStream(uri)?.use { input ->
            tmp.outputStream().use { output -> input.copyTo(output, 1 shl 16) }
        } ?: throw IOException("Cannot open $uri")
        if (!tmp.renameTo(target)) {
            tmp.delete()
            throw IOException("Cannot move the imported model into place")
        }
        return ModelSpec(name, ModelSpec.Location.FILE, target.absolutePath, target.length())
    }

    /** Deletes an imported or external model. Models bundled as assets cannot be deleted. */
    fun delete(spec: ModelSpec): Boolean {
        if (spec.location != ModelSpec.Location.FILE) return false
        File(spec.path.substringBeforeLast('.') + ".txt").delete()
        return File(spec.path).delete()
    }

    private fun isModelFile(name: String) = MODEL_EXTENSIONS.any { name.endsWith(it, ignoreCase = true) }

    companion object {
        const val MODELS_DIR = "models"
        private val MODEL_EXTENSIONS = listOf(".tflite", ".lite")
    }
}
