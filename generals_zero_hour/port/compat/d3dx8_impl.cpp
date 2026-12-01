// GZH_PORT: implementation of the D3DX subset in d3dx8.h, on top of DXVK's D3D8.
#if !defined(_WIN32) && defined(GZH_USE_DXVK)
#include "win32_compat.h"
#include "d3dx8.h"
#include <cstdio>
#include <cstring>
#include <vector>
#include <string>
#include "d3dx8_asm.h"

// ---- vertex format size -------------------------------------------------------------
UINT D3DXGetFVFVertexSize(DWORD fvf) {
  UINT size = 0;
  switch (fvf & D3DFVF_POSITION_MASK) {
    case D3DFVF_XYZ:    size += 12; break;
    case D3DFVF_XYZRHW: size += 16; break;
    case D3DFVF_XYZB1:  size += 16; break;
    case D3DFVF_XYZB2:  size += 20; break;
    case D3DFVF_XYZB3:  size += 24; break;
    case D3DFVF_XYZB4:  size += 28; break;
    case D3DFVF_XYZB5:  size += 32; break;
    default: break;
  }
  if (fvf & D3DFVF_NORMAL)   size += 12;
  if (fvf & D3DFVF_PSIZE)    size += 4;
  if (fvf & D3DFVF_DIFFUSE)  size += 4;
  if (fvf & D3DFVF_SPECULAR) size += 4;
  UINT texCount = (fvf & D3DFVF_TEXCOUNT_MASK) >> D3DFVF_TEXCOUNT_SHIFT;
  for (UINT i = 0; i < texCount; ++i) {
    // Per-set coordinate size: 2 bits at 16 + 2*i (0 = 2 floats, 1 = 3, 2 = 4, 3 = 1).
    switch ((fvf >> (16 + 2 * i)) & 3) {
      case 0: size += 8; break;
      case 1: size += 12; break;
      case 2: size += 16; break;
      case 3: size += 4; break;
    }
  }
  return size;
}

HRESULT D3DXGetErrorStringA(HRESULT hr, char* buffer, UINT size) {
  if (!buffer || !size) return D3DERR_INVALIDCALL;
  snprintf(buffer, size, "D3D error 0x%08x", (unsigned)hr);
  return D3D_OK;
}

// ---- texture creation -----------------------------------------------------------------
// D3D8 already treats 0 mip levels as "full chain"; D3DX_DEFAULT means the same.
static UINT levels(UINT mips) { return mips == D3DX_DEFAULT ? 0 : mips; }

HRESULT D3DXCreateTexture(IDirect3DDevice8* dev, UINT w, UINT h, UINT mips, DWORD usage, D3DFORMAT fmt,
                          D3DPOOL pool, IDirect3DTexture8** tex) {
  if (!dev || !tex) return D3DERR_INVALIDCALL;
  if (w == D3DX_DEFAULT) w = 256;
  if (h == D3DX_DEFAULT) h = 256;
  return dev->CreateTexture(w, h, levels(mips), usage, fmt, pool, tex);
}
HRESULT D3DXCreateCubeTexture(IDirect3DDevice8* dev, UINT size, UINT mips, DWORD usage, D3DFORMAT fmt,
                              D3DPOOL pool, IDirect3DCubeTexture8** tex) {
  if (!dev || !tex) return D3DERR_INVALIDCALL;
  if (size == D3DX_DEFAULT) size = 256;
  return dev->CreateCubeTexture(size, levels(mips), usage, fmt, pool, tex);
}
HRESULT D3DXCreateVolumeTexture(IDirect3DDevice8* dev, UINT w, UINT h, UINT d, UINT mips, DWORD usage,
                                D3DFORMAT fmt, D3DPOOL pool, IDirect3DVolumeTexture8** tex) {
  if (!dev || !tex) return D3DERR_INVALIDCALL;
  return dev->CreateVolumeTexture(w, h, d, levels(mips), usage, fmt, pool, tex);
}
HRESULT D3DXCreateTextureFromFileExA(IDirect3DDevice8*, const char* file, UINT, UINT, UINT, DWORD, D3DFORMAT,
                                     D3DPOOL, DWORD, DWORD, D3DCOLOR, void*, PALETTEENTRY*, IDirect3DTexture8** tex) {
  // The engine loads textures through its own loaders; this direct path is not ported yet.
  if (tex) *tex = NULL;
  fprintf(stderr, "[gzh] D3DXCreateTextureFromFileExA(%s): not implemented\n", file ? file : "");
  return E_NOTIMPL;
}
HRESULT D3DXLoadSurfaceFromFileInMemory(IDirect3DSurface8*, const PALETTEENTRY*, const RECT*, const void*, UINT,
                                        const RECT*, DWORD, D3DCOLOR, void*) {
  fprintf(stderr, "[gzh] D3DXLoadSurfaceFromFileInMemory: not implemented\n");
  return E_NOTIMPL;
}

