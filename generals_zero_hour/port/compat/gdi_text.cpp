// GZH_PORT: FreeType implementation of gdi_text.h.
#ifndef _WIN32
#include "gdi_text.h"
#include <ft2build.h>
#include FT_FREETYPE_H
#include FT_SYNTHESIS_H
#include <cctype>
#include <cstdlib>
#include <cstring>
#include <string>
#include <vector>

namespace {
enum Kind { K_DC = 0x44430000, K_FONT = 0x464F4E54, K_BITMAP = 0x424D5000 };
struct Obj { Kind kind; };
struct Font : Obj { FT_Face face; int ascent, height, descent, aveWidth; bool synthBold; };
struct Bitmap : Obj { int width, height, stride; std::vector<uint8_t> bits; };
struct DC : Obj { Font* font = nullptr; Bitmap* bitmap = nullptr; COLORREF bk = 0, text = 0xFFFFFF; };

FT_Library library() {
  static FT_Library lib = nullptr;
  if (!lib && FT_Init_FreeType(&lib) != 0) lib = nullptr;
  return lib;
}

std::string lower(const char* s) { std::string r(s ? s : ""); for (auto& c : r) c = (char)tolower((unsigned char)c); return r; }

// Family name -> candidate file names. Liberation fonts share Arial/Times/Courier metrics.
std::vector<std::string> candidates(const std::string& family, bool bold) {
  std::vector<std::string> r;
  if (family.find("times") != std::string::npos)
    r.push_back(bold ? "LiberationSerif-Bold.ttf" : "LiberationSerif-Regular.ttf");
  else if (family.find("courier") != std::string::npos || family.find("mono") != std::string::npos)
    r.push_back(bold ? "LiberationMono-Bold.ttf" : "LiberationMono-Regular.ttf");
  r.push_back(bold ? "LiberationSans-Bold.ttf" : "LiberationSans-Regular.ttf");   // Arial and default
  r.push_back(bold ? "DejaVuSans-Bold.ttf" : "DejaVuSans.ttf");
  r.push_back("Roboto-Regular.ttf");                                             // Android system font
  return r;
}

std::vector<std::string> searchDirs() {
  std::vector<std::string> d;
  if (const char* e = getenv("GZH_FONT_DIR")) d.push_back(e);
  d.push_back("fonts");                    // next to the game data
  d.push_back("/usr/share/fonts/truetype/liberation2");
  d.push_back("/usr/share/fonts/truetype/liberation");
  d.push_back("/usr/share/fonts/truetype/dejavu");
  d.push_back("/system/fonts");            // Android
  return d;
}

FT_Face openFace(const char* family, bool bold, bool& gotBoldFile) {
  FT_Library lib = library();
  if (!lib) return nullptr;
  std::string fam = lower(family);
  for (const std::string& file : candidates(fam, bold))
    for (const std::string& dir : searchDirs()) {
      FT_Face face;
      if (FT_New_Face(lib, (dir + "/" + file).c_str(), 0, &face) == 0) {
        gotBoldFile = bold && file.find("Bold") != std::string::npos;
        return face;
      }
    }
  return nullptr;
}

template <class T> T* as(void* h, Kind k) { Obj* o = (Obj*)h; return (o && o->kind == k) ? (T*)o : nullptr; }

// Renders one glyph; returns its advance in pixels. 'draw' false only measures.
int glyph(Font* f, wchar_t ch, Bitmap* bmp, int penX, int top, COLORREF bk, COLORREF text, bool draw) {
  if (!f || !f->face) return 0;
  if (FT_Load_Char(f->face, (FT_ULong)ch, FT_LOAD_DEFAULT | FT_LOAD_TARGET_NORMAL) != 0) return 0;
  FT_GlyphSlot g = f->face->glyph;
  if (f->synthBold) FT_GlyphSlot_Embolden(g);
  int advance = (int)((g->advance.x + 32) >> 6);
  if (!draw || !bmp) return advance;
  if (FT_Render_Glyph(g, FT_RENDER_MODE_NORMAL) != 0) return advance;
  const FT_Bitmap& gb = g->bitmap;
  int baseline = top + f->ascent;
  for (unsigned row = 0; row < gb.rows; ++row) {
    int y = baseline - g->bitmap_top + (int)row;
    if (y < 0 || y >= bmp->height) continue;
    for (unsigned col = 0; col < gb.width; ++col) {
      int x = penX + g->bitmap_left + (int)col;
      if (x < 0 || x >= bmp->width) continue;
      unsigned a = gb.buffer[row * gb.pitch + col];
      if (!a) continue;
      uint8_t* p = &bmp->bits[y * bmp->stride + x * 3];
      // stored B, G, R like a Windows DIB; COLORREF is 0x00BBGGRR
      unsigned tc[3] = { (text >> 16) & 255, (text >> 8) & 255, text & 255 };
      for (int c = 0; c < 3; ++c) p[c] = (uint8_t)((p[c] * (255 - a) + tc[c] * a) / 255);
    }
  }
  return advance;
}
} // namespace

HDC GetDC(HWND) { static DC screen; screen.kind = K_DC; return &screen; }
int ReleaseDC(HWND, HDC) { return 1; }
HDC CreateCompatibleDC(HDC) { DC* d = new DC; d->kind = K_DC; return d; }
BOOL DeleteDC(HDC h) { DC* d = as<DC>(h, K_DC); if (!d || d == GetDC(0)) return FALSE; d->kind = (Kind)0; delete d; return TRUE; }

