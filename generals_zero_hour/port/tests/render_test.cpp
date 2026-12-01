// GZH_PORT: render smoke test. Drives the game's own renderer (WW3D2) through DXVK:
// clears the screen, draws a solid quad, a procedurally generated texture and a line
// of text rasterised by FreeType, then reads the back buffer back and writes it to a
// BMP file. No game data is needed. Written for the port.
//   usage: gzh_render_test <output.bmp>
#include "win32_compat.h"
#include <SDL.h>
#include <cstdio>
#include <vector>
#include "ww3d.h"
#include "dx8wrapper.h"
#include "assetmgr.h"
#include "render2d.h"
#include "render2dsentence.h"
#include "texture.h"
#include "rect.h"
#include "Common/GameMemory.h"
#include "d3dx8.h"

static bool writeBmp(const char* path, int w, int h, const std::vector<uint32_t>& px) {
	FILE* f = fopen(path, "wb");
	if (!f) return false;
	BITMAPFILEHEADER fh = {}; BITMAPINFOHEADER ih = {};
	fh.bfType = 0x4D42; fh.bfOffBits = sizeof fh + sizeof ih; fh.bfSize = fh.bfOffBits + w * h * 4;
	ih.biSize = sizeof ih; ih.biWidth = w; ih.biHeight = -h; ih.biPlanes = 1; ih.biBitCount = 32; ih.biCompression = BI_RGB;
	fwrite(&fh, sizeof fh, 1, f); fwrite(&ih, sizeof ih, 1, f); fwrite(px.data(), 4, px.size(), f);
	fclose(f);
	return true;
}

