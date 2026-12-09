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
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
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
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.ExpandLess
import androidx.compose.material.icons.filled.ExpandMore
import androidx.compose.material.icons.filled.FileOpen
import androidx.compose.material.icons.filled.PowerSettingsNew
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Save
import androidx.compose.material.icons.filled.Tune
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.FilterChip
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Slider
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Tab
import androidx.compose.material3.PrimaryTabRow
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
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
import com.damar.vision.tactical.RecoilController
import com.damar.vision.ui.theme.Accent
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
    val profiles: List<String> = emptyList(),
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
    val onSaveProfile: (String) -> Unit = {},
    val onLoadProfile: (String) -> Unit = {},
    val onDeleteProfile: (String) -> Unit = {},
    val onRequestAudioPermission: () -> Unit = {},
    val onExportSettings: () -> Unit = {},
    val onImportSettings: () -> Unit = {},
)

/**
 * Collapsible control panel along the bottom edge. Uses tabs to separate:
 *   Tab 0 — AIM (aim config + profiles + HID)
 *   Tab 1 — DETECT (detection + display)
 *   Tab 2 — INPUT (input source + model + classes)
 */
@Composable
fun ControlPanel(
    state: PanelState,
    actions: PanelActions,
    modifier: Modifier = Modifier,
    maxBodyHeight: Dp = 260.dp,
    landscape: Boolean = false,
    onAimConfig: (AimConfig) -> Unit = {},
    onHidMode: (TransportMode) -> Unit = {},
) {
    val s = state.settings
    var selectedTab by rememberSaveable { mutableIntStateOf(0) }
    var showPinUnlock by remember { mutableStateOf(false) }
    var pinUnlockInput by remember { mutableStateOf("") }
    var pinError by remember { mutableStateOf(false) }
    val tabs = listOf("التوجيه", "الكشف", "المصدر", "تكتيك")

    val surfaceMod = if (landscape) modifier.fillMaxHeight() else modifier.fillMaxWidth()
    val surfaceShape = if (landscape)
        RoundedCornerShape(topStart = 14.dp, bottomStart = 14.dp)
    else
        RoundedCornerShape(topStart = 14.dp, topEnd = 14.dp)

    Surface(
        surfaceMod,
        shape = surfaceShape,
        color = PanelBackground,
        contentColor = MaterialTheme.colorScheme.onSurface,
    ) {
        Column {
            // ── PIN Unlock Dialog ──────────────────────────────────────
            if (showPinUnlock) {
                AlertDialog(
                    onDismissRequest = { showPinUnlock = false; pinUnlockInput = ""; pinError = false },
                    title = { Text("أدخل الرقم السري") },
                    text = {
                        Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
                            OutlinedTextField(
                                value = pinUnlockInput,
                                onValueChange = { if (it.length <= 6) pinUnlockInput = it.filter { c -> c.isDigit() } },
                                label = { Text("الرقم السري") },
                                singleLine = true,
                                isError = pinError,
                            )
                            if (pinError) Text("رقم غير صحيح", color = MaterialTheme.colorScheme.error, style = MaterialTheme.typography.bodySmall)
                        }
                    },
                    confirmButton = {
                        Button(onClick = {
                            if (pinUnlockInput == s.settingsPin) {
                                actions.onSettings { it.copy(panelExpanded = true) }
                                showPinUnlock = false; pinUnlockInput = ""; pinError = false
                            } else { pinError = true }
                        }) { Text("فتح") }
                    },
                    dismissButton = { TextButton(onClick = { showPinUnlock = false; pinUnlockInput = ""; pinError = false }) { Text("إلغاء") } },
                )
            }
            // ── Header (always visible) ──────────────────────────────────
            Row(
                Modifier
                    .fillMaxWidth()
                    .clickable {
                        if (!s.panelExpanded && s.settingsPin != null) {
                            pinUnlockInput = ""; pinError = false; showPinUnlock = true
                        } else {
                            actions.onSettings { it.copy(panelExpanded = !it.panelExpanded) }
                        }
                    }
                    .padding(horizontal = 14.dp, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Icon(Icons.Filled.Tune, contentDescription = null, tint = MaterialTheme.colorScheme.primary)
                Spacer(Modifier.width(8.dp))
                Text("الإعدادات", fontWeight = FontWeight.SemiBold)
                Spacer(Modifier.width(12.dp))
                Text(
                    "${sourceText(state.activeSource, state.sourceState)}  |  ${modelText(state.model)}",
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f),
                )
                val anyActive = s.aimConfig.enabled || s.enableMicroMotion || s.enableAudioRadar || s.enableRecoilControl
                IconButton(
                    onClick = {
                        actions.onSettings { it.copy(
                            enableMicroMotion = false,
                            enableAudioRadar = false,
                            enableRecoilControl = false,
                        )}
                        actions.onSettings { it.copy(aimConfig = it.aimConfig.copy(enabled = false)) }
                    },
                ) {
                    Icon(
                        Icons.Filled.PowerSettingsNew,
                        contentDescription = "إيقاف كل شيء",
                        tint = if (anyActive) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
                Icon(
                    if (s.panelExpanded) Icons.Filled.ExpandMore else Icons.Filled.ExpandLess,
                    contentDescription = if (s.panelExpanded) "طي" else "توسيع",
                    tint = MaterialTheme.colorScheme.primary,
                )
            }

            // ── Expandable body ──────────────────────────────────────────
            AnimatedVisibility(visible = s.panelExpanded, enter = expandVertically(), exit = shrinkVertically()) {
                Column {
                    // Tab bar
                    PrimaryTabRow(
                        selectedTabIndex = selectedTab,
                        modifier = Modifier.fillMaxWidth(),
                    ) {
                        tabs.forEachIndexed { index, title ->
                            Tab(
                                selected = selectedTab == index,
                                onClick = { selectedTab = index },
                                text = {
                                    Text(
                                        title,
                                        style = MaterialTheme.typography.labelMedium,
                                        fontWeight = if (selectedTab == index) FontWeight.Bold else FontWeight.Normal,
                                    )
                                },
                            )
                        }
                    }

                    // Tab content
                    BoxWithConstraints(
                        Modifier
                            .fillMaxWidth()
                            .heightIn(max = maxBodyHeight)
                            .verticalScroll(rememberScrollState())
                            .padding(start = 14.dp, end = 14.dp, top = 10.dp, bottom = 12.dp),
                    ) {
                        Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
                            when (selectedTab) {
                                0 -> AimTab(state, actions, onAimConfig, onHidMode)
                                1 -> DetectTab(state, actions)
                                2 -> InputTab(state, actions)
                                3 -> TacticalTab(state, actions)
                            }
                        }
                    }
                }
            }
        }
    }
}

