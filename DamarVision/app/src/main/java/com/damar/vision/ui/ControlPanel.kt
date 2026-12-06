package com.damar.vision.ui

import android.hardware.usb.UsbDevice
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.expandVertically
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.ArrowDropDown
import androidx.compose.material.icons.filled.ExpandLess
import androidx.compose.material.icons.filled.ExpandMore
import androidx.compose.material.icons.filled.FileOpen
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Tune
import androidx.compose.material3.Button
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Slider
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.damar.hidcontroller.TransportMode
import com.damar.vision.detector.Accelerator
import com.damar.vision.detector.ModelSpec
import com.damar.vision.image.RoiConfig
import com.damar.vision.pipeline.AimConfig
import com.damar.vision.pipeline.ModelState
import com.damar.vision.settings.AppSettings
import com.damar.vision.source.SourceState
import com.damar.vision.source.SourceType
import com.damar.vision.source.UvcDeviceMonitor
import com.damar.vision.ui.theme.PanelBackground
import kotlin.math.roundToInt

/** Everything the panel displays. */
data class PanelState(
    val settings: AppSettings,
    val activeSource: SourceType?,
    val sourceState: SourceState,
    val usbDevices: List<UsbDevice>,
    val models: List<ModelSpec>,
    val model: ModelState,
    val roi: RoiConfig,
    /** Shorter side of the current stream, which bounds the ROI crop; null when not streaming. */
    val streamShortSide: Int?,
    val classFilter: ClassFilterState? = null,
    val upload: UploadUiState = UploadUiState(),
    val aimConfig: AimConfig = AimConfig(),
    val hidStatus: String = "Disconnected",
    val hidMode: TransportMode? = null,
)

/** What the panel can ask for. */
class PanelActions(
    val onSource: (SourceType) -> Unit = {},
    val onFrontCamera: (Boolean) -> Unit = {},
    val onAutoSwitchUsb: (Boolean) -> Unit = {},
    val onUsbDevice: (UsbDevice) -> Unit = {},
    val onRequestCameraPermission: () -> Unit = {},
    val onModel: (ModelSpec) -> Unit = {},
    val onImportModel: () -> Unit = {},
    val onRescanModels: () -> Unit = {},
    val onAccelerator: (Accelerator) -> Unit = {},
    val onSettings: ((AppSettings) -> AppSettings) -> Unit = {},
    val onToggleClass: (Int) -> Unit = {},
    val onAllClasses: (Boolean) -> Unit = {},
    val onUploadServer: (Boolean) -> Unit = {},
)

/**
 * Collapsible control panel along the bottom edge. The header stays visible when collapsed; the
 * body lays its four sections out side by side on wide (landscape) screens and stacked otherwise.
 */
@Composable
fun ControlPanel(
    state: PanelState,
    actions: PanelActions,
    modifier: Modifier = Modifier,
    /** Tallest the expanded body may get before it scrolls; keep it well under the screen height. */
    maxBodyHeight: Dp = 220.dp,
    onAimConfig: (AimConfig) -> Unit = {},
    onHidMode: (TransportMode) -> Unit = {},
) {
    val s = state.settings
    Surface(
        modifier.fillMaxWidth(),
        shape = RoundedCornerShape(topStart = 14.dp, topEnd = 14.dp),
        color = PanelBackground,
        contentColor = MaterialTheme.colorScheme.onSurface,
    ) {
        Column {
            Row(
                Modifier
                    .fillMaxWidth()
                    .clickable { actions.onSettings { it.copy(panelExpanded = !it.panelExpanded) } }
                    .padding(horizontal = 14.dp, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Icon(Icons.Filled.Tune, contentDescription = null, tint = MaterialTheme.colorScheme.primary)
                Spacer(Modifier.width(8.dp))
                Text("Controls", fontWeight = FontWeight.SemiBold)
                Spacer(Modifier.width(12.dp))
                Text(
                    "${sourceText(state.activeSource, state.sourceState)}  |  ${modelText(state.model)}",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f),
                )
                Icon(
                    if (s.panelExpanded) Icons.Filled.ExpandMore else Icons.Filled.ExpandLess,
                    contentDescription = if (s.panelExpanded) "Collapse controls" else "Expand controls",
                )
            }

            AnimatedVisibility(visible = s.panelExpanded, enter = expandVertically(), exit = shrinkVertically()) {
                BoxWithConstraints(
                    Modifier
                        .fillMaxWidth()
                        .heightIn(max = maxBodyHeight)
                        .verticalScroll(rememberScrollState())
                        .padding(start = 14.dp, end = 14.dp, bottom = 12.dp),
                ) {
                    val wide = maxWidth >= 720.dp
                    Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
                        if (wide) {
                            Row(horizontalArrangement = Arrangement.spacedBy(18.dp)) {
                                Section("Input", Modifier.weight(1f)) { InputSection(state, actions) }
                                Section("Model", Modifier.weight(1.1f)) { ModelSection(state, actions) }
                                Section("Detection", Modifier.weight(1.2f)) { DetectionSection(state, actions) }
                                Section("Display", Modifier.weight(0.8f)) { DisplaySection(s, actions) }
                            }
                        } else {
                            Section("Input") { InputSection(state, actions) }
                            Section("Model") { ModelSection(state, actions) }
                            Section("Detection") { DetectionSection(state, actions) }
                            Section("Display") { DisplaySection(s, actions) }
                        }
                        Section("Aim & HID") { AimHidSection(state, onAimConfig, onHidMode) }
                        state.classFilter?.let { ClassesSection(it, actions) }
                    }
                }
            }
        }
    }
}

