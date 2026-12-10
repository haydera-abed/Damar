#include "udp_client.hpp"

#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <winsock2.h>
#include <ws2tcpip.h>
#pragma comment(lib, "ws2_32.lib")

#include <cstring>
#include <iostream>

UdpClient::UdpClient(UdpConfig cfg) : cfg_(std::move(cfg)) {}

UdpClient::~UdpClient() {
    if (sock_ != ~0ULL) closesocket((SOCKET)sock_);
    WSACleanup();
}

bool UdpClient::init() {
    if (cfg_.dry_run) {
        std::cout << "[UdpClient] dry_run mode — packets will not be sent\n";
        return true;
    }

    WSADATA wsa{};
    if (WSAStartup(MAKEWORD(2,2), &wsa) != 0) {
        std::cerr << "[UdpClient] WSAStartup failed\n";
        return false;
    }

    SOCKET s = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
    if (s == INVALID_SOCKET) {
        std::cerr << "[UdpClient] socket() failed\n";
        WSACleanup(); return false;
    }

    // Non-blocking, minimal buffer
    DWORD nb = 1;
    ioctlsocket(s, FIONBIO, &nb);

    int sndbuf = 4096;
    setsockopt(s, SOL_SOCKET, SO_SNDBUF,
               reinterpret_cast<const char*>(&sndbuf), sizeof(sndbuf));

    sock_ = (uintptr_t)s;

    std::cout << "[UdpClient] UDP → " << cfg_.remote_ip
              << ":" << cfg_.remote_port << "\n";
    return true;
}

void UdpClient::obfuscate(SyncPacket& pkt) const {
    uint8_t* b       = reinterpret_cast<uint8_t*>(&pkt);
    uint8_t  base    = cfg_.base_key;
    uint8_t  seq_lo  = b[1];   // seq low byte (plaintext, read before XOR)

    // Byte 0: header — standard rolling key
    b[0] ^= (base + 0 + seq_lo) & 0xFF;

    // Bytes 1-2: seq — fixed keys so receiver can decode seq first
    b[1] ^= (base ^ 0x11);
    b[2] ^= (base ^ 0x22);

    // Bytes 3-6: dx/dy — rolling key using seq_lo
    for (int i = 3; i <= 6; ++i)
        b[i] ^= (base + i + seq_lo) & 0xFF;

    // Byte 7: flags
    b[7] ^= (base + 7 + seq_lo) & 0xFF;

    // Byte 8: checksum — fixed key
    b[8] ^= (base ^ 0x33);
}

bool UdpClient::send(int16_t dx, int16_t dy, uint8_t flags) {
    SyncPacket pkt{};
    pkt.header = 0xA5;
    pkt.seq    = seq_++;
    pkt.dx     = dx;
    pkt.dy     = dy;
    pkt.flags  = flags;

    // Checksum over plaintext bytes 0-7
    uint8_t chk = 0;
    const uint8_t* raw = reinterpret_cast<const uint8_t*>(&pkt);
    for (int i = 0; i < 8; ++i) chk ^= raw[i];
    pkt.checksum = chk;

    if (cfg_.dry_run) return true;

    obfuscate(pkt);

    sockaddr_in addr{};
    addr.sin_family = AF_INET;
    addr.sin_port   = htons(cfg_.remote_port);
    inet_pton(AF_INET, cfg_.remote_ip.c_str(), &addr.sin_addr);

    int sent = sendto((SOCKET)sock_,
                      reinterpret_cast<const char*>(&pkt), sizeof(pkt), 0,
                      reinterpret_cast<sockaddr*>(&addr), sizeof(addr));
    return sent == sizeof(pkt);
}