// ─────────────────────────────────────────────────────────────────────────────
// Tab 0 — AIM
// ─────────────────────────────────────────────────────────────────────────────

@Composable
private fun AimTab(
    state: PanelState,
    actions: PanelActions,
    onAimConfig: (AimConfig) -> Unit,
    onHidMode: (TransportMode) -> Unit,
) {
    Section("الإعدادات المحفوظة") { ProfilesSection(state, actions) }
    Section("التوجيه والاتصال") { AimHidSection(state, onAimConfig, onHidMode) }
}

@Composable
private fun ProfilesSection(state: PanelState, actions: PanelActions) {
    var showSaveDialog by remember { mutableStateOf(false) }
    var profileName by remember { mutableStateOf("") }
    var selectedProfile by remember { mutableStateOf<String?>(null) }

    // Save dialog
    if (showSaveDialog) {
        AlertDialog(
            onDismissRequest = { showSaveDialog = false; profileName = "" },
            title = { Text("حفظ الإعدادات الحالية") },
            text = {
                OutlinedTextField(
                    value = profileName,
                    onValueChange = { profileName = it },
                    label = { Text("اسم الإعداد") },
                    singleLine = true,
                    modifier = Modifier.fillMaxWidth(),
                )
            },
            confirmButton = {
                Button(
                    onClick = {
                        if (profileName.isNotBlank()) {
                            actions.onSaveProfile(profileName.trim())
                            showSaveDialog = false
                            profileName = ""
                        }
                    },
                ) { Text("حفظ") }
            },
            dismissButton = {
                TextButton(onClick = { showSaveDialog = false; profileName = "" }) { Text("إلغاء") }
            },
        )
    }

    // Save button
    OutlinedButton(
        onClick = { showSaveDialog = true },
        contentPadding = CompactButtonPadding,
    ) {
        Icon(Icons.Filled.Save, contentDescription = null, modifier = Modifier.size(16.dp))
        Spacer(Modifier.width(6.dp))
        Text("حفظ الحالي")
    }

    if (state.profiles.isNotEmpty()) {
        // Profile picker
        Row(
            Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Dropdown(
                items = state.profiles,
                selectedLabel = selectedProfile ?: "اختر إعداداً...",
                itemLabel = { it },
                onSelect = { selectedProfile = it },
                modifier = Modifier.weight(1f),
            )
            // Load
            Button(
                onClick = { selectedProfile?.let { actions.onLoadProfile(it) } },
                enabled = selectedProfile != null,
                contentPadding = CompactButtonPadding,
            ) { Text("تحميل") }
            // Delete
            OutlinedButton(
                onClick = {
                    selectedProfile?.let {
                        actions.onDeleteProfile(it)
                        selectedProfile = null
                    }
                },
                enabled = selectedProfile != null,
                contentPadding = CompactButtonPadding,
            ) {
                Icon(Icons.Filled.Delete, contentDescription = "Delete", modifier = Modifier.size(16.dp))
            }
        }
    } else {
        Text(
            "لا توجد إعدادات محفوظة بعد.",
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
    }
}

@Composable
private fun AimHidSection(
    state: PanelState,
    onAimConfig: (AimConfig) -> Unit,
    onHidMode: (TransportMode) -> Unit,
) {
    val cfg = state.aimConfig
    LabeledSwitch("المساعدة التلقائية", cfg.enabled) { on -> onAimConfig(cfg.copy(enabled = on)) }
    LabeledSwitch("تفضيل الرأس", cfg.preferHeadClass) { on -> onAimConfig(cfg.copy(preferHeadClass = on)) }
    LabeledSwitch("طبقة ESP", cfg.espEnabled) { on -> onAimConfig(cfg.copy(espEnabled = on)) }
    if (cfg.espEnabled) {
        LabeledSwitch("خطوط الوميض", cfg.espSnapLines) { on -> onAimConfig(cfg.copy(espSnapLines = on)) }
        LabeledSwitch("تعبئة الإطار", cfg.espBoxFill) { on -> onAimConfig(cfg.copy(espBoxFill = on)) }
        LabeledSwitch("الهيكل العظمي", cfg.espSkeleton) { on -> onAimConfig(cfg.copy(espSkeleton = on)) }
    }
    LabeledSwitch("الإطلاق التلقائي", cfg.triggerbotEnabled) { on -> onAimConfig(cfg.copy(triggerbotEnabled = on)) }
    if (cfg.triggerbotEnabled) {
        LabeledSlider("نطاق التشغيل", cfg.triggerRadiusPx, "${cfg.triggerRadiusPx.roundToInt()} px", 5f..80f, 14) { v -> onAimConfig(cfg.copy(triggerRadiusPx = v)) }
        LabeledSlider("فاصل الإطلاق", cfg.triggerCooldownMs.toFloat(), "${cfg.triggerCooldownMs} ms", 50f..500f, 8) { v -> onAimConfig(cfg.copy(triggerCooldownMs = v.toLong())) }
        LabeledSlider("تعويض الارتداد Y", cfg.recoilCompYPx, if (cfg.recoilCompYPx == 0f) "معطّل" else "${cfg.recoilCompYPx.roundToInt()} px", -50f..50f, 19) { v -> onAimConfig(cfg.copy(recoilCompYPx = v)) }
    }
    LabeledSwitch("تجاهل الذات", cfg.excludeSelf) { on -> onAimConfig(cfg.copy(excludeSelf = on)) }
    LabeledSlider("سرعة التوجيه", cfg.aimSpeed, "%.2f".format(cfg.aimSpeed), 0.05f..0.60f, 10) { v -> onAimConfig(cfg.copy(aimSpeed = v)) }
    LabeledSlider("المنطقة الميتة", cfg.deadzonePx, "${cfg.deadzonePx.roundToInt()} px", 0f..15f, 14) { v -> onAimConfig(cfg.copy(deadzonePx = v)) }
    LabeledSlider("الحد الأقصى للخطوة", cfg.maxStepPx, "${cfg.maxStepPx.roundToInt()} px", 10f..200f, 18) { v -> onAimConfig(cfg.copy(maxStepPx = v)) }
    LabeledSlider("منحنى التوجيه", cfg.aimCurve, "%.1f".format(cfg.aimCurve), 0.3f..2.0f, 16) { v -> onAimConfig(cfg.copy(aimCurve = v)) }
    LabeledSlider("نطاق الرؤية", cfg.fovRadiusPx, if (cfg.fovRadiusPx < 1f) "معطّل" else "${cfg.fovRadiusPx.roundToInt()} px", 0f..600f, 23) { v -> onAimConfig(cfg.copy(fovRadiusPx = v)) }
    LabeledSlider("توقع السرعة", cfg.velocityScale, if (cfg.velocityScale < 0.01f) "معطّل" else "%.2f".format(cfg.velocityScale), 0f..1f, 19) { v -> onAimConfig(cfg.copy(velocityScale = v)) }
    LabeledSlider("إزاحة الشبكة Y", cfg.crosshairOffsetYPx, "${cfg.crosshairOffsetYPx.roundToInt()} px", -100f..120f, 43) { v -> onAimConfig(cfg.copy(crosshairOffsetYPx = v)) }
    LabeledSlider("إزاحة التوجيه Y", cfg.aimYOffsetRatio, "%.2f".format(cfg.aimYOffsetRatio), 0.0f..0.8f, 15) { v -> onAimConfig(cfg.copy(aimYOffsetRatio = v)) }
    if (cfg.excludeSelf) {
        LabeledSlider("حد استثناء الذات", cfg.excludeTopNorm, "${(cfg.excludeTopNorm * 100).roundToInt()}%", 0.40f..0.90f, 9) { v -> onAimConfig(cfg.copy(excludeTopNorm = v)) }
    }
    LabeledSlider("نعومة الحركة", cfg.targetSmoothAlpha, "%.2f".format(cfg.targetSmoothAlpha), 0.1f..1.0f, 17) { v -> onAimConfig(cfg.copy(targetSmoothAlpha = v)) }
    LabeledSlider("الحد الأدنى للارتفاع", cfg.minTargetHeightPx, if (cfg.minTargetHeightPx < 1f) "معطّل" else "${cfg.minTargetHeightPx.roundToInt()} px", 0f..80f, 15) { v -> onAimConfig(cfg.copy(minTargetHeightPx = v)) }
    LabeledSlider("التخميد", cfg.pdKD, if (cfg.pdKD < 0.01f) "معطّل" else "%.2f".format(cfg.pdKD), 0f..1.0f, 19) { v -> onAimConfig(cfg.copy(pdKD = v)) }

    // HID transport
    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        FilterChip(
            selected = state.hidMode == TransportMode.BLUETOOTH_HID,
            onClick = { onHidMode(TransportMode.BLUETOOTH_HID) },
            label = { Text("بلوتوث HID") },
        )
        FilterChip(
            selected = state.hidMode == TransportMode.USB_SERIAL,
            onClick = { onHidMode(TransportMode.USB_SERIAL) },
            label = { Text("USB متسلسل") },
        )
    }
    Text(
        "الاتصال: ${state.hidStatus}",
        style = MaterialTheme.typography.bodySmall,
        color = MaterialTheme.colorScheme.onSurfaceVariant,
    )
}