@Composable
private fun AimHidSection(
    state: PanelState,
    onAimConfig: (AimConfig) -> Unit,
    onHidMode: (TransportMode) -> Unit,
) {
    val cfg = state.aimConfig
    LabeledSwitch("Aim assist", cfg.enabled) { on ->
        onAimConfig(cfg.copy(enabled = on))
    }
    LabeledSwitch("ESP overlay", cfg.espEnabled) { on ->
        onAimConfig(cfg.copy(espEnabled = on))
    }
    LabeledSwitch("Triggerbot", cfg.triggerbotEnabled) { on ->
        onAimConfig(cfg.copy(triggerbotEnabled = on))
    }
    if (cfg.triggerbotEnabled) {
        LabeledSlider(
            label = "Trigger radius",
            value = cfg.triggerRadiusPx,
            valueText = "${cfg.triggerRadiusPx.roundToInt()} px",
            range = 5f..80f,
            steps = 14,
        ) { v -> onAimConfig(cfg.copy(triggerRadiusPx = v)) }
        LabeledSlider(
            label = "Fire cooldown",
            value = cfg.triggerCooldownMs.toFloat(),
            valueText = "${cfg.triggerCooldownMs} ms",
            range = 50f..500f,
            steps = 8,
        ) { v -> onAimConfig(cfg.copy(triggerCooldownMs = v.toLong())) }
        LabeledSlider(
            label = "Recoil comp Y",
            value = cfg.recoilCompYPx,
            valueText = if (cfg.recoilCompYPx == 0f) "off" else "${cfg.recoilCompYPx.roundToInt()} px",
            range = -50f..50f,
            steps = 19,
        ) { v -> onAimConfig(cfg.copy(recoilCompYPx = v)) }
    }
    LabeledSwitch("Exclude self", cfg.excludeSelf) { on ->
        onAimConfig(cfg.copy(excludeSelf = on))
    }
    LabeledSlider(
        label = "Aim speed",
        value = cfg.aimSpeed,
        valueText = "%.2f".format(cfg.aimSpeed),
        range = 0.05f..0.60f,
        steps = 10,
    ) { v ->
        onAimConfig(cfg.copy(aimSpeed = v))
    }
    LabeledSlider(
        label = "Deadzone",
        value = cfg.deadzonePx,
        valueText = "${cfg.deadzonePx.roundToInt()} px",
        range = 0f..15f,
        steps = 14,
    ) { v ->
        onAimConfig(cfg.copy(deadzonePx = v))
    }
    LabeledSlider(
        label = "Crosshair Y",
        value = cfg.crosshairOffsetYPx,
        valueText = "${cfg.crosshairOffsetYPx.roundToInt()} px",
        range = -100f..120f,
        steps = 43,
    ) { v ->
        onAimConfig(cfg.copy(crosshairOffsetYPx = v))
    }
    LabeledSlider(
        label = "Aim Y offset",
        value = cfg.aimYOffsetRatio,
        valueText = "%.2f".format(cfg.aimYOffsetRatio),
        range = 0.0f..0.8f,
        steps = 15,
    ) { v ->
        onAimConfig(cfg.copy(aimYOffsetRatio = v))
    }
    if (cfg.excludeSelf) {
        LabeledSlider(
            label = "Self top",
            value = cfg.excludeTopNorm,
            valueText = "${(cfg.excludeTopNorm * 100).roundToInt()}%",
            range = 0.40f..0.90f,
            steps = 9,
        ) { v ->
            onAimConfig(cfg.copy(excludeTopNorm = v))
        }
    }
    LabeledSlider(
        label = "FOV radius",
        value = cfg.fovRadiusPx,
        valueText = if (cfg.fovRadiusPx < 1f) "off" else "${cfg.fovRadiusPx.roundToInt()} px",
        range = 0f..350f,
        steps = 13,
    ) { v -> onAimConfig(cfg.copy(fovRadiusPx = v)) }
    LabeledSlider(
        label = "Velocity pred",
        value = cfg.velocityScale,
        valueText = if (cfg.velocityScale < 0.01f) "off" else "%.2f".format(cfg.velocityScale),
        range = 0f..1f,
        steps = 19,
    ) { v -> onAimConfig(cfg.copy(velocityScale = v)) }
    LabeledSlider(
        label = "Min height",
        value = cfg.minTargetHeightPx,
        valueText = if (cfg.minTargetHeightPx < 1f) "off" else "${cfg.minTargetHeightPx.roundToInt()} px",
        range = 0f..80f,
        steps = 15,
    ) { v -> onAimConfig(cfg.copy(minTargetHeightPx = v)) }
    LabeledSlider(
        label = "Aim curve",
        value = cfg.aimCurve,
        valueText = "%.1f".format(cfg.aimCurve),
        range = 0.3f..2.0f,
        steps = 16,
    ) { v -> onAimConfig(cfg.copy(aimCurve = v)) }
    LabeledSlider(
        label = "Dampening",
        value = cfg.pdKD,
        valueText = if (cfg.pdKD < 0.01f) "off" else "%.2f".format(cfg.pdKD),
        range = 0f..1.0f,
        steps = 19,
    ) { v -> onAimConfig(cfg.copy(pdKD = v)) }
    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        FilterChip(
            selected = state.hidMode == TransportMode.BLUETOOTH_HID,
            onClick = { onHidMode(TransportMode.BLUETOOTH_HID) },
            label = { Text("Bluetooth HID") },
        )
        FilterChip(
            selected = state.hidMode == TransportMode.USB_SERIAL,
            onClick = { onHidMode(TransportMode.USB_SERIAL) },
            label = { Text("USB Serial") },
        )
    }
    Text(
        "HID: ${state.hidStatus}",
        style = MaterialTheme.typography.bodySmall,
        color = MaterialTheme.colorScheme.onSurfaceVariant,
    )
}

