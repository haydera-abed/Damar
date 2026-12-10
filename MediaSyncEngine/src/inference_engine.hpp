#pragma once
#include <onnxruntime_cxx_api.h>
#include <opencv2/opencv.hpp>
#include <array>
#include <memory>
#include <optional>
#include <string>
#include <vector>

// YOLOv8-pose keypoint indices (COCO layout)
static constexpr int KP_NOSE        = 0;
static constexpr int KP_L_EYE       = 1;
static constexpr int KP_R_EYE       = 2;
static constexpr int KP_L_EAR       = 3;
static constexpr int KP_R_EAR       = 4;
static constexpr int KP_L_SHOULDER  = 5;
static constexpr int KP_R_SHOULDER  = 6;
static constexpr int KP_COUNT       = 17;

struct Keypoint {
    float x{0.f};    // pixel coord in input-image space
    float y{0.f};
    float vis{0.f};  // visibility [0, 1]
};

struct PoseDet {
    float cx{0.f}, cy{0.f};  // bbox center, pixels
    float bw{0.f}, bh{0.f};  // bbox width/height, pixels
    float conf{0.f};
    std::array<Keypoint, KP_COUNT> kps{};
};

struct AimOffset {
    float dx{0.f};    // pixels right of frame center (positive = right)
    float dy{0.f};    // pixels below frame center  (positive = down)
    float conf{0.f};
    bool  valid{false};
};

struct InferenceTelemetry {
    double preprocess_ms{0.0};
    double inference_ms{0.0};
    double postprocess_ms{0.0};
    int    raw_count{0};
    int    nms_count{0};
};

class InferenceEngine {
public:
    struct Config {
        std::string model_path{"yolov8n-pose.onnx"};
        int   input_size{640};
        float conf_threshold{0.50f};
        float nms_iou_threshold{0.45f};
        float deadzone_px{5.0f};
        float sensitivity{1.0f};
        float smoothing{0.35f};   // EMA alpha: 0 = frozen, 1 = instant
    };

    explicit InferenceEngine(Config cfg);
    ~InferenceEngine() = default;

    // Load model from disk; must be called before run().
    bool load();

    // Run one inference frame.  Returns nullopt if no person detected.
    std::optional<AimOffset> run(const cv::Mat& bgr_frame, InferenceTelemetry& tel);

private:
    void preprocess(const cv::Mat& bgr, float* dst) const;
    std::vector<PoseDet> decode(const float* data, int64_t n_boxes) const;
    std::vector<PoseDet> nms(std::vector<PoseDet> dets) const;
    AimOffset            pick_target(const std::vector<PoseDet>& dets) const;

    Config      cfg_;
    Ort::Env    env_;
    Ort::SessionOptions sess_opts_;
    std::unique_ptr<Ort::Session> session_;
    std::string input_name_;
    std::string output_name_;
    std::vector<float> input_buf_;
    AimOffset smooth_{};
};