// ─────────────────────────────────────────────────────────────────────────────
// Tab 1 — DETECT
// ─────────────────────────────────────────────────────────────────────────────

@Composable
private fun DetectTab(state: PanelState, actions: PanelActions) {
    Section("إعدادات الكشف") { DetectionSection(state, actions) }
    Section("إعدادات العرض") { DisplaySection(state.settings, actions) }
    state.classFilter?.let { Section("الفئات") { ClassesSection(it, actions) } }
}

// ─────────────────────────────────────────────────────────────────────────────
// Tab 2 — INPUT
// ─────────────────────────────────────────────────────────────────────────────

@Composable
private fun InputTab(state: PanelState, actions: PanelActions) {
    Section("مصدر الصورة") { InputSection(state, actions) }
    Section("نموذج الذكاء") { ModelSection(state, actions) }
    Section("الإعدادات العامة") { GeneralSettingsSection(state.settings, actions) }
}

@Composable
private fun GeneralSettingsSection(s: AppSettings, actions: PanelActions) {
    // الثيم
    LabeledSwitch("الوضع الداكن", s.darkTheme) { actions.onSettings { it.copy(darkTheme = !it.darkTheme) } }
    // تصدير / استيراد
    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        OutlinedButton(onClick = actions.onExportSettings, contentPadding = CompactButtonPadding) {
            Icon(Icons.Filled.Save, contentDescription = null, modifier = Modifier.size(18.dp))
            Spacer(Modifier.width(6.dp)); Text("تصدير JSON")
        }
        OutlinedButton(onClick = actions.onImportSettings, contentPadding = CompactButtonPadding) {
            Icon(Icons.Filled.FileOpen, contentDescription = null, modifier = Modifier.size(18.dp))
            Spacer(Modifier.width(6.dp)); Text("استيراد JSON")
        }
    }
    // قفل بـ PIN
    PinSection(s, actions)
}

