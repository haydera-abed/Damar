#include "video_source.hpp"

#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <avrt.h>      // AvSetMmThreadCharacteristicsW
#pragma comment(lib, "avrt.lib")

#include <iostream>

VideoSource::VideoSource(Config cfg) : cfg_(std::move(cfg)) {
    // Pre-allocate all triple-buffer slots to crop_size (avoids runtime alloc)
    for (auto& m : slots_)
        m.create(cfg_.crop_size, cfg_.crop_size, CV_8UC3);
}

VideoSource::~VideoSource() { stop(); }

bool VideoSource::start() {
    cv::VideoCapture cap;

    // Try DirectShow first (lowest latency for virtual cameras on Windows)
    cap.open(cfg_.camera_index, cv::CAP_DSHOW);
    if (!cap.isOpened())
        cap.open(cfg_.camera_index, cv::CAP_MSMF);
    if (!cap.isOpened()) {
        std::cerr << "[VideoSource] Cannot open camera index "
                  << cfg_.camera_index << " (" << cfg_.camera_name << ")\n";
        return false;
    }

    cap.set(cv::CAP_PROP_FRAME_WIDTH,  1920);
    cap.set(cv::CAP_PROP_FRAME_HEIGHT, 1080);
    cap.set(cv::CAP_PROP_FPS,          cfg_.target_fps);
    cap.set(cv::CAP_PROP_BUFFERSIZE,   1);  // single-frame buffer → minimum latency

    std::cout << "[VideoSource] "
              << cfg_.camera_name << "  "
              << (int)cap.get(cv::CAP_PROP_FRAME_WIDTH) << "x"
              << (int)cap.get(cv::CAP_PROP_FRAME_HEIGHT) << " @ "
              << cap.get(cv::CAP_PROP_FPS) << " fps\n";

    cap.release();  // re-open inside the thread to bind it to that thread's context

    running_ = true;
    thread_  = std::thread(&VideoSource::capture_loop, this);
    return true;
}

void VideoSource::stop() {
    running_ = false;
    if (thread_.joinable()) thread_.join();
}

bool VideoSource::read(cv::Mat& dst, FrameTelemetry& tel) {
    // Atomically take the latest ready slot; return false if none since last call
    int idx = ready_idx_.exchange(-1, std::memory_order_acq_rel);
    if (idx < 0) return false;

    // Swap front and the newly read slot to avoid a copy where possible,
    // but we must clone to give the caller a stable buffer
    slots_[front_idx_].copyTo(dst);  // dst already allocated to crop_size
    std::swap(front_idx_, idx);

    tel = tels_[front_idx_];
    return true;
}

void VideoSource::capture_loop() {
    // Elevate thread priority via MMCSS "Capture"
    DWORD task_idx = 0;
    HANDLE mmcss   = AvSetMmThreadCharacteristicsW(L"Capture", &task_idx);
    SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_HIGHEST);

    cv::VideoCapture cap;
    cap.open(cfg_.camera_index, cv::CAP_DSHOW);
    if (!cap.isOpened()) cap.open(cfg_.camera_index, cv::CAP_MSMF);
    if (!cap.isOpened()) { running_ = false; return; }

    cap.set(cv::CAP_PROP_FRAME_WIDTH,  1920);
    cap.set(cv::CAP_PROP_FRAME_HEIGHT, 1080);
    cap.set(cv::CAP_PROP_FPS,          cfg_.target_fps);
    cap.set(cv::CAP_PROP_BUFFERSIZE,   1);

    cv::Mat raw;
    using Clock = std::chrono::steady_clock;

    while (running_.load(std::memory_order_relaxed)) {
        auto t0 = Clock::now();

        if (!cap.read(raw) || raw.empty()) continue;

        // Write directly into the pre-allocated back slot (zero alloc per frame)
        cv::Mat& back = slots_[back_idx_];
        {
            int S = cfg_.crop_size;
            int sw = raw.cols, sh = raw.rows;
            int dim = std::min(sw, sh);
            int x0  = (sw - dim) / 2, y0 = (sh - dim) / 2;
            cv::Mat cropped = raw(cv::Rect(x0, y0, dim, dim));
            if (dim == S) {
                cropped.copyTo(back);
            } else {
                cv::resize(cropped, back, {S, S}, 0, 0, cv::INTER_LINEAR);
            }
        }

        auto t1 = Clock::now();
        double cap_ms = std::chrono::duration<double, std::milli>(t1 - t0).count();

        if (first_) {
            fps_ema_ = static_cast<double>(cfg_.target_fps);
            first_   = false;
        } else {
            double dt  = std::chrono::duration<double>(t1 - t_last_).count();
            fps_ema_   = 0.1 * (dt > 1e-9 ? 1.0/dt : cfg_.target_fps) + 0.9 * fps_ema_;
        }
        t_last_ = t1;

        tels_[back_idx_] = { cap_ms, fps_ema_, ++frame_counter_ };

        // Promote back to ready (consumers see only the newest frame)
        int old_ready = ready_idx_.exchange(back_idx_, std::memory_order_acq_rel);

        // Choose next back slot: whichever isn't ready or front
        // If old_ready >= 0, that slot is now "free" — recycle it
        back_idx_ = (old_ready >= 0) ? old_ready
                  : (3 - back_idx_ - front_idx_);  // the third slot
    }

    cap.release();
    if (mmcss) AvRevertMmThreadCharacteristics(mmcss);
}
