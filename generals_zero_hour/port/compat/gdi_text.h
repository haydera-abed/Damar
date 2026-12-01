// GZH_PORT: the few GDI calls WW3D2's font code (render2dsentence.cpp) uses to rasterise
// glyphs into a 24-bit bitmap, implemented on FreeType. Font family names are mapped
// to font files (see gdi_text.cpp). Written for the port.
#pragma once
#ifndef _WIN32
#include "win32_compat.h"

typedef void* HFONT_;
#define FW_NORMAL 400
#define FW_BOLD 700
#define DEFAULT_CHARSET 1
#define OUT_DEFAULT_PRECIS 0
#define CLIP_DEFAULT_PRECIS 0
#define ANTIALIASED_QUALITY 4
#define VARIABLE_PITCH 2
#define DIB_RGB_COLORS 0
#define ETO_OPAQUE 0x0002

typedef struct tagTEXTMETRIC {
  LONG tmHeight, tmAscent, tmDescent, tmInternalLeading, tmExternalLeading, tmAveCharWidth, tmMaxCharWidth,
       tmWeight, tmOverhang, tmDigitizedAspectX, tmDigitizedAspectY;
  wchar_t tmFirstChar, tmLastChar, tmDefaultChar, tmBreakChar;
  BYTE tmItalic, tmUnderlined, tmStruckOut, tmPitchAndFamily, tmCharSet;
} TEXTMETRIC, *LPTEXTMETRIC;
typedef struct tagRGBQUAD { BYTE rgbBlue, rgbGreen, rgbRed, rgbReserved; } RGBQUAD;
typedef struct tagBITMAPINFO { BITMAPINFOHEADER bmiHeader; RGBQUAD bmiColors[1]; } BITMAPINFO, *PBITMAPINFO, *LPBITMAPINFO;

HDC GetDC(HWND);
int ReleaseDC(HWND, HDC);
HDC CreateCompatibleDC(HDC);
BOOL DeleteDC(HDC);
HFONT CreateFont(int height, int width, int escapement, int orientation, int weight, DWORD italic,
                 DWORD underline, DWORD strikeOut, DWORD charSet, DWORD outPrecision, DWORD clipPrecision,
                 DWORD quality, DWORD pitchAndFamily, const char* faceName);
HBITMAP CreateDIBSection(HDC, const BITMAPINFO* info, UINT usage, void** bits, HANDLE section, DWORD offset);
HGDIOBJ SelectObject(HDC, HGDIOBJ);
BOOL DeleteObject(HGDIOBJ);
COLORREF SetBkColor(HDC, COLORREF);
COLORREF SetTextColor(HDC, COLORREF);
BOOL GetTextMetrics(HDC, TEXTMETRIC*);
BOOL ExtTextOutW(HDC, int x, int y, UINT options, const RECT* rect, const wchar_t* text, UINT count, const int* dx);
BOOL GetTextExtentPoint32W(HDC, const wchar_t* text, int count, SIZE* size);
#define CreateFontA CreateFont
#define GetTextMetricsA GetTextMetrics
#endif
