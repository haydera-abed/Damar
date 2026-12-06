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
                    "${sourceText(state.activeSource, state.sourceState)}  \vert{}${modelText(state.model)}",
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