// ---- pixel formats ----------------------------------------------------------------------
namespace {
struct FormatInfo { int bytes; bool block; int blockBytes; };

FormatInfo info(D3DFORMAT f) {
  switch (f) {
    case D3DFMT_A8R8G8B8: case D3DFMT_X8R8G8B8: return { 4, false, 0 };
    case D3DFMT_R8G8B8: return { 3, false, 0 };
    case D3DFMT_R5G6B5: case D3DFMT_X1R5G5B5: case D3DFMT_A1R5G5B5:
    case D3DFMT_A4R4G4B4: case D3DFMT_X4R4G4B4: case D3DFMT_A8L8: return { 2, false, 0 };
    case D3DFMT_A8: case D3DFMT_L8: case D3DFMT_A4L4: case D3DFMT_P8: return { 1, false, 0 };
    case D3DFMT_DXT1: return { 0, true, 8 };
    case D3DFMT_DXT2: case D3DFMT_DXT3: case D3DFMT_DXT4: case D3DFMT_DXT5: return { 0, true, 16 };
    default: return { 0, false, 0 };
  }
}

inline uint32_t expand(uint32_t v, int bits) {   // scale an n-bit channel to 8 bits
  return bits == 8 ? v : (v * 255 + ((1u << bits) - 1) / 2) / ((1u << bits) - 1);
}

// Reads one pixel as A8R8G8B8. Returns false for formats it cannot decode.
bool decode(D3DFORMAT f, const uint8_t* p, uint32_t& argb) {
  uint32_t v;
  switch (f) {
    case D3DFMT_A8R8G8B8: memcpy(&argb, p, 4); return true;
    case D3DFMT_X8R8G8B8: memcpy(&v, p, 4); argb = v | 0xFF000000u; return true;
    case D3DFMT_R8G8B8: argb = 0xFF000000u | (p[2] << 16) | (p[1] << 8) | p[0]; return true;
    case D3DFMT_R5G6B5: v = p[0] | (p[1] << 8);
      argb = 0xFF000000u | (expand((v >> 11) & 31, 5) << 16) | (expand((v >> 5) & 63, 6) << 8) | expand(v & 31, 5); return true;
    case D3DFMT_X1R5G5B5: case D3DFMT_A1R5G5B5: v = p[0] | (p[1] << 8);
      argb = ((f == D3DFMT_X1R5G5B5 || (v & 0x8000)) ? 0xFF000000u : 0) | (expand((v >> 10) & 31, 5) << 16) |
             (expand((v >> 5) & 31, 5) << 8) | expand(v & 31, 5); return true;
    case D3DFMT_A4R4G4B4: case D3DFMT_X4R4G4B4: v = p[0] | (p[1] << 8);
      argb = ((f == D3DFMT_X4R4G4B4 ? 0xFFu : expand((v >> 12) & 15, 4)) << 24) | (expand((v >> 8) & 15, 4) << 16) |
             (expand((v >> 4) & 15, 4) << 8) | expand(v & 15, 4); return true;
    case D3DFMT_A8: argb = (uint32_t)p[0] << 24 | 0x00FFFFFFu; return true;
    case D3DFMT_L8: argb = 0xFF000000u | (p[0] << 16) | (p[0] << 8) | p[0]; return true;
    case D3DFMT_A8L8: argb = ((uint32_t)p[1] << 24) | (p[0] << 16) | (p[0] << 8) | p[0]; return true;
    case D3DFMT_A4L4: { uint32_t l = expand(p[0] & 15, 4); argb = (expand(p[0] >> 4, 4) << 24) | (l << 16) | (l << 8) | l; return true; }
    default: return false;
  }
}

inline uint32_t shrink(uint32_t v8, int bits) { return (v8 * ((1u << bits) - 1) + 127) / 255; }

bool encode(D3DFORMAT f, uint32_t argb, uint8_t* p) {
  uint32_t a = argb >> 24, r = (argb >> 16) & 255, g = (argb >> 8) & 255, b = argb & 255, v;
  switch (f) {
    case D3DFMT_A8R8G8B8: memcpy(p, &argb, 4); return true;
    case D3DFMT_X8R8G8B8: v = argb | 0xFF000000u; memcpy(p, &v, 4); return true;
    case D3DFMT_R8G8B8: p[0] = (uint8_t)b; p[1] = (uint8_t)g; p[2] = (uint8_t)r; return true;
    case D3DFMT_R5G6B5: v = (shrink(r, 5) << 11) | (shrink(g, 6) << 5) | shrink(b, 5); p[0] = (uint8_t)v; p[1] = (uint8_t)(v >> 8); return true;
    case D3DFMT_X1R5G5B5: case D3DFMT_A1R5G5B5:
      v = ((f == D3DFMT_X1R5G5B5 || a >= 128) ? 0x8000u : 0) | (shrink(r, 5) << 10) | (shrink(g, 5) << 5) | shrink(b, 5);
      p[0] = (uint8_t)v; p[1] = (uint8_t)(v >> 8); return true;
    case D3DFMT_A4R4G4B4: case D3DFMT_X4R4G4B4:
      v = ((f == D3DFMT_X4R4G4B4 ? 15u : shrink(a, 4)) << 12) | (shrink(r, 4) << 8) | (shrink(g, 4) << 4) | shrink(b, 4);
      p[0] = (uint8_t)v; p[1] = (uint8_t)(v >> 8); return true;
    case D3DFMT_A8: p[0] = (uint8_t)a; return true;
    case D3DFMT_L8: p[0] = (uint8_t)((r * 77 + g * 150 + b * 29) >> 8); return true;
    case D3DFMT_A8L8: p[0] = (uint8_t)((r * 77 + g * 150 + b * 29) >> 8); p[1] = (uint8_t)a; return true;
    case D3DFMT_A4L4: p[0] = (uint8_t)((shrink(a, 4) << 4) | shrink((r * 77 + g * 150 + b * 29) >> 8, 4)); return true;
    default: return false;
  }
}

struct Locked { D3DSURFACE_DESC desc; D3DLOCKED_RECT lr; RECT rect; };
} // namespace

