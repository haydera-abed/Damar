#pragma once
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <winsock2.h>
#include <ws2tcpip.h>
#include <cstdint>
#include <string>

// 7-byte binary packet sent to the ESP32 over UDP.
// Field layout (packed, little-endian):
//   byte  0    : header magic 0xA5
//   bytes 1-2  : dx  — signed 16-bit, pixels right of frame center
//   bytes 3-4  : dy  — signed 16-bit, pixels below frame center
//   byte  5    : flags — bit0=LMB, bit1=audio_event, bit2=pipeline_active
//   byte  6    : checksum — XOR of plaintext bytes 0..5
// All 7 bytes are then XOR-obfuscated with a fixed positional key (see below).
#pragma pack(push, 1)
struct HidPacket {
    uint8_t  header;
    int16_t  dx;
    int16_t  dy;
    uint8_t  flags;
    uint8_t  checksum;
};
#pragma pack(pop)
static_assert(sizeof(HidPacket) == 7, "HidPacket struct size mismatch");

class UdpClient {
public:
    struct Config {
        std::string target_ip{"192.168.4.1"};
        uint16_t    target_port{7788};
        bool        dry_run{true};
    };

    explicit UdpClient(Config cfg);
    ~UdpClient();

    bool open();
    void close();

    // Returns true when the packet was sent (or dry_run is active).
    bool send(int16_t dx, int16_t dy, uint8_t flags);

private:
    // XOR of bytes data[0..len-1]
    static uint8_t xor_checksum(const uint8_t* data, int len) noexcept;
    // In-place fixed positional XOR obfuscation (self-inverse):
    //   data[i] ^= (0x5A + i) & 0xFF
    static void xor_transform(uint8_t* data, int len) noexcept;

    Config      cfg_;
    SOCKET      sock_{INVALID_SOCKET};
    sockaddr_in addr_{};
};
