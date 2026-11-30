// Minimal Win32/MSVC compatibility layer for building Generals Zero Hour with
// GCC/Clang on Linux and Android. Grows as the port progresses; anything that
// really needs the OS should move to a proper platform layer (SDL) instead.
#pragma once
#ifndef _WIN32

#include <cstddef>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <cstdarg>
#include <cctype>
#include <cwchar>
#include <cmath>
#include <climits>
#include <cfloat>
#include <ctime>
#include <new>
#include <strings.h>
#include <unistd.h>
#include <sys/stat.h>
#include <sys/types.h>

// ---- calling conventions / keywords ---------------------------------------
#define __cdecl
#define __stdcall
#define __fastcall
#define _cdecl
#define _stdcall
#define WINAPI
#define APIENTRY
#define CALLBACK
#define PASCAL
#define FAR
#define NEAR
#define far
#define near
#define __declspec(x)
#define __forceinline inline __attribute__((always_inline))
#define _inline inline
#define __int8  char
#define __int16 short
#define __int32 int
#define __int64 long long
#define IN
#define OUT
#define OPTIONAL
#define CONST const

// ---- basic types ----------------------------------------------------------
typedef int            BOOL;
typedef unsigned char  BYTE;
typedef unsigned short WORD;
typedef uint32_t       DWORD;
typedef int32_t        LONG;
typedef uint32_t       ULONG;
typedef uint32_t       UINT;
typedef int            INT;
typedef short          SHORT;
typedef unsigned short USHORT;
typedef char           CHAR;
typedef unsigned char  UCHAR;
typedef float          FLOAT;
typedef double         DOUBLE;
typedef wchar_t        WCHAR;
typedef char           TCHAR;
typedef void           VOID;
typedef void*          PVOID;
typedef void*          LPVOID;
typedef const void*    LPCVOID;
typedef char*          LPSTR;
typedef const char*    LPCSTR;
typedef char*          LPTSTR;
typedef const char*    LPCTSTR;
typedef wchar_t*       LPWSTR;
typedef const wchar_t* LPCWSTR;
typedef BYTE*          LPBYTE;
typedef DWORD*         LPDWORD;
typedef LONG*          LPLONG;
typedef BOOL*          LPBOOL;
typedef WORD*          LPWORD;
typedef int64_t        LONGLONG;
typedef uint64_t       ULONGLONG;
typedef uint64_t       DWORDLONG;
typedef intptr_t       INT_PTR;
typedef uintptr_t      UINT_PTR;
typedef intptr_t       LONG_PTR;
typedef uintptr_t      ULONG_PTR;
typedef uintptr_t      DWORD_PTR;
typedef intptr_t       LPARAM;
typedef uintptr_t      WPARAM;
typedef intptr_t       LRESULT;
typedef long           HRESULT;
typedef DWORD          COLORREF;
typedef void*          HANDLE;
typedef HANDLE*        LPHANDLE;
typedef void*          HWND;
typedef void*          HINSTANCE;
typedef void*          HMODULE;
typedef void*          HDC;
typedef void*          HBITMAP;
typedef void*          HFONT;
typedef void*          HICON;
typedef void*          HCURSOR;
typedef void*          HBRUSH;
typedef void*          HMENU;
typedef void*          HKEY;
typedef void*          HGLOBAL;
typedef void*          HPALETTE;
typedef void*          HRGN;
typedef void*          HGDIOBJ;
typedef void*          HMONITOR;
typedef HKEY*          PHKEY;
typedef int (*FARPROC)();

typedef union _LARGE_INTEGER {
  struct { DWORD LowPart; LONG HighPart; };
  struct { DWORD LowPart; LONG HighPart; } u;
  LONGLONG QuadPart;
} LARGE_INTEGER, *PLARGE_INTEGER;

typedef struct tagPOINT { LONG x, y; } POINT, *LPPOINT;
typedef struct tagSIZE  { LONG cx, cy; } SIZE, *LPSIZE;
typedef struct tagRECT  { LONG left, top, right, bottom; } RECT, *LPRECT;
typedef const RECT* LPCRECT;
typedef struct _GUID { uint32_t Data1; uint16_t Data2, Data3; uint8_t Data4[8]; } GUID, IID, CLSID;
typedef const GUID& REFGUID;
typedef const IID&  REFIID;
typedef const CLSID& REFCLSID;
typedef struct _FILETIME { DWORD dwLowDateTime, dwHighDateTime; } FILETIME, *LPFILETIME;
typedef struct _SYSTEMTIME {
  WORD wYear, wMonth, wDayOfWeek, wDay, wHour, wMinute, wSecond, wMilliseconds;
} SYSTEMTIME, *LPSYSTEMTIME;

