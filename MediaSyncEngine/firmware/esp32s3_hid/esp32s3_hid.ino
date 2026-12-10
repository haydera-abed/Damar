// =============================================================================
//  esp32s3_hid.ino — UDP-to-HID Mouse Bridge for ESP32-S3
//
//  Hardware  : ESP32-S3 dev board, native USB OTG port wired to the PC
//  Framework : Arduino via arduino-esp32 >= 3.0.0
//  Upload    : First flash via UART; after that the USB port works as HID
//
//  IMPORTANT — USB identifiers below:
//  Replace USB_VID / USB_PID / USB_MFG / USB_PROD with the values of the
//  physical mouse you want to emulate.  Find them in Windows:
//    Device Manager → <mouse> → Properties → Details → Hardware IDs
//  Example: HID\VID_046D&PID_C548 → VID=0x046D PID=0xC548
// =============================================================================

#include "USB.h"
#include "USBHIDMouse.h"
#include <WiFi.h>
#include <WiFiUdp.h>

// ─── USB identity ─────────────────────────────────────────────────────────────
#define USB_VID   0x046D                // ← replace with your mouse VID
#define USB_PID   0xC548                // ← replace with your mouse PID
#define USB_MFG   "Logitech"           // ← replace with manufacturer string
#define USB_PROD  "USB Optical Mouse"  // ← replace with product string

// ─── Network ──────────────────────────────────────────────────────────────────
// 0 = connect to an existing Wi-Fi network (Station mode)
// 1 = start a small SoftAP that the PC or phone joins
#define USE_SOFTAP  0

#if USE_SOFTAP == 0
  #define WIFI_SSID      "YourNetworkSSID"       // ← your network
  #define WIFI_PASSWORD  "YourNetworkPassword"   // ← your password
#else
  #define SOFTAP_SSID    "MediaSync-AP"
  #define SOFTAP_PASS    "12345678"
#endif

#define UDP_PORT  7788   // must match config.json "udp_port"

// ─── Motion ───────────────────────────────────────────────────────────────────
// Sub-pixel accumulation: accumulate fractional moves and flush integer HID
// reports.  Increase to slow down the physical cursor for large dx/dy values.
#define SUBPX_SCALE   2    // divide accumulated delta by this before each report
#define MAX_HID_STEP  127  // HID mouse report is int8_t [−127, 127]

// =============================================================================

// ─── Packet layout (must exactly match udp_client.hpp on the PC) ─────────────
#pragma pack(push, 1)
struct HidPacket {
    uint8_t  header;    // 0xA5
    int16_t  dx;
    int16_t  dy;
    uint8_t  flags;     // bit0=LMB  bit1=audio  bit2=active
    uint8_t  checksum;  // XOR of plaintext bytes 0..5
};
#pragma pack(pop)

static_assert(sizeof(HidPacket) == 7, "HidPacket size mismatch — check packing");

// =============================================================================

USBHIDMouse Mouse;
WiFiUDP     udp;

// Sub-pixel accumulators (int32 avoids overflow on rapid successive packets)
static int32_t acc_x = 0;
static int32_t acc_y = 0;
static bool    btn1_prev = false;

// ─── Helpers ─────────────────────────────────────────────────────────────────

// XOR checksum over len bytes
static uint8_t xor_cksum(const uint8_t* d, int len) {
    uint8_t x = 0;
    for (int i = 0; i < len; ++i) x ^= d[i];
    return x;
}

// Fixed positional XOR — self-inverse, same key as the PC sender:
//   byte[i] ^= (0x5A + i) & 0xFF
static void xor_transform(uint8_t* d, int len) {
    for (int i = 0; i < len; ++i)
        d[i] ^= (uint8_t)((0x5A + i) & 0xFF);
}

static bool packet_valid(const HidPacket& p) {
    if (p.header != 0xA5) return false;
    return xor_cksum((const uint8_t*)&p, 6) == p.checksum;
}

// Send accumulated motion as one (or more) int8 HID reports
static void flush_motion() {
    // Pull one step per call; the loop in loop() calls this for each packet
    int step_x = acc_x / SUBPX_SCALE;
    int step_y = acc_y / SUBPX_SCALE;
    step_x = constrain(step_x, -MAX_HID_STEP, MAX_HID_STEP);
    step_y = constrain(step_y, -MAX_HID_STEP, MAX_HID_STEP);

    if (step_x || step_y) {
        Mouse.move((int8_t)step_x, (int8_t)step_y, 0);
        acc_x -= step_x * SUBPX_SCALE;
        acc_y -= step_y * SUBPX_SCALE;
    }
}

// =============================================================================

void setup() {
    // --- USB HID setup (must run BEFORE USB.begin()) -------------------------
    USB.VID(USB_VID);
    USB.PID(USB_PID);
    USB.manufacturerName(USB_MFG);
    USB.productName(USB_PROD);

    Mouse.begin();
    USB.begin();

    // Give the USB stack a moment before touching Wi-Fi
    delay(200);

    // --- Wi-Fi ---------------------------------------------------------------
#if USE_SOFTAP
    WiFi.softAP(SOFTAP_SSID, SOFTAP_PASS);
#else
    WiFi.mode(WIFI_STA);
    WiFi.begin(WIFI_SSID, WIFI_PASSWORD);

    uint32_t deadline = millis() + 15000;
    while (WiFi.status() != WL_CONNECTED && millis() < deadline) {
        delay(300);
    }
    // If still not connected we fall through; loop() guards against sending
#endif

    udp.begin(UDP_PORT);
}

// =============================================================================

void loop() {
    // ── Guard: skip processing if STA is disconnected ────────────────────────
#if USE_SOFTAP == 0
    if (WiFi.status() != WL_CONNECTED) {
        delay(10);
        return;
    }
#endif

    // ── Drain all available UDP packets ──────────────────────────────────────
    int len = udp.parsePacket();
    if (len == 0) return;

    if (len != (int)sizeof(HidPacket)) {
        udp.flush();  // wrong size — discard
        return;
    }

    HidPacket pkt;
    if (udp.read((uint8_t*)&pkt, sizeof(pkt)) != sizeof(pkt)) return;

    // Deobfuscate then verify integrity
    xor_transform((uint8_t*)&pkt, sizeof(pkt));
    if (!packet_valid(pkt)) return;

    // ── Accumulate motion ────────────────────────────────────────────────────
    acc_x += (int32_t)pkt.dx;
    acc_y += (int32_t)pkt.dy;
    flush_motion();

    // ── Button state (bit 0 = left button) ───────────────────────────────────
    bool btn1 = pkt.flags & 0x01;
    if (btn1 && !btn1_prev) Mouse.press(MOUSE_LEFT);
    if (!btn1 && btn1_prev) Mouse.release(MOUSE_LEFT);
    btn1_prev = btn1;
}
