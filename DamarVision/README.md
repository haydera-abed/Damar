# Damar Vision (Android)

Real-time YOLO object detection on Android from either the phone camera (CameraX) or an HDMI-to-USB
capture card (UVC), with a centered ROI crop and LiteRT GPU / NNAPI / CPU acceleration.

The project also holds the **HID mouse controller**: the `:hidcontroller` library module, which sends
mouse motion and clicks from the phone to a PC over Bluetooth HID or a USB-serial bridge, and the
bridge firmware in `firmware/`. The app depends on the module (`implementation(project(":hidcontroller"))`).
Library usage, the serial protocol and firmware flashing are documented in
[`hidcontroller/README.md`](hidcontroller/README.md).

```
DamarVision/
├── app/              the Damar Vision app (com.damar.vision)
├── hidcontroller/    HID mouse library (com.damar.hidcontroller), minSdk 28
└── firmware/         ESP32-S3 / ATmega32U4 USB HID bridge sketch + host-side parser tests
```

## Build

Requires JDK 17+ and the Android SDK (platform 36). Point `local.properties` at the SDK
(`sdk.dir=/path/to/sdk`) or set `ANDROID_HOME`, then:

```bash
./gradlew assembleDebug          # app/build/outputs/apk/debug/app-debug.apk
./gradlew testDebugUnitTest      # app tests + :hidcontroller motion/protocol/controller tests

# Firmware protocol parser on the host
cd firmware/test && g++ -std=c++17 -Wall -Wextra -Werror -I../hid_mouse_bridge protocol_test.cpp && ./a.out
```

The app's `minSdk` is 28 (Android 9), required by the library's `BluetoothHidDevice` transport.
`usb-serial-for-android` comes from JitPack (`com.github.mik3y:usb-serial-for-android:3.8.1`); the
JitPack repository is declared in `settings.gradle.kts` and limited to that group.

The UI snapshot test (Robolectric) renders the HUD, overlay and control panel with fake data into
`app/build/snapshots/*.png`, so layout can be reviewed without a device. Robolectric downloads
Android jars from Maven Central on first run; pass `-ProbolectricRepo=<maven url>` to use a mirror.

## Models

Drop `.tflite` YOLO exports into `app/src/main/assets/models/`, or add them at runtime without
rebuilding:

- **Import** in the control panel (system file picker);
- **Wi-Fi upload**: switch it on in the Model section and open the address it shows
  (`http://<phone-ip>:8080/?t=<token>`) on a computer on the same network, then drag `.tflite` files
  (and optional `.txt` label files of the same name) onto the page. The server is off by default,
  needs the per-session token in the URL, and stops when the app goes to the background;
- copy to `Android/data/com.damar.vision/files/models/` over USB.

See `app/src/main/assets/models/README.md` for exporting and label files.

## Class filtering

The Classes section of the control panel lists the loaded model's classes; tap a chip to hide or show
that class, or use All / None. The selection is saved per model. Disabled classes are removed inside
the detector before NMS, so they are never drawn or counted and never suppress an enabled class.

## Layout

```
app/src/main/java/com/damar/vision/
├── MainActivity.kt              Wires sources, ViewModel and the Compose screen; USB intents, permissions
├── ui/
│   ├── VisionScreen.kt          Root layout: aspect-correct preview + overlay, HUD, control panel
│   ├── PreviewLayer.kt          CameraX PreviewView or UVC SurfaceView, whichever input is active
│   ├── DetectionOverlay.kt      Boxes, labels, ROI frame and center crosshair (Canvas)
│   ├── Hud.kt                   FPS, inference/pipeline/latency timings, source and model status
│   ├── ControlPanel.kt          Collapsible panel: input, model, accelerator, sliders, display toggles
│   ├── VisionViewModel.kt       Pipeline, settings, model list, model import
│   └── theme/Theme.kt           Dark Material 3 theme
├── settings/                    AppSettings + SharedPreferences persistence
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
│   ├── ModelFileStore.kt        Validated, atomic writes of model and label files
│   ├── ModelMetadata.kt         Class names embedded by Ultralytics exports
│   └── Detection.kt             Result types
├── net/
│   ├── ModelUploadServer.kt     Token-protected local HTTP server for Wi-Fi model upload
│   ├── UploadPage.kt            The drag-and-drop page it serves
│   └── LocalAddresses.kt        The phone's LAN IPv4 addresses
├── pipeline/VisionPipeline.kt   Latest-frame mailbox and inference thread
└── util/                        FPS meter, EMA, thread helpers
```