@Composable
private fun Section(title: String, modifier: Modifier = Modifier, content: @Composable ColumnScope.() -> Unit) {
    Column(modifier, verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text(
            title.uppercase(),
            style = MaterialTheme.typography.labelSmall,
            color = MaterialTheme.colorScheme.primary,
            fontWeight = FontWeight.Bold,
        )
        content()
    }
}

@Composable
private fun InputSection(state: PanelState, actions: PanelActions) {
    val s = state.settings
    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        FilterChip(
            selected = state.activeSource == SourceType.CAMERA,
            onClick = { actions.onSource(SourceType.CAMERA) },
            label = { Text("Camera") },
        )
        FilterChip(
            selected = state.activeSource == SourceType.UVC,
            onClick = { actions.onSource(SourceType.UVC) },
            label = { Text("USB capture" + if (state.usbDevices.isNotEmpty()) " (${state.usbDevices.size})" else "") },
        )
        FilterChip(
            selected = state.activeSource == SourceType.PC_STREAM,
            onClick = { actions.onSource(SourceType.PC_STREAM) },
            label = { Text("PC Stream") },
        )
    }
    if (state.activeSource == SourceType.CAMERA || state.activeSource == null) {
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            FilterChip(selected = !s.frontCamera, onClick = { actions.onFrontCamera(false) }, label = { Text("Back") })
            FilterChip(selected = s.frontCamera, onClick = { actions.onFrontCamera(true) }, label = { Text("Front") })
        }
    } else if (state.activeSource == SourceType.UVC && state.usbDevices.size > 1) {
        Dropdown(
            items = state.usbDevices,
            selectedLabel = (state.sourceState as? SourceState.Streaming)?.info?.description ?: "Choose device",
            itemLabel = UvcDeviceMonitor::describe,
            onSelect = actions.onUsbDevice,
        )
    }
    LabeledSwitch("Auto-switch to USB card", s.autoSwitchUsb, actions.onAutoSwitchUsb)
    val st = state.sourceState
    if (st is SourceState.Unavailable && st.needsPermission) {
        Button(onClick = actions.onRequestCameraPermission) { Text("Grant camera permission") }
    } else if (st is SourceState.Unavailable || st is SourceState.Error) {
        Text(
            sourceText(state.activeSource, st),
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.error,
        )
    }
}

