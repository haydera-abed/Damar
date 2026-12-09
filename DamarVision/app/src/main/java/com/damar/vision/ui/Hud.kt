package com.damar.vision.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.damar.vision.detector.Accelerator
import com.damar.vision.pipeline.AimLockStatus
import com.damar.vision.pipeline.ModelState
import com.damar.vision.pipeline.PipelineStats
import com.damar.vision.source.SourceState
import com.damar.vision.source.SourceType
import com.damar.vision.ui.theme.Accent
import com.damar.vision.ui.theme.Danger
import com.damar.vision.ui.theme.HudBackground
import com.damar.vision.ui.theme.Warning

/** Snapshot of everything the HUD shows. */
data class HudData(
    val stats: PipelineStats,
    val sourceFps: Float,
    val activeSource: SourceType?,
    val sourceState: SourceState,
    val model: ModelState,
    val detectionCount: Int,
    val roiCrop: Int,
    val roiOutput: Int,
    val aimLockStatus: AimLockStatus? = null,
    val aimErrorPx: Float = 0f,
    val aimEnabled: Boolean = false,
    val motionEnabled: Boolean = false,
    val audioEnabled: Boolean = false,
    val recoilEnabled: Boolean = false,
    val sessionStats: SessionStats? = null,
)

private val mono = TextStyle(fontFamily = FontFamily.Monospace, fontSize = 11.sp, color = Color(0xFFE5E7EB))

private fun fpsColor(fps: Float) = when {
    fps >= 50f -> Accent
    fps >= 25f -> Warning
    else -> Danger
}

private fun msColor(ms: Float) = when {
    ms <= 16.7f -> Accent
    ms <= 33.3f -> Warning
    else -> Danger
}

/** Real-time statistics, top-left over the preview. */
@Composable
fun Hud(data: HudData, modifier: Modifier = Modifier) {
    Column(
        modifier
            .widthIn(max = 360.dp)
            .background(HudBackground, RoundedCornerShape(8.dp))
            .padding(horizontal = 10.dp, vertical = 8.dp),
        verticalArrangement = Arrangement.spacedBy(2.dp),
    ) {
        Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Text(
                "%.0f".format(data.stats.processedFps),
                style = mono.copy(fontSize = 26.sp, fontWeight = FontWeight.Bold, color = fpsColor(data.stats.processedFps)),
            )
            Column(Modifier.padding(bottom = 3.dp)) {
                Text("معدل المعالجة", style = mono.copy(fontSize = 9.sp, color = Color(0xFF9CA3AF)))
                Text("إدخال %.0f fps".format(data.sourceFps), style = mono.copy(color = fpsColor(data.sourceFps)))
            }
        }
        // Active feature indicators
        Row(horizontalArrangement = Arrangement.spacedBy(5.dp), verticalAlignment = Alignment.CenterVertically) {
            StatusDot("🎯", data.aimEnabled, Accent)
            StatusDot("👁", data.motionEnabled, Warning)
            StatusDot("🔊", data.audioEnabled, Color(0xFF60A5FA))
            StatusDot("↓", data.recoilEnabled, Color(0xFFF472B6))
        }
        Metric("استدلال  ", "%.1f ms".format(data.stats.inferenceMs), msColor(data.stats.inferenceMs))
        Metric("معالجة   ", "%.1f ms".format(data.stats.totalMs), msColor(data.stats.totalMs))
        Metric("تأخر     ", "%.1f ms".format(data.stats.latencyMs), msColor(data.stats.latencyMs))
        Metric("مفقود    ", data.stats.droppedFrames.toString(), Color(0xFF9CA3AF))
        Metric("أهداف    ", data.detectionCount.toString(), Accent)
        Metric("منطقة    ", if (data.roiCrop == data.roiOutput) "${data.roiOutput} px" else "${data.roiCrop}→${data.roiOutput} px", Color(0xFFE5E7EB))
        Line(sourceText(data.activeSource, data.sourceState), sourceColor(data.sourceState))
        Line(modelText(data.model), modelColor(data.model))
        data.aimLockStatus?.let { status ->
            val (label, color) = when (status) {
                AimLockStatus.IDLE      -> return@let
                AimLockStatus.SEARCHING -> "توجيه: بحث  " to Color(0xFF9CA3AF)
                AimLockStatus.LOCKED    -> "توجيه: مقفل " to Color(0xFF22C55E)
                AimLockStatus.PREDICTING -> "توجيه: توقع " to Warning
            }
            Line(label, color)
            if (status != AimLockStatus.SEARCHING && data.aimErrorPx > 0f) {
                Metric("خطأ التوجيه", "%.1f px".format(data.aimErrorPx), msColor(data.aimErrorPx))
            }
        }
        data.sessionStats?.let { s ->
            Metric("وقت الجلسة", "${s.runtimeSeconds}ث", Color(0xFF9CA3AF))
            Metric("الكشوفات ", s.totalDetections.toString(), Accent)
        }
    }
}

@Composable
private fun Metric(name: String, value: String, color: Color) {
    Row {
        Text(name.padEnd(10), style = mono.copy(color = Color(0xFF9CA3AF)))
        Text(value, style = mono.copy(color = color))
    }
}

@Composable
private fun Line(text: String, color: Color) {
    Text(text, style = mono.copy(color = color), maxLines = 1, overflow = TextOverflow.Ellipsis)
}

fun sourceText(active: SourceType?, state: SourceState): String {
    val prefix = when (active) {
        SourceType.CAMERA -> "CAM"
        SourceType.UVC -> "USB"
        SourceType.PC_STREAM -> "PC"
        null -> "---"
    }
    return "$prefix " + when (state) {
        SourceState.Idle -> "جاهز"
        SourceState.Starting -> "يبدأ..."
        is SourceState.Streaming -> state.info.description
        is SourceState.Unavailable -> state.reason
        is SourceState.Error -> state.message
    }
}

private fun sourceColor(state: SourceState) = when (state) {
    is SourceState.Streaming -> Accent
    is SourceState.Error -> Danger
    is SourceState.Unavailable -> Warning
    else -> Color(0xFF9CA3AF)
}

fun modelText(state: ModelState): String = when (state) {
    ModelState.None -> "لا يوجد نموذج"
    is ModelState.Loading -> "جاري تحميل ${state.spec.name}..."
    is ModelState.Ready -> "${state.spec.baseName} ${state.inputWidth}x${state.inputHeight} ${state.accelerator.label}"
    is ModelState.Failed -> "${state.spec.name}: ${state.message}"
}

private fun modelColor(state: ModelState) = when (state) {
    is ModelState.Ready -> if (state.accelerator == Accelerator.CPU) Warning else Accent
    is ModelState.Failed -> Danger
    is ModelState.Loading -> Warning
    ModelState.None -> Color(0xFF9CA3AF)
}

@Composable
private fun StatusDot(label: String, active: Boolean, color: Color) {
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(2.dp)) {
        Box(
            Modifier
                .size(6.dp)
                .background(if (active) color else Color(0xFF374151), CircleShape),
        )
        Text(label, style = mono.copy(fontSize = 9.sp, color = if (active) color else Color(0xFF4B5563)))
    }
}
