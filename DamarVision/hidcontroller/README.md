# HID Mouse Controller (Android library + firmware)

An Android library that sends relative mouse motion and clicks from a phone to a PC, over one of
two switchable transports:

| Mode | Path | Needs |
|---|---|---|
| `BLUETOOTH_HID` | Phone **is** a Bluetooth mouse (`BluetoothHidDevice`) | Android 9+, a ROM with the HID Device profile |
| `USB_SERIAL` | Phone → USB-serial → ESP32-S3 / ATmega32U4 → **USB HID mouse** on the PC | USB OTG, the firmware in `firmware/` |

```
 ┌──────────────┐  Bluetooth HID (report ID 1: buttons, x, y, wheel)  ┌────┐
 │ Android app  │ ───────────────────────────────────────────────────▶│    │
 │  move/click  │                                                     │ PC │
 │      │       │  USB OTG    UART 115200 8N1          native USB HID │    │
 │ HidMouse-    │ ─────────▶ [bridge] ─────────▶ ESP32-S3 / 32U4 ───▶│    │
 │ Controller   │   packets [0x80, dx, dy, buttons]                   └────┘
 └──────────────┘
```

```
DamarVision/
├── hidcontroller/                   the library module (com.damar.hidcontroller)
│   ├── HidMouseController.kt    facade: modes, report loop, clicks, heartbeat
│   ├── motion/                  sensitivity, deadzone, smoothing, sub-pixel carry
│   ├── protocol/                serial packet encoder + reference decoder
│   ├── transport/bluetooth/     BluetoothHidDevice mouse
│   ├── transport/usb/           usb-serial-for-android transport + permission flow
│   └── input/                   TrackpadTouchListener (turns a View into a trackpad)
└── firmware/
    ├── hid_mouse_bridge/            Arduino sketch (ESP32-S3/S2, Leonardo/Micro/Pro Micro)
    └── test/protocol_test.cpp       host-side parser tests
```

## Using the library

The module is included in the DamarVision Gradle project (`include(":hidcontroller")`); the app
depends on it with `implementation(project(":hidcontroller"))`. Usage:

```kotlin
class TrackpadActivity : AppCompatActivity() {
    private lateinit var controller: HidMouseController

    private val askPermissions =
        registerForActivityResult(ActivityResultContracts.RequestMultiplePermissions()) { granted ->
            if (granted.values.all { it }) controller.connectAsync(TransportMode.BLUETOOTH_HID)
        }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContentView(R.layout.trackpad)

        controller = HidMouseController(
            this,
            ControllerConfig(
                motion = MotionConfig(
                    sensitivityX = 1.6f,
                    sensitivityY = 1.6f,
                    smoothing = 0.3f,      // 0 = off .. 0.95 = very smooth (more lag)
                    deadzone = 0.5f,       // raw units; drops touch/gyro jitter
                    deadzoneMode = DeadzoneMode.RADIAL_SCALED,
                ),
                reportRateHz = 125,
            ),
        )

        findViewById<View>(R.id.pad).setOnTouchListener(TrackpadTouchListener(findViewById(R.id.pad), controller))

        lifecycleScope.launch {
            controller.connectionState.collect { state -> statusText.text = state.toString() }
        }

        // Bluetooth: ask once for permissions, and let the user make the phone discoverable the
        // first time so the PC can pair with it.
        askPermissions.launch(HidPermissions.requiredRuntimePermissions(TransportMode.BLUETOOTH_HID))
        pairButton.setOnClickListener { startActivity(BluetoothHidMouseTransport.discoverableIntent()) }

        // Switching modes tears the old link down first (held buttons are released).
        usbButton.setOnClickListener { controller.connectAsync(TransportMode.USB_SERIAL) }
    }

    override fun onDestroy() {
        controller.close()
        super.onDestroy()
    }
}
```

Programmatic control (e.g. from an `AccessibilityService`, a gyro listener or automation code):

```kotlin
controller.move(dx = 12.5f, dy = -3f)    // any thread, any rate; fractions are kept
controller.click()                        // left click (press, 30 ms, release)
controller.click(MouseButton.RIGHT)
controller.doubleClick()
controller.press(MouseButton.LEFT)        // drag: press, move..., release
controller.release(MouseButton.LEFT)
controller.scroll(-3)                     // Bluetooth only
controller.motionConfig = controller.motionConfig.copy(sensitivityX = 2f)  // live retune
```

### How motion is processed

For every raw sample: **invert → deadzone → sensitivity → accumulate.** Every report tick
(`reportRateHz`), the accumulated motion goes through an **exponential smoothing** filter, then
whole counts are sent and the **fraction is carried** to the next tick. Slow motion is never lost to
rounding, motion over ±127 is split across reports, and the smoothing tail is paid out exactly, so
the total distance is preserved. `maxBacklog` caps how much motion can queue up.

| `MotionConfig` | Default | Meaning |
|---|---|---|
| `sensitivityX`, `sensitivityY` | 1.0 | Per-axis gain applied after the deadzone |
| `smoothing` | 0.0 | 0 = off; each tick moves `1 - smoothing` of the way to the new input (max 0.95) |
| `deadzone` | 0.0 | Samples shorter than this (raw units) are noise |
| `deadzoneMode` | `RADIAL_SCALED` | `RADIAL_SCALED` (no jump at the edge), `RADIAL`, or `AXIAL` (per axis) |
| `invertX`, `invertY` | false | |
| `maxBacklog` | 1024 | Maximum queued counts per axis |