@Composable
private fun PinSection(s: AppSettings, actions: PanelActions) {
    var showPinDialog by remember { mutableStateOf(false) }
    var pinInput by remember { mutableStateOf("") }
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.SpaceBetween, modifier = Modifier.fillMaxWidth()) {
        Text("قفل الإعدادات", style = MaterialTheme.typography.bodyMedium)
        OutlinedButton(onClick = { pinInput = ""; showPinDialog = true }, contentPadding = CompactButtonPadding) {
            Text(if (s.settingsPin != null) "تغيير الرقم السري" else "تفعيل القفل")
        }
    }
    if (s.settingsPin != null) {
        TextButton(onClick = { actions.onSettings { it.copy(settingsPin = null) } }) {
            Text("إزالة القفل", color = MaterialTheme.colorScheme.error)
        }
    }
    if (showPinDialog) {
        AlertDialog(
            onDismissRequest = { showPinDialog = false },
            title = { Text("رقم سري جديد") },
            text = {
                OutlinedTextField(
                    value = pinInput,
                    onValueChange = { if (it.length <= 6) pinInput = it.filter { c -> c.isDigit() } },
                    label = { Text("4–6 أرقام") },
                    singleLine = true,
                )
            },
            confirmButton = {
                Button(onClick = {
                    if (pinInput.length in 4..6) {
                        actions.onSettings { it.copy(settingsPin = pinInput) }
                        showPinDialog = false
                    }
                }) { Text("حفظ") }
            },
            dismissButton = { TextButton(onClick = { showPinDialog = false }) { Text("إلغاء") } },
        )
    }
}