#ifndef TRUE
#define TRUE 1
#define FALSE 0
#endif
#define MAX_PATH 260
#define _MAX_PATH 260
#define _MAX_DRIVE 3
#define _MAX_DIR 256
#define _MAX_FNAME 256
#define _MAX_EXT 256
#define INVALID_HANDLE_VALUE ((HANDLE)(intptr_t)-1)
#define S_OK ((HRESULT)0)
#define S_FALSE ((HRESULT)1)
#define E_FAIL ((HRESULT)0x80004005L)
#define E_OUTOFMEMORY ((HRESULT)0x8007000EL)
#define E_INVALIDARG ((HRESULT)0x80070057L)
#define E_NOTIMPL ((HRESULT)0x80004001L)
#define SUCCEEDED(hr) (((HRESULT)(hr)) >= 0)
#define FAILED(hr) (((HRESULT)(hr)) < 0)
#define LOWORD(l) ((WORD)((DWORD_PTR)(l) & 0xffff))
#define HIWORD(l) ((WORD)(((DWORD_PTR)(l) >> 16) & 0xffff))
#define LOBYTE(w) ((BYTE)((DWORD_PTR)(w) & 0xff))
#define HIBYTE(w) ((BYTE)(((DWORD_PTR)(w) >> 8) & 0xff))
#define MAKELONG(a, b) ((LONG)(((WORD)(a)) | ((DWORD)((WORD)(b))) << 16))
#define MAKEWORD(a, b) ((WORD)(((BYTE)(a)) | ((WORD)((BYTE)(b))) << 8))
#define RGB(r,g,b) ((COLORREF)(((BYTE)(r)|((WORD)((BYTE)(g))<<8))|(((DWORD)(BYTE)(b))<<16)))
#define ZeroMemory(p, n) memset((p), 0, (n))
#define FillMemory(p, n, v) memset((p), (v), (n))
#define CopyMemory(d, s, n) memcpy((d), (s), (n))
#define MoveMemory(d, s, n) memmove((d), (s), (n))
#define UNREFERENCED_PARAMETER(p) (void)(p)
#define TEXT(s) s
#define _T(s) s
#define __TEXT(s) s

// ---- MSVC CRT names ----------------------------------------------------------
#define stricmp strcasecmp
#define _stricmp strcasecmp
#define strnicmp strncasecmp
#define _strnicmp strncasecmp
#define strcmpi strcasecmp
#define _strcmpi strcasecmp
#define wcsicmp wcscasecmp
#define _wcsicmp wcscasecmp
#define wcsnicmp wcsncasecmp
#define _wcsnicmp wcsncasecmp
#define _snprintf snprintf
#define _vsnprintf vsnprintf
#define _snwprintf swprintf
#define _vsnwprintf vswprintf
#define _isnan std::isnan
#define _finite std::isfinite
#define _access access
#define _unlink unlink
#define _getcwd getcwd
#define _chdir chdir
#define _rmdir rmdir
#define _strdup strdup
#define _fileno fileno
#define _stat stat
#define _fstat fstat
#define _alloca alloca
#define __max(a,b) (((a) > (b)) ? (a) : (b))
#define __min(a,b) (((a) < (b)) ? (a) : (b))
#include <alloca.h>

inline char* _strupr(char* s) { for (char* p = s; *p; ++p) *p = (char)toupper((unsigned char)*p); return s; }
inline char* _strlwr(char* s) { for (char* p = s; *p; ++p) *p = (char)tolower((unsigned char)*p); return s; }
#define strupr _strupr
#define strlwr _strlwr
inline char* _itoa(int v, char* buf, int radix) {
  if (radix == 10) { sprintf(buf, "%d", v); return buf; }
  char tmp[40]; int i = 0; unsigned u = (unsigned)v;
  do { int d = u % radix; tmp[i++] = (char)(d < 10 ? '0' + d : 'a' + d - 10); u /= radix; } while (u);
  int j = 0; while (i) buf[j++] = tmp[--i]; buf[j] = 0; return buf;
}
#define itoa _itoa
inline char* _ltoa(long v, char* buf, int radix) { return _itoa((int)v, buf, radix); }
#define ltoa _ltoa
inline char* _ultoa(unsigned long v, char* buf, int radix) { return _itoa((int)v, buf, radix); }

