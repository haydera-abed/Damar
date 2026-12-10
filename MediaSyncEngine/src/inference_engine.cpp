#include "inference_engine.hpp"
#include "dml_provider_factory.h"   // from ONNX Runtime DirectML package

#include <algorithm>
#include <thread>
#include <chrono>
#include <cmath>
#include <iostream>
#include <numeric>
#include <stdexcept>

namespace {
    using Clock = std::chrono::high_resolution_clock;
    double ms_since(Clock::time_point t0) {
        return std::chrono::duration<double, std::milli>(Clock::now() - t0).count();
    }
}

InferenceEngine::InferenceEngine(Config cfg)
    : cfg_(std::move(cfg))
    , env_(ORT_LOGGING_LEVEL_WARNING, "mediasync_ort")
{
    sess_opts_.SetIntraOpNumThreads(1);
    sess_opts_.SetGraphOptimizationLevel(GraphOptimizationLevel::ORT_ENABLE_ALL);
    sess_opts_.DisableMemPattern();
}

bool InferenceEngine::load() {
    std::wstring wpath(cfg_.model_path.begin(), cfg_.model_path.end());

    // Try DirectML (GPU 0) first; fall back to CPU on any failure
    bool dml_ok = false;
    try {
        Ort::SessionOptions dml_opts = sess_opts_;
        OrtSessionOptionsAppendExecutionProvider_DML(dml_opts, 0);
        session_ = std::make_unique<Ort::Session>(env_, wpath.c_str(), dml_opts);
        dml_ok = true;
        std::cout << "[Inference] DirectML execution provider active (GPU 0)\n";
    } catch (const Ort::Exception& ex) {
        std::cout << "[Inference] DirectML unavailable (" << ex.what() << "), falling back to CPU\n";
    } catch (...) {
        std::cout << "[Inference] DirectML unavailable, falling back to CPU\n";
    }

    if (!dml_ok) {
        try {
            Ort::SessionOptions cpu_opts;
            cpu_opts.SetIntraOpNumThreads(std::max(1u, std::thread::hardware_concurrency() / 2));
            cpu_opts.SetGraphOptimizationLevel(GraphOptimizationLevel::ORT_ENABLE_ALL);
            session_ = std::make_unique<Ort::Session>(env_, wpath.c_str(), cpu_opts);
            std::cout << "[Inference] CPU execution provider active\n";
        } catch (const Ort::Exception& ex) {
            std::cerr << "[Inference] Failed to create session: " << ex.what() << "\n";
            return false;
        }
    }

    // Read I/O names from the model (avoids hard-coding "images" / "output0")
    Ort::AllocatorWithDefaultOptions alloc;
    {
        auto n = session_->GetInputNameAllocated(0, alloc);
        input_name_ = n.get();
    }
    {
        auto n = session_->GetOutputNameAllocated(0, alloc);
        output_name_ = n.get();
    }

    int S = cfg_.input_size;
    input_buf_.resize(1ULL * 3 * S * S);

    std::cout << "[Inference] Model: " << cfg_.model_path
              << "  input=" << S << "x" << S
              << "  I/O: " << input_name_ << " → " << output_name_ << "\n";
    return true;
}

void InferenceEngine::preprocess(const cv::Mat& bgr, float* dst) const {
    int S = cfg_.input_size;
    cv::Mat rgb;
    cv::cvtColor(bgr, rgb, cv::COLOR_BGR2RGB);

    // Resize if the caller gave a differently-sized crop
    if (rgb.cols != S || rgb.rows != S) {
        cv::Mat tmp;
        cv::resize(rgb, tmp, {S, S}, 0, 0, cv::INTER_LINEAR);
        rgb = std::move(tmp);
    }

    // HWC uint8 → NCHW float32 [0, 1]
    const float inv = 1.0f / 255.0f;
    int plane = S * S;
    for (int r = 0; r < S; ++r) {
        const uint8_t* row = rgb.ptr<uint8_t>(r);
        for (int c = 0; c < S; ++c) {
            int pix = r * S + c;
            dst[0 * plane + pix] = row[c * 3 + 0] * inv;  // R
            dst[1 * plane + pix] = row[c * 3 + 1] * inv;  // G
            dst[2 * plane + pix] = row[c * 3 + 2] * inv;  // B
        }
    }
}

