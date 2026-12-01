// GZH_PORT: the slice of D3DX math the game and renderer use, written for this port
// in place of Microsoft's D3DX library (closed source, Windows only). Conventions
// match the original: row vectors, out = v * M, matrices stored row-major.
#pragma once
#ifndef _WIN32
#include <cmath>

#if defined(GZH_USE_DXVK)
#include <d3d8types.h>
#define GZH_D3DX_MATRIX_BASE : public D3DMATRIX
#else
// Without DXVK the matrix carries its own storage (logic-only builds).
struct GZH_D3DMatrixStorage { float m[4][4]; };
#define GZH_D3DX_MATRIX_BASE : public GZH_D3DMatrixStorage
#endif

#define D3DX_PI    ((float)3.141592654f)
#define D3DX_1BYPI ((float)0.318309886f)

#if defined(GZH_USE_DXVK)
struct D3DXVECTOR3 : public D3DVECTOR {   // like the original, usable wherever a D3DVECTOR is
  D3DXVECTOR3() {}
  D3DXVECTOR3(const D3DVECTOR& v) { x = v.x; y = v.y; z = v.z; }
  D3DXVECTOR3(float x_, float y_, float z_) { x = x_; y = y_; z = z_; }
#else
struct D3DXVECTOR3 {
  float x, y, z;
  D3DXVECTOR3() {}
  D3DXVECTOR3(float x_, float y_, float z_) : x(x_), y(y_), z(z_) {}
#endif
  operator float*() { return &x; }
  operator const float*() const { return &x; }
};

struct D3DXVECTOR4 {
  float x, y, z, w;
  D3DXVECTOR4() {}
  D3DXVECTOR4(float x_, float y_, float z_, float w_) : x(x_), y(y_), z(z_), w(w_) {}
  operator float*() { return &x; }
  operator const float*() const { return &x; }
};

struct D3DXMATRIX GZH_D3DX_MATRIX_BASE {
  D3DXMATRIX() {}
  D3DXMATRIX(float a00, float a01, float a02, float a03,
             float a10, float a11, float a12, float a13,
             float a20, float a21, float a22, float a23,
             float a30, float a31, float a32, float a33) {
    const float v[16] = { a00, a01, a02, a03, a10, a11, a12, a13, a20, a21, a22, a23, a30, a31, a32, a33 };
    for (int i = 0; i < 16; ++i) m[i / 4][i % 4] = v[i];
  }
  float& operator()(int r, int c) { return m[r][c]; }
  float operator()(int r, int c) const { return m[r][c]; }
  operator float*() { return &m[0][0]; }
  operator const float*() const { return &m[0][0]; }
  D3DXMATRIX& operator*=(const D3DXMATRIX& b) { *this = (*this) * b; return *this; }
  D3DXMATRIX operator*(const D3DXMATRIX& b) const {
    D3DXMATRIX r;
    for (int i = 0; i < 4; ++i) for (int j = 0; j < 4; ++j)
      r.m[i][j] = m[i][0] * b.m[0][j] + m[i][1] * b.m[1][j] + m[i][2] * b.m[2][j] + m[i][3] * b.m[3][j];
    return r;
  }
};

inline float D3DXVec4Dot(const D3DXVECTOR4* a, const D3DXVECTOR4* b) {
  return a->x * b->x + a->y * b->y + a->z * b->z + a->w * b->w;
}

inline D3DXVECTOR4* D3DXVec4Transform(D3DXVECTOR4* out, const D3DXVECTOR4* v, const D3DXMATRIX* mat) {
  D3DXVECTOR4 r;
  for (int c = 0; c < 4; ++c)
    r[c] = (*v)[0] * mat->m[0][c] + (*v)[1] * mat->m[1][c] + (*v)[2] * mat->m[2][c] + (*v)[3] * mat->m[3][c];
  *out = r;
  return out;
}

// (x, y, z, 1) * M
inline D3DXVECTOR4* D3DXVec3Transform(D3DXVECTOR4* out, const D3DXVECTOR3* v, const D3DXMATRIX* mat) {
  D3DXVECTOR4 h(v->x, v->y, v->z, 1.0f);
  return D3DXVec4Transform(out, &h, mat);
}

inline D3DXMATRIX* D3DXMatrixIdentity(D3DXMATRIX* out) {
  for (int r = 0; r < 4; ++r) for (int c = 0; c < 4; ++c) out->m[r][c] = (r == c) ? 1.0f : 0.0f;
  return out;
}

inline D3DXMATRIX* D3DXMatrixScaling(D3DXMATRIX* out, float sx, float sy, float sz) {
  D3DXMatrixIdentity(out); out->m[0][0] = sx; out->m[1][1] = sy; out->m[2][2] = sz; return out;
}

// Row-vector convention: the translation lives in the last row.
inline D3DXMATRIX* D3DXMatrixTranslation(D3DXMATRIX* out, float x, float y, float z) {
  D3DXMatrixIdentity(out); out->m[3][0] = x; out->m[3][1] = y; out->m[3][2] = z; return out;
}

inline D3DXMATRIX* D3DXMatrixRotationZ(D3DXMATRIX* out, float angle) {
  float c = std::cos(angle), s = std::sin(angle);
  D3DXMatrixIdentity(out);
  out->m[0][0] = c; out->m[0][1] = s;
  out->m[1][0] = -s; out->m[1][1] = c;
  return out;
}

inline D3DXMATRIX* D3DXMatrixMultiply(D3DXMATRIX* out, const D3DXMATRIX* a, const D3DXMATRIX* b) {
  D3DXMATRIX r = (*a) * (*b); *out = r; return out;
}

inline D3DXMATRIX* D3DXMatrixTranspose(D3DXMATRIX* out, const D3DXMATRIX* in) {
  D3DXMATRIX r;
  for (int i = 0; i < 4; ++i) for (int j = 0; j < 4; ++j) r.m[i][j] = in->m[j][i];
  *out = r; return out;
}

// General 4x4 inverse (Gauss-Jordan with partial pivoting). Returns NULL if singular.
inline D3DXMATRIX* D3DXMatrixInverse(D3DXMATRIX* out, float* determinant, const D3DXMATRIX* in) {
  double a[4][8];
  for (int r = 0; r < 4; ++r)
    for (int c = 0; c < 8; ++c) a[r][c] = c < 4 ? in->m[r][c] : (c - 4 == r ? 1.0 : 0.0);
  double det = 1.0;
  for (int col = 0; col < 4; ++col) {
    int piv = col;
    for (int r = col + 1; r < 4; ++r) if (std::fabs(a[r][col]) > std::fabs(a[piv][col])) piv = r;
    if (a[piv][col] == 0.0) { if (determinant) *determinant = 0.0f; return 0; }
    if (piv != col) { for (int c = 0; c < 8; ++c) { double t = a[col][c]; a[col][c] = a[piv][c]; a[piv][c] = t; } det = -det; }
    double p = a[col][col]; det *= p;
    for (int c = 0; c < 8; ++c) a[col][c] /= p;
    for (int r = 0; r < 4; ++r) if (r != col) { double f = a[r][col]; if (f != 0.0) for (int c = 0; c < 8; ++c) a[r][c] -= f * a[col][c]; }
  }
  for (int r = 0; r < 4; ++r) for (int c = 0; c < 4; ++c) out->m[r][c] = (float)a[r][c + 4];
  if (determinant) *determinant = (float)det;
  return out;
}
#endif
