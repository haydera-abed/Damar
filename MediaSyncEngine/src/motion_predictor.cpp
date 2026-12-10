#include "motion_predictor.hpp"
#include <cmath>
#include <cstring>

// ---- index helpers ----------------------------------------------------------
static inline float& m44(MotionPredictor::M44& A, int r, int c) { return A[r*4+c]; }
static inline float  m44(const MotionPredictor::M44& A, int r, int c) { return A[r*4+c]; }
static inline float& m42(MotionPredictor::M42& A, int r, int c) { return A[r*2+c]; }
static inline float  m42(const MotionPredictor::M42& A, int r, int c) { return A[r*2+c]; }
static inline float& m24(MotionPredictor::M24& A, int r, int c) { return A[r*4+c]; }
static inline float  m24(const MotionPredictor::M24& A, int r, int c) { return A[r*4+c]; }
static inline float& m22(MotionPredictor::M22& A, int r, int c) { return A[r*2+c]; }
static inline float  m22(const MotionPredictor::M22& A, int r, int c) { return A[r*2+c]; }

// ---- static matrix helpers --------------------------------------------------
MotionPredictor::V4 MotionPredictor::mv44(const M44& A, const V4& v) noexcept {
    V4 out{};
    for (int r = 0; r < 4; ++r)
        for (int c = 0; c < 4; ++c)
            out[r] += m44(A,r,c) * v[c];
    return out;
}

MotionPredictor::M44 MotionPredictor::mm44(const M44& A, const M44& B) noexcept {
    M44 out{};
    for (int r = 0; r < 4; ++r)
        for (int c = 0; c < 4; ++c)
            for (int k = 0; k < 4; ++k)
                out[r*4+c] += m44(A,r,k) * m44(B,k,c);
    return out;
}

MotionPredictor::M44 MotionPredictor::add44(const M44& A, const M44& B) noexcept {
    M44 out;
    for (int i = 0; i < 16; ++i) out[i] = A[i] + B[i];
    return out;
}

MotionPredictor::M44 MotionPredictor::transpose44(const M44& A) noexcept {
    M44 out{};
    for (int r = 0; r < 4; ++r)
        for (int c = 0; c < 4; ++c)
            out[r*4+c] = m44(A,c,r);
    return out;
}

// S = H*P*H^T + R  (2×4 × 4×4 × 4×2 + 2×2 = 2×2)
MotionPredictor::M22 MotionPredictor::compute_HPHt_R(
    const M24& H, const M44& P, const M42& Ht, const M22& R) noexcept
{
    // HP = H(2×4) * P(4×4) = 2×4
    float HP[2][4]{};
    for (int r = 0; r < 2; ++r)
        for (int c = 0; c < 4; ++c)
            for (int k = 0; k < 4; ++k)
                HP[r][c] += m24(H,r,k) * m44(P,k,c);

    // S = HP * Ht (2×4 × 4×2 = 2×2) + R
    M22 S{};
    for (int r = 0; r < 2; ++r)
        for (int c = 0; c < 2; ++c) {
            float sum = 0.f;
            for (int k = 0; k < 4; ++k)
                sum += HP[r][k] * m42(Ht,k,c);
            m22(S,r,c) = sum + m22(R,r,c);
        }
    return S;
}

// Analytical 2×2 inverse
MotionPredictor::M22 MotionPredictor::inv22(const M22& S) noexcept {
    float det = m22(S,0,0)*m22(S,1,1) - m22(S,0,1)*m22(S,1,0);
    if (std::abs(det) < 1e-10f) det = 1e-10f;  // guard against singularity
    float inv_det = 1.f / det;
    return { m22(S,1,1)*inv_det, -m22(S,0,1)*inv_det,
            -m22(S,1,0)*inv_det,  m22(S,0,0)*inv_det };
}

// K = P * H^T * S^-1  (4×4 × 4×2 × 2×2 = 4×2)
MotionPredictor::M42 MotionPredictor::compute_K(
    const M44& P, const M42& Ht, const M22& Sinv) noexcept
{
    // PHt = P(4×4) * Ht(4×2) = 4×2
    float PHt[4][2]{};
    for (int r = 0; r < 4; ++r)
        for (int c = 0; c < 2; ++c)
            for (int k = 0; k < 4; ++k)
                PHt[r][c] += m44(P,r,k) * m42(Ht,k,c);

    // K = PHt * Sinv (4×2 × 2×2 = 4×2)
    M42 K{};
    for (int r = 0; r < 4; ++r)
        for (int c = 0; c < 2; ++c)
            for (int k = 0; k < 2; ++k)
                m42(K,r,c) += PHt[r][k] * m22(Sinv,k,c);
    return K;
}

