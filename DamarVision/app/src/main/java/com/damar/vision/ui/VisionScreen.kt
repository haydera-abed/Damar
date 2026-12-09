package com.damar.vision.ui

import android.Manifest
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.SoundPool
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.layout.wrapContentSize
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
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
import androidx.core.content.ContextCompat
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.damar.hidcontroller.HidPermissions
import com.damar.hidcontroller.TransportMode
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
    val profiles by vm.profiles.collectAsStateWithLifecycle()
    val sessionStats by vm.sessionStats.collectAsStateWithLifecycle()
    var hidMode by remember { mutableStateOf<TransportMode?>(null) }

    // ── Launcher: استيراد ملف إعدادات JSON ─────────────────────────────────
    val importSettingsLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.GetContent()
    ) { uri -> if (uri != null) vm.importSettings(uri) }

    // ── صوت عند قفل الهدف ──────────────────────────────────────────────────
    val soundPool = remember {
        SoundPool.Builder()
            .setMaxStreams(1)
            .setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_GAME).build())
            .build()
    }
    DisposableEffect(soundPool) { onDispose { soundPool.release() } }
    var prevAimStatus by remember { mutableStateOf<AimLockStatus?>(null) }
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

    val audioPermissionLauncher = rememberLauncherForActivityResult(
        ActivityResultContracts.RequestPermission()
    ) { granted ->
        vm.update { it.copy(enableAudioRadar = granted) }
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
    data class AimSnapshot(val status: AimLockStatus?, val errorPx: Float, val targetMotion: Int = 0)
    val aimSnap by produceState(AimSnapshot(null, 0f), vm) {
        while (true) {
            val b = vm.aimBridge
            value = AimSnapshot(
                status = if (b.config.enabled) b.lockStatus else null,
                errorPx = b.aimErrorPx,
                targetMotion = b.targetMotion,
            )
            delay(100)
        }
    }

    // تاريخ FPS لـ Sparkline — 30 نقطة
    val fpsHistory = remember { ArrayDeque<Float>(30) }
    LaunchedEffect(stats.processedFps) {
        if (stats.processedFps > 0f) {
            if (fpsHistory.size >= 30) fpsHistory.removeFirst()
            fpsHistory.addLast(stats.processedFps)
        }
    }

    // إشعار صوتي عند انتقال حالة التوجيه إلى LOCKED
    LaunchedEffect(aimSnap.status) {
        val cur = aimSnap.status
        if (cur == AimLockStatus.LOCKED && prevAimStatus != AimLockStatus.LOCKED) {
            // نغمة نقر قصيرة مولّدة برمجياً (بدون ملف صوتي خارجي)
            try {
                val sr = 44100; val dur = 0.04f
                val samples = (sr * dur).toInt()
                val pcm = ShortArray(samples) { i ->
                    val t = i.toFloat() / sr
                    (Short.MAX_VALUE * 0.5f * kotlin.math.sin(2 * Math.PI * 880.0 * t) *
                        (1f - t / dur)).toInt().toShort()
                }
                val track = android.media.AudioTrack.Builder()
                    .setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_GAME).build())
                    .setAudioFormat(android.media.AudioFormat.Builder()
                        .setSampleRate(sr).setEncoding(android.media.AudioFormat.ENCODING_PCM_16BIT)
                        .setChannelMask(android.media.AudioFormat.CHANNEL_OUT_MONO).build())
                    .setBufferSizeInBytes(samples * 2)
                    .setTransferMode(android.media.AudioTrack.MODE_STATIC).build()
                track.write(pcm, 0, samples)
                track.play()
                delay(50)
                track.stop(); track.release()
            } catch (_: Exception) {}
        }
        prevAimStatus = cur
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
            if (settings.showPreview) PreviewLayer(active, sources, Modifier.fillMaxSize())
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
                    showEsp = settings.aimConfig.espEnabled,
                    espSnapLines = settings.aimConfig.espSnapLines,
                    espBoxFill = settings.aimConfig.espBoxFill,
                    espSkeleton = settings.aimConfig.espSkeleton,
                    showMotionClusters = settings.enableMicroMotion,
                    showAudioRadar = settings.enableAudioRadar,
                ),
                modifier = Modifier.fillMaxSize(),
                audioRadarState = vm.audioRadarState,
            )
        }

        BoxWithConstraints(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing)) {
            val isLandscape = maxWidth > maxHeight
            // The panel body never takes more than ~40% of the available dimension
            val panelBodyMax = if (isLandscape) maxHeight else (maxHeight * 0.4f).coerceAtLeast(120.dp)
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
                        aimEnabled = settings.aimConfig.enabled,
                        motionEnabled = settings.enableMicroMotion,
                        audioEnabled = settings.enableAudioRadar,
                        recoilEnabled = settings.enableRecoilControl,
                        sessionStats = sessionStats,
                        fpsHistory = fpsHistory.toList(),
                        targetMotion = if (aimSnap.status == AimLockStatus.LOCKED) aimSnap.targetMotion else null,
                    ),
                    Modifier.align(Alignment.TopStart).padding(10.dp),
                )
            }
            ControlPanel(
                landscape = isLandscape,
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
                    profiles = profiles,
                ),
                actions = PanelActions(
                    onSource = actions.onSource,
                    onFrontCamera = actions.onFrontCamera,
                    onAutoSwitchUsb = actions.onAutoSwitchUsb,
                    onUsbDevice = actions.onUsbDevice,
                    onRequestCameraPermission = actions.onRequestCameraPermission,
                    onModel = actions.onModel,
                    onImportModel = actions.onImportModel,
                    onRescanModels = actions.onRescanModels,
                    onAccelerator = actions.onAccelerator,
                    onSettings = actions.onSettings,
                    onToggleClass = actions.onToggleClass,
                    onAllClasses = actions.onAllClasses,
                    onUploadServer = actions.onUploadServer,
                    onSaveProfile = actions.onSaveProfile,
                    onLoadProfile = actions.onLoadProfile,
                    onDeleteProfile = actions.onDeleteProfile,
                    onRequestAudioPermission = {
                        val hasPermission = ContextCompat.checkSelfPermission(
                            context, Manifest.permission.RECORD_AUDIO
                        ) == PackageManager.PERMISSION_GRANTED
                        if (hasPermission) vm.update { it.copy(enableAudioRadar = true) }
                        else audioPermissionLauncher.launch(Manifest.permission.RECORD_AUDIO)
                    },
                    onExportSettings = { vm.exportSettings() },
                    onImportSettings = { importSettingsLauncher.launch("application/json") },
                ),
                modifier = if (isLandscape)
                    Modifier.align(Alignment.CenterEnd).widthIn(max = (maxWidth * 0.38f).coerceAtLeast(240.dp))
                else
                    Modifier.align(Alignment.BottomCenter),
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
