#ifndef _WIN32
#include "wide16.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <climits>
#include <string>
#include <cstdint>

size_t wcslen(const char16_t* s) { size_t n = 0; while (s[n]) ++n; return n; }
char16_t* wcscpy(char16_t* d, const char16_t* s) { char16_t* r = d; while ((*d++ = *s++)) {} return r; }
char16_t* wcsncpy(char16_t* d, const char16_t* s, size_t n) { size_t i = 0; for (; i < n && s[i]; ++i) d[i] = s[i]; for (; i < n; ++i) d[i] = 0; return d; }
char16_t* wcscat(char16_t* d, const char16_t* s) { wcscpy(d + wcslen(d), s); return d; }
char16_t* wcsncat(char16_t* d, const char16_t* s, size_t n) { char16_t* p = d + wcslen(d); size_t i = 0; for (; i < n && s[i]; ++i) p[i] = s[i]; p[i] = 0; return d; }
int wcscmp(const char16_t* a, const char16_t* b) { while (*a && *a == *b) { ++a; ++b; } return (int)*a - (int)*b; }
int wcsncmp(const char16_t* a, const char16_t* b, size_t n) { for (; n; --n, ++a, ++b) { if (*a != *b || !*a) return (int)*a - (int)*b; } return 0; }
static char16_t lower16(char16_t c) { return (char16_t)towlower((wint_t)c); }
int wcscasecmp(const char16_t* a, const char16_t* b) { while (*a && lower16(*a) == lower16(*b)) { ++a; ++b; } return (int)lower16(*a) - (int)lower16(*b); }
int wcsncasecmp(const char16_t* a, const char16_t* b, size_t n) { for (; n; --n, ++a, ++b) { if (lower16(*a) != lower16(*b) || !*a) return (int)lower16(*a) - (int)lower16(*b); } return 0; }
const char16_t* wcschr(const char16_t* s, char16_t c) { for (;; ++s) { if (*s == c) return s; if (!*s) return 0; } }
char16_t* wcschr(char16_t* s, char16_t c) { return const_cast<char16_t*>(wcschr((const char16_t*)s, c)); }
const char16_t* wcsrchr(const char16_t* s, char16_t c) { const char16_t* r = 0; for (;; ++s) { if (*s == c) r = s; if (!*s) return r; } }
char16_t* wcsrchr(char16_t* s, char16_t c) { return const_cast<char16_t*>(wcsrchr((const char16_t*)s, c)); }
const char16_t* wcsstr(const char16_t* h, const char16_t* n) {
  if (!*n) return h; size_t ln = wcslen(n);
  for (; *h; ++h) if (*h == *n && wcsncmp(h, n, ln) == 0) return h;
  return 0;
}
char16_t* wcsstr(char16_t* h, const char16_t* n) { return const_cast<char16_t*>(wcsstr((const char16_t*)h, n)); }

// Numbers are ASCII, so narrowing for strtol & co. is exact.
static std::string narrow(const char16_t* s) { std::string r; for (; *s; ++s) r += (*s < 0x80) ? (char)*s : '\x7f'; return r; }
long wcstol(const char16_t* s, char16_t** end, int base) { std::string n = narrow(s); char* e; long v = strtol(n.c_str(), &e, base); if (end) *end = const_cast<char16_t*>(s) + (e - n.c_str()); return v; }
unsigned long wcstoul(const char16_t* s, char16_t** end, int base) { std::string n = narrow(s); char* e; unsigned long v = strtoul(n.c_str(), &e, base); if (end) *end = const_cast<char16_t*>(s) + (e - n.c_str()); return v; }
double wcstod(const char16_t* s, char16_t** end) { std::string n = narrow(s); char* e; double v = strtod(n.c_str(), &e); if (end) *end = const_cast<char16_t*>(s) + (e - n.c_str()); return v; }
size_t wcsspn(const char16_t* s, const char16_t* a) { size_t n = 0; while (s[n] && wcschr(a, s[n])) ++n; return n; }
size_t wcscspn(const char16_t* s, const char16_t* r) { size_t n = 0; while (s[n] && !wcschr(r, s[n])) ++n; return n; }

