#pragma once
#include <opencv2/opencv.hpp>
#include <atomic>
#include <array>
#include <chrono>
#include <string>
#include <thread>

struct FrameTelemetry {
    double capture_ms{0.0};
    double fps_smooth{0.0};
    uint64_t frame_id{0};
};

// Lock-free triple-buffer video source.
//
// A dedicated capture thread fills the "back" slot continuously.
// When a frame completes, it atomically promotes the back to "ready".
// The consumer calls read() to swap "ready" into "front" — always
// returns the most-recently-completed frame with no blocking and no
// per-frame heap allocations.
class VideoSource {
public:
    struct Config {
        int         camera_index{0};
        std::string camera_name{"OBS Virtual Camera"};
        int         crop_size{640};    // must be 320 or 640
        int         target_fps{60};
    };

    explicit VideoSource(Config cfg);
    ~VideoSource();

    // Spawns the capture thread.  Returns false if the camera cannot be opened.
    bool start();
    void stop();

    // Non-blocking: copies the latest completed frame into dst and fills tel.
    // Returns false if no new frame is available since the last call.
    bool read(cv::Mat& dst, FrameTelemetry& tel);

    [[nodiscard]] bool is_running() const noexcept { return running_.load(); }
    [[nodiscard]] int  crop_size()  const noexcept { return cfg_.crop_size; }

private:
    void capture_loop();
    cv::Mat center_crop(const cv::Mat& src) const;

    Config cfg_;

    // Triple buffer: slots 0, 1, 2
    // back_   = slot the writer is filling  (only writer touches this)
    // ready_  = slot with the latest completed frame  (atomic swap)
    // front_  = slot the reader is consuming  (only reader touches this)
    static constexpr int NSLOTS = 3;
    std::array<cv::Mat,          NSLOTS> slots_;
    std::array<FrameTelemetry,   NSLOTS> tels_;
    std::atomic<int>  ready_idx_{-1};   // -1 = no frame ready yet
    int               back_idx_{0};
    int               front_idx_{2};

    std::thread       thread_;
    std::atomic<bool> running_{false};
    uint64_t          frame_counter_{0};
    double            fps_ema_{0.0};
    std::chrono::steady_clock::time_point t_last_;
    bool              first_{true};
};