// ─────────────────────────────────────────────────────────────────────────────
// Shared section composables
// ─────────────────────────────────────────────────────────────────────────────

@Composable
private fun Section(title: String, modifier: Modifier = Modifier, content: @Composable ColumnScope.() -> Unit) {
    Column(modifier, verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            modifier = Modifier.fillMaxWidth(),
        ) {
            Box(
                Modifier
                    .width(3.dp)
                    .height(14.dp)
                    .background(Accent, RoundedCornerShape(2.dp)),
            )
            Spacer(Modifier.width(7.dp))
            Text(
                title,
                style = MaterialTheme.typography.labelMedium,
                color = MaterialTheme.colorScheme.primary,
                fontWeight = FontWeight.Bold,
            )
        }
        content()
        Spacer(Modifier.height(2.dp))
    }
}

@Composable
private fun InputSection(state: PanelState, actions: PanelActions) {
    val s = state.settings
    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        FilterChip(selected = state.activeSource == SourceType.CAMERA, onClick = { actions.onSource(SourceType.CAMERA) }, label = { Text("الكاميرا") })
        FilterChip(
            selected = state.activeSource == SourceType.UVC,
            onClick = { actions.onSource(SourceType.UVC) },
            label = { Text("كاميرا USB" + if (state.usbDevices.isNotEmpty()) " (${state.usbDevices.size})" else "") },
        )
        FilterChip(selected = state.activeSource == SourceType.PC_STREAM, onClick = { actions.onSource(SourceType.PC_STREAM) }, label = { Text("بث الحاسوب") })
    }
    if (state.activeSource == SourceType.CAMERA || state.activeSource == null) {
        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            FilterChip(selected = !s.frontCamera, onClick = { actions.onFrontCamera(false) }, label = { Text("الخلفية") })
            FilterChip(selected = s.frontCamera, onClick = { actions.onFrontCamera(true) }, label = { Text("الأمامية") })
        }
    } else if (state.activeSource == SourceType.UVC && state.usbDevices.size > 1) {
        Dropdown(
            items = state.usbDevices,
            selectedLabel = (state.sourceState as? SourceState.Streaming)?.info?.description ?: "اختر جهازاً",
            itemLabel = UvcDeviceMonitor::describe,
            onSelect = actions.onUsbDevice,
        )
    }
    LabeledSwitch("تبديل تلقائي لـ USB", s.autoSwitchUsb, actions.onAutoSwitchUsb)
    val st = state.sourceState
    if (st is SourceState.Unavailable && st.needsPermission) {
        Button(onClick = actions.onRequestCameraPermission) { Text("منح إذن الكاميرا") }
    } else if (st is SourceState.Unavailable || st is SourceState.Error) {
        Text(sourceText(state.activeSource, st), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.error)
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
        Text("لم يُعثر على نماذج. استورد ملف .tflite", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
    } else {
        Dropdown(items = state.models, selectedLabel = current?.name ?: "اختر نموذجاً", itemLabel = { spec -> "${spec.name}  (${formatSize(spec.sizeBytes)})" }, onSelect = actions.onModel)
    }
    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        OutlinedButton(onClick = actions.onImportModel, contentPadding = CompactButtonPadding) {
            Icon(Icons.Filled.FileOpen, contentDescription = null, modifier = Modifier.size(18.dp))
            Spacer(Modifier.width(6.dp)); Text("استيراد")
        }
        OutlinedButton(onClick = actions.onRescanModels, contentPadding = CompactButtonPadding) {
            Icon(Icons.Filled.Refresh, contentDescription = null, modifier = Modifier.size(18.dp))
            Spacer(Modifier.width(6.dp)); Text("تحديث")
        }
    }
    Text("المعالج", style = MaterialTheme.typography.bodySmall)
    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        Accelerator.entries.forEach { acc ->
            FilterChip(selected = s.accelerator == acc, onClick = { actions.onAccelerator(acc) }, label = { Text(if (acc == Accelerator.CPU) "CPU" else acc.label) })
        }
    }
    val m = state.model
    // مؤشر التحميل
    if (m is ModelState.Loading) {
        androidx.compose.material3.LinearProgressIndicator(Modifier.fillMaxWidth().padding(vertical = 4.dp))
    }
    val detail = when (m) {
        is ModelState.Ready -> "${m.inputWidth}x${m.inputHeight}, ${m.numClasses} classes on ${m.accelerator.label}" +
            if (m.labels.isNotEmpty()) ": " + m.labels.take(4).joinToString() + if (m.labels.size > 4) "…" else "" else ""
        else -> modelText(m)
    }
    Text(detail, style = MaterialTheme.typography.bodySmall, color = if (m is ModelState.Failed) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurfaceVariant, maxLines = 2, overflow = TextOverflow.Ellipsis)
    UploadControls(state.upload, actions)
}

