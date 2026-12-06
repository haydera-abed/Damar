package com.damar.vision.ui

import android.graphics.Bitmap
import android.graphics.Rect
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.wrapContentSize
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.activity.ComponentActivity
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.unit.dp
import com.damar.vision.detector.Accelerator
import com.damar.vision.detector.Detection
import com.damar.vision.detector.DetectionOutput
import com.damar.vision.detector.ModelSpec
import com.damar.vision.image.RoiConfig
import com.damar.vision.pipeline.ModelState
import com.damar.vision.pipeline.PipelineResult
import com.damar.vision.pipeline.PipelineStats
import com.damar.vision.settings.AppSettings
import com.damar.vision.source.SourceState
import com.damar.vision.source.SourceType
import com.damar.vision.source.StreamInfo
import com.damar.vision.ui.theme.DamarTheme
import kotlinx.coroutines.flow.MutableStateFlow
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import java.io.File

/**
 * Renders the HUD, overlay and control panel with fake data and writes PNGs to
 * `app/build/snapshots/`. Catches layout crashes and gives a picture to review without a device.
 */
@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [35])
class UiSnapshotTest {

    @get:Rule
    val compose = createAndroidComposeRule<ComponentActivity>()

    private val stream = StreamInfo(1920, 1080, 60, "USB3 Video (534d:2130) 1920x1080 @ 60 fps")
    private val models = listOf(
        ModelSpec("yolo11n_float16.tflite", ModelSpec.Location.ASSET, "models/yolo11n_float16.tflite", 5_400_000),
        ModelSpec("yolo11s_int8.tflite", ModelSpec.Location.FILE, "/data/models/yolo11s_int8.tflite", 9_900_000),
    )
    private val ready = ModelState.Ready(models[0], Accelerator.GPU, 320, 320, 80, listOf("person", "bicycle", "car", "dog", "cat"))

    private fun result(cropSide: Int): PipelineResult {
        val left = (1920 - cropSide) / 2
        val top = (1080 - cropSide) / 2
        return PipelineResult(
            output = DetectionOutput(
                detections = listOf(
                    Detection(0, "person", 0.91f, 130f, 60f, 200f, 300f),
                    Detection(16, "dog", 0.78f, 210f, 200f, 300f, 290f),
                    Detection(0, "person", 0.55f, 10f, 90f, 60f, 260f),
                ),
                imageWidth = 320,
                imageHeight = 320,
                preprocessMs = 0.9f,
                inferenceMs = 6.8f,
                postprocessMs = 0.4f,
            ),
            sourceType = SourceType.UVC,
            sourceWidth = 1920,
            sourceHeight = 1080,
            roiInSource = Rect(left, top, left + cropSide, top + cropSide),
            frameTimestampNanos = 0,
            latencyMs = 11.2f,
        )
    }

    @Composable
    private fun Scene(settings: AppSettings, cropSide: Int, panelHeightFraction: Float = 0.4f) {
        val results = MutableStateFlow<PipelineResult?>(result(cropSide))
        DamarTheme {
            Box(Modifier.fillMaxSize().background(Color.Black)) {
                Box(Modifier.fillMaxSize().wrapContentSize(Alignment.Center).aspectRatio(16f / 9f)) {
                    FakeFeed(Modifier.fillMaxSize())
                    DetectionOverlay(
                        results,
                        visible = true,
                        OverlayOptions(settings.showLabels, settings.showRoi, settings.showCrosshair),
                        Modifier.fillMaxSize(),
                    )
                }
                Box(Modifier.fillMaxSize()) {
                    Hud(
                        HudData(
                            stats = PipelineStats(58.7f, 6.8f, 8.1f, 11.2f, 42),
                            sourceFps = 60f,
                            activeSource = SourceType.UVC,
                            sourceState = SourceState.Streaming(stream),
                            model = ready,
                            detectionCount = 3,
                            roiCrop = cropSide,
                            roiOutput = 320,
                        ),
                        Modifier.align(Alignment.TopStart).padding(10.dp),
                    )
                    ControlPanel(
                        PanelState(
                            settings = settings,
                            activeSource = SourceType.UVC,
                            sourceState = SourceState.Streaming(stream),
                            usbDevices = emptyList(),
                            models = models,
                            model = ready,
                            roi = RoiConfig(320, cropSide),
                            streamShortSide = 1080,
                            classFilter = ClassFilterState(models[0].id, ready.labels, disabled = setOf(1, 4)),
                            upload = UploadUiState(running = true, urls = listOf("http://192.168.1.42:8080/?t=k7m2q9xp")),
                        ),
                        PanelActions(),
                        Modifier.align(Alignment.BottomCenter),
                        maxBodyHeight = (LocalConfiguration.current.screenHeightDp * panelHeightFraction).dp,
                    )
                }
            }
        }
    }

    /** Stand-in for video: a dusky gradient with a few shapes. */
    @Composable
    private fun FakeFeed(modifier: Modifier) {
        Canvas(modifier) {
            drawRect(Brush.verticalGradient(listOf(Color(0xFF2B3A4A), Color(0xFF51606B), Color(0xFF3A3328))))
            drawRect(Color(0xFF1C242C), Offset(0f, size.height * 0.72f), Size(size.width, size.height * 0.28f))
            drawRect(Color(0xFF6B5B4B), Offset(size.width * 0.12f, size.height * 0.30f), Size(size.width * 0.16f, size.height * 0.42f))
            drawCircle(Color(0xFFCBB49A), size.height * 0.05f, Offset(size.width * 0.495f, size.height * 0.34f))
            drawRect(Color(0xFF3F6E8C), Offset(size.width * 0.47f, size.height * 0.39f), Size(size.width * 0.05f, size.height * 0.3f))
        }
    }

    private fun save(name: String) {
        val dir = File("build/snapshots").apply { mkdirs() }
        compose.waitForIdle()
        // Draw the window directly; captureToImage() waits for a frame callback Robolectric never sends.
        val root = compose.activity.window.decorView.rootView
        val bitmap = Bitmap.createBitmap(root.width, root.height, Bitmap.Config.ARGB_8888)
        root.draw(android.graphics.Canvas(bitmap))
        File(dir, "$name.png").outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
    }

    @Test
    @Config(qualifiers = "w892dp-h412dp-land-xhdpi")
    fun landscapeExpanded() {
        compose.setContent { Scene(AppSettings(panelExpanded = true), cropSide = 320) }
        save("landscape_expanded")
    }

    @Test
    @Config(qualifiers = "w892dp-h412dp-land-xhdpi")
    fun landscapeCollapsedWideRoi() {
        compose.setContent { Scene(AppSettings(panelExpanded = false, cropScale = 2f), cropSide = 640) }
        save("landscape_collapsed_wide_roi")
    }

    /** Panel opened tall enough to show the Wi-Fi upload block and the classes section. */
    @Test
    @Config(qualifiers = "w892dp-h620dp-land-xhdpi")
    fun panelClassesAndUpload() {
        compose.setContent { Scene(AppSettings(panelExpanded = true), cropSide = 320, panelHeightFraction = 0.85f) }
        save("panel_classes_upload")
    }

    @Test
    @Config(qualifiers = "w412dp-h892dp-port-xhdpi")
    fun portraitStackedPanel() {
        compose.setContent { Scene(AppSettings(panelExpanded = true), cropSide = 320) }
        save("portrait_stacked")
    }
}