// x + K*y  (V4 + 4×2 × V2 = V4)
MotionPredictor::V4 MotionPredictor::add_Ky(
    const V4& x, const M42& K, const V2& y) noexcept
{
    V4 out = x;
    for (int r = 0; r < 4; ++r)
        for (int c = 0; c < 2; ++c)
            out[r] += m42(K,r,c) * y[c];
    return out;
}

// P = (I - K*H) * P_pred  (Joseph form omitted for speed; standard form is fine here)
MotionPredictor::M44 MotionPredictor::update_cov(
    const M42& K, const M24& H, const M44& P) noexcept
{
    // KH = K(4×2) * H(2×4) = 4×4
    M44 KH{};
    for (int r = 0; r < 4; ++r)
        for (int c = 0; c < 4; ++c)
            for (int k = 0; k < 2; ++k)
                m44(KH,r,c) += m42(K,r,k) * m24(H,k,c);

    // I - KH
    M44 IKH{};
    for (int i = 0; i < 4; ++i)
        for (int j = 0; j < 4; ++j)
            m44(IKH,i,j) = (i == j ? 1.f : 0.f) - m44(KH,i,j);

    return mm44(IKH, P);
}

MotionPredictor::M44 MotionPredictor::make_F(float dt) noexcept {
    M44 F{};
    // Identity base
    for (int i = 0; i < 4; ++i) m44(F,i,i) = 1.f;
    // dt terms: F[0][2]=dt, F[1][3]=dt
    m44(F,0,2) = dt;
    m44(F,1,3) = dt;
    return F;
}

// ---- Constructor ------------------------------------------------------------
MotionPredictor::MotionPredictor(Config cfg) : cfg_(cfg) {
    float dt = cfg_.dt_s;

    F_ = make_F(dt);

    // Q = diag(qp*dt^2, qp*dt^2, qv*dt, qv*dt)
    Q_ = {};
    m44(Q_,0,0) = cfg_.q_pos * dt * dt;
    m44(Q_,1,1) = cfg_.q_pos * dt * dt;
    m44(Q_,2,2) = cfg_.q_vel * dt;
    m44(Q_,3,3) = cfg_.q_vel * dt;

    // R = diag(r, r)
    R_ = {};
    m22(R_,0,0) = cfg_.r_meas;
    m22(R_,1,1) = cfg_.r_meas;

    // H: maps state to measurement  [[1,0,0,0],[0,1,0,0]]
    H_ = {};
    m24(H_,0,0) = 1.f;
    m24(H_,1,1) = 1.f;

    // Ht = H^T  [[1,0],[0,1],[0,0],[0,0]]
    Ht_ = {};
    m42(Ht_,0,0) = 1.f;
    m42(Ht_,1,1) = 1.f;

    // Initial covariance: large uncertainty
    P_ = {};
    for (int i = 0; i < 4; ++i) m44(P_,i,i) = 100.f;
}

// ---- Public API -------------------------------------------------------------
void MotionPredictor::reset() {
    x_ = {};
    P_ = {};
    for (int i = 0; i < 4; ++i) m44(P_,i,i) = 100.f;
    init_ = false;
}

void MotionPredictor::update(float px, float py) {
    if (!init_) {
        // Cold-start: set position directly, zero velocity
        x_ = {px, py, 0.f, 0.f};
        init_ = true;
        return;
    }

    // ---- Predict step ----
    V4  x_pred = mv44(F_, x_);
    M44 Ft     = transpose44(F_);
    M44 P_pred = add44(mm44(mm44(F_, P_), Ft), Q_);

    // ---- Update step ----
    V2  z  = {px, py};
    V2  y  = {z[0] - x_pred[0], z[1] - x_pred[1]};  // innovation
    M22 S  = compute_HPHt_R(H_, P_pred, Ht_, R_);
    M22 Si = inv22(S);
    M42 K  = compute_K(P_pred, Ht_, Si);

    x_ = add_Ky(x_pred, K, y);
    P_ = update_cov(K, H_, P_pred);
}

std::pair<float, float> MotionPredictor::predict() const {
    if (!init_) return {0.f, 0.f};

    // Predict ahead by pipeline latency
    float dt_ahead = cfg_.latency_ms / 1000.f;
    M44   F_ahead  = make_F(dt_ahead);
    V4    x_ahead  = mv44(F_ahead, x_);
    return {x_ahead[0], x_ahead[1]};
}
