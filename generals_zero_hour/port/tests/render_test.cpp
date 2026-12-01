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

	WW3D::Begin_Render(true, true, Vector3(0.10f, 0.20f, 0.40f));                  // dark blue background
	solid.Render();
	textured.Render();
	text.Render();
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

	img->Release(); bb->Release();
	REF_PTR_RELEASE(tex);
	delete assets;
	WW3D::Shutdown();
	SDL_DestroyWindow(win);
	SDL_Quit();
	return 0;
}
