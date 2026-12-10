#include "inference_engine.hpp"

#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <avrt.h>

#include <chrono>
#include <cmath>
#include <algorithm>
#include <iostream>
#include <thread>

InferenceEngine::InferenceEngine(InferenceConfig cfg)
    : cfg_(std::move(cfg))
    , env_(ORT_LOGGING_LEVEL_WARNING, "mediasync")
{}

bool InferenceEngine::init() {
    opts_.SetIntraOpNumThreads(1);
    opts_.SetInterOpNumThreads(1);
    opts_.SetGraphOptimizationLevel(GraphOptimizationLevel::ORT_ENABLE_ALL);
    opts_.DisableMemPattern();
    opts_.DisableCpuMemArena();

    // Try DirectML EP (GPU/NPU) first; fall back silently to CPU
    try {
        OrtApi const& api = Ort::GetApi();
        OrtDmlApi const* dml_api = nullptr;
        api.GetExecutionProviderApi("DML", ORT_API_VERSION,
                                    reinterpret_cast<const void**>(&dml_api));
        if (dml_api) {
            opts_.AppendExecutionProvider("DML");
            std::cout << "[InferenceEngine] DirectML EP enabled\n";
        }
    } catch (...) {
        std::cout << "[InferenceEngine] DirectML not available, using CPU\n";
    }

    try {
        std::wstring wpath(cfg_.model_path.begin(), cfg_.model_path.end());
        session_ = std::make_unique<Ort::Session>(env_, wpath.c_str(), opts_);
    } catch (const Ort::Exception& e) {
        std::cerr << "[InferenceEngine] Session create failed: " << e.what() << "\n";
        return false;
    }

    Ort::AllocatorWithDefaultOptions alloc;
    auto iname = session_->GetInputNameAllocated(0, alloc);
    auto oname = session_->GetOutputNameAllocated(0, alloc);
    in_name_  = iname.get();
    out_name_ = oname.get();

    // Detect FP16 model by checking input element type
    auto in_info  = session_->GetInputTypeInfo(0);
    auto in_tinfo = in_info.GetTensorTypeAndShapeInfo();
    fp16_model_   = (in_tinfo.GetElementType() == ONNX_TENSOR_ELEMENT_DATA_TYPE_FLOAT16);

    int S = cfg_.input_size;
    mem_cpu_ = Ort::MemoryInfo::CreateCpu(OrtArenaAllocator, OrtMemTypeDefault);

    // Pre-allocate fp32 input (we always pre-process in fp32; pass as fp16 if needed)
    input_buf_.assign((size_t)3 * S * S, 0.f);

    // Output: [1, 56, 8400]
    output_buf_.assign(1 * 56 * 8400, 0.f);

    std::array<int64_t,4> in_shape  { 1, 3, S, S };
    std::array<int64_t,3> out_shape { 1, 56, 8400 };

    in_tensor_ = Ort::Value::CreateTensor<float>(
        mem_cpu_, input_buf_.data(), input_buf_.size(),
        in_shape.data(), in_shape.size());

    out_tensor_ = Ort::Value::CreateTensor<float>(
        mem_cpu_, output_buf_.data(), output_buf_.size(),
        out_shape.data(), out_shape.size());

    // IOBinding
    binding_ = std::make_unique<Ort::IoBinding>(*session_);
    binding_->BindInput(in_name_.c_str(),  in_tensor_);
    binding_->BindOutput(out_name_.c_str(), out_tensor_);

    std::cout << "[InferenceEngine] Model loaded: " << cfg_.model_path
              << " (" << (fp16_model_ ? "FP16" : "FP32") << ")\n";
    return true;
}

void InferenceEngine::preprocess(const uint8_t* bgr, int w, int h) {
    int S = cfg_.input_size;
    // Input is already cropped to SxS (from VideoSource) but we re-stride here
    float inv = 1.f / 255.f;
    // BGR → RGB, HWC → CHW, normalize [0,1]
    size_t plane = (size_t)S * S;
    for (int y = 0; y < h; ++y) {
        const uint8_t* row = bgr + (size_t)y * w * 3;
        for (int x = 0; x < w; ++x) {
            uint8_t b = row[x*3+0], g = row[x*3+1], r = row[x*3+2];
            size_t idx = (size_t)y * S + x;
            input_buf_[idx]           = r * inv;  // R plane
            input_buf_[plane + idx]   = g * inv;  // G plane
            input_buf_[2*plane + idx] = b * inv;  // B plane
        }
    }
}

