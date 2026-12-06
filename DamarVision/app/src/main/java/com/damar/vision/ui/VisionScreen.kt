package com.damar.vision.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.layout.wrapContentSize
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.damar.hidcontroller.HidPermissions
import com.damar.hidcontroller.TransportMode
import com.damar.vision.detector.Detection
import com.damar.vision.pipeline.AimLockStatus
import com.damar.vision.pipeline.PipelineStats
import com.damar.vision.source.FrameSourceManager
import com.damar.vision.source.SourceState
import kotlinx.coroutines.FlowPreview
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.sample

/**
 * The whole screen: preview and overlay in a box with the stream's aspect ratio (letterboxed on black),
 * the HUD in the top-left corner and the control panel along the bottom.
 */
@OptIn(FlowPreview::class)
@Composable
fun VisionScreen(
    vm: VisionViewModel,
    sources: FrameSourceManager,
    actions: PanelActions,
) {
    val settings by vm.settings.collectAsStateWithLifecycle()
    val active by sources.active.collectAsStateWithLifecycle()
    val sourceState by sources.activeState.collectAsStateWithLifecycle()
    val usbDevices by sources.usbMonitor.devices.collectAsStateWithLifecycle()
    val models by vm.models.collectAsStateWithLifecycle()
    val model by vm.pipeline.model.collectAsStateWithLifecycle()
    val roi by vm.roiConfig.collectAsStateWithLifecycle()
    val classFilter by vm.classFilter.collectAsStateWithLifecycle()
    val upload by vm.upload.collectAsStateWithLifecycle()
    val hidState by vm.hidController.connectionState.collectAsStateWithLifecycle()
    var hidMode by remember { mutableStateOf<TransportMode?>(null) }
    var pendingHidMode by remember { mutableStateOf<TransportMode?>(null) }
    val context = LocalContext.current

    val btPermissionLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.RequestMultiplePermissions()
    ) { results ->
        val pending = pendingHidMode
        pendingHidMode = null
        if (pending != null && results.values.all { it }) {
            hidMode = pending
            vm.setHidMode(pending)
        }
    }

    // Statistics change every frame; four updates a second is readable and cheap.
    val stats by remember(vm) { vm.pipeline.stats.sample(250) }.collectAsStateWithLifecycle(PipelineStats())
    val detectionCount by remember(vm) { vm.pipeline.results.sample(250) }
        .collectAsStateWithLifecycle(null)
    val sourceFps by produceState(0f, sources) {
        while (true) {
            value = sources.activeMeasuredFps
            delay(500)
        }
    }
    data class AimSnapshot(val status: AimLockStatus?, val errorPx: Float, val locked: Detection?)
    val aimSnap by produceState(AimSnapshot(null, 0f, null), vm) {
        while (true) {
            val b = vm.aimBridge
            value = AimSnapshot(
                status = if (b.config.enabled) b.lockStatus else null,
                errorPx = b.aimErrorPx,
                locked = if (b.config.enabled) b.lockedDetection else null,
            )
            delay(100)
        }
    }

    val snackbar = remember { SnackbarHostState() }
    LaunchedEffect(vm) {
        vm.messages.collect { snackbar.showSnackbar(it) }
    }

    val stream = (sourceState as? SourceState.Streaming)?.info
    val aspect = stream?.let { it.width.toFloat() / it.height } ?: (16f / 9f)

    Box(Modifier.fillMaxSize().background(Color.Black)) {
        // Preview and overlay share one box sized to the stream's aspect ratio, so the capture card
        // picture is never stretched and one scale factor maps frame pixels to the screen.
        Box(
            Modifier
                .fillMaxSize()
                .wrapContentSize(Alignment.Center)
                .aspectRatio(aspect),
        ) {
            PreviewLayer(active, sources, Modifier.fillMaxSize())
            DetectionOverlay(
                results = vm.pipeline.results,
                visible = stream != null,
                options = OverlayOptions(
                    showLabels = settings.showLabels,
                    showRoi = settings.showRoi,
                    showCrosshair = settings.showCrosshair,
                    crosshairOffsetXPx = settings.aimConfig.crosshairOffsetXPx,
                    crosshairOffsetYPx = settings.aimConfig.crosshairOffsetYPx,
                    showExclusionZone = settings.aimConfig.excludeSelf && settings.panelExpanded,
                    excludeLeftNorm = settings.aimConfig.excludeLeftNorm,
                    excludeRightNorm = settings.aimConfig.excludeRightNorm,
                    excludeTopNorm = settings.aimConfig.excludeTopNorm,
                    excludeBottomNorm = settings.aimConfig.excludeBottomNorm,
                    showFovCircle = settings.aimConfig.enabled,
                    fovRadiusPx = settings.aimConfig.fovRadiusPx,
                    aimEnabled = settings.aimConfig.enabled,
                    lockedDetection = aimSnap.locked,
                    showEsp = settings.aimConfig.espEnabled,
                ),
                modifier = Modifier.fillMaxSize(),
            )
        }

        BoxWithConstraints(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing)) {
            // The panel body never takes more than ~40% of the height, so the picture stays visible.
            val panelBodyMax = (maxHeight * 0.4f).coerceAtLeast(120.dp)
            if (settings.showHud) {
                Hud(
                    HudData(
                        stats = stats,
                        sourceFps = sourceFps,
                        activeSource = active,
                        sourceState = sourceState,
                        model = model,
                        detectionCount = detectionCount?.output?.detections?.size ?: 0,
                        roiCrop = stream?.let { roi.effectiveCropSize(it.width, it.height) } ?: roi.cropSize,
                        roiOutput = roi.outputSize,
                        aimLockStatus = aimSnap.status,
                        aimErrorPx = aimSnap.errorPx,
                    ),
                    Modifier.align(Alignment.TopStart).padding(10.dp),
                )
            }
            ControlPanel(
                state = PanelState(
                    settings = settings,
                    activeSource = active,
                    sourceState = sourceState,
                    usbDevices = usbDevices,
                    models = models,
                    model = model,
                    roi = roi,
                    streamShortSide = stream?.let { minOf(it.width, it.height) },
                    classFilter = classFilter,
                    upload = upload,
                    aimConfig = settings.aimConfig,
                    hidStatus = hidState.toString(),
                    hidMode = hidMode,
                ),
                actions = actions,
                modifier = Modifier.align(Alignment.BottomCenter),
                maxBodyHeight = panelBodyMax,
                onAimConfig = { vm.setAimConfig(it) },
                onHidMode = { mode ->
                    if (mode == TransportMode.BLUETOOTH_HID &&
                        !HidPermissions.hasRuntimePermissions(context, mode)
                    ) {
                        pendingHidMode = mode
                        btPermissionLauncher.launch(HidPermissions.requiredRuntimePermissions(mode))
                    } else {
                        hidMode = mode
                        vm.setHidMode(mode)
                    }
                },
            )
            SnackbarHost(snackbar, Modifier.align(Alignment.TopCenter).padding(top = 8.dp))
        }
    }
}
