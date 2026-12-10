#pragma once
#include <string>
#include <cstdint>

// 9-byte SyncPacket layout (little-endian on wire after XOR obfuscation):
//   [0]      header  = 0xA5
//   [1-2]    seq     uint16_t  (little-endian)
//   [3-4]    dx      int16_t
//   [5-6]    dy      int16_t
//   [7]      flags
//   [8]      checksum
#pragma pack(push, 1)
struct SyncPacket {
    uint8_t  header;
    uint16_t seq;
    int16_t  dx;
    int16_t  dy;
    uint8_t  flags;
    uint8_t  checksum;
};
static_assert(sizeof(SyncPacket) == 9, "SyncPacket must be 9 bytes");
#pragma pack(pop)

struct UdpConfig {
    std::string remote_ip   = "192.168.4.1";
    uint16_t    remote_port = 7788;
    bool        dry_run     = true;
    uint8_t     base_key    = 0x37;
};

class UdpClient {
public:
    explicit UdpClient(UdpConfig cfg);
    ~UdpClient();

    bool init();
    bool send(int16_t dx, int16_t dy, uint8_t flags = 0);

    uint16_t seq() const { return seq_; }

private:
    UdpConfig cfg_;
    uint16_t  seq_ = 0;

    // Winsock socket handle stored as uintptr_t to avoid including winsock2.h in header
    uintptr_t sock_ = ~0ULL;

    void obfuscate(SyncPacket& pkt) const;
};
