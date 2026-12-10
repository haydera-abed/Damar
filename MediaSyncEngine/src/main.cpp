#include <algorithm>
#include <chrono>
#include <fstream>
#include <iomanip>
#include <iostream>
#include <thread>

#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>

#include <nlohmann/json.hpp>

#include "audio_monitor.hpp"
#include "inference_engine.hpp"
#include "udp_client.hpp"
#include "video_source.hpp"

using json = nlohmann::json;

static json load_config(const std::string& path) {
    std::ifstream f(path);
    if (!f.is_open()) throw std::runtime_error("Cannot open: " + path);
    json j;
    f >> j;
    return j;
}

// Keep the console alive on Ctrl+C so the last line is visible
static std::atomic<bool> g_stop{false};
BOOL WINAPI ctrl_handler(DWORD) { g_stop = true; return TRUE; }

int main(int argc, char* argv[]) {
    SetConsoleCtrlHandler(ctrl_handler, TRUE);

    std::string cfg_path = (argc > 1) ? argv[1] : "config.json";

    json cfg;
    try {
        cfg = load_config(cfg_path);
    } catch (const std::exception& e) {
        std::cerr << "[Main] Config error: " << e.what() << "\n";
        return 1;
    }

    bool dry_run = cfg.value("dry_run", true);

    std::cout << "========================================\n"
              << "  MediaSyncEngine  |  "
              << (dry_run ? "DRY-RUN (no packets sent)" : "LIVE") << "\n"
              << "========================================\n\n";

    // ---- Video source -------------------------------------------------------
    VideoSource::Config vs;
    vs.camera_index = cfg.value("camera_index", 0);
    vs.camera_name  = cfg.value("camera_name",  "OBS Virtual Camera");
    vs.crop_size    = cfg.value("input_size",    640);
    vs.target_fps   = cfg.value("target_fps",   60);

    VideoSource video(vs);
    if (!video.open()) {
        std::cerr << "[Main] VideoSource failed to open.\n";
        return 1;
    }

    // ---- Inference engine ---------------------------------------------------
    InferenceEngine::Config ie;
    ie.model_path         = cfg.value("model_path",           "yolov8n-pose.onnx");
    ie.input_size         = cfg.value("input_size",           640);
    ie.conf_threshold     = cfg.value("confidence_threshold", 0.50f);
    ie.nms_iou_threshold  = cfg.value("nms_iou_threshold",    0.45f);
    ie.deadzone_px        = cfg.value("deadzone_px",          5.0f);
    ie.sensitivity        = cfg.value("sensitivity",          1.0f);
    ie.smoothing          = cfg.value("smoothing_factor",     0.35f);

    InferenceEngine engine(ie);
    if (!engine.load()) {
        std::cerr << "[Main] InferenceEngine failed to load model.\n";
        return 1;
    }

    // ---- Audio monitor ------------------------------------------------------
    AudioMonitor::Config am;
    am.rms_threshold  = cfg.value("audio_threshold", 0.02f);
    am.poll_interval_ms = cfg.value("audio_poll_ms", 10);

    AudioMonitor audio(am);
    audio.start();  // non-fatal; logs its own error if WASAPI unavailable

    // ---- UDP client ---------------------------------------------------------
    UdpClient::Config uc;
    uc.target_ip   = cfg.value("udp_ip",   "192.168.4.1");
    uc.target_port = cfg.value("udp_port", static_cast<uint16_t>(7788));
    uc.dry_run     = dry_run;

    UdpClient udp(uc);
    if (!udp.open()) {
        std::cerr << "[Main] UdpClient failed to open.\n";
        return 1;
    }

    // ---- Telemetry header ---------------------------------------------------
    if (dry_run) {
        std::cout
            << std::left
            << std::setw(7)  << "FPS"
            << std::setw(9)  << "Cap ms"
            << std::setw(11) << "Inf ms"
            << std::setw(9)  << "dx"
            << std::setw(9)  << "dy"
            << std::setw(7)  << "conf"
            << std::setw(7)  << "audio"
            << "dets\n"
            << std::string(68, '-') << "\n";
    }

    // ---- Main loop ----------------------------------------------------------
    uint64_t frame_n = 0;
    while (!g_stop.load(std::memory_order_relaxed)) {
        cv::Mat frame;
        FrameTelemetry ft;
        if (!video.read(frame, ft)) {
            std::this_thread::sleep_for(std::chrono::milliseconds(5));
            continue;
        }

        InferenceTelemetry it;
        auto aim = engine.run(frame, it);

        AudioEvent ae = audio.poll();

        int16_t dx = 0, dy = 0;
        uint8_t flags = 0x04;  // bit2 = pipeline active

        if (aim) {
            dx = static_cast<int16_t>(
                     std::clamp(aim->dx, -32767.f, 32767.f));
            dy = static_cast<int16_t>(
                     std::clamp(aim->dy, -32767.f, 32767.f));
        }
        if (ae.triggered) flags |= 0x02;  // bit1 = audio event

        udp.send(dx, dy, flags);

        // Print telemetry every 10 frames to avoid terminal flooding
        if (dry_run && (frame_n % 10 == 0)) {
            std::cout
                << std::fixed << std::setprecision(1) << std::left
                << std::setw(7)  << ft.fps_smooth
                << std::setw(9)  << ft.capture_ms
                << std::setw(11) << it.inference_ms
                << std::setw(9)  << (aim ? aim->dx : 0.f)
                << std::setw(9)  << (aim ? aim->dy : 0.f)
                << std::setw(7)  << (aim ? aim->conf : 0.f)
                << std::setw(7)  << (ae.triggered ? "YES" : "-")
                << it.nms_count << "\n";
        }
        ++frame_n;
    }

    std::cout << "\n[Main] Stopping…\n";
    audio.stop();
    video.close();
    udp.close();
    return 0;
}
