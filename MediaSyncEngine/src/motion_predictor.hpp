#pragma once
#include <array>
#include <utility>

// 2D constant-velocity Kalman filter.
// State  x = [px, py, vx, vy]  (pixel offsets from frame center + velocity)
// Measurement z = [px, py]
// Predicts the target position ahead by pipeline_latency_ms to compensate
// end-to-end capture → inference lag.
class MotionPredictor {
public:
    struct Config {
        float dt_s{1.f / 60.f};         // seconds per frame at nominal FPS
        float q_pos{0.08f};             // process noise — position component
        float q_vel{0.80f};             // process noise — velocity component
        float r_meas{2.50f};            // measurement noise (pixels)
        float latency_ms{22.0f};        // pipeline latency to predict ahead
    };

    explicit MotionPredictor(Config cfg);

    // Feed a new raw measurement (pixel offsets from inference output).
    void update(float px, float py);

    // Predict the compensated (dx, dy) ahead by latency_ms.
    // Returns the last known value if not yet initialized.
    std::pair<float, float> predict() const;

    // Hard-reset on target loss or identity switch.
    void reset();

    [[nodiscard]] bool is_initialized() const noexcept { return init_; }

private:
    // Fixed-size matrix aliases (row-major flat storage)
    using V4  = std::array<float, 4>;
    using V2  = std::array<float, 2>;
    using M44 = std::array<float, 16>;  // 4×4
    using M42 = std::array<float, 8>;   // 4×2
    using M24 = std::array<float, 8>;   // 2×4
    using M22 = std::array<float, 4>;   // 2×2

    // Matrix helpers (all static, no heap)
    static V4  mv44(const M44& A, const V4& v) noexcept;
    static M44 mm44(const M44& A, const M44& B) noexcept;
    static M44 add44(const M44& A, const M44& B) noexcept;
    static M44 transpose44(const M44& A) noexcept;
    static M22 compute_HPHt_R(const M24& H, const M44& P, const M42& Ht,
                               const M22& R) noexcept;
    static M22 inv22(const M22& S) noexcept;
    static M42 compute_K(const M44& P, const M42& Ht, const M22& Sinv) noexcept;
    static V4  add_Ky(const V4& x, const M42& K, const V2& y) noexcept;
    static M44 update_cov(const M42& K, const M24& H, const M44& P) noexcept;
    static M44 make_F(float dt) noexcept;

    Config cfg_;
    V4     x_{};   // state
    M44    P_{};   // covariance
    // Pre-built constant matrices
    M44    F_{}, Q_{};
    M22    R_{};
    M24    H_{};
    M42    Ht_{};
    bool   init_{false};
};
