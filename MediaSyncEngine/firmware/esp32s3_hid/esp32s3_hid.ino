/*
 * ESP32-S3 USB HID — 1000Hz mouse, WiFi UDP receiver
 * Adafruit TinyUSB library (setPollInterval = 1ms)
 * esp_timer at 1000µs for HID control loop
 * Bezier ease-out + P-controller humanization
 * LCG micro-jitter ±0.25px
 */

// ── Adafruit TinyUSB ──────────────────────────────────────────────────────────
#include "Adafruit_TinyUSB.h"

// ── WiFi / UDP ────────────────────────────────────────────────────────────────
#include <WiFi.h>
#include <WiFiUdp.h>

// ── RTOS ──────────────────────────────────────────────────────────────────────
#include <freertos/FreeRTOS.h>
#include <freertos/task.h>
#include <esp_timer.h>

// ═══════════════════════ CONFIG ═══════════════════════════════════════════════
#define USE_SOFTAP        0

#if USE_SOFTAP
  #define WIFI_SSID       "MediaSync"
  #define WIFI_PASS       "sync1234"
#else
  #define WIFI_SSID       "YourSSID"
  #define WIFI_PASS       "YourPassword"
#endif

#define UDP_PORT          7788
#define PKT_SIZE          9

// XOR base key — must match host config.json xor_base_key
#define XOR_BASE_KEY      0x37u

// Humanization
#define BEZ_STEPS         12      // Bezier steps per move
#define KP_CTRL           0.72f   // P-controller gain
#define JITTER_AMP        0.25f   // ±px LCG noise amplitude

// ═══════════════════════ USB HID DESCRIPTOR ═══════════════════════════════════
// Boot-protocol mouse: buttons, X, Y (relative), wheel
static const uint8_t desc_hid_report[] = {
    TUD_HID_REPORT_DESC_MOUSE()
};

Adafruit_USBD_HID usb_hid(desc_hid_report, sizeof(desc_hid_report),
                           HID_ITF_PROTOCOL_MOUSE, 1 /*interval ms*/, false);

// ═══════════════════════ PACKET ═══════════════════════════════════════════════
#pragma pack(push, 1)
struct SyncPacket {
    uint8_t  header;
    uint16_t seq;
    int16_t  dx;
    int16_t  dy;
    uint8_t  flags;
    uint8_t  checksum;
};
#pragma pack(pop)

// ═══════════════════════ STATE ════════════════════════════════════════════════
static WiFiUDP udp;

// Shared between UDP task and HID ISR (protected by no-IRQ atomic ops on int32)
static volatile int32_t  g_target_dx = 0;
static volatile int32_t  g_target_dy = 0;
static volatile bool     g_acquired  = false;
static volatile uint8_t  g_buttons   = 0;

// HID loop state (only accessed in timer ISR)
static float rem_x = 0.f, rem_y = 0.f;   // sub-pixel accumulator
static float disp_x = 0.f, disp_y = 0.f; // how far we've dispatched
static float total_x = 0.f, total_y = 0.f;
static float bez_t   = 0.f;
static uint32_t lcg_state = 0xDEADBEEFu;

// ═══════════════════════ DEOBFUSCATION ════════════════════════════════════════
static bool deobfuscate_verify(uint8_t* b) {
    // 1. Decode seq bytes first (fixed keys)
    b[1] ^= (XOR_BASE_KEY ^ 0x11u);
    b[2] ^= (XOR_BASE_KEY ^ 0x22u);
    uint8_t seq_lo = b[1];

    // 2. Decode header
    b[0] ^= (XOR_BASE_KEY + 0 + seq_lo) & 0xFFu;

    // 3. Decode dx/dy/flags
    for (int i = 3; i <= 7; ++i)
        b[i] ^= (XOR_BASE_KEY + i + seq_lo) & 0xFFu;

    // 4. Decode checksum
    b[8] ^= (XOR_BASE_KEY ^ 0x33u);

    // 5. Verify header
    if (b[0] != 0xA5u) return false;

    // 6. Verify checksum (XOR of bytes 0-7)
    uint8_t chk = 0;
    for (int i = 0; i < 8; ++i) chk ^= b[i];
    return chk == b[8];
}