| `ControllerConfig` | Default | |
|---|---|---|
| `reportRateHz` | 125 | Flush rate while moving (10–1000). The loop sleeps when idle |
| `clickDurationMs` | 30 | Hold time for `click()` |
| `doubleClickGapMs` | 60 | |
| `heartbeatIntervalMs` | 250 | Re-send held buttons this often (the firmware failsafe is 1 s) |
| `bluetooth` | | `serviceName`, `hostAddress` (auto-reconnect target), ... |
| `usbSerial` | | `baudRate` (115200), `vendorId`/`productId` filter, `dtr`/`rts`, `startupDelayMs`, extra CDC IDs |

The default `reportRateHz` of 125 suits Bluetooth, where the host polls at roughly 90–133 Hz. Over
USB serial, 250–500 Hz is fine.

### Bluetooth HID notes

* First pairing: call `connect(BLUETOOTH_HID)`, open `discoverableIntent()`, then pair from the PC's
  Bluetooth settings. The state stays `Connecting("Waiting for a host...")` until the PC connects.
* Later, the transport reconnects to the last host, or to `BluetoothHidOptions.hostAddress` (pick
  it from `BluetoothHidMouseTransport.bondedDevices(context)`).
* Only one app on a phone can be the HID device at a time, and registration ends with the process.
  For long sessions, host the controller in a foreground service.
* Boot-protocol hosts (BIOS/UEFI) are handled: reports switch to the 3-byte boot format.
* Some vendor ROMs remove the HID Device profile. Then `connect` ends in `ConnectionState.Error`.

### USB serial notes

* Supported adapters (via usb-serial-for-android): CP210x, CH34x/CH9102, FTDI, PL2303 and CDC-ACM.
  Espressif and Arduino CDC IDs are added to the probe table.
* The library asks for USB permission itself. To skip the dialog when the cable is plugged in, add the
  `USB_DEVICE_ATTACHED` intent filter with `@xml/hid_usb_device_filter` to your activity (instructions are
  in that file).
* `dtr`/`rts` are left untouched by default. Toggling them can reset ESP32 dev boards through the
  auto-reset circuit.
* Unplugging moves the state to `Error("...unplugged")`. Call `connect` again after re-plugging.

## Serial protocol

4 bytes per packet, 115200 baud 8N1 by default:

| Byte | Content |
|---|---|
| 0 | Header `0x80` |
| 1 | dx, int8, −127..127 |
| 2 | dy, int8, −127..127 (positive = down) |
| 3 | Button **state**: bit0 left, 1 right, 2 middle, 3 back, 4 forward; bits 5–7 = 0 |

* **Self-synchronising without escaping.** `0x80` is −128 (never sent as a delta) and has bit 7 set
  (never set in a button byte), so it only ever appears as a header.
* **Confirmed frames.** The receiver accepts a frame only when the next header arrives or the line
  has been idle for 8 byte times (~0.7 ms at 115200). A plain 4-byte parser can splice a fake frame,
  with fake button bits, when two bytes are lost close together. With this rule, a fake frame needs
  four lost bytes in one packet's span. Each packet therefore goes out as one contiguous write.
* **State, not events.** Press and release are separate packets that carry the full button mask, so
  dragging works and a lost packet is corrected by the next one.
* **Heartbeat and failsafe.** While a button is held, the phone re-sends the state every 250 ms. The
  firmware releases everything after 1 s of silence, so a pulled cable can't leave the PC stuck in a
  drag.

## Firmware

`firmware/hid_mouse_bridge/hid_mouse_bridge.ino`, one sketch for both boards:

**ESP32-S3** (arduino-esp32 2.x or 3.x)
1. Tools → USB Mode: **USB-OTG (TinyUSB)**; USB CDC On Boot: **Disabled**.
2. Upload through the **UART** port. Then connect the **USB** port to the PC (it enumerates as a
   mouse) and the **UART** port to the phone with an OTG cable.
3. Boards without a UART bridge: wire a 3.3 V CP2102/CH340 adapter to `LINK_RX_PIN`/`LINK_TX_PIN`
   (defaults: GPIO44/43) and cross TX/RX.

**Arduino Leonardo / Micro / Pro Micro**
1. Board: Arduino Leonardo (or Micro). Upload over USB as usual.
2. USB port → PC. A USB-TTL adapter at the board's logic level goes to `Serial1`: adapter TX → pin 0
   (RX), adapter RX → pin 1 (TX), GND → GND. The adapter plugs into the phone.
3. The stock `Mouse` library has 3 buttons, so back and forward are ignored.

The sketch merges packets and emits at most one HID report per millisecond. It flushes pending motion
before any button change, so clicks land where the pointer is. `LINK_BAUD`, `LINK_TIMEOUT_MS` and
`REPORT_INTERVAL_US` can be overridden at the top of the sketch.

## Building and testing

```bash
# Android library + JVM unit tests (motion pipeline, protocol, controller loop with a fake transport)
./gradlew :hidcontroller:testDebugUnitTest      # from DamarVision/

# Firmware protocol parser on the host
cd firmware/test && g++ -std=c++17 -Wall -Wextra -Werror -I../hid_mouse_bridge protocol_test.cpp && ./a.out
```

`usb-serial-for-android` comes from JitPack (`com.github.mik3y:usb-serial-for-android:3.8.1`). JitPack
is declared in the root `settings.gradle.kts` and limited to that group.
