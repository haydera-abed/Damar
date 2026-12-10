#include <iostream>
#include <fstream>
#include <atomic>
#include <chrono>
#include <thread>
#include <cmath>

#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <avrt.h>
#pragma comment(lib, "avrt.lib")

#include <nlohmann/json.hpp>
#include <opencv2/opencv.hpp>

#include "video_source.hpp"
#include "inference_engine.hpp"
#include "motion_predictor.hpp"
#include "audio_monitor.hpp"
#include "udp_client.hpp"

using json = nlohmann::json;

static std::atomic<bool> g_running{ true };

BOOL WINAPI ctrl_handler(DWORD ctrl) {
    if (ctrl == CTRL_C_EVENT || ctrl == CTRL_CLOSE_EVENT) {
        g_running = false;
        return TRUE;
    }
    return FALSE;
}

int main() {
    // ── Elevate process priority ──────────────────────────────────────────────
    SetPriorityClass(GetCurrentProcess(), HIGH_PRIORITY_CLASS);
    SetConsoleCtrlHandler(ctrl_handler, TRUE);

    // ── Load config ───────────────────────────────────────────────────────────
    json cfg;
    {
        std::ifstream f("config.json");
        if (!f) { std::cerr << "[main] config.json not found\n"; return 1; }
        f >> cfg;
    }

    bool dry_run = cfg.value("dry_run", true);

    // ── Video source ──────────────────────────────────────────────────────────
    VideoConfig vcfg;
    vcfg.camera_index = cfg.value("camera_index", 0);
    vcfg.camera_name  = cfg.value("camera_name",  std::string("OBS Virtual Camera"));
    vcfg.crop_size    = cfg.value("input_size",    640);
    vcfg.target_fps   = cfg.value("target_fps",    60.0);

    VideoSource vsrc(vcfg);
    if (!vsrc.start()) { std::cerr << "[main] VideoSource failed\n"; return 1; }

    // ── Inference engine ─────────────────────────────────────────────────────
    InferenceConfig icfg;
    icfg.model_path           = cfg.value("model_path",            std::string("model.onnx"));
    icfg.input_size           = cfg.value("input_size",            640);
    icfg.confidence_threshold = cfg.value("confidence_threshold",  0.50f);
    icfg.nms_iou_threshold    = cfg.value("nms_iou_threshold",     0.45f);
    icfg.deadzone_px          = cfg.value("deadzone_px",           5.0f);
    icfg.sensitivity          = cfg.value("sensitivity",           1.0f);

    InferenceEngine engine(icfg);
    if (!engine.init()) { std::cerr << "[main] InferenceEngine failed\n"; return 1; }

    // ── Motion predictor (Kalman) ─────────────────────────────────────────────
    KalmanConfig kcfg;
    kcfg.q_pos      = cfg.value("kalman_q_pos",      0.08f);
    kcfg.q_vel      = cfg.value("kalman_q_vel",      0.80f);
    kcfg.r_meas     = cfg.value("kalman_r_meas",     2.50f);
    kcfg.latency_ms = cfg.value("kalman_latency_ms", 22.0f);

    MotionPredictor predictor(kcfg);

    // ── Audio monitor ─────────────────────────────────────────────────────────
    AudioConfig acfg;
    acfg.threshold_rms   = cfg.value("audio_threshold",      0.02f);
    acfg.direction_ratio = cfg.value("audio_direction_ratio", 1.45f);
    acfg.poll_interval_ms = cfg.value("audio_poll_ms",        10);

    AudioMonitor audio(acfg);
    if (!audio.start()) std::cerr << "[main] AudioMonitor failed (non-fatal)\n";

    // ── UDP client ────────────────────────────────────────────────────────────
    UdpConfig ucfg;
    ucfg.remote_ip   = cfg.value("udp_ip",      std::string("192.168.4.1"));
    ucfg.remote_port = cfg.value("udp_port",    (uint16_t)7788);
    ucfg.dry_run     = dry_run;
    ucfg.base_key    = (uint8_t)cfg.value("xor_base_key", 55);

    UdpClient udp(ucfg);
    if (!udp.init()) { std::cerr << "[main] UdpClient failed\n"; return 1; }

    // ── MMCSS for main inference thread ──────────────────────────────────────
    DWORD task_idx = 0;
    HANDLE mmcss   = AvSetMmThreadCharacteristicsW(L"Pro Audio", &task_idx);
    SetThreadPriority(GetCurrentThread(), THREAD_PRIORITY_TIME_CRITICAL);

    // ── Main loop ─────────────────────────────────────────────────────────────
    cv::Mat      frame;
    FrameTelemetry ftel;
    uint64_t     loop_count = 0;
    using Clock = std::chrono::steady_clock;
    auto t_last_frame = Clock::now();

    std::cout << "[main] Running"
              << (dry_run ? " [dry_run]" : " [live]")
              << " — Ctrl+C to stop\n";

    while (g_running.load(std::memory_order_relaxed)) {
        // Try to get the latest captured frame (non-blocking)
        if (!vsrc.read(frame, ftel)) {
            std::this_thread::sleep_for(std::chrono::microseconds(500));
            continue;
        }

        auto t0 = Clock::now();
        double dt_s = std::chrono::duration<double>(t0 - t_last_frame).count();
        t_last_frame = t0;

        // Run inference
        AimOffset offset = engine.run(frame.data, frame.cols, frame.rows);

        // Update Kalman filter
        int16_t send_dx = 0, send_dy = 0;
        uint8_t flags   = 0;

        if (offset.valid) {
            // Convert frame-relative offset to absolute position estimate
            float center = icfg.input_size * 0.5f;
            float abs_x  = center + offset.dx;
            float abs_y  = center + offset.dy;

            predictor.update(abs_x, abs_y);

            auto [pred_x, pred_y] = predictor.predict();

            // Convert predicted absolute position back to delta from center
            float pdx = pred_x - center;
            float pdy = pred_y - center;

            send_dx = static_cast<int16_t>(std::clamp(pdx, -32767.f, 32767.f));
            send_dy = static_cast<int16_t>(std::clamp(pdy, -32767.f, 32767.f));
            flags   = 0x01;  // target acquired
        } else {
            predictor.reset();
        }

        // Poll audio direction
        AudioEvent aevt = audio.poll();
        if (aevt.valid) {
            uint8_t dir_bits = static_cast<uint8_t>(aevt.direction);
            flags |= (dir_bits << 1);  // bits 1-2 carry direction
        }

        // Send packet
        udp.send(send_dx, send_dy, flags);

        ++loop_count;

        // Console telemetry in dry_run (every 30 frames)
        if (dry_run && (loop_count % 30 == 0)) {
            auto t1 = Clock::now();
            double loop_ms = std::chrono::duration<double,std::milli>(t1 - t0).count();
            std::cout << std::fixed
                << "[telemetry] "
                << "fps=" << std::setprecision(1) << ftel.fps_ema
                << "  infer=" << std::setprecision(2) << engine.last_infer_ms() << "ms"
                << "  kalman=" << (offset.valid ? "tracking" : "lost   ")
                << "  dx=" << std::setprecision(1) << (float)send_dx
                << "  dy=" << (float)send_dy
                << "  conf=" << std::setprecision(2) << offset.conf
                << "  audio=" << (aevt.valid ? std::to_string((int)aevt.direction) : "-")
                << "  loop=" << std::setprecision(2) << loop_ms << "ms"
                << "\n";
        }
    }

    std::cout << "[main] Stopping…\n";
    audio.stop();
    vsrc.stop();
    if (mmcss) AvRevertMmThreadCharacteristics(mmcss);
    return 0;
}
