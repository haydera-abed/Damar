#include "udp_client.hpp"
#include <cstring>
#include <iostream>
#include <stdexcept>

#pragma comment(lib, "ws2_32.lib")

UdpClient::UdpClient(Config cfg) : cfg_(std::move(cfg)) {}

UdpClient::~UdpClient() { close(); }

bool UdpClient::open() {
    if (cfg_.dry_run) {
        std::cout << "[UDP] Dry-run mode active — packets will be computed but not sent\n";
        return true;
    }

    WSADATA wsa{};
    if (WSAStartup(MAKEWORD(2, 2), &wsa) != 0) {
        std::cerr << "[UDP] WSAStartup failed: " << WSAGetLastError() << "\n";
        return false;
    }

    sock_ = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
    if (sock_ == INVALID_SOCKET) {
        std::cerr << "[UDP] socket() failed: " << WSAGetLastError() << "\n";
        WSACleanup();
        return false;
    }

    std::memset(&addr_, 0, sizeof(addr_));
    addr_.sin_family = AF_INET;
    addr_.sin_port   = htons(cfg_.target_port);
    if (inet_pton(AF_INET, cfg_.target_ip.c_str(), &addr_.sin_addr) != 1) {
        std::cerr << "[UDP] Invalid target IP: " << cfg_.target_ip << "\n";
        closesocket(sock_);
        sock_ = INVALID_SOCKET;
        WSACleanup();
        return false;
    }

    std::cout << "[UDP] Sending to " << cfg_.target_ip << ":" << cfg_.target_port << "\n";
    return true;
}

void UdpClient::close() {
    if (sock_ != INVALID_SOCKET) {
        closesocket(sock_);
        sock_ = INVALID_SOCKET;
        WSACleanup();
    }
}

uint8_t UdpClient::xor_checksum(const uint8_t* data, int len) noexcept {
    uint8_t x = 0;
    for (int i = 0; i < len; ++i) x ^= data[i];
    return x;
}

void UdpClient::xor_transform(uint8_t* data, int len) noexcept {
    for (int i = 0; i < len; ++i)
        data[i] ^= static_cast<uint8_t>((0x5A + i) & 0xFF);
}

bool UdpClient::send(int16_t dx, int16_t dy, uint8_t flags) {
    HidPacket pkt{};
    pkt.header   = 0xA5;
    pkt.dx       = dx;
    pkt.dy       = dy;
    pkt.flags    = flags;
    pkt.checksum = xor_checksum(reinterpret_cast<uint8_t*>(&pkt), 6);  // over header..flags

    if (cfg_.dry_run) return true;

    xor_transform(reinterpret_cast<uint8_t*>(&pkt), sizeof(pkt));

    int n = sendto(sock_,
                   reinterpret_cast<const char*>(&pkt), sizeof(pkt),
                   0,
                   reinterpret_cast<const sockaddr*>(&addr_), sizeof(addr_));
    return n == static_cast<int>(sizeof(pkt));
}
