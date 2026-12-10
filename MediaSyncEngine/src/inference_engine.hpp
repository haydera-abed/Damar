#pragma once
#include <string>
#include <vector>
#include <memory>
#include <array>

#include <onnxruntime_cxx_api.h>

struct AimOffset {
    float dx   = 0.f;
    float dy   = 0.f;
    float conf = 0.f;
    bool  valid = false;
};

struct InferenceConfig {
    std::string model_path;
    int         input_size          = 640;
    float       confidence_threshold = 0.50f;
    float       nms_iou_threshold   = 0.45f;
    float       deadzone_px         = 5.0f;
    float       sensitivity         = 1.0f;
};

class InferenceEngine {
public:
    explicit InferenceEngine(InferenceConfig cfg);
    ~InferenceEngine() = default;

    bool      init();
    AimOffset run(const uint8_t* bgr_data, int width, int height);

    double last_infer_ms() const { return last_ms_; }

private:
    InferenceConfig cfg_;

    Ort::Env            env_;
    Ort::SessionOptions opts_;
    std::unique_ptr<Ort::Session>   session_;
    std::unique_ptr<Ort::IoBinding> binding_;
    Ort::MemoryInfo      mem_cpu_{ nullptr };

    // Pre-allocated tensors (IOBinding)
    std::vector<float>   input_buf_;    // CHW fp32 or fp16 handled via API
    std::vector<float>   output_buf_;   // [1,56,8400]

    Ort::Value in_tensor_{ nullptr };
    Ort::Value out_tensor_{ nullptr };

    std::string in_name_;
    std::string out_name_;

    bool fp16_model_ = false;
    double last_ms_  = 0.0;

    void preprocess(const uint8_t* bgr, int w, int h);
    AimOffset decode_output();

    static float iou(const std::array<float,4>& a, const std::array<float,4>& b);
};