HFONT CreateFont(int height, int width, int, int, int weight, DWORD, DWORD, DWORD, DWORD, DWORD, DWORD, DWORD, DWORD,
                 const char* faceName) {
  bool bold = weight >= FW_BOLD, gotBold = false;
  FT_Face face = openFace(faceName, bold, gotBold);
  if (!face) return nullptr;
  int px = height < 0 ? -height : (height > 0 ? height : 16);   // negative = character (em) height
  // GDI's width is the average character width; FreeType's is the em width (about twice that).
  FT_Set_Pixel_Sizes(face, width > 0 ? (FT_UInt)(width * 2) : 0, (FT_UInt)px);
  Font* f = new Font;
  f->kind = K_FONT; f->face = face; f->synthBold = bold && !gotBold;
  f->ascent = (int)((face->size->metrics.ascender + 63) >> 6);
  f->descent = (int)((-face->size->metrics.descender + 63) >> 6);
  f->height = f->ascent + f->descent;
  f->aveWidth = (int)((face->size->metrics.max_advance + 63) >> 6) / 2;
  return f;
}

HBITMAP CreateDIBSection(HDC, const BITMAPINFO* info, UINT, void** bits, HANDLE, DWORD) {
  if (!info || info->bmiHeader.biBitCount != 24) { if (bits) *bits = nullptr; return nullptr; }
  Bitmap* b = new Bitmap;
  b->kind = K_BITMAP;
  b->width = info->bmiHeader.biWidth;
  b->height = info->bmiHeader.biHeight < 0 ? -info->bmiHeader.biHeight : info->bmiHeader.biHeight;   // top-down only
  b->stride = ((b->width * 3) + 3) & ~3;
  b->bits.assign((size_t)b->stride * b->height, 0);
  if (bits) *bits = b->bits.data();
  return b;
}

HGDIOBJ SelectObject(HDC h, HGDIOBJ obj) {
  DC* d = as<DC>(h, K_DC);
  if (!d || !obj) return nullptr;
  if (Font* f = as<Font>(obj, K_FONT)) { Font* old = d->font; d->font = f; return old; }
  if (Bitmap* b = as<Bitmap>(obj, K_BITMAP)) { Bitmap* old = d->bitmap; d->bitmap = b; return old; }
  return nullptr;
}

BOOL DeleteObject(HGDIOBJ obj) {
  if (Font* f = as<Font>(obj, K_FONT)) { FT_Done_Face(f->face); f->kind = (Kind)0; delete f; return TRUE; }
  if (Bitmap* b = as<Bitmap>(obj, K_BITMAP)) { b->kind = (Kind)0; delete b; return TRUE; }
  return FALSE;
}

COLORREF SetBkColor(HDC h, COLORREF c) { DC* d = as<DC>(h, K_DC); if (!d) return 0; COLORREF o = d->bk; d->bk = c; return o; }
COLORREF SetTextColor(HDC h, COLORREF c) { DC* d = as<DC>(h, K_DC); if (!d) return 0; COLORREF o = d->text; d->text = c; return o; }

BOOL GetTextMetrics(HDC h, TEXTMETRIC* tm) {
  DC* d = as<DC>(h, K_DC);
  if (!d || !d->font || !tm) return FALSE;
  memset(tm, 0, sizeof(*tm));
  tm->tmHeight = d->font->height; tm->tmAscent = d->font->ascent; tm->tmDescent = d->font->descent;
  tm->tmAveCharWidth = d->font->aveWidth; tm->tmMaxCharWidth = d->font->aveWidth * 2; tm->tmOverhang = 0;
  tm->tmWeight = FW_NORMAL;
  return TRUE;
}

BOOL ExtTextOutW(HDC h, int x, int y, UINT options, const RECT* rect, const wchar_t* text, UINT count, const int*) {
  DC* d = as<DC>(h, K_DC);
  if (!d || !d->bitmap) return FALSE;
  Bitmap* b = d->bitmap;
  if ((options & ETO_OPAQUE) && rect) {
    uint8_t bg[3] = { (uint8_t)((d->bk >> 16) & 255), (uint8_t)((d->bk >> 8) & 255), (uint8_t)(d->bk & 255) };
    for (int yy = rect->top < 0 ? 0 : rect->top; yy < rect->bottom && yy < b->height; ++yy)
      for (int xx = rect->left < 0 ? 0 : rect->left; xx < rect->right && xx < b->width; ++xx)
        memcpy(&b->bits[yy * b->stride + xx * 3], bg, 3);
  }
  int pen = x;
  for (UINT i = 0; i < count; ++i) pen += glyph(d->font, text[i], b, pen, y, d->bk, d->text, true);
  return TRUE;
}

BOOL GetTextExtentPoint32W(HDC h, const wchar_t* text, int count, SIZE* size) {
  DC* d = as<DC>(h, K_DC);
  if (!d || !d->font || !size) return FALSE;
  int w = 0;
  for (int i = 0; i < count; ++i) w += glyph(d->font, text[i], nullptr, 0, 0, 0, 0, false);
  size->cx = w; size->cy = d->font->height;
  return TRUE;
}
#endif
