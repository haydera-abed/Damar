// GZH_PORT: the small slice of vector/matrix math the game logic uses, written for
// this port in place of the DirectX math library (not available off Windows).
// Convention matches the original: row vectors, out = v * M.
#pragma once
#ifndef _WIN32

struct D3DXVECTOR4 {
  float x, y, z, w;
  D3DXVECTOR4() {}
  D3DXVECTOR4(float x_, float y_, float z_, float w_) : x(x_), y(y_), z(z_), w(w_) {}
  float& operator[](int i) { return (&x)[i]; }
  float operator[](int i) const { return (&x)[i]; }
};

struct D3DXMATRIX {
  float m[4][4];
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

// General 4x4 inverse (Gauss-Jordan with partial pivoting). Returns NULL if singular.
inline D3DXMATRIX* D3DXMatrixInverse(D3DXMATRIX* out, float* determinant, const D3DXMATRIX* in) {
  double a[4][8];
  for (int r = 0; r < 4; ++r)
    for (int c = 0; c < 8; ++c) a[r][c] = c < 4 ? in->m[r][c] : (c - 4 == r ? 1.0 : 0.0);
  double det = 1.0;
  for (int col = 0; col < 4; ++col) {
    int piv = col;
    for (int r = col + 1; r < 4; ++r) if ((a[r][col] < 0 ? -a[r][col] : a[r][col]) > (a[piv][col] < 0 ? -a[piv][col] : a[piv][col])) piv = r;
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