std::optional<AimOffset> InferenceEngine::run(const cv::Mat& frame, InferenceTelemetry& tel) {
    if (!session_) return std::nullopt;

    int S = cfg_.input_size;

    // ---- preprocess -------------------------------------------------------
    auto t0 = Clock::now();
    preprocess(frame, input_buf_.data());
    tel.preprocess_ms = ms_since(t0);

    // ---- inference --------------------------------------------------------
    auto t1 = Clock::now();

    std::array<int64_t, 4> in_shape{1, 3, S, S};
    Ort::MemoryInfo cpu_mem = Ort::MemoryInfo::CreateCpu(OrtArenaAllocator, OrtMemTypeDefault);
    Ort::Value in_tensor = Ort::Value::CreateTensor<float>(
        cpu_mem,
        input_buf_.data(), input_buf_.size(),
        in_shape.data(),   in_shape.size());

    const char* in_names[]  = {input_name_.c_str()};
    const char* out_names[] = {output_name_.c_str()};

    auto outputs = session_->Run(
        Ort::RunOptions{nullptr},
        in_names,  &in_tensor, 1,
        out_names, 1);

    tel.inference_ms = ms_since(t1);

    // ---- postprocess ------------------------------------------------------
    auto t2 = Clock::now();

    auto shape   = outputs[0].GetTensorTypeAndShapeInfo().GetShape();
    // shape = [1, 56, n_boxes]
    int64_t n_boxes = shape[2];
    tel.raw_count   = static_cast<int>(n_boxes);

    const float* out_data = outputs[0].GetTensorData<float>();
    auto dets  = decode(out_data, n_boxes);
    auto kept  = nms(std::move(dets));
    tel.nms_count = static_cast<int>(kept.size());

    tel.postprocess_ms = ms_since(t2);

    if (kept.empty()) {
        smooth_.valid = false;
        return std::nullopt;
    }

    AimOffset raw = pick_target(kept);
    if (!raw.valid) { smooth_.valid = false; return std::nullopt; }

    // EMA smoothing
    float a = cfg_.smoothing;
    smooth_.dx   = a * raw.dx   + (1.f - a) * smooth_.dx;
    smooth_.dy   = a * raw.dy   + (1.f - a) * smooth_.dy;
    smooth_.conf = raw.conf;
    smooth_.valid = true;

    // Apply sensitivity and deadzone
    float dx = smooth_.dx * cfg_.sensitivity;
    float dy = smooth_.dy * cfg_.sensitivity;
    if (std::abs(dx) < cfg_.deadzone_px) dx = 0.f;
    if (std::abs(dy) < cfg_.deadzone_px) dy = 0.f;

    return AimOffset{dx, dy, smooth_.conf, true};
}

// YOLOv8-pose output layout: [1, 56, n_boxes]
// Row index i maps to: 0-3 bbox, 4 conf, 5..55 keypoints (x,y,vis × 17)
// Coordinates are in input-image pixel space.
std::vector<PoseDet> InferenceEngine::decode(const float* data, int64_t nb) const {
    std::vector<PoseDet> out;
    out.reserve(32);
    for (int64_t b = 0; b < nb; ++b) {
        float conf = data[4 * nb + b];
        if (conf < cfg_.conf_threshold) continue;

        PoseDet d;
        d.cx   = data[0 * nb + b];
        d.cy   = data[1 * nb + b];
        d.bw   = data[2 * nb + b];
        d.bh   = data[3 * nb + b];
        d.conf = conf;

        for (int k = 0; k < KP_COUNT; ++k) {
            int base = 5 + k * 3;
            d.kps[k].x   = data[(base + 0) * nb + b];
            d.kps[k].y   = data[(base + 1) * nb + b];
            d.kps[k].vis = data[(base + 2) * nb + b];
        }
        out.push_back(d);
    }
    return out;
}

static float iou_det(const PoseDet& a, const PoseDet& b) noexcept {
    float ax1 = a.cx - a.bw * .5f, ay1 = a.cy - a.bh * .5f;
    float ax2 = a.cx + a.bw * .5f, ay2 = a.cy + a.bh * .5f;
    float bx1 = b.cx - b.bw * .5f, by1 = b.cy - b.bh * .5f;
    float bx2 = b.cx + b.bw * .5f, by2 = b.cy + b.bh * .5f;
    float ix1 = std::max(ax1, bx1), iy1 = std::max(ay1, by1);
    float ix2 = std::min(ax2, bx2), iy2 = std::min(ay2, by2);
    float inter = std::max(0.f, ix2 - ix1) * std::max(0.f, iy2 - iy1);
    float uni   = (ax2-ax1)*(ay2-ay1) + (bx2-bx1)*(by2-by1) - inter;
    return (uni > 1e-7f) ? (inter / uni) : 0.f;
}

std::vector<PoseDet> InferenceEngine::nms(std::vector<PoseDet> dets) const {
    std::sort(dets.begin(), dets.end(),
              [](const PoseDet& a, const PoseDet& b){ return a.conf > b.conf; });

    std::vector<bool> suppressed(dets.size(), false);
    std::vector<PoseDet> kept;
    for (size_t i = 0; i < dets.size(); ++i) {
        if (suppressed[i]) continue;
        kept.push_back(dets[i]);
        for (size_t j = i + 1; j < dets.size(); ++j)
            if (!suppressed[j] && iou_det(dets[i], dets[j]) > cfg_.nms_iou_threshold)
                suppressed[j] = true;
    }
    return kept;
}

AimOffset InferenceEngine::pick_target(const std::vector<PoseDet>& dets) const {
    // Always aim at the highest-confidence detection
    const PoseDet& best = dets.front();
    float S  = static_cast<float>(cfg_.input_size);
    float cx = S * 0.5f;
    float cy = S * 0.5f;

    // Priority: nose > midpoint of ears > bbox top-center
    const auto& nose = best.kps[KP_NOSE];
    float tx, ty;

    if (nose.vis > 0.5f) {
        tx = nose.x;
        ty = nose.y;
    } else {
        // Try midpoint between visible ears
        const auto& le = best.kps[KP_L_EAR];
        const auto& re = best.kps[KP_R_EAR];
        if (le.vis > 0.3f && re.vis > 0.3f) {
            tx = (le.x + re.x) * 0.5f;
            ty = (le.y + re.y) * 0.5f;
        } else {
            // Approximate head from bbox top-center
            tx = best.cx;
            ty = best.cy - best.bh * 0.30f;
        }
    }

    return {tx - cx, ty - cy, best.conf, true};
}
