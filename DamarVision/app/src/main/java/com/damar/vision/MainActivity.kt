package com.damar.vision

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbManager
import android.os.Bundle
import android.view.WindowManager
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.viewModels
import androidx.camera.core.CameraSelector
import androidx.core.content.ContextCompat
import androidx.core.content.IntentCompat
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.lifecycleScope
import androidx.lifecycle.repeatOnLifecycle
import com.damar.vision.source.FrameSourceManager
import com.damar.vision.ui.PanelActions
import com.damar.vision.ui.VisionScreen
import com.damar.vision.ui.VisionViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.compose.runtime.getValue
import com.damar.vision.ui.theme.DamarTheme
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.launch

class MainActivity : ComponentActivity() {

    private val vm: VisionViewModel by viewModels()
    private lateinit var sources: FrameSourceManager

    private val requestCamera = registerForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        // Restart either way: with permission the camera opens; without it the source reports why.
        if (lifecycle.currentState.isAtLeast(Lifecycle.State.STARTED)) {
            if (granted) sources.restartActive() else sources.start()
        }
    }

    private val pickModel = registerForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        uri?.let(vm::importModel)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(savedInstanceState)
        window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.N) {
            window.setSustainedPerformanceMode(true)
        }
        WindowCompat.getInsetsController(window, window.decorView).apply {
            hide(WindowInsetsCompat.Type.systemBars())
            systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
        }

        sources = FrameSourceManager(this, this, lifecycleScope, vm.pipeline, vm.roiConfig.value)
        val initial = vm.settings.value
        sources.autoSwitchToUsb = initial.autoSwitchUsb
        sources.switchTo(initial.source) // not started yet: only records the preferred input
        sources.setLensFacing(lensFor(initial.frontCamera))

        // The ROI follows the loaded model's input size and the field-of-view setting.
        lifecycleScope.launch {
            repeatOnLifecycle(Lifecycle.State.CREATED) {
                vm.roiConfig.collect { sources.updateRoi(it) }
            }
        }

        val actions = PanelActions(
            onSource = { type ->
                vm.update { it.copy(source = type) }
                sources.switchTo(type)
            },
            onFrontCamera = { front ->
                vm.update { it.copy(frontCamera = front) }
                sources.setLensFacing(lensFor(front))
            },
            onAutoSwitchUsb = { on ->
                vm.update { it.copy(autoSwitchUsb = on) }
                sources.autoSwitchToUsb = on
            },
            onUsbDevice = sources::useUsbDevice,
            onRequestCameraPermission = { requestCamera.launch(Manifest.permission.CAMERA) },
            onModel = vm::selectModel,
            onImportModel = { pickModel.launch(arrayOf("application/octet-stream", "*/*")) },
            onRescanModels = { vm.refreshModels() },
            onAccelerator = vm::setAccelerator,
            onSettings = vm::update,
            onToggleClass = vm::toggleClass,
            onAllClasses = vm::setAllClasses,
            onUploadServer = vm::setUploadServer,
            onSaveProfile = vm::saveProfile,
            onLoadProfile = vm::loadProfile,
            onDeleteProfile = vm::deleteProfile,
        )

        setContent {
            val settings by vm.settings.collectAsStateWithLifecycle()
            DamarTheme(darkTheme = settings.darkTheme) {
                VisionScreen(vm, sources, actions)
            }
        }

        handleUsbIntent(intent)
    }

    override fun onStart() {
        super.onStart()
        sources.start()
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.CAMERA) != PackageManager.PERMISSION_GRANTED) {
            requestCamera.launch(Manifest.permission.CAMERA)
        }
    }

    override fun onStop() {
        sources.stop()
        // Never leave a port open while the app is out of sight.
        vm.setUploadServer(false)
        super.onStop()
    }

    override fun onDestroy() {
        sources.release()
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

    private fun lensFor(front: Boolean) =
        if (front) CameraSelector.LENS_FACING_FRONT else CameraSelector.LENS_FACING_BACK
}