@Composable
private fun ModelSection(state: PanelState, actions: PanelActions) {
    val s = state.settings
    val current = when (val m = state.model) {
        is ModelState.Ready -> m.spec
        is ModelState.Loading -> m.spec
        is ModelState.Failed -> m.spec
        ModelState.None -> null
    }
    if (state.models.isEmpty()) {
        Text(
            "No models found. Import a .tflite file or copy one to Android/data/<app>/files/models.",
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
    } else {
        Dropdown(
            items = state.models,
            selectedLabel = current?.name ?: "Choose model",
            itemLabel = { spec -> "${spec.name}  (${formatSize(spec.sizeBytes)})" },
            onSelect = actions.onModel,
        )
    }
    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        OutlinedButton(onClick = actions.onImportModel, contentPadding = CompactButtonPadding) {
            Icon(Icons.Filled.FileOpen, contentDescription = null, modifier = Modifier.size(18.dp))
            Spacer(Modifier.width(6.dp))
            Text("Import")
        }
        OutlinedButton(onClick = actions.onRescanModels, contentPadding = CompactButtonPadding) {
            Icon(Icons.Filled.Refresh, contentDescription = null, modifier = Modifier.size(18.dp))
            Spacer(Modifier.width(6.dp))
            Text("Rescan")
        }
    }
    Text("Accelerator", style = MaterialTheme.typography.bodySmall)
    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        Accelerator.entries.forEach { acc ->
            FilterChip(
                selected = s.accelerator == acc,
                onClick = { actions.onAccelerator(acc) },
                label = { Text(if (acc == Accelerator.CPU) "CPU" else acc.label) },
            )
        }
    }
    val m = state.model
    val detail = when (m) {
        is ModelState.Ready -> "${m.inputWidth}x${m.inputHeight}, ${m.numClasses} classes on ${m.accelerator.label}" +
            if (m.labels.isNotEmpty()) ": " + m.labels.take(4).joinToString() + if (m.labels.size > 4) "..." else "" else ""
        else -> modelText(m)
    }
    Text(
        detail,
        style = MaterialTheme.typography.bodySmall,
        color = if (m is ModelState.Failed) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurfaceVariant,
        maxLines = 2,
        overflow = TextOverflow.Ellipsis,
    )
    UploadControls(state.upload, actions)
}