float InferenceEngine::iou(const std::array<float,4>& a, const std::array<float,4>& b) {
    float ix1 = std::max(a[0], b[0]), iy1 = std::max(a[1], b[1]);
    float ix2 = std::min(a[2], b[2]), iy2 = std::min(a[3], b[3]);
    float iw = std::max(0.f, ix2 - ix1), ih = std::max(0.f, iy2 - iy1);
    float inter = iw * ih;
    if (inter == 0.f) return 0.f;
    float area_a = (a[2]-a[0]) * (a[3]-a[1]);
    float area_b = (b[2]-b[0]) * (b[3]-b[1]);
    return inter / (area_a + area_b - inter + 1e-6f);
}

AimOffset InferenceEngine::decode_output() {
    // YOLOv8-pose output: [1, 56, 8400]
    // Each column = one detection: [cx,cy,w,h,conf, kp0_x,kp0_y,kp0_v, ..., kp16_x,kp16_y,kp16_v]
    int S = cfg_.input_size;
    const float* data = output_buf_.data();
    constexpr int COLS  = 8400;
    constexpr int ROWS  = 56;

    struct Det {
        std::array<float,4> box;  // x1,y1,x2,y2 (pixels, input space)
        float conf;
        float nose_x, nose_y;
        float head_x, head_y;    // fallback target
        bool  has_nose;
    };

    std::vector<Det> dets;
    dets.reserve(32);

    for (int c = 0; c < COLS; ++c) {
        float conf = data[4 * COLS + c];
        if (conf < cfg_.confidence_threshold) continue;

        float cx = data[0 * COLS + c];
        float cy = data[1 * COLS + c];
        float bw = data[2 * COLS + c];
        float bh = data[3 * COLS + c];

        Det d;
        d.conf = conf;
        d.box  = { cx - bw*0.5f, cy - bh*0.5f, cx + bw*0.5f, cy + bh*0.5f };

        // Keypoint 0 = nose
        float kp0x = data[(5 + 0*3 + 0) * COLS + c];
        float kp0y = data[(5 + 0*3 + 1) * COLS + c];
        float kp0v = data[(5 + 0*3 + 2) * COLS + c];
        d.has_nose = (kp0v > 0.5f);
        d.nose_x   = kp0x;
        d.nose_y   = kp0y;

        // Head fallback: midpoint of ears (kp3=left ear, kp4=right ear)
        float le_x = data[(5 + 3*3 + 0) * COLS + c];
        float le_y = data[(5 + 3*3 + 1) * COLS + c];
        float re_x = data[(5 + 4*3 + 0) * COLS + c];
        float re_y = data[(5 + 4*3 + 1) * COLS + c];
        d.head_x = (le_x + re_x) * 0.5f;
        d.head_y = (le_y + re_y) * 0.5f;

        dets.push_back(d);
    }

    if (dets.empty()) return {};

    // NMS by confidence
    std::sort(dets.begin(), dets.end(), [](auto& a, auto& b){ return a.conf > b.conf; });

    std::vector<bool> suppressed(dets.size(), false);
    for (size_t i = 0; i < dets.size(); ++i) {
        if (suppressed[i]) continue;
        for (size_t j = i+1; j < dets.size(); ++j) {
            if (!suppressed[j] && iou(dets[i].box, dets[j].box) > cfg_.nms_iou_threshold)
                suppressed[j] = true;
        }
    }

    // Pick highest-conf surviving detection
    const Det* best = nullptr;
    for (size_t i = 0; i < dets.size(); ++i) {
        if (!suppressed[i]) { best = &dets[i]; break; }
    }
    if (!best) return {};

    float half = S * 0.5f;
    float tx = best->has_nose ? best->nose_x : best->head_x;
    float ty = best->has_nose ? best->nose_y : best->head_y;

    float dx = (tx - half) * cfg_.sensitivity;
    float dy = (ty - half) * cfg_.sensitivity;

    // Deadzone
    float dist = std::sqrt(dx*dx + dy*dy);
    if (dist < cfg_.deadzone_px) return { 0.f, 0.f, best->conf, true };

    return { dx, dy, best->conf, true };
}

AimOffset InferenceEngine::run(const uint8_t* bgr_data, int width, int height) {
    using Clock = std::chrono::steady_clock;
    auto t0 = Clock::now();

    preprocess(bgr_data, width, height);

    try {
        Ort::RunOptions run_opts;
        session_->Run(run_opts, *binding_);
        binding_->SynchronizeOutputs();
    } catch (const Ort::Exception& e) {
        std::cerr << "[InferenceEngine] Run failed: " << e.what() << "\n";
        return {};
    }

    AimOffset result = decode_output();

    auto t1 = Clock::now();
    last_ms_ = std::chrono::duration<double, std::milli>(t1 - t0).count();

    return result;
}