// UTF-8 <-> UTF-16 for CP_UTF8 (65001); every other code page is treated as Latin-1,
// which matches the ANSI text the game itself writes.
int MultiByteToWideChar(UINT cp, unsigned long, const char* src, int srclen, char16_t* dst, int dstlen) {
  size_t len = srclen < 0 ? strlen(src) + 1 : (size_t)srclen;
  std::u16string out;
  for (size_t i = 0; i < len;) {
    unsigned char c = (unsigned char)src[i];
    if (cp != 65001 || c < 0x80) { out += (char16_t)c; ++i; continue; }
    int extra = c >= 0xF0 ? 3 : c >= 0xE0 ? 2 : c >= 0xC0 ? 1 : 0;
    uint32_t cpnt = extra == 3 ? (c & 7) : extra == 2 ? (c & 15) : (c & 31);
    if (!extra || i + extra >= len) { out += u'?'; ++i; continue; }  // stray or truncated sequence
    bool ok = true;
    for (int k = 1; k <= extra; ++k) { unsigned char cc = (unsigned char)src[i + k]; if ((cc & 0xC0) != 0x80) { ok = false; break; } cpnt = (cpnt << 6) | (cc & 0x3F); }
    if (!ok) { out += u'?'; ++i; continue; }
    i += extra + 1;
    if (cpnt >= 0x10000) { cpnt -= 0x10000; out += (char16_t)(0xD800 + (cpnt >> 10)); out += (char16_t)(0xDC00 + (cpnt & 0x3FF)); }
    else out += (char16_t)cpnt;
  }
  if (dstlen == 0) return (int)out.size();
  int n = (int)out.size() < dstlen ? (int)out.size() : dstlen;
  memcpy(dst, out.data(), n * sizeof(char16_t)); return n;
}
int WideCharToMultiByte(UINT cp, unsigned long, const char16_t* src, int srclen, char* dst, int dstlen, const char* def, int* used) {
  size_t len = srclen < 0 ? wcslen(src) + 1 : (size_t)srclen;
  std::string out; if (used) *used = 0;
  for (size_t i = 0; i < len; ++i) {
    uint32_t c = src[i];
    if (cp != 65001) { if (c > 0xFF) { out += def ? *def : '?'; if (used) *used = 1; } else out += (char)c; continue; }
    if (c >= 0xD800 && c < 0xDC00 && i + 1 < len) { c = 0x10000 + ((c - 0xD800) << 10) + (src[i + 1] - 0xDC00); ++i; }
    if (c < 0x80) out += (char)c;
    else if (c < 0x800) { out += (char)(0xC0 | (c >> 6)); out += (char)(0x80 | (c & 0x3F)); }
    else if (c < 0x10000) { out += (char)(0xE0 | (c >> 12)); out += (char)(0x80 | ((c >> 6) & 0x3F)); out += (char)(0x80 | (c & 0x3F)); }
    else { out += (char)(0xF0 | (c >> 18)); out += (char)(0x80 | ((c >> 12) & 0x3F)); out += (char)(0x80 | ((c >> 6) & 0x3F)); out += (char)(0x80 | (c & 0x3F)); }
  }
  if (dstlen == 0) return (int)out.size();
  int n = (int)out.size() < dstlen ? (int)out.size() : dstlen;
  memcpy(dst, out.data(), n); return n;
}
int fwprintf(FILE* f, const char16_t* fmt, ...) {
  va_list ap, ap2; va_start(ap, fmt); va_copy(ap2, ap);
  int n = vswprintf((char16_t*)0, 0, fmt, ap); va_end(ap);
  std::u16string buf((size_t)n + 1, u'\0');
  vswprintf(&buf[0], buf.size(), fmt, ap2); va_end(ap2);
  for (int i = 0; i < n; ++i) { unsigned c = buf[i]; fputc((int)(c & 0xFF), f); fputc((int)(c >> 8), f); }  // UTF-16LE
  return n;
}
int swscanf(const char16_t* str, const char16_t* fmt, ...) {
  // Narrow both strings (non-ASCII becomes 0x7f, which never matches a numeric
  // conversion) and defer to vsscanf. %s/%c targets would be narrow buffers; the
  // game does not use them with this function.
  std::string s = narrow(str), f = narrow(fmt);
  va_list ap; va_start(ap, fmt); int r = vsscanf(s.c_str(), f.c_str(), ap); va_end(ap); return r;
}
int _wtoi(const char16_t* s) { return (int)wcstol(s, 0, 10); }
double _wtof(const char16_t* s) { return wcstod(s, 0); }

// ---- printf ---------------------------------------------------------------
static void pad_append(std::u16string& out, const std::u16string& s, int width, int prec, bool left) {
  std::u16string v = (prec >= 0 && (size_t)prec < s.size()) ? s.substr(0, prec) : s;
  if (width > 0 && (size_t)width > v.size()) {
    std::u16string pad(width - v.size(), u' ');
    out += left ? v + pad : pad + v;
  } else out += v;
}

