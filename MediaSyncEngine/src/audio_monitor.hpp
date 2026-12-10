#pragma once
#include <atomic>
#include <chrono>
#include <cstdint>
#include <thread>

struct AudioEvent {
    bool  triggered{false};
    float intensity{0.0f};
    std::chrono::steady_clock::time_point timestamp{};
};

// Captures Windows system loopback audio via WASAPI and fires an event
// when the RMS energy of a captured packet exceeds the configured threshold.
// All COM work happens on the internal thread; the caller only calls poll().
class AudioMonitor {
public:
    struct Config {
        float rms_threshold{0.02f};
        int   poll_interval_ms{10};
    };

    explicit AudioMonitor(Config cfg);
    ~AudioMonitor();

    // Spawns the capture thread.  Non-fatal if WASAPI is unavailable.
    bool start();
    void stop();

    // Returns and atomically clears the latest event (if triggered).
    AudioEvent poll();

private:
    void loop();

    Config            cfg_;
    std::thread       thread_;
    std::atomic<bool> running_{false};

    // Written by the audio thread, read by poll() — all 32-bit atomics are
    // lock-free on MSVC x64.
    std::atomic<bool>    evt_flag_{false};
    std::atomic<float>   evt_intensity_{0.0f};
    std::atomic<int64_t> evt_time_ns_{0};
};