@Composable
private fun UploadControls(upload: UploadUiState, actions: PanelActions) {
    LabeledSwitch("Wi-Fi upload", upload.running, actions.onUploadServer)
    when {
        upload.error != null -> Text(
            upload.error,
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.error,
        )
        upload.running && upload.urls.isEmpty() -> Text(
            "Running, but no Wi-Fi address found. Join a Wi-Fi network or turn on the hotspot.",
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.error,
        )
        upload.running -> {
            Text(
                "Open on a computer on the same network:",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            SelectionContainer {
                Column {
                    upload.urls.forEach { url ->
                        Text(
                            url,
                            style = MaterialTheme.typography.bodyMedium.copy(fontFamily = FontFamily.Monospace),
                            color = MaterialTheme.colorScheme.primary,
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun ClassesSection(filter: ClassFilterState, actions: PanelActions) {
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(
                "CLASSES",
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.primary,
                fontWeight = FontWeight.Bold,
            )
            Spacer(Modifier.width(10.dp))
            Text(
                "${filter.enabledCount} of ${filter.labels.size} shown",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.weight(1f),
            )
            TextButton(onClick = { actions.onAllClasses(true) }, contentPadding = CompactButtonPadding) { Text("All") }
            TextButton(onClick = { actions.onAllClasses(false) }, contentPadding = CompactButtonPadding) { Text("None") }
        }
        if (filter.labels.isEmpty()) {
            Text(
                "This model does not say how many classes it has; add a .txt label file to filter.",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            filter.labels.forEachIndexed { id, label ->
                val on = id !in filter.disabled
                FilterChip(
                    selected = on,
                    onClick = { actions.onToggleClass(id) },
                    label = { Text(label) },
                    leadingIcon = {
                        Box(
                            Modifier
                                .size(10.dp)
                                .background(
                                    if (on) colorForClass(id) else colorForClass(id).copy(alpha = 0.3f),
                                    CircleShape,
                                ),
                        )
                    },
                )
            }
        }
    }
}

@Composable
private fun DetectionSection(state: PanelState, actions: PanelActions) {
    val s = state.settings
    LabeledSwitch("Run detection", s.detectionEnabled) { on -> actions.onSettings { it.copy(detectionEnabled = on) } }
    LabeledSwitch("Stabilize (anti-flicker)", s.stabilizeDetections) { on -> actions.onSettings { it.copy(stabilizeDetections = on) } }
    LabeledSlider(
        label = "Confidence",
        value = s.confidence,
        valueText = "%.2f".format(s.confidence),
        range = 0.05f..0.95f,
        steps = 17,
    ) { v -> actions.onSettings { it.copy(confidence = v) } }
    LabeledSlider(
        label = "NMS IoU",
        value = s.iou,
        valueText = "%.2f".format(s.iou),
        range = 0.1f..0.9f,
        steps = 15,
    ) { v -> actions.onSettings { it.copy(iou = v) } }

    val crop = state.streamShortSide?.let { state.roi.effectiveCropSize(it, it) } ?: state.roi.cropSize
    LabeledSlider(
        label = "ROI view",
        value = s.cropScale,
        valueText = "$crop px %.2gx".format(s.cropScale),
        range = AppSettings.CROP_SCALE_MIN..AppSettings.CROP_SCALE_MAX,
        steps = 11,
    ) { v -> actions.onSettings { it.copy(cropScale = (v * 4).roundToInt() / 4f) } }
}

@Composable
private fun DisplaySection(s: AppSettings, actions: PanelActions) {
    LabeledSwitch("Labels", s.showLabels) { on -> actions.onSettings { it.copy(showLabels = on) } }
    LabeledSwitch("ROI frame", s.showRoi) { on -> actions.onSettings { it.copy(showRoi = on) } }
    LabeledSwitch("Crosshair", s.showCrosshair) { on -> actions.onSettings { it.copy(showCrosshair = on) } }
    LabeledSwitch("HUD", s.showHud) { on -> actions.onSettings { it.copy(showHud = on) } }
    LabeledSwitch("Class-agnostic NMS", s.classAgnosticNms) { on -> actions.onSettings { it.copy(classAgnosticNms = on) } }
}

@Composable
private fun LabeledSwitch(label: String, checked: Boolean, onChange: (Boolean) -> Unit) {
    Row(
        Modifier
            .fillMaxWidth()
            .clickable { onChange(!checked) },
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(label, style = MaterialTheme.typography.bodyMedium, modifier = Modifier.weight(1f))
        Switch(checked = checked, onCheckedChange = onChange)
    }
}

@Composable
private fun LabeledSlider(
    label: String,
    value: Float,
    valueText: String,
    range: ClosedFloatingPointRange<Float>,
    steps: Int,
    onChange: (Float) -> Unit,
) {
    // Label, value and slider share one row to keep the panel short.
    Row(verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.width(96.dp)) {
            Text(label, style = MaterialTheme.typography.bodySmall, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(valueText, style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.primary, maxLines = 1)
        }
        Slider(
            value = value.coerceIn(range),
            onValueChange = onChange,
            valueRange = range,
            steps = steps,
            modifier = Modifier.weight(1f),
        )
    }
}

@Composable
private fun <T> Dropdown(
    items: List<T>,
    selectedLabel: String,
    itemLabel: (T) -> String,
    onSelect: (T) -> Unit,
) {
    var expanded by remember { mutableStateOf(false) }
    Box {
        TextButton(onClick = { expanded = true }) {
            Text(selectedLabel, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f, fill = false))
            Icon(Icons.Filled.ArrowDropDown, contentDescription = "Open list")
        }
        DropdownMenu(expanded = expanded, onDismissRequest = { expanded = false }) {
            items.forEach { item ->
                DropdownMenuItem(
                    text = { Text(itemLabel(item)) },
                    onClick = {
                        expanded = false
                        onSelect(item)
                    },
                )
            }
        }
    }
}

private val CompactButtonPadding = PaddingValues(horizontal = 12.dp, vertical = 6.dp)

private fun formatSize(bytes: Long): String = when {
    bytes < 0 -> "?"
    bytes < 1024 * 1024 -> "${bytes / 1024} KB"
    else -> "%.1f MB".format(bytes / (1024f * 1024f))
}