int main(int argc, char** argv) {
	const char* out = argc > 1 ? argv[1] : "render_test.bmp";
	const int W = 640, H = 480;
	initMemoryManager();	// W3D objects come from the engine's memory pools
	SDL_setenv("DXVK_WSI_DRIVER", "SDL2", 0);
	if (SDL_Init(SDL_INIT_VIDEO) != 0) { printf("SDL_Init: %s\n", SDL_GetError()); return 1; }
	SDL_Window* win = SDL_CreateWindow("gzh render test", 0, 0, W, H, SDL_WINDOW_VULKAN);
	if (!win) { printf("window: %s\n", SDL_GetError()); return 1; }

	if (WW3D::Init(win) != WW3D_ERROR_OK) { puts("WW3D::Init failed"); return 1; }
	if (WW3D::Set_Render_Device(0, W, H, 32, 1, false) != WW3D_ERROR_OK) { puts("Set_Render_Device failed"); return 1; }
	WW3DAssetManager* assets = new WW3DAssetManager;
	IDirect3DDevice8* dev = DX8Wrapper::_Get_D3D_Device8();
	printf("device %p\n", (void*)dev);

	// 64x64 checkerboard texture, generated here
	IDirect3DTexture8* d3dtex = NULL;
	if (FAILED(dev->CreateTexture(64, 64, 1, 0, D3DFMT_A8R8G8B8, D3DPOOL_MANAGED, &d3dtex))) { puts("CreateTexture failed"); return 1; }
	D3DLOCKED_RECT lr;
	d3dtex->LockRect(0, &lr, NULL, 0);
	for (int y = 0; y < 64; ++y)
		for (int x = 0; x < 64; ++x)
			((uint32_t*)((uint8_t*)lr.pBits + y * lr.Pitch))[x] = ((x / 8 + y / 8) & 1) ? 0xFFFFFFFFu : 0xFF00A000u;
	d3dtex->UnlockRect(0);
	TextureClass* tex = new TextureClass(d3dtex);

	Render2DClass solid, textured;
	solid.Set_Coordinate_Range(RectClass(0, 0, (float)W, (float)H));
	textured.Set_Coordinate_Range(RectClass(0, 0, (float)W, (float)H));
	textured.Set_Texture(tex);
	solid.Add_Quad(RectClass(40, 40, 240, 240), 0xFFFF0000u);                         // red square
	textured.Add_Quad(RectClass(300, 40, 556, 296), RectClass(0, 0, 1, 1));         // checkerboard

	Render2DSentenceClass text;
	FontCharsClass* font = assets->Get_FontChars("Arial", 24, true);
	text.Set_Font(font);
	text.Set_Location(Vector2(40, 360));
	text.Build_Sentence(L"Generals Zero Hour - port render test", NULL, NULL);
	text.Draw_Sentence(0xFFFFFF00u);                                                  // yellow text

	// Programmable pipeline: vs.1.1 + ps.1.1 assembled at run time (compat/d3dx8_asm.cpp),
	// the same path the game's water uses.
	const char* vsText =
		"vs.1.1\n"
		"mad oPos, v0, c0, c1   ; pixels -> clip space\n"
		"mov oD0, v1\n"
		"mov oT0, v2\n";
	const char* psText =
		"ps.1.1\n"
		"def c0, 0.0, 0.0, 0.5, 1.0\n"
		"tex t0\n"
		"mul r1, t0, v0          ; texture * vertex colour\n"
		"mul_x2 r1, r1, c1       ; c1 = 0.5 -> unchanged\n"
		"add r0.rgb, r1, c0      ; + blue\n"
		"+mov r0.a, c0.a\n";
	DWORD decl[] = { D3DVSD_STREAM(0), D3DVSD_REG(0, D3DVSDT_FLOAT3), D3DVSD_REG(1, D3DVSDT_D3DCOLOR),
	                 D3DVSD_REG(2, D3DVSDT_FLOAT2), D3DVSD_END() };
	DWORD vsHandle = 0, psHandle = 0;
	LPD3DXBUFFER code = NULL;
	HRESULT shr = D3DXAssembleShader(vsText, (UINT)strlen(vsText), 0, NULL, &code, NULL);
	if (SUCCEEDED(shr)) { shr = dev->CreateVertexShader(decl, (DWORD*)code->GetBufferPointer(), &vsHandle, 0); code->Release(); }
	printf("vertex shader hr=0x%08x\n", (unsigned)shr);
	shr = D3DXAssembleShader(psText, (UINT)strlen(psText), 0, NULL, &code, NULL);
	if (SUCCEEDED(shr)) { shr = dev->CreatePixelShader((DWORD*)code->GetBufferPointer(), &psHandle); code->Release(); }
	printf("pixel shader hr=0x%08x\n", (unsigned)shr);
	struct ShaderVertex { float x, y, z; DWORD color; float u, v; };
	const float qx0 = 40, qy0 = 260, qx1 = 240, qy1 = 336;
	ShaderVertex quad[4] = {
		{ qx0, qy0, 0, 0xFFFF8000u, 0, 0 },                       { qx1, qy0, 0, 0xFFFF8000u, (qx1 - qx0) / 64, 0 },
		{ qx0, qy1, 0, 0xFFFF8000u, 0, (qy1 - qy0) / 64 },        { qx1, qy1, 0, 0xFFFF8000u, (qx1 - qx0) / 64, (qy1 - qy0) / 64 } };
	float vsConst[8] = { 2.0f / W, -2.0f / H, 0, 0,   -1, 1, 0, 1 };
	float psConst[4] = { 0.5f, 0.5f, 0.5f, 0.5f };

	WW3D::Begin_Render(true, true, Vector3(0.10f, 0.20f, 0.40f));                  // dark blue background
	solid.Render();
	textured.Render();
	text.Render();
	if (vsHandle && psHandle) {
		dev->SetRenderState(D3DRS_ZENABLE, FALSE);
		dev->SetRenderState(D3DRS_CULLMODE, D3DCULL_NONE);
		dev->SetRenderState(D3DRS_ALPHABLENDENABLE, FALSE);
		dev->SetRenderState(D3DRS_ALPHATESTENABLE, FALSE);
		dev->SetTexture(0, d3dtex);
		dev->SetTextureStageState(0, D3DTSS_ADDRESSU, D3DTADDRESS_WRAP);
		dev->SetTextureStageState(0, D3DTSS_ADDRESSV, D3DTADDRESS_WRAP);
		dev->SetTextureStageState(0, D3DTSS_MINFILTER, D3DTEXF_POINT);
		dev->SetTextureStageState(0, D3DTSS_MAGFILTER, D3DTEXF_POINT);
		dev->SetTextureStageState(0, D3DTSS_TEXTURETRANSFORMFLAGS, D3DTTFF_DISABLE);
		dev->SetVertexShaderConstant(0, vsConst, 2);
		dev->SetPixelShaderConstant(1, psConst, 1);
		dev->SetVertexShader(vsHandle);
		dev->SetPixelShader(psHandle);
		dev->DrawPrimitiveUP(D3DPT_TRIANGLESTRIP, 2, quad, sizeof(ShaderVertex));
		dev->SetPixelShader(0);
	}
	WW3D::End_Render(false);

	// read the back buffer back
	IDirect3DSurface8 *bb = NULL, *img = NULL;
	dev->GetBackBuffer(0, D3DBACKBUFFER_TYPE_MONO, &bb);
	D3DSURFACE_DESC desc; bb->GetDesc(&desc);
	dev->CreateImageSurface(desc.Width, desc.Height, desc.Format, &img);
	HRESULT hr = dev->CopyRects(bb, NULL, 0, img, NULL);
	std::vector<uint32_t> px(desc.Width * desc.Height);
	img->LockRect(&lr, NULL, D3DLOCK_READONLY);
	for (UINT y = 0; y < desc.Height; ++y)
		memcpy(&px[y * desc.Width], (uint8_t*)lr.pBits + y * lr.Pitch, desc.Width * 4);
	img->UnlockRect();
	printf("back buffer %ux%u format %d copy hr=0x%08x\n", desc.Width, desc.Height, (int)desc.Format, (unsigned)hr);
	writeBmp(out, desc.Width, desc.Height, px);
	auto at = [&](int x, int y) { return px[y * desc.Width + x] & 0xFFFFFF; };
	printf("pixel background=%06x red=%06x checker=%06x/%06x\n", at(5, 5), at(140, 140), at(310, 50), at(310 + 32, 50));
	// Shader quad: white texel -> (1, .5, 0) + (0, 0, .5) = ff8080; green 00a000 -> 005080.
	printf("pixel shader-quad white=%06x green=%06x\n", at(52, 264), at(44, 264));

	img->Release(); bb->Release();
	// Extra arguments: shader source files to assemble and hand to DXVK (the game's .nvp/.nvv/.vsh/.psh).
	int shaderFailures = 0;
	for (int i = 2; i < argc; ++i) {
		LPD3DXBUFFER c = NULL, errs = NULL;
		HRESULT r = D3DXAssembleShaderFromFile(argv[i], 0, NULL, &c, &errs);
		DWORD handle = 0;
		bool isPixel = false;
		if (SUCCEEDED(r)) {
			const DWORD* tokens = (const DWORD*)c->GetBufferPointer();
			isPixel = (tokens[0] & 0xFFFF0000u) == 0xFFFF0000u;
			// Generic declaration: seven float4 inputs, enough for every vertex shader in the game.
			DWORD anyDecl[] = { D3DVSD_STREAM(0), D3DVSD_REG(0, D3DVSDT_FLOAT4), D3DVSD_REG(1, D3DVSDT_FLOAT4),
			                    D3DVSD_REG(2, D3DVSDT_FLOAT4), D3DVSD_REG(3, D3DVSDT_FLOAT4), D3DVSD_REG(4, D3DVSDT_FLOAT4),
			                    D3DVSD_REG(5, D3DVSDT_FLOAT4), D3DVSD_REG(6, D3DVSDT_FLOAT4), D3DVSD_END() };
			r = isPixel ? dev->CreatePixelShader(tokens, &handle) : dev->CreateVertexShader(anyDecl, tokens, &handle, 0);
			c->Release();
			if (SUCCEEDED(r)) { if (isPixel) dev->DeletePixelShader(handle); else dev->DeleteVertexShader(handle); }
		}
		if (errs) errs->Release();
		if (FAILED(r)) ++shaderFailures;
		printf("shader %s: %s\n", argv[i], SUCCEEDED(r) ? "ok" : "FAILED");
	}
	if (argc > 2) printf("shaders: %d of %d created\n", argc - 2 - shaderFailures, argc - 2);
	if (vsHandle) dev->DeleteVertexShader(vsHandle);
	if (psHandle) dev->DeletePixelShader(psHandle);
	REF_PTR_RELEASE(tex);
	delete assets;
	WW3D::Shutdown();
	SDL_DestroyWindow(win);
	SDL_Quit();
	return 0;
}