@Composable
private fun UploadControls(upload: UploadUiState, actions: PanelActions) {
    LabeledSwitch("رفع عبر الواي فاي", upload.running, actions.onUploadServer)
    when {
        upload.error != null -> Text(upload.error, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.error)
        upload.running && upload.urls.isEmpty() -> Text("يعمل، لا يوجد عنوان واي فاي.", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.error)
        upload.running -> {
            Text("افتح من حاسوب على نفس الشبكة:", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
            SelectionContainer {
                Column {
                    upload.urls.forEach { url ->
                        Text(url, style = MaterialTheme.typography.bodyMedium.copy(fontFamily = FontFamily.Monospace), color = MaterialTheme.colorScheme.primary)
                    }
                }
            }
        }
    }
}

@Composable
private fun ClassesSection(filter: ClassFilterState, actions: PanelActions) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        Text("${filter.enabledCount} من ${filter.labels.size}", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.weight(1f))
        TextButton(onClick = { actions.onAllClasses(true) }, contentPadding = CompactButtonPadding) { Text("الكل") }
        TextButton(onClick = { actions.onAllClasses(false) }, contentPadding = CompactButtonPadding) { Text("لا شيء") }
    }
    if (filter.labels.isEmpty()) {
        Text("النموذج لا يعرف عدد الفئات؛ أضف ملف .txt للتصفية.", style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
    FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        filter.labels.forEachIndexed { id, label ->
            val on = id !in filter.disabled
            FilterChip(
                selected = on,
                onClick = { actions.onToggleClass(id) },
                label = { Text(label) },
                leadingIcon = {
                    Box(Modifier.size(10.dp).background(if (on) colorForClass(id) else colorForClass(id).copy(alpha = 0.3f), CircleShape))
                },
            )
        }
    }
}