// Exposed for the unit test.
bool gzh_d3dx_decode(D3DFORMAT f, const uint8_t* p, uint32_t& argb) { return decode(f, p, argb); }
bool gzh_d3dx_encode(D3DFORMAT f, uint32_t argb, uint8_t* p) { return encode(f, argb, p); }

// Box/point resample between two locked rectangles of decodable formats.
static void resample(const uint8_t* src, int srcPitch, D3DFORMAT sf, int sw, int sh,
                     uint8_t* dst, int dstPitch, D3DFORMAT df, int dw, int dh, bool box) {
  int sb = info(sf).bytes, db = info(df).bytes;
  for (int y = 0; y < dh; ++y) {
    for (int x = 0; x < dw; ++x) {
      uint32_t out;
      if (!box || (sw == dw && sh == dh)) {
        int sx = x * sw / dw, sy = y * sh / dh;
        decode(sf, src + sy * srcPitch + sx * sb, out);
      } else {
        // average the source pixels that map onto this destination pixel
        int x0 = x * sw / dw, x1 = (x + 1) * sw / dw; if (x1 <= x0) x1 = x0 + 1;
        int y0 = y * sh / dh, y1 = (y + 1) * sh / dh; if (y1 <= y0) y1 = y0 + 1;
        uint32_t sum[4] = { 0, 0, 0, 0 }, n = 0;
        for (int yy = y0; yy < y1; ++yy) for (int xx = x0; xx < x1; ++xx) {
          uint32_t c; decode(sf, src + yy * srcPitch + xx * sb, c);
          sum[0] += c >> 24; sum[1] += (c >> 16) & 255; sum[2] += (c >> 8) & 255; sum[3] += c & 255; ++n;
        }
        out = ((sum[0] + n / 2) / n << 24) | ((sum[1] + n / 2) / n << 16) | ((sum[2] + n / 2) / n << 8) | ((sum[3] + n / 2) / n);
      }
      encode(df, out, dst + y * dstPitch + x * db);
    }
  }
}

