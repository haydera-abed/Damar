#include "video_source.hpp"
#include <iostream>

VideoSource::VideoSource(Config cfg) : cfg_(std::move(cfg)) {}

VideoSource::~VideoSource() { close(); }

bool VideoSource::open() {
    // CAP_DSHOW is preferred for virtual cameras on Windows (lower latency than MSMF)
    cap_.open(cfg_.camera_index, cv::CAP_DSHOW);
    if (!cap_.isOpened()) {
        cap_.open(cfg_.camera_index, cv::CAP_MSMF);
    }
    if (!cap_.isOpened()) {
        std::cerr << "[VideoSource] Cannot open camera index " << cfg_.camera_index
                  << " (" << cfg_.camera_name << ")\n";
        return false;
    }

    cap_.set(cv::CAP_PROP_FRAME_WIDTH,  1920);
    cap_.set(cv::CAP_PROP_FRAME_HEIGHT, 1080);
    cap_.set(cv::CAP_PROP_FPS,          cfg_.target_fps);
    cap_.set(cv::CAP_PROP_BUFFERSIZE,   1);  // keep buffer at 1 frame → minimal latency

    double actual_w   = cap_.get(cv::CAP_PROP_FRAME_WIDTH);
    double actual_h   = cap_.get(cv::CAP_PROP_FRAME_HEIGHT);
    double actual_fps = cap_.get(cv::CAP_PROP_FPS);

    std::cout << "[VideoSource] Opened: " << cfg_.camera_name
              << "  res=" << (int)actual_w << "x" << (int)actual_h
              << "  fps=" << actual_fps << "\n";
    return true;
}

void VideoSource::close() {
    if (cap_.isOpened()) cap_.release();
}

bool VideoSource::is_open() const noexcept { return cap_.isOpened(); }

bool VideoSource::read(cv::Mat& frame_out, FrameTelemetry& tel) {
    using Clock = std::chrono::steady_clock;
    auto t0 = Clock::now();

    cv::Mat raw;
    if (!cap_.read(raw) || raw.empty()) return false;

    frame_out = center_crop(raw);

    auto t1 = Clock::now();
    tel.capture_ms = std::chrono::duration<double, std::milli>(t1 - t0).count();

    if (first_frame_) {
        fps_ema_    = static_cast<double>(cfg_.target_fps);
        first_frame_ = false;
    } else {
        double dt      = std::chrono::duration<double>(t1 - t_last_).count();
        double fps_now = (dt > 1e-9) ? (1.0 / dt) : static_cast<double>(cfg_.target_fps);
        fps_ema_ = 0.1 * fps_now + 0.9 * fps_ema_;
    }
    t_last_      = t1;
    tel.fps_smooth = fps_ema_;
    return true;
}

cv::Mat VideoSource::center_crop(const cv::Mat& src) const {
    int S  = cfg_.crop_size;
    int sw = src.cols;
    int sh = src.rows;

    if (sw == S && sh == S) return src.clone();

    // Square center-crop from the larger dimension
    int dim  = std::min(sw, sh);
    int x0   = (sw - dim) / 2;
    int y0   = (sh - dim) / 2;
    cv::Mat cropped = src(cv::Rect(x0, y0, dim, dim));

    if (dim == S) return cropped.clone();

    cv::Mat out;
    cv::resize(cropped, out, {S, S}, 0, 0, cv::INTER_LINEAR);
    return out;
}