@Composable
private fun DetectionSection(state: PanelState, actions: PanelActions) {
    val s = state.settings
    LabeledSwitch("تشغيل الكشف", s.detectionEnabled) { on -> actions.onSettings { it.copy(detectionEnabled = on) } }
    LabeledSwitch("تثبيت (منع الوميض)", s.stabilizeDetections) { on -> actions.onSettings { it.copy(stabilizeDetections = on) } }
    LabeledSlider("دقة الكشف", s.confidence, "%.2f".format(s.confidence), 0.05f..0.95f, 17) { v -> actions.onSettings { it.copy(confidence = v) } }
    LabeledSlider("تصفية التداخل", s.iou, "%.2f".format(s.iou), 0.1f..0.9f, 15) { v -> actions.onSettings { it.copy(iou = v) } }
    val crop = state.streamShortSide?.let { state.roi.effectiveCropSize(it, it) } ?: state.roi.cropSize
    LabeledSlider("نطاق الكشف", s.cropScale, "$crop px %.2gx".format(s.cropScale), AppSettings.CROP_SCALE_MIN..AppSettings.CROP_SCALE_MAX, 11) { v -> actions.onSettings { it.copy(cropScale = (v * 4).roundToInt() / 4f) } }
}

@Composable
private fun DisplaySection(s: AppSettings, actions: PanelActions) {
    LabeledSwitch("إظهار الفيديو", s.showPreview) { on -> actions.onSettings { it.copy(showPreview = on) } }
    LabeledSwitch("تسميات الأهداف", s.showLabels) { on -> actions.onSettings { it.copy(showLabels = on) } }
    LabeledSwitch("إطار المنطقة", s.showRoi) { on -> actions.onSettings { it.copy(showRoi = on) } }
    LabeledSwitch("الشبكة", s.showCrosshair) { on -> actions.onSettings { it.copy(showCrosshair = on) } }
    LabeledSwitch("لوحة البيانات", s.showHud) { on -> actions.onSettings { it.copy(showHud = on) } }
}

