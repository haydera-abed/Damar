package com.damar.vision

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbManager
import android.os.Bundle
import android.view.Gravity
import android.view.SurfaceHolder
import android.view.SurfaceView
import android.view.View
import android.view.ViewGroup.LayoutParams.MATCH_PARENT
import android.view.ViewGroup.LayoutParams.WRAP_CONTENT
import android.widget.Button
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import androidx.activity.ComponentActivity
import androidx.activity.result.contract.ActivityResultContracts
import androidx.camera.view.PreviewView
import androidx.core.content.ContextCompat
import androidx.core.content.IntentCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.lifecycleScope
import androidx.lifecycle.repeatOnLifecycle
import com.damar.vision.detector.ModelRepository
import com.damar.vision.detector.ModelSpec
import com.damar.vision.image.RoiConfig
import com.damar.vision.pipeline.ModelState
import com.damar.vision.pipeline.VisionPipeline
import com.damar.vision.source.FrameSourceManager
import com.damar.vision.source.PreviewTarget
import com.damar.vision.source.SourceState
import com.damar.vision.source.SourceType
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * Phase 2 harness: live preview of the active input plus a text HUD, with buttons to switch input and
 * cycle models. Phase 3 replaces this screen with the Compose UI and drawn overlay; the pipeline
 * classes it wires together stay the same.
 */
class MainActivity : ComponentActivity() {

    private lateinit var repository: ModelRepository
    private lateinit var pipeline: VisionPipeline
    private lateinit var sources: FrameSourceManager

    private lateinit var previewView: PreviewView
    private lateinit var uvcSurface: SurfaceView
    private lateinit var hud: TextView

    private var models: List<ModelSpec> = emptyList()
    private var modelIndex = -1