int vswprintf(char16_t* buf, size_t n, const char16_t* fmt, va_list ap) {
  std::u16string out;
  for (const char16_t* p = fmt; *p; ++p) {
    if (*p != u'%') { out += *p; continue; }
    ++p;
    if (*p == u'%') { out += u'%'; continue; }
    std::string spec = "%";
    bool left = false;
    while (*p == u'-' || *p == u'+' || *p == u' ' || *p == u'#' || *p == u'0') { if (*p == u'-') left = true; spec += (char)*p++; }
    int width = -1, prec = -1;
    if (*p == u'*') { width = va_arg(ap, int); if (width < 0) { left = true; width = -width; } spec += std::to_string(width); ++p; }
    else { if (*p >= u'0' && *p <= u'9') width = 0; while (*p >= u'0' && *p <= u'9') { width = width * 10 + (*p - u'0'); spec += (char)*p++; } }
    if (*p == u'.') {
      spec += '.'; ++p; prec = 0;
      if (*p == u'*') { prec = va_arg(ap, int); spec += std::to_string(prec); ++p; }
      else while (*p >= u'0' && *p <= u'9') { prec = prec * 10 + (*p - u'0'); spec += (char)*p++; }
    }
    // length modifiers (incl. MSVC I64/I32)
    enum { L_NONE, L_HH, L_H, L_L, L_LL, L_BIGL, L_Z } len = L_NONE;
    for (;;) {
      if (*p == u'h') { len = (len == L_H) ? L_HH : L_H; ++p; }
      else if (*p == u'l') { len = (len == L_L) ? L_LL : L_L; ++p; }
      else if (*p == u'L') { len = L_BIGL; ++p; }
      else if (*p == u'w') { len = L_L; ++p; }   // MSVC: %ws / %wc = wide
      else if (*p == u'z' || *p == u'j' || *p == u't') { len = L_Z; ++p; }
      else if (*p == u'I' && p[1] == u'6' && p[2] == u'4') { len = L_LL; p += 3; }
      else if (*p == u'I' && p[1] == u'3' && p[2] == u'2') { len = L_NONE; p += 3; }
      else break;
    }
    char16_t conv = *p;
    if (!conv) break;
    char tmp[512];
    switch (conv) {
      case u's': case u'S': {
        bool wide = (conv == u's') ? (len != L_H) : (len == L_L);
        std::u16string s;
        if (wide) { const char16_t* a = va_arg(ap, const char16_t*); s = a ? a : u"(null)"; }
        else { const char* a = va_arg(ap, const char*); if (!a) a = "(null)"; for (; *a; ++a) s += (char16_t)(unsigned char)*a; }
        pad_append(out, s, width, prec, left);
        break;
      }
      case u'c': case u'C': {
        int c = va_arg(ap, int);
        bool wide = (conv == u'c') ? (len != L_H) : (len == L_L);
        pad_append(out, std::u16string(1, wide ? (char16_t)c : (char16_t)(unsigned char)c), width, -1, left);
        break;
      }
      case u'd': case u'i': case u'u': case u'x': case u'X': case u'o': {
        const char* lm = len == L_LL ? "ll" : len == L_L ? "l" : len == L_Z ? "z" : len == L_H ? "h" : len == L_HH ? "hh" : "";
        std::string f = spec + lm + (char)conv;
        if (len == L_LL) snprintf(tmp, sizeof tmp, f.c_str(), va_arg(ap, long long));
        else if (len == L_L) snprintf(tmp, sizeof tmp, f.c_str(), va_arg(ap, long));
        else if (len == L_Z) snprintf(tmp, sizeof tmp, f.c_str(), va_arg(ap, size_t));
        else snprintf(tmp, sizeof tmp, f.c_str(), va_arg(ap, int));
        for (char* q = tmp; *q; ++q) out += (char16_t)*q;
        break;
      }
      case u'f': case u'F': case u'e': case u'E': case u'g': case u'G': case u'a': case u'A': {
        std::string f = spec + (len == L_BIGL ? "L" : "") + (char)conv;
        if (len == L_BIGL) snprintf(tmp, sizeof tmp, f.c_str(), va_arg(ap, long double));
        else snprintf(tmp, sizeof tmp, f.c_str(), va_arg(ap, double));
        for (char* q = tmp; *q; ++q) out += (char16_t)*q;
        break;
      }
      case u'p': {
        snprintf(tmp, sizeof tmp, (spec + "p").c_str(), va_arg(ap, void*));
        for (char* q = tmp; *q; ++q) out += (char16_t)*q;
        break;
      }
      case u'n': { int* q = va_arg(ap, int*); if (q) *q = (int)out.size(); break; }
      default: out += u'%'; out += conv; break;
    }
  }
  if (n == 0) return (int)out.size();
  size_t k = out.size() < n - 1 ? out.size() : n - 1;
  memcpy(buf, out.data(), k * sizeof(char16_t)); buf[k] = 0;
  return out.size() < n ? (int)out.size() : -1;   // MSVC returns -1 on truncation
}
int swprintf(char16_t* buf, size_t n, const char16_t* fmt, ...) { va_list ap; va_start(ap, fmt); int r = vswprintf(buf, n, fmt, ap); va_end(ap); return r; }
int vswprintf(char16_t* buf, const char16_t* fmt, va_list ap) { return vswprintf(buf, (size_t)INT_MAX, fmt, ap); }
int swprintf(char16_t* buf, const char16_t* fmt, ...) { va_list ap; va_start(ap, fmt); int r = vswprintf(buf, (size_t)INT_MAX, fmt, ap); va_end(ap); return r; }
#endif
