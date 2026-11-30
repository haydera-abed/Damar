// GZH_PORT: the D3DX helper functions the renderer calls, written for this port
// (Microsoft's D3DX is closed source and Windows only). Only what the game uses
// is provided; declarations follow the game's call sites. Requires DXVK's D3D8.
#pragma once
#ifndef _WIN32
#include "d3dx8math.h"
#if defined(GZH_USE_DXVK)
#include <d3d8.h>

#define D3DX_DEFAULT ((UINT)-1)
#define D3DX_FILTER_NONE      (1 << 0)
#define D3DX_FILTER_POINT     (2 << 0)
#define D3DX_FILTER_LINEAR    (3 << 0)
#define D3DX_FILTER_TRIANGLE  (4 << 0)
#define D3DX_FILTER_BOX       (5 << 0)
#define D3DX_FILTER_DITHER    (1 << 19)
#define D3DXASM_DEBUG          (1 << 0)
#define D3DXASM_SKIPVALIDATION (1 << 1)

// Memory blob returned by the shader assembler.
struct ID3DXBuffer {
  virtual ~ID3DXBuffer() {}
  virtual void* GetBufferPointer() = 0;
  virtual DWORD GetBufferSize() = 0;
  virtual ULONG AddRef() = 0;
  virtual ULONG Release() = 0;
};
typedef ID3DXBuffer* LPD3DXBUFFER;

UINT D3DXGetFVFVertexSize(DWORD fvf);
HRESULT D3DXGetErrorStringA(HRESULT hr, char* buffer, UINT size);

HRESULT D3DXCreateTexture(IDirect3DDevice8* device, UINT width, UINT height, UINT mipLevels, DWORD usage,
                          D3DFORMAT format, D3DPOOL pool, IDirect3DTexture8** texture);
HRESULT D3DXCreateCubeTexture(IDirect3DDevice8* device, UINT size, UINT mipLevels, DWORD usage,
                              D3DFORMAT format, D3DPOOL pool, IDirect3DCubeTexture8** texture);
HRESULT D3DXCreateVolumeTexture(IDirect3DDevice8* device, UINT width, UINT height, UINT depth, UINT mipLevels,
                                DWORD usage, D3DFORMAT format, D3DPOOL pool, IDirect3DVolumeTexture8** texture);
HRESULT D3DXCreateTextureFromFileExA(IDirect3DDevice8* device, const char* file, UINT width, UINT height,
                                     UINT mipLevels, DWORD usage, D3DFORMAT format, D3DPOOL pool, DWORD filter,
                                     DWORD mipFilter, D3DCOLOR colorKey, void* srcInfo, PALETTEENTRY* palette,
                                     IDirect3DTexture8** texture);

// Copies (and converts / rescales) one surface region into another.
HRESULT D3DXLoadSurfaceFromSurface(IDirect3DSurface8* dst, const PALETTEENTRY* dstPalette, const RECT* dstRect,
                                   IDirect3DSurface8* src, const PALETTEENTRY* srcPalette, const RECT* srcRect,
                                   DWORD filter, D3DCOLOR colorKey);
HRESULT D3DXLoadSurfaceFromFileInMemory(IDirect3DSurface8* dst, const PALETTEENTRY* dstPalette, const RECT* dstRect,
                                        const void* data, UINT size, const RECT* srcRect, DWORD filter,
                                        D3DCOLOR colorKey, void* srcInfo);
// Regenerates mip levels below srcLevel from srcLevel.
HRESULT D3DXFilterTexture(IDirect3DBaseTexture8* texture, const PALETTEENTRY* palette, UINT srcLevel, DWORD filter);

// D3D8 vertex/pixel shader assembly. Not implemented yet: callers get an error and
// use their fixed-function paths.
HRESULT D3DXAssembleShader(const void* source, UINT length, DWORD flags, LPD3DXBUFFER* constants,
                           LPD3DXBUFFER* code, LPD3DXBUFFER* errors);
HRESULT D3DXAssembleShaderFromFile(const char* file, DWORD flags, LPD3DXBUFFER* constants,
                                   LPD3DXBUFFER* code, LPD3DXBUFFER* errors);
#define D3DXAssembleShaderFromFileA D3DXAssembleShaderFromFile
#define D3DXCreateTextureFromFileEx D3DXCreateTextureFromFileExA
#define D3DXGetErrorString D3DXGetErrorStringA
#endif // GZH_USE_DXVK
#endif