// ─────────────────────────────────────────────────────────────────────────────
// Tab 3 — TACT (Tactical Suite)
// ─────────────────────────────────────────────────────────────────────────────

@Composable
private fun TacticalTab(state: PanelState, actions: PanelActions) {
    val s = state.settings
    Section("كشف الحركة") {
        LabeledSwitch("كشف المختبئين", s.enableMicroMotion) { on ->
            actions.onSettings { it.copy(enableMicroMotion = on) }
        }
        if (s.enableMicroMotion) {
            LabeledSlider("الحساسية", s.microMotionSensitivity,
                "%.0f%%".format(s.microMotionSensitivity * 100f), 0f..1f, 9) { v ->
                actions.onSettings { it.copy(microMotionSensitivity = v) }
            }
        }
    }
    Section("الرادار الصوتي") {
        LabeledSwitch("رادار صوتي 360°", s.enableAudioRadar) { on ->
            if (on) actions.onRequestAudioPermission()
            else actions.onSettings { it.copy(enableAudioRadar = false) }
        }
        if (s.enableAudioRadar) {
            LabeledSlider("الحساسية", s.audioRadarSensitivity,
                "%.0f%%".format(s.audioRadarSensitivity * 100f), 0f..1f, 9) { v ->
                actions.onSettings { it.copy(audioRadarSensitivity = v) }
            }
        }
    }
    Section("التحكم بالارتداد") {
        LabeledSwitch("تعويض الارتداد التلقائي", s.enableRecoilControl) { on ->
            actions.onSettings { it.copy(enableRecoilControl = on) }
        }
        if (s.enableRecoilControl) {
            val profiles = RecoilController.PROFILES.map { it.name }
            val weaponAr = mapOf(
                "Off" to "معطّل",
                "Light SMG" to "رشاش خفيف",
                "Medium AR" to "بندقية متوسطة",
                "Heavy AR" to "بندقية ثقيلة",
                "Custom" to "مخصص",
            )
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text("السلاح", style = MaterialTheme.typography.bodyMedium, modifier = Modifier.weight(1f))
                Dropdown(
                    items = profiles,
                    selectedLabel = weaponAr[s.selectedWeaponProfile] ?: s.selectedWeaponProfile,
                    itemLabel = { weaponAr[it] ?: it },
                    onSelect = { name -> actions.onSettings { it.copy(selectedWeaponProfile = name) } },
                )
            }
            LabeledSlider("القوة", s.recoilStrength,
                "%.1fx".format(s.recoilStrength), 0f..2f, 7) { v ->
                actions.onSettings { it.copy(recoilStrength = v) }
            }
        }
    }
}

// ─────────────────────────────────────────────────────────────────────────────
// Primitives
// ─────────────────────────────────────────────────────────────────────────────

@Composable
private fun LabeledSwitch(label: String, checked: Boolean, onChange: (Boolean) -> Unit) {
    Row(
        Modifier.fillMaxWidth().clickable { onChange(!checked) },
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
    Row(verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.width(96.dp)) {
            Text(label, style = MaterialTheme.typography.bodySmall, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(valueText, style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.primary, maxLines = 1)
        }
        Slider(value = value.coerceIn(range), onValueChange = onChange, valueRange = range, steps = steps, modifier = Modifier.weight(1f))
    }
}

@Composable
private fun <T> Dropdown(
    items: List<T>,
    selectedLabel: String,
    itemLabel: (T) -> String,
    onSelect: (T) -> Unit,
    modifier: Modifier = Modifier,
) {
    var expanded by remember { mutableStateOf(false) }
    Box(modifier) {
        TextButton(onClick = { expanded = true }) {
            Text(selectedLabel, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f, fill = false))
            Icon(Icons.Filled.ArrowDropDown, contentDescription = "Open list")
        }
        DropdownMenu(expanded = expanded, onDismissRequest = { expanded = false }) {
            items.forEach { item ->
                DropdownMenuItem(
                    text = { Text(itemLabel(item)) },
                    onClick = { expanded = false; onSelect(item) },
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
