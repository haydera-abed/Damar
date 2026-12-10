# MediaSyncEngine — Setup Guide

## 1. Export `yolov8n-pose.onnx`

### Install Ultralytics
```
pip install ultralytics
```

### Export
```python
from ultralytics import YOLO

model = YOLO("yolov8n-pose.pt")          # ~6 MB download on first run
model.export(
    format   = "onnx",
    imgsz    = 640,       # use 320 for lower latency / weaker GPU
    opset    = 12,
    simplify = True,
    dynamic  = False,
)
# Output: yolov8n-pose.onnx  (~12 MB)
```

Copy `yolov8n-pose.onnx` next to `mediasync.exe`, or point `config.json → model_path`
to its full path.

---

## 2. OBS Virtual Camera at 60 FPS

1. Open **OBS Studio**.
2. **Settings → Video** → set *Common FPS Values* to **60**.
3. Set *Base (Canvas) Resolution* and *Output (Scaled) Resolution* to your preferred
   capture size (e.g. 1920×1080 — the app center-crops it to `input_size × input_size`).
4. Add any source (Game Capture, Window Capture, etc.) to the OBS scene.
5. **Tools → Virtual Camera → Start Virtual Camera**.
6. Verify: open the Windows Camera app and select **OBS Virtual Camera**.

> **Tip:** To expose a specific window without the OBS canvas border, use
> *Window Capture* as the OBS source and set the Output Resolution to match.

---

## 3. Install Dependencies

### A — vcpkg (recommended)

```bat
git clone https://github.com/microsoft/vcpkg C:\vcpkg
C:\vcpkg\bootstrap-vcpkg.bat
C:\vcpkg\vcpkg install opencv4[core,highgui,videoio]:x64-windows
C:\vcpkg\vcpkg install nlohmann-json:x64-windows
```

### B — ONNX Runtime DirectML (manual)

1. Go to <https://github.com/microsoft/onnxruntime/releases>
2. Download the latest **`onnxruntime-win-x64-directml-*.zip`** package.
3. Extract to `C:\onnxruntime-win-x64-directml-<version>\`
4. Edit `CMakeLists.txt` → update `ONNXRUNTIME_ROOT_DIR` to match.

---

## 4. Build (Release, x64)

```bat
cmake -B build ^
      -DCMAKE_BUILD_TYPE=Release ^
      -DCMAKE_TOOLCHAIN_FILE=C:/vcpkg/scripts/buildsystems/vcpkg.cmake ^
      -DVCPKG_TARGET_TRIPLET=x64-windows

cmake --build build --config Release
```

The post-build step copies `onnxruntime.dll` and `DirectML.dll` next to the
executable automatically.

---

## 5. Run in Dry-Run Mode (no ESP32 needed)

`config.json` ships with `"dry_run": true`.

```bat
cd build\Release
mediasync.exe
```

Expected console output:

```
========================================
  MediaSyncEngine  |  DRY-RUN (no packets sent)
========================================

[VideoSource] Opened: OBS Virtual Camera  res=1920x1080  fps=60
[Inference]   DirectML execution provider active (GPU 0)
[Inference]   Model: yolov8n-pose.onnx  input=640x640  I/O: images → output0
[AudioMonitor] WASAPI loopback started (2 ch, float32)
[UDP] Dry-run mode active — packets will be computed but not sent

FPS    Cap ms   Inf ms     dx       dy       conf   audio  dets
--------------------------------------------------------------------
58.9   2.1      14.3       -12.4    6.8      0.91   -      1
59.1   2.0      13.8       -11.0    5.9      0.93   YES    1
...
```

---

## 6. Flash the ESP32-S3 Firmware

### PlatformIO (recommended)
```
cd firmware/esp32s3_hid
pio run --target upload
```

### Arduino IDE
| Setting            | Value                              |
|--------------------|------------------------------------|
| Board              | ESP32S3 Dev Module                 |
| USB Mode           | USB-OTG (Hardware CDC and JTAG)    |
| USB CDC on Boot    | Disabled                           |
| Upload Mode        | UART0 (for the initial flash only) |

After the first UART flash, the native USB port acts as HID.

### Customize USB VID/PID
Open `esp32s3_hid.ino` and edit the four lines at the top:
```cpp
#define USB_VID   0x046D   // your mouse VID (from Device Manager Hardware IDs)
#define USB_PID   0xC548   // your mouse PID
#define USB_MFG   "Logitech"
#define USB_PROD  "USB Optical Mouse"
```

### Wi-Fi
- **Station mode** (default): fill in `WIFI_SSID` / `WIFI_PASSWORD`.
- **SoftAP mode**: set `USE_SOFTAP 1` and join the `MediaSync-AP` network from the PC
  (`config.json → udp_ip = "192.168.4.1"`).

---

## 7. Enable Live Mode

1. Connect the ESP32-S3's **native USB port** to the PC.
2. Wait for it to enumerate as the mouse VID/PID you configured.
3. Edit `config.json`:
   ```json
   "udp_ip":  "192.168.x.x",   // ESP32's IP (or 192.168.4.1 for SoftAP)
   "dry_run": false
   ```
4. Run `mediasync.exe`.

---

## Tuning Reference

| `config.json` key      | Effect                                                   |
|------------------------|----------------------------------------------------------|
| `input_size`           | 320 = fast (≈5 ms GPU), 640 = accurate (≈15 ms GPU)     |
| `confidence_threshold` | Lower = more detections, more false positives            |
| `deadzone_px`          | Minimum offset before a move is sent                     |
| `sensitivity`          | Multiplier applied to dx/dy before sending               |
| `smoothing_factor`     | 0.0 = maximum smoothing, 1.0 = raw (no smoothing)        |
| `audio_threshold`      | RMS level that triggers the audio flag                   |
| `dry_run`              | true = console-only telemetry, no UDP traffic            |