HRESULT D3DXLoadSurfaceFromSurface(IDirect3DSurface8* dst, const PALETTEENTRY*, const RECT* dstRect,
                                   IDirect3DSurface8* src, const PALETTEENTRY*, const RECT* srcRect,
                                   DWORD filter, D3DCOLOR) {
  if (!dst || !src) return D3DERR_INVALIDCALL;
  Locked s, d;
  src->GetDesc(&s.desc); dst->GetDesc(&d.desc);
  s.rect = srcRect ? *srcRect : RECT{ 0, 0, (LONG)s.desc.Width, (LONG)s.desc.Height };
  d.rect = dstRect ? *dstRect : RECT{ 0, 0, (LONG)d.desc.Width, (LONG)d.desc.Height };
  int sw = s.rect.right - s.rect.left, sh = s.rect.bottom - s.rect.top;
  int dw = d.rect.right - d.rect.left, dh = d.rect.bottom - d.rect.top;
  FormatInfo si = info(s.desc.Format), di = info(d.desc.Format);
  bool sameCopy = s.desc.Format == d.desc.Format && sw == dw && sh == dh;
  if (!sameCopy && (si.bytes == 0 || di.bytes == 0)) {
    fprintf(stderr, "[gzh] D3DXLoadSurfaceFromSurface: conversion %d -> %d not supported\n", (int)s.desc.Format, (int)d.desc.Format);
    return E_NOTIMPL;
  }
  // Lock whole surfaces: block-compressed rectangles need block alignment anyway.
  if (FAILED(src->LockRect(&s.lr, NULL, D3DLOCK_READONLY))) return D3DERR_INVALIDCALL;
  if (FAILED(dst->LockRect(&d.lr, NULL, 0))) { src->UnlockRect(); return D3DERR_INVALIDCALL; }
  const uint8_t* sp = (const uint8_t*)s.lr.pBits;
  uint8_t* dp = (uint8_t*)d.lr.pBits;
  if (sameCopy) {
    if (si.block) {
      int bx0 = s.rect.left / 4, by0 = s.rect.top / 4, dbx0 = d.rect.left / 4, dby0 = d.rect.top / 4;
      int rows = (sh + 3) / 4, rowBytes = ((sw + 3) / 4) * si.blockBytes;
      for (int r = 0; r < rows; ++r)
        memcpy(dp + (dby0 + r) * d.lr.Pitch + dbx0 * si.blockBytes, sp + (by0 + r) * s.lr.Pitch + bx0 * si.blockBytes, rowBytes);
    } else {
      for (int r = 0; r < sh; ++r)
        memcpy(dp + (d.rect.top + r) * d.lr.Pitch + d.rect.left * di.bytes,
               sp + (s.rect.top + r) * s.lr.Pitch + s.rect.left * si.bytes, (size_t)sw * si.bytes);
    }
  } else {
    bool box = (filter & 0xFF) == D3DX_FILTER_BOX || (filter & 0xFF) == D3DX_FILTER_TRIANGLE || (filter & 0xFF) == D3DX_FILTER_LINEAR;
    resample(sp + s.rect.top * s.lr.Pitch + s.rect.left * si.bytes, s.lr.Pitch, s.desc.Format, sw, sh,
             dp + d.rect.top * d.lr.Pitch + d.rect.left * di.bytes, d.lr.Pitch, d.desc.Format, dw, dh, box);
  }
  dst->UnlockRect(); src->UnlockRect();
  return D3D_OK;
}