    private val requestCamera = registerForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        // Without the camera the USB input still works; start either way.
        if (lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED)) sources.start()
        if (!granted) hud.text = getString(R.string.app_name) + ": camera permission denied"
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        buildViews()

        repository = ModelRepository(this)
        pipeline = VisionPipeline(repository)
        sources = FrameSourceManager(this, this, lifecycleScope, pipeline)

        // Crop the ROI at the model's input size so the detector never resizes.
        pipeline.onModelInputSize = { w, h ->
            runOnUiThread { sources.updateRoi(RoiConfig(outputSize = minOf(w, h))) }
        }

        previewView.implementationMode = PreviewView.ImplementationMode.PERFORMANCE
        sources.setCameraPreview(PreviewTarget.CameraXSurfaceProvider(previewView.surfaceProvider))
        uvcSurface.holder.addCallback(object : SurfaceHolder.Callback {
            override fun surfaceCreated(holder: SurfaceHolder) = Unit
            override fun surfaceChanged(holder: SurfaceHolder, format: Int, width: Int, height: Int) {
                sources.setUvcPreview(PreviewTarget.PlainSurface(holder.surface, width, height))
            }
            override fun surfaceDestroyed(holder: SurfaceHolder) {
                sources.setUvcPreview(null)
            }
        })

        lifecycleScope.launch {
            models = withContext(Dispatchers.IO) { repository.scan() }
            if (models.isNotEmpty()) nextModel()
        }

        lifecycleScope.launch {
            repeatOnLifecycle(Lifecycle.State.STARTED) {
                sources.active.collect { type ->
                    previewView.visibility = if (type == SourceType.UVC) View.GONE else View.VISIBLE
                    uvcSurface.visibility = if (type == SourceType.UVC) View.VISIBLE else View.GONE
                }
            }
        }
        lifecycleScope.launch {
            repeatOnLifecycle(Lifecycle.State.STARTED) {
                combine(sources.activeState, pipeline.model, pipeline.stats, pipeline.results) { s, m, st, r ->
                    buildString {
                        appendLine(sourceLine(s))
                        appendLine(modelLine(m))
                        appendLine("FPS %.1f  inference %.1f ms  total %.1f ms  latency %.1f ms  dropped %d"
                            .format(st.processedFps, st.inferenceMs, st.totalMs, st.latencyMs, st.droppedFrames))
                        val dets = r?.output?.detections.orEmpty()
                        append("detections ${dets.size}")
                        dets.firstOrNull()?.let { d ->
                            append("  nearest: ${d.label} %.2f at (%.0f, %.0f)".format(d.score, d.centerX, d.centerY))
                        }
                    }
                }.collect { hud.text = it }
            }
        }

        handleUsbIntent(intent)
    }

    override fun onStart() {
        super.onStart()
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) {
            sources.start()
        } else {
            requestCamera.launch(Manifest.permission.CAMERA)
        }
    }

    override fun onStop() {
        sources.stop()
        super.onStop()
    }

    override fun onDestroy() {
        sources.release()
        pipeline.release()
        super.onDestroy()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        handleUsbIntent(intent)
    }

    private fun handleUsbIntent(intent: Intent?) {
        if (intent?.action != UsbManager.ACTION_USB_DEVICE_ATTACHED) return
        val device = IntentCompat.getParcelableExtra(intent, UsbManager.EXTRA_DEVICE, UsbDevice::class.java) ?: return
        sources.onUsbDeviceAttachedIntent(device)
    }

    private fun nextModel() {
        if (models.isEmpty()) return
        modelIndex = (modelIndex + 1) % models.size
        pipeline.loadModel(models[modelIndex])
    }

    private fun sourceLine(state: SourceState): String = when (state) {
        SourceState.Idle -> "Source: idle"
        SourceState.Starting -> "Source: starting..."
        is SourceState.Streaming -> "Source: ${state.info.description}"
        is SourceState.Unavailable -> "Source: ${state.reason}"
        is SourceState.Error -> "Source error: ${state.message}"
    }

    private fun modelLine(state: ModelState): String = when (state) {
        ModelState.None -> if (models.isEmpty()) {
            "Model: none found (add .tflite files to assets/models or ${repository.externalDir})"
        } else {
            "Model: none"
        }
        is ModelState.Loading -> "Model: loading ${state.spec.name}..."
        is ModelState.Ready -> "Model: ${state.spec.name} ${state.inputWidth}x${state.inputHeight}, " +
            "${state.numClasses} classes, ${state.accelerator.label}"
        is ModelState.Failed -> "Model ${state.spec.name} failed: ${state.message}"
    }

    private fun buildViews() {
        previewView = PreviewView(this).apply { scaleType = PreviewView.ScaleType.FIT_CENTER }
        uvcSurface = SurfaceView(this).apply { visibility = View.GONE }
        hud = TextView(this).apply {
            setTextColor(Color.rgb(52, 211, 153))
            setBackgroundColor(Color.argb(150, 0, 0, 0))
            textSize = 12f
            setPadding(16, 12, 16, 12)
            typeface = android.graphics.Typeface.MONOSPACE
        }
        val sourceButton = Button(this).apply {
            text = "Switch input"
            setOnClickListener {
                val next = if (sources.active.value == SourceType.UVC) SourceType.CAMERA else SourceType.UVC
                sources.switchTo(next)
            }
        }
        val modelButton = Button(this).apply {
            text = "Next model"
            setOnClickListener { nextModel() }
        }
        val buttons = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            addView(sourceButton)
            addView(modelButton)
        }
        val root = FrameLayout(this).apply {
            setBackgroundColor(Color.BLACK)
            addView(previewView, FrameLayout.LayoutParams(MATCH_PARENT, MATCH_PARENT))
            addView(uvcSurface, FrameLayout.LayoutParams(MATCH_PARENT, MATCH_PARENT, Gravity.CENTER))
            addView(hud, FrameLayout.LayoutParams(WRAP_CONTENT, WRAP_CONTENT, Gravity.TOP or Gravity.START))
            addView(buttons, FrameLayout.LayoutParams(WRAP_CONTENT, WRAP_CONTENT, Gravity.BOTTOM or Gravity.END))
        }
        setContentView(root)
    }
}