// ---- timing / debug (implemented in compat/win32_compat.cpp) ----------------
DWORD timeGetTime();
DWORD GetTickCount();
BOOL QueryPerformanceCounter(LARGE_INTEGER* c);
BOOL QueryPerformanceFrequency(LARGE_INTEGER* f);
void Sleep(DWORD ms);
void OutputDebugString(const char* s);
#define OutputDebugStringA OutputDebugString
DWORD GetLastError();
DWORD GetCurrentThreadId();
void GetLocalTime(SYSTEMTIME* t);
void GetSystemTime(SYSTEMTIME* t);
inline int MessageBox(HWND, const char* text, const char* caption, UINT) { fprintf(stderr, "[%s] %s\n", caption ? caption : "", text ? text : ""); return 1; }
#define MessageBoxA MessageBox
#define MB_OK 0
#define MB_ICONERROR 0x10
#define MB_ICONWARNING 0x30
#define MB_ICONINFORMATION 0x40
#define MB_YESNO 4
#define MB_OKCANCEL 1
#define MB_ABORTRETRYIGNORE 2
#define MB_TASKMODAL 0x2000
#define MB_SYSTEMMODAL 0x1000
#define MB_APPLMODAL 0
#define MB_SETFOREGROUND 0x10000
#define MB_TOPMOST 0x40000
#define MB_ICONSTOP MB_ICONERROR
#define MB_ICONEXCLAMATION MB_ICONWARNING
#define IDOK 1
#define IDCANCEL 2
#define IDABORT 3
#define IDRETRY 4
#define IDIGNORE 5
#define IDYES 6
#define IDNO 7

#endif // !_WIN32

#ifndef _WIN32
// ---- atomics / misc (appended) ------------------------------------------------
// MSVC's Interlocked* operate on 32-bit values; keep that width on LP64 platforms.
#define InterlockedIncrement(p) __atomic_add_fetch((int32_t volatile*)(p), 1, __ATOMIC_SEQ_CST)
#define InterlockedDecrement(p) __atomic_sub_fetch((int32_t volatile*)(p), 1, __ATOMIC_SEQ_CST)
#define InterlockedExchange(p, v) __atomic_exchange_n((int32_t volatile*)(p), (int32_t)(v), __ATOMIC_SEQ_CST)
#define InterlockedExchangeAdd(p, v) __atomic_fetch_add((int32_t volatile*)(p), (int32_t)(v), __ATOMIC_SEQ_CST)
inline uint32_t _lrotl(uint32_t v, int s) { s &= 31; return s ? (v << s) | (v >> (32 - s)) : v; }
inline uint32_t _lrotr(uint32_t v, int s) { s &= 31; return s ? (v >> s) | (v << (32 - s)) : v; }
inline unsigned int _rotl(unsigned int v, int s) { return _lrotl(v, s); }
inline unsigned int _rotr(unsigned int v, int s) { return _lrotr(v, s); }
inline UINT timeBeginPeriod(UINT) { return 0; }
inline UINT timeEndPeriod(UINT) { return 0; }
#endif

#ifndef _WIN32
// ---- TCHAR (ANSI build) -----------------------------------------------------
#define _tcslen strlen
#define _tcsclen strlen
#define _tcscpy strcpy
#define _tcsncpy strncpy
#define _tcscat strcat
#define _tcscmp strcmp
#define _tcsicmp strcasecmp
#define _tcsnicmp strncasecmp
#define _tcschr strchr
#define _tcsrchr strrchr
#define _tcsstr strstr
#define _tcsdup strdup
#define _stprintf sprintf
#define _sntprintf snprintf
#define _tprintf printf
#define _ttoi atoi
#define _tcstol strtol
#endif

#ifndef _WIN32
// ---- critical sections (recursive, like Win32's) ------------------------------
#include <pthread.h>
typedef struct _CRITICAL_SECTION { pthread_mutex_t m; } CRITICAL_SECTION, *LPCRITICAL_SECTION;
inline void InitializeCriticalSection(CRITICAL_SECTION* cs) {
  pthread_mutexattr_t a; pthread_mutexattr_init(&a);
  pthread_mutexattr_settype(&a, PTHREAD_MUTEX_RECURSIVE);
  pthread_mutex_init(&cs->m, &a); pthread_mutexattr_destroy(&a);
}
inline void DeleteCriticalSection(CRITICAL_SECTION* cs) { pthread_mutex_destroy(&cs->m); }
inline void EnterCriticalSection(CRITICAL_SECTION* cs) { pthread_mutex_lock(&cs->m); }
inline void LeaveCriticalSection(CRITICAL_SECTION* cs) { pthread_mutex_unlock(&cs->m); }
inline BOOL TryEnterCriticalSection(CRITICAL_SECTION* cs) { return pthread_mutex_trylock(&cs->m) == 0; }
#define lstrcpyn(d, s, n) (strncpy((d), (s), (n) - 1), (d)[(n) - 1] = 0, (d))
#define lstrcpy strcpy
#define lstrcat strcat
#define lstrlen(s) ((int)strlen(s))
#define lstrcmpi strcasecmp
#define lstrcmp strcmp
#endif

#ifndef _WIN32
#include <arpa/inet.h>   // htonl/ntohl and friends
#endif
