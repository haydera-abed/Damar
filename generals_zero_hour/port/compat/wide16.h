// GZH_PORT: 16-bit wide-string helpers for platforms where wchar_t is 32-bit.
// The engine's WideChar is char16_t there; these overloads give it the same
// wcs*/swprintf vocabulary the original code uses with wchar_t on Windows.
#pragma once
#ifndef _WIN32
#include <cstddef>
#include <cstdarg>
#include <cwchar>
#include <cwctype>

size_t   wcslen(const char16_t* s);
char16_t* wcscpy(char16_t* d, const char16_t* s);
char16_t* wcsncpy(char16_t* d, const char16_t* s, size_t n);
char16_t* wcscat(char16_t* d, const char16_t* s);
char16_t* wcsncat(char16_t* d, const char16_t* s, size_t n);
int      wcscmp(const char16_t* a, const char16_t* b);
int      wcsncmp(const char16_t* a, const char16_t* b, size_t n);
int      wcscasecmp(const char16_t* a, const char16_t* b);
int      wcsncasecmp(const char16_t* a, const char16_t* b, size_t n);
const char16_t* wcschr(const char16_t* s, char16_t c);
char16_t*       wcschr(char16_t* s, char16_t c);
const char16_t* wcsrchr(const char16_t* s, char16_t c);
char16_t*       wcsrchr(char16_t* s, char16_t c);
const char16_t* wcsstr(const char16_t* h, const char16_t* n);
char16_t*       wcsstr(char16_t* h, const char16_t* n);
long     wcstol(const char16_t* s, char16_t** end, int base);
unsigned long wcstoul(const char16_t* s, char16_t** end, int base);
double   wcstod(const char16_t* s, char16_t** end);
size_t   wcsspn(const char16_t* s, const char16_t* accept);
size_t   wcscspn(const char16_t* s, const char16_t* reject);
int      _wtoi(const char16_t* s);
double   _wtof(const char16_t* s);

// printf family with MSVC wide semantics: %s/%c take WideChar strings/chars,
// %S/%hs/%C/%hc take narrow ones. Output is always NUL-terminated when n > 0.
int vswprintf(char16_t* buf, size_t n, const char16_t* fmt, va_list ap);
int swprintf(char16_t* buf, size_t n, const char16_t* fmt, ...);
// Pre-standard MSVC form without a size argument.
int swprintf(char16_t* buf, const char16_t* fmt, ...);
int vswprintf(char16_t* buf, const char16_t* fmt, va_list ap);

// fwprintf writing 16-bit units, as the Windows build does (replay files store
// player and map names this way). Returns the number of characters written.
#include <cstdio>
int fwprintf(FILE* f, const char16_t* fmt, ...);

// sscanf over 16-bit text; the game only scans ASCII (numbers, addresses).
int swscanf(const char16_t* str, const char16_t* fmt, ...);

// Win32 APIs that take WideChar text (see win32_compat.cpp).
typedef unsigned int UINT;
int MultiByteToWideChar(UINT cp, unsigned long flags, const char* src, int srclen, char16_t* dst, int dstlen);
int WideCharToMultiByte(UINT cp, unsigned long flags, const char16_t* src, int srclen, char* dst, int dstlen, const char* defchar, int* useddef);
#endif
