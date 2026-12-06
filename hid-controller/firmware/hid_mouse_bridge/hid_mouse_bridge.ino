// HID mouse bridge: receives 4-byte packets from the Android controller over a UART and acts as a
// USB HID mouse on the PC.
//
// Supported boards
//   * ESP32-S3 (or S2), arduino-esp32 core 2.x / 3.x
//       Tools > USB Mode: "USB-OTG (TinyUSB)",  Tools > USB CDC On Boot: "Disabled"
//       Native USB port ("USB")      -> PC          (HID mouse)
//       UART bridge port ("UART")    -> phone (OTG)  (UART0, GPIO43 TX / GPIO44 RX)
//       Boards without a UART bridge: wire a CP2102/CH340 adapter to LINK_RX_PIN / LINK_TX_PIN.
//   * ATmega32U4: Arduino Leonardo, Micro, Pro Micro
//       USB port -> PC (HID mouse).  Serial1 (pin 0 RX, pin 1 TX) <- USB-TTL adapter <- phone.
//       Use a 5 V adapter on 5 V boards (or a level shifter); always connect GND.
//
// Safety: if buttons are held and no packet arrives for LINK_TIMEOUT_MS, all buttons are released,
// so a dropped cable can never leave the PC stuck in a drag. The Android side re-sends the button
// state every 250 ms while a button is held.

#include "mouse_protocol.h"

// ------------------------------------------------------------------------------------------------
// Configuration
// ------------------------------------------------------------------------------------------------

#ifndef LINK_BAUD
#define LINK_BAUD 115200  // Must match UsbSerialOptions.baudRate on the phone.
#endif

#ifndef LINK_TIMEOUT_MS
#define LINK_TIMEOUT_MS 1000  // Release buttons after this much silence.
#endif

#ifndef REPORT_INTERVAL_US
#define REPORT_INTERVAL_US 1000  // At most one motion report per USB frame (1 kHz).
#endif

// Uncomment to print link statistics back over the link UART every 5 s (ESP32 only; open the
// "UART" port in a serial monitor instead of the phone to read them).
// #define BRIDGE_DEBUG

// ------------------------------------------------------------------------------------------------
// Board support
// ------------------------------------------------------------------------------------------------

#if defined(ARDUINO_ARCH_ESP32)

#if !defined(CONFIG_IDF_TARGET_ESP32S3) && !defined(CONFIG_IDF_TARGET_ESP32S2)
#error "Only the ESP32-S3 / ESP32-S2 have native USB. Use one of those, or a Leonardo/Micro."
#endif
#if defined(ARDUINO_USB_MODE) && ARDUINO_USB_MODE == 1
#error "Set Tools > USB Mode to \"USB-OTG (TinyUSB)\"; HID is not available in Hardware CDC/JTAG mode."
#endif

#include "USB.h"
#include "USBHIDMouse.h"

#ifndef LINK_RX_PIN
#define LINK_RX_PIN 44  // UART0 RX, wired to the DevKitC's USB-UART bridge
#endif
#ifndef LINK_TX_PIN
#define LINK_TX_PIN 43  // UART0 TX
#endif

static USBHIDMouse Mouse;
static HardwareSerial& Link = Serial0;
static constexpr uint8_t kSupportedButtons = 0x1F;  // left, right, middle, back, forward

static void boardBegin() {
  // Must be configured before USB.begin().
  USB.productName("Android HID Mouse Bridge");
  USB.manufacturerName("Damar");
  Mouse.begin();
  USB.begin();

  Link.setRxBufferSize(1024);  // before begin(); ~350 ms of packets at full rate
  Link.begin(LINK_BAUD, SERIAL_8N1, LINK_RX_PIN, LINK_TX_PIN);
}

#elif defined(__AVR_ATmega32U4__)

#include <Mouse.h>

static HardwareSerial& Link = Serial1;
static constexpr uint8_t kSupportedButtons = 0x07;  // the stock Mouse library reports 3 buttons

static void boardBegin() {
  Mouse.begin();
  Link.begin(LINK_BAUD);
}

#else
#error "Unsupported board: use an ESP32-S3/S2 or an ATmega32U4 board (Leonardo, Micro, Pro Micro)."
#endif

// ------------------------------------------------------------------------------------------------
// Bridge
// ------------------------------------------------------------------------------------------------

static mouseproto::Parser parser(mouseproto::commitIdleUsForBaud(LINK_BAUD));
static mouseproto::MotionAccumulator motion;
static uint8_t heldButtons = 0;
static uint32_t lastPacketMs = 0;
static uint32_t lastReportUs = 0;
static uint32_t packetCount = 0;

// Sends all accumulated motion now (used before a button change so the click lands where the
// pointer is), split into reports of at most 127 per axis.
static void flushMotion() {
  int8_t dx, dy;
  while (motion.take(dx, dy)) {
    Mouse.move(dx, dy, 0);
  }
  lastReportUs = micros();
}

// Applies a new button state by pressing/releasing only the bits that changed.
static void applyButtons(uint8_t buttons) {
  buttons &= kSupportedButtons;
  const uint8_t changed = buttons ^ heldButtons;
  if (!changed) return;
  flushMotion();
  for (uint8_t bit = 0x01; bit <= 0x10; bit <<= 1) {
    if (!(changed & bit)) continue;
    if (buttons & bit) {
      Mouse.press(bit);
    } else {
      Mouse.release(bit);
    }
  }
  heldButtons = buttons;
}

static void releaseAll() {
  motion.clear();
  applyButtons(0);
}

static void onPacket(const mouseproto::Packet& packet, uint32_t nowMs) {
  lastPacketMs = nowMs;
  ++packetCount;
  motion.add(packet.dx, packet.dy);
  if ((packet.buttons & kSupportedButtons) != heldButtons) applyButtons(packet.buttons);
}

void setup() {
  boardBegin();
  lastPacketMs = millis();
}

void loop() {
  const uint32_t nowMs = millis();

  // 1. Drain the UART. Bounded so a flood can't starve USB servicing.
  mouseproto::Packet packet;
  for (int budget = 256; budget > 0 && Link.available() > 0; --budget) {
    if (parser.feed(static_cast<uint8_t>(Link.read()), micros(), packet)) onPacket(packet, nowMs);
  }
  if (Link.available() == 0 && parser.poll(micros(), packet)) onPacket(packet, nowMs);

  // 2. Emit motion at most once per report interval; the accumulator merges packets in between.
  const uint32_t nowUs = micros();
  if (motion.pending() && static_cast<uint32_t>(nowUs - lastReportUs) >= REPORT_INTERVAL_US) {
    int8_t dx, dy;
    if (motion.take(dx, dy)) Mouse.move(dx, dy, 0);
    lastReportUs = nowUs;
  }

  // 3. Fail-safe: the phone went quiet while a button was held.
  if (heldButtons != 0 && static_cast<uint32_t>(nowMs - lastPacketMs) > LINK_TIMEOUT_MS) {
    releaseAll();
    parser.reset();
  }

#if defined(BRIDGE_DEBUG) && defined(ARDUINO_ARCH_ESP32)
  static uint32_t lastStatsMs = 0;
  if (nowMs - lastStatsMs >= 5000) {
    lastStatsMs = nowMs;
    Link.printf("[bridge] packets=%lu dropped=%lu buttons=0x%02X\n",
                static_cast<unsigned long>(packetCount),
                static_cast<unsigned long>(parser.droppedFrames()), heldButtons);
  }
#endif
}