// ═══════════════════════ HID TIMER ISR ════════════════════════════════════════
static void IRAM_ATTR hid_tick(void* /*arg*/) {
    if (!usb_hid.ready()) return;

    // LCG jitter
    lcg_state = lcg_state * 1664525u + 1013904223u;
    float jx = ((int32_t)(lcg_state >> 10) & 0x1FF) * (JITTER_AMP / 256.f) - JITTER_AMP * 0.5f;
    lcg_state = lcg_state * 1664525u + 1013904223u;
    float jy = ((int32_t)(lcg_state >> 10) & 0x1FF) * (JITTER_AMP / 256.f) - JITTER_AMP * 0.5f;

    float tx = (float)g_target_dx + jx;
    float ty = (float)g_target_dy + jy;

    // If new target arrived, reset Bezier
    if (fabsf(tx - total_x) > 0.5f || fabsf(ty - total_y) > 0.5f) {
        total_x = tx; total_y = ty;
        disp_x  = 0.f; disp_y = 0.f;
        bez_t   = 0.f;
    }

    if (bez_t < 1.f) {
        // Advance Bezier parameter
        bez_t += 1.f / BEZ_STEPS;
        if (bez_t > 1.f) bez_t = 1.f;

        // Quadratic ease-out: speed profile B(t) = 2t - t²
        float speed  = 2.f * bez_t - bez_t * bez_t;
        float bz_x   = speed * total_x;
        float bz_y   = speed * total_y;

        // P-controller error
        float err_x  = bz_x - disp_x;
        float err_y  = bz_y - disp_y;
        float move_x = KP_CTRL * err_x + rem_x;
        float move_y = KP_CTRL * err_y + rem_y;

        int8_t idx = (int8_t)move_x;
        int8_t idy = (int8_t)move_y;
        rem_x = move_x - idx;
        rem_y = move_y - idy;

        disp_x += idx;
        disp_y += idy;

        if (idx != 0 || idy != 0 || g_buttons != 0) {
            usb_hid.mouseReport(0, g_buttons, idx, idy, 0, 0);
        }
    } else {
        // Idle tick — send zero to keep 1000Hz bInterval satisfied
        // Only if buttons held
        if (g_buttons != 0)
            usb_hid.mouseReport(0, g_buttons, 0, 0, 0, 0);
    }
}

// ═══════════════════════ UDP RECEIVE TASK ════════════════════════════════════
static void udp_task(void* /*arg*/) {
    for (;;) {
        int sz = udp.parsePacket();
        if (sz == PKT_SIZE) {
            uint8_t buf[PKT_SIZE];
            udp.read(buf, PKT_SIZE);

            if (deobfuscate_verify(buf)) {
                SyncPacket* pkt = reinterpret_cast<SyncPacket*>(buf);
                g_target_dx = pkt->dx;
                g_target_dy = pkt->dy;
                g_acquired  = (pkt->flags & 0x01) != 0;

                // Button from flags bit 7 (optional)
                g_buttons = (pkt->flags & 0x80) ? MOUSE_BUTTON_LEFT : 0;
            }
        }
        vTaskDelay(pdMS_TO_TICKS(1));
    }
}

// ═══════════════════════ SETUP ════════════════════════════════════════════════
void setup() {
    // TinyUSB device descriptor
    TinyUSBDevice.setManufacturerDescriptor("Generic");
    TinyUSBDevice.setProductDescriptor("Input Device");
    TinyUSBDevice.setID(0x046D, 0xC52B);  // Generic/logitech VID:PID blend

    usb_hid.setPollInterval(1);  // 1ms = 1000Hz
    usb_hid.setReportDescriptor(desc_hid_report, sizeof(desc_hid_report));
    usb_hid.begin();

    // Wait for USB enumeration
    while (!TinyUSBDevice.mounted()) delay(1);

    // WiFi
#if USE_SOFTAP
    WiFi.softAP(WIFI_SSID, WIFI_PASS);
#else
    WiFi.begin(WIFI_SSID, WIFI_PASS);
    while (WiFi.status() != WL_CONNECTED) delay(100);
#endif

    udp.begin(UDP_PORT);

    // UDP receive task on core 0 (USB/HID on core 1 via timer ISR)
    xTaskCreatePinnedToCore(udp_task, "udp", 4096, nullptr, 5, nullptr, 0);

    // esp_timer at 1000µs (1kHz) on core 1
    esp_timer_create_args_t timer_args{};
    timer_args.callback = hid_tick;
    timer_args.dispatch_method = ESP_TIMER_TASK;
    timer_args.name = "hid1k";

    esp_timer_handle_t htimer;
    esp_timer_create(&timer_args, &htimer);
    esp_timer_start_periodic(htimer, 1000);  // 1000µs = 1ms
}

void loop() {
    // All work in tasks/ISR; yield
    delay(100);
}
