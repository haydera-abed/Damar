#pragma once
#include <atomic>
#include <thread>
#include <cstdint>

enum class AudioDirection : uint8_t {
    NONE   = 0,
    LEFT   = 1,
    CENTER = 2,
    RIGHT  = 3
};

struct AudioEvent {
    AudioDirection direction = AudioDirection::NONE;
    float          intensity = 0.f;   // average RMS of the louder channel
    bool           valid     = false;
};

struct AudioConfig {
    float threshold_rms  = 0.02f;   // minimum RMS to trigger an event
    float direction_ratio = 1.45f;  // L/R > ratio → LEFT, L/R < 1/ratio → RIGHT
    int   poll_interval_ms = 10;
};

class AudioMonitor {
public:
    explicit AudioMonitor(AudioConfig cfg);
    ~AudioMonitor();

    bool start();
    void stop();

    // Non-blocking: returns and clears the latest pending event
    AudioEvent poll();

private:
    AudioConfig cfg_;
    std::thread thread_;
    std::atomic<bool>    running_{ false };

    // Atomic storage for the latest event
    std::atomic<uint32_t> evt_packed_{ 0 };  // direction(2b)|valid(1b) packed
    std::atomic<float>    evt_intensity_{ 0.f };

    void capture_loop();
};