HRESULT D3DXFilterTexture(IDirect3DBaseTexture8* base, const PALETTEENTRY*, UINT srcLevel, DWORD filter) {
  if (!base) return D3DERR_INVALIDCALL;
  if (srcLevel == D3DX_DEFAULT) srcLevel = 0;
  if (filter == D3DX_DEFAULT) filter = D3DX_FILTER_BOX;
  if (base->GetType() != D3DRTYPE_TEXTURE) return D3D_OK;   // cube/volume mips: not needed by the game
  IDirect3DTexture8* tex = static_cast<IDirect3DTexture8*>(base);
  DWORD count = tex->GetLevelCount();
  D3DSURFACE_DESC desc; tex->GetLevelDesc(srcLevel, &desc);
  if (info(desc.Format).block) return D3D_OK;   // compressed textures ship with their mip chain
  for (DWORD level = srcLevel + 1; level < count; ++level) {
    IDirect3DSurface8 *upper = NULL, *lower = NULL;
    tex->GetSurfaceLevel(level - 1, &upper); tex->GetSurfaceLevel(level, &lower);
    HRESULT hr = (upper && lower) ? D3DXLoadSurfaceFromSurface(lower, NULL, NULL, upper, NULL, NULL, filter, 0) : D3DERR_INVALIDCALL;
    if (upper) upper->Release();
    if (lower) lower->Release();
    if (FAILED(hr)) return hr;
  }
  return D3D_OK;
}

// ---- shader assembly ----------------------------------------------------------------------
namespace {
struct VectorBuffer : ID3DXBuffer {
  std::vector<unsigned char> data;
  ULONG refs = 1;
  void* GetBufferPointer() override { return data.empty() ? NULL : data.data(); }
  DWORD GetBufferSize() override { return (DWORD)data.size(); }
  ULONG AddRef() override { return ++refs; }
  ULONG Release() override {
    ULONG r = --refs;
    if (r == 0) delete this;
    return r;
  }
};
LPD3DXBUFFER makeBuffer(const void* p, size_t n) {
  VectorBuffer* b = new VectorBuffer;
  b->data.assign((const unsigned char*)p, (const unsigned char*)p + n);
  return b;
}
HRESULT finishAssembly(const gzh_asm::Result& r, LPD3DXBUFFER* constants, LPD3DXBUFFER* code,
                       LPD3DXBUFFER* errors) {
  if (constants) *constants = NULL;
  if (code) *code = NULL;
  if (errors) *errors = NULL;
  if (!r.ok()) {
    fprintf(stderr, "D3DXAssembleShader: %s", r.errors.c_str());
    if (errors) *errors = makeBuffer(r.errors.c_str(), r.errors.size() + 1);
    return D3DERR_INVALIDCALL;
  }
  if (code) *code = makeBuffer(r.code.data(), r.code.size() * sizeof(uint32_t));
  if (constants && !r.constants.empty())
    *constants = makeBuffer(r.constants.data(), r.constants.size() * sizeof(uint32_t));
  return D3D_OK;
}
}  // namespace

HRESULT D3DXAssembleShader(const void* source, UINT length, DWORD, LPD3DXBUFFER* constants, LPD3DXBUFFER* code,
                           LPD3DXBUFFER* errors) {
  std::string text(source ? (const char*)source : "", source ? length : 0);
  return finishAssembly(gzh_asm::assemble(text, ""), constants, code, errors);
}
HRESULT D3DXAssembleShaderFromFile(const char* file, DWORD, LPD3DXBUFFER* constants, LPD3DXBUFFER* code,
                                   LPD3DXBUFFER* errors) {
  return finishAssembly(gzh_asm::assembleFile(file ? file : ""), constants, code, errors);
}
#endif
