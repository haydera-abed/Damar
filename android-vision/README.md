# Damar Vision (Android)

Real-time YOLO object detection on Android from either the phone camera (CameraX) or an HDMI-to-USB
capture card (UVC), with a centered ROI crop and LiteRT GPU / NNAPI / CPU acceleration.

## Build

Requires JDK 17+ and the Android SDK (platform 36). Point `local.properties` at the SDK
(`sdk.dir=/path/to/sdk`) or set `ANDROID_HOME`, then:

```bash
./gradlew assembleDebug          # app/build/outputs/apk/debug/app-debug.apk
./gradlew testDebugUnitTest      # decoder, NMS and metadata tests
```

## Models

Drop `.tflite` YOLO exports into `app/src/main/assets/models/`, or copy them at runtime to
`Android/data/com.damar.vision/files/models/`. See `app/src/main/assets/models/README.md`.

## Layout

```
app/src/main/java/com/damar/vision/
├── MainActivity.kt              Phase 2 harness (preview + text HUD); replaced by the Compose UI in Phase 3
├── source/
│   ├── FrameSource.kt           FrameSource interface, Frame, SourceState, PreviewTarget
│   ├── CameraXSource.kt         CameraX ImageAnalysis, KEEP_ONLY_LATEST, RGBA, 60 FPS AE range
│   ├── UvcCaptureSource.kt      UVCAndroid capture card input, MJPEG mode selection
│   ├── UvcDeviceMonitor.kt      USB attach/detach detection
│   └── FrameSourceManager.kt    Hot-swapping between inputs, auto-switch on plug/unplug
├── image/
│   ├── RoiConfig.kt             ROI output size and crop size
│   ├── RoiCropper.kt            Center crop straight from the frame buffer, rotate, scale
│   └── BitmapPool.kt            Pooled ROI bitmaps shared between capture and inference threads
├── detector/
│   ├── YoloDetector.kt          LiteRT interpreter, delegates, pre/post-processing
│   ├── YoloOutputDecoder.kt     YOLOv8/11, YOLOv5 and end-to-end output layouts
│   ├── Nms.kt, Candidates.kt    Allocation-free NMS
│   ├── ModelRepository.kt       Model discovery (assets, private, external) and import
│   ├── ModelMetadata.kt         Class names embedded by Ultralytics exports
│   └── Detection.kt             Result types
├── pipeline/VisionPipeline.kt   Latest-frame mailbox and inference thread
└── util/                        FPS meter, EMA, thread helpers
```
