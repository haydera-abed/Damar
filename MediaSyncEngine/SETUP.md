# MediaSyncEngine — Setup Guide

## 1. Export FP16 ONNX Model

If you have a `.tflite` model, first convert to ONNX then to FP16.

### From `yolov8n-pose_float32.tflite`

```bash
pip install ultralytics onnx onnxconverter-common onnxruntime

# Option A — Export directly from Ultralytics (recommended)
python - <<'EOF'
from ultralytics import YOLO
# Load from .tflite weights via re-export (use original .pt if available)
model = YOLO("yolov8n-pose.pt")
model.export(format="onnx", half=True, imgsz=640, opset=17)
# Outputs: yolov8n-pose.onnx  (FP16 inputs/weights)
EOF

# Option B — Convert FP32 ONNX to FP16
python - <<'EOF'
import onnx
from onnxconverter_common import float16
model = onnx.load("yolov8n-pose.onnx")
model_fp16 = float16.convert_float_to_float16(model)
onnx.save(model_fp16, "model.onnx")
EOF
```

Place `model.onnx` in the same directory as `mediasync.exe` or update `config.json`.

---

## 2. OBS Virtual Camera — 60fps Center-Crop

1. Open OBS Studio → **Settings → Output**: set recording FPS to 60.
2. In the main scene, add a **Display Capture** or **Game Capture** source.
3. Right-click the source → **Filters** → **+** → **Crop/Pad**:
   - Crop to a square region centered on your display (e.g., 1080×1080 from 1920×1080: Left=420, Right=420).
4. Add a **Scale/Aspect Ratio** filter (if needed): 640×640.
5. Click **Start Virtual Camera**.

`config.json` defaults: `"camera_name": "OBS Virtual Camera"`, `"input_size": 640`.

---

## 3. Build (Windows — MSVC x64 Release)

### Prerequisites

| Tool | Version |
|------|---------|
| Visual Studio 2022 | C++20, Desktop workload |
| CMake | ≥ 3.21 |
| vcpkg | latest (optional) |
| ONNX Runtime | ≥ 1.17 with DirectML support |
| OpenCV | ≥ 4.8 (prebuilt or vcpkg) |

### Environment variables

```cmd
set ONNXRUNTIME_ROOT=C:\onnxruntime   # contains include\ and lib\
set OpenCV_DIR=C:\opencv\build        # contains OpenCVConfig.cmake
```

### Build

```cmd
cd MediaSyncEngine
cmake -B build -DCMAKE_BUILD_TYPE=Release -G "Visual Studio 17 2022" -A x64
cmake --build build --config Release
```

Output: `build\Release\mediasync.exe`

---

## 4. `dry_run` Test (No ESP32 Required)

`config.json` ships with `"dry_run": true`. In this mode:

- UDP packets are computed but **not sent** over the network.
- Console telemetry prints every 30 frames.

```cmd
cd build\Release
mediasync.exe
```

Expected output:

```
[VideoSource] OBS Virtual Camera  640x640 @ 60 fps
[InferenceEngine] DirectML EP enabled
[InferenceEngine] Model loaded: model.onnx (FP16)
[AudioMonitor] WASAPI loopback started (2ch, 48000 Hz)
[UdpClient] dry_run mode — packets will not be sent
[main] Running [dry_run] — Ctrl+C to stop
[telemetry] fps=59.8  infer=5.14ms  kalman=tracking  dx=12.0  dy=-3.0  conf=0.87  audio=-  loop=6.1ms
```

---

## 5. Live Mode

Edit `config.json`:

```json
"dry_run": false,
"udp_ip": "192.168.4.1"
```

Ensure the ESP32-S3 is powered and connected to the same WiFi (or acting as SoftAP).

---

## 6. Flash ESP32-S3 Firmware

### PlatformIO (recommended)

```bash
cd firmware/esp32s3_hid
pio run --target upload
```

> **Important**: Set `ARDUINO_USB_MODE=0` in `platformio.ini` (already set).  
> This enables Adafruit TinyUSB instead of the arduino-esp32 built-in USB stack, which is required for 1000Hz (`setPollInterval(1)`).

### Arduino IDE

1. Install **Adafruit TinyUSB Library** via Library Manager.
2. Board: **ESP32-S3 Dev Module**.
3. USB Mode: **TinyUSB** (Tools → USB Mode).
4. Upload speed: 921600.
5. Click **Upload**.

### WiFi credentials

Edit the `#define` values in `esp32s3_hid.ino`:

```cpp
#define WIFI_SSID  "YourSSID"
#define WIFI_PASS  "YourPassword"
```

Or enable SoftAP (`USE_SOFTAP 1`) — the board creates `MediaSync` / `sync1234` and the host connects to it.

---

## 7. Kalman & Performance Tuning

| Parameter | Default | Effect |
|-----------|---------|--------|
| `kalman_q_pos` | 0.08 | Process noise for position — higher = faster tracking, more jitter |
| `kalman_q_vel` | 0.80 | Process noise for velocity |
| `kalman_r_meas` | 2.50 | Measurement noise — higher = smoother but laggier |
| `kalman_latency_ms` | 22.0 | Pipeline latency to predict ahead for |
| `deadzone_px` | 5.0 | Ignore offsets smaller than this |
| `sensitivity` | 1.0 | Scale dx/dy before Kalman |
| `audio_direction_ratio` | 1.45 | L/R RMS ratio threshold |
| `xor_base_key` | 55 | UDP XOR obfuscation key — must match firmware |

### ESP32-S3 HID tuning

| Parameter | Default | Effect |
|-----------|---------|--------|
| `BEZ_STEPS` | 12 | Bezier curve steps per movement |
| `KP_CTRL` | 0.72 | P-controller gain |
| `JITTER_AMP` | 0.25 | LCG micro-jitter amplitude in pixels |

---

## 8. Architecture Overview

```
OBS Virtual Camera
        │  60fps, 640×640
        ▼
┌─────────────────────┐
│   VideoSource        │  Lock-free triple-buffer (zero alloc per frame)
│   (MMCSS Capture)   │  Dedicated capture thread
└──────────┬──────────┘
           │  cv::Mat (pre-allocated)
           ▼
┌─────────────────────┐
│  InferenceEngine     │  ONNX Runtime + DirectML EP
│  (MMCSS Pro Audio)  │  FP16/FP32 auto, IOBinding
└──────────┬──────────┘
           │  AimOffset {dx,dy,conf}
           ▼
┌─────────────────────┐
│  MotionPredictor     │  2D Kalman [x,y,vx,vy]
│  (latency comp.)    │  Predicts ahead by kalman_latency_ms
└──────────┬──────────┘
           │  predicted {dx,dy}
           ▼
┌─────────────────────┐    ┌──────────────────────┐
│   UdpClient          │    │   AudioMonitor        │
│  9-byte SyncPacket  │◄───│  WASAPI loopback       │
│  Rolling XOR obfusc │    │  L/R RMS → direction  │
└──────────┬──────────┘    └──────────────────────┘
           │  UDP / WiFi
           ▼
┌─────────────────────┐
│  ESP32-S3 Firmware  │  Adafruit TinyUSB 1000Hz
│  Bezier+PID+jitter  │  esp_timer 1ms, sub-pixel accum
└─────────────────────┘
           │  USB HID
           ▼
        Host OS
```
