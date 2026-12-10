#pragma once
#include <opencv2/opencv.hpp>
#include <chrono>
#include <string>

struct FrameTelemetry {
    double capture_ms{0.0};
    double fps_smooth{0.0};
};

class VideoSource {
public:
    struct Config {
        int         camera_index{0};
        std::string camera_name{"OBS Virtual Camera"};
        int         crop_size{640};   // square side, pixels (320 or 640)
        int         target_fps{60};
    };

    explicit VideoSource(Config cfg);
    ~VideoSource();

    bool open();
    void close();

    // Blocking read; populates frame_out (crop_size × crop_size BGR) and telemetry.
    // Returns false on capture failure.
    bool read(cv::Mat& frame_out, FrameTelemetry& tel);

    [[nodiscard]] bool is_open()  const noexcept;
    [[nodiscard]] int  crop_size() const noexcept { return cfg_.crop_size; }

private:
    cv::Mat center_crop(const cv::Mat& src) const;

    Config                                cfg_;
    cv::VideoCapture                      cap_;
    std::chrono::steady_clock::time_point t_last_;
    double                                fps_ema_{0.0};
    bool                                  first_frame_{true};
};
