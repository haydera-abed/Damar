// Minimal Win32/MSVC compatibility layer for building Generals Zero Hour with
// GCC/Clang on Linux and Android. Grows as the port progresses; anything that
// really needs the OS should move to a proper platform layer (SDL) instead.
#pragma once
#if !defined(_WIN32) && defined(GZH_USE_DXVK)
// DXVK Native brings its own Windows base types for its D3D8/D3D9 headers; build
// on top of them so renderer and engine agree. Its MEMORYSTATUS has only two
// fields, so it is renamed out of the way and the full one below is used.
#define MEMORYSTATUS gzh_dxvk_unused_MEMORYSTATUS
#include <windows_base.h>
#undef MEMORYSTATUS
#define GZH_HAVE_DXVK_WINBASE 1
#endif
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
#ifndef __stdcall
#define __stdcall
#endif
#define __fastcall
#define _cdecl
#define _stdcall
#ifndef WINAPI
#define WINAPI
#endif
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
#define _int64 long long
#define IN
#define OUT
#define OPTIONAL
#ifndef CONST
#define CONST const
#endif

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
typedef int32_t        HRESULT;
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

#ifndef GZH_HAVE_DXVK_WINBASE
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
#else
typedef LARGE_INTEGER* PLARGE_INTEGER;
typedef SIZE* LPSIZE;
typedef const RECT* LPCRECT;
typedef GUID CLSID;
#endif
typedef struct _FILETIME { DWORD dwLowDateTime, dwHighDateTime; } FILETIME, *LPFILETIME;
typedef struct _SYSTEMTIME {
  WORD wYear, wMonth, wDayOfWeek, wDay, wHour, wMinute, wSecond, wMilliseconds;
} SYSTEMTIME, *LPSYSTEMTIME;

#ifndef TRUE
#ifndef TRUE
#define TRUE 1
#endif
#define FALSE 0
#endif
#ifndef MAX_PATH
#define MAX_PATH 260
#endif
#define _MAX_PATH 260
#define _MAX_DRIVE 3
#define _MAX_DIR 256
#define _MAX_FNAME 256
#define _MAX_EXT 256
#ifndef INVALID_HANDLE_VALUE
#define INVALID_HANDLE_VALUE ((HANDLE)(intptr_t)-1)
#endif
#ifndef S_OK
#define S_OK ((HRESULT)0)
#endif
#ifndef S_FALSE
#define S_FALSE ((HRESULT)1)
#endif
#ifndef E_FAIL
#define E_FAIL ((HRESULT)0x80004005L)
#endif
#ifndef E_OUTOFMEMORY
#define E_OUTOFMEMORY ((HRESULT)0x8007000EL)
#endif
#ifndef E_INVALIDARG
#define E_INVALIDARG ((HRESULT)0x80070057L)
#endif
#ifndef E_NOTIMPL
#define E_NOTIMPL ((HRESULT)0x80004001L)
#endif
#ifndef SUCCEEDED
#define SUCCEEDED(hr) (((HRESULT)(hr)) >= 0)
#endif
#ifndef FAILED
#define FAILED(hr) (((HRESULT)(hr)) < 0)
#endif
#define LOWORD(l) ((WORD)((DWORD_PTR)(l) & 0xffff))
#define HIWORD(l) ((WORD)(((DWORD_PTR)(l) >> 16) & 0xffff))
#define LOBYTE(w) ((BYTE)((DWORD_PTR)(w) & 0xff))
#define HIBYTE(w) ((BYTE)(((DWORD_PTR)(w) >> 8) & 0xff))
#define MAKELONG(a, b) ((LONG)(((WORD)(a)) | ((DWORD)((WORD)(b))) << 16))
#define MAKEWORD(a, b) ((WORD)(((BYTE)(a)) | ((WORD)((BYTE)(b))) << 8))
#ifndef RGB
#define RGB(r,g,b) ((COLORREF)(((BYTE)(r)|((WORD)((BYTE)(g))<<8))|(((DWORD)(BYTE)(b))<<16)))
#endif
#ifndef ZeroMemory
#define ZeroMemory(p, n) memset((p), 0, (n))
#endif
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
// Functions, not macros, so '::lstrlen(...)' works.
inline char* lstrcpyn(char* d, const char* s, int n) { if (n <= 0) return d; strncpy(d, s, n - 1); d[n - 1] = 0; return d; }
inline char* lstrcpy(char* d, const char* s) { return strcpy(d, s); }
inline char* lstrcat(char* d, const char* s) { return strcat(d, s); }
inline int lstrlen(const char* s) { return s ? (int)strlen(s) : 0; }
inline int lstrcmpi(const char* a, const char* b) { return strcasecmp(a, b); }
inline int lstrcmp(const char* a, const char* b) { return strcmp(a, b); }
#endif

#ifndef _WIN32
#include <arpa/inet.h>   // htonl/ntohl and friends
#endif

#ifndef _WIN32
// ============================================================================
// Batch 2: Win32 APIs used by the core engine. Real implementations live in
// win32_compat.cpp; anything purely Windows-specific (registry, fonts, windows)
// is a harmless no-op until the SDL platform layer replaces the caller.
// ============================================================================
#include <fcntl.h>
#include <pthread.h>
#include <wctype.h>

// ---- message boxes / keys / misc constants --------------------------------
#define MB_DEFBUTTON1 0
#define MB_DEFBUTTON2 0x100
#define MB_DEFBUTTON3 0x200
#define MB_RETRYCANCEL 5
#define MB_YESNOCANCEL 3
#define MB_ICONQUESTION 0x20
#define VK_BACK 0x08
#define VK_TAB 0x09
#define VK_RETURN 0x0D
#define VK_SHIFT 0x10
#define VK_CONTROL 0x11
#define VK_MENU 0x12
#define VK_ESCAPE 0x1B
#define VK_SPACE 0x20
#define VK_LEFT 0x25
#define VK_UP 0x26
#define VK_RIGHT 0x27
#define VK_DOWN 0x28
#define VK_DELETE 0x2E
#define UNLEN 256
#define CP_ACP 0
#define CP_UTF8 65001
#define MAKEINTRESOURCE(i) ((LPSTR)(uintptr_t)(WORD)(i))
typedef void* HACCEL;
typedef void* HRSRC;
typedef HANDLE HFILE;

// ---- strings / CRT -----------------------------------------------------------
int MultiByteToWideChar(UINT cp, DWORD flags, const char* src, int srclen, wchar_t* dst, int dstlen);
int WideCharToMultiByte(UINT cp, DWORD flags, const wchar_t* src, int srclen, char* dst, int dstlen, const char* defchar, BOOL* useddef);
void _splitpath(const char* path, char* drive, char* dir, char* fname, char* ext);
void _makepath(char* path, const char* drive, const char* dir, const char* fname, const char* ext);
inline int iswascii(wint_t c) { return c < 0x80; }
#define _S_IFDIR S_IFDIR
#define _S_IFREG S_IFREG
#define _O_RDONLY O_RDONLY
#define _O_WRONLY O_WRONLY
#define _O_RDWR O_RDWR
#define _O_CREAT O_CREAT
#define _O_TRUNC O_TRUNC
#define _O_APPEND O_APPEND
#define _O_EXCL O_EXCL
#define _O_BINARY 0
#define _O_TEXT 0
#define O_BINARY 0
#define O_TEXT 0
#define _S_IREAD S_IRUSR
#define _S_IWRITE S_IWUSR
// Functions, not macros: classes in the game have members named close/read/write.
inline int _open(const char* p, int fl, int mode = 0644) { return ::open(p, fl, mode); }
inline int _close(int fd) { return ::close(fd); }
inline int _read(int fd, void* b, unsigned n) { return (int)::read(fd, b, n); }
inline int _write(int fd, const void* b, unsigned n) { return (int)::write(fd, b, n); }
inline long _lseek(int fd, long off, int wh) { return (long)::lseek(fd, off, wh); }
inline long _tell(int fd) { return (long)::lseek(fd, 0, SEEK_CUR); }
#define _mkdir(p) mkdir((p), 0755)
long _filelength(int fd);

// ---- files -------------------------------------------------------------------
#define GENERIC_READ 0x80000000u
#define GENERIC_WRITE 0x40000000u
#define FILE_SHARE_READ 1
#define FILE_SHARE_WRITE 2
#define CREATE_NEW 1
#define CREATE_ALWAYS 2
#define OPEN_EXISTING 3
#define OPEN_ALWAYS 4
#define TRUNCATE_EXISTING 5
#define FILE_ATTRIBUTE_READONLY 0x1
#define FILE_ATTRIBUTE_HIDDEN 0x2
#define FILE_ATTRIBUTE_DIRECTORY 0x10
#define FILE_ATTRIBUTE_NORMAL 0x80
#define INVALID_FILE_ATTRIBUTES ((DWORD)-1)
#define FILE_BEGIN 0
#define FILE_CURRENT 1
#define FILE_END 2
#define INVALID_FILE_SIZE ((DWORD)0xFFFFFFFF)
typedef struct _WIN32_FIND_DATA {
  DWORD dwFileAttributes; FILETIME ftCreationTime, ftLastAccessTime, ftLastWriteTime;
  DWORD nFileSizeHigh, nFileSizeLow, dwReserved0, dwReserved1;
  char cFileName[MAX_PATH]; char cAlternateFileName[14];
} WIN32_FIND_DATA, *LPWIN32_FIND_DATA, WIN32_FIND_DATAA;
HANDLE FindFirstFile(const char* pattern, WIN32_FIND_DATA* fd);
BOOL FindNextFile(HANDLE h, WIN32_FIND_DATA* fd);
BOOL FindClose(HANDLE h);
DWORD GetFileAttributes(const char* path);
BOOL DeleteFile(const char* path);
BOOL CreateDirectory(const char* path, void* sec);
BOOL RemoveDirectory(const char* path);
BOOL MoveFile(const char* from, const char* to);
BOOL CopyFile(const char* from, const char* to, BOOL failIfExists);
DWORD GetCurrentDirectory(DWORD len, char* buf);
BOOL SetCurrentDirectory(const char* path);
DWORD GetModuleFileName(HMODULE, char* buf, DWORD len);
UINT GetWindowsDirectory(char* buf, UINT len);
DWORD GetTempPath(DWORD len, char* buf);
UINT GetTempFileName(const char* dir, const char* prefix, UINT unique, char* out);
BOOL GetDiskFreeSpace(const char* root, DWORD* spc, DWORD* bps, DWORD* freeClusters, DWORD* totalClusters);
HANDLE CreateFile(const char* name, DWORD access, DWORD share, void* sec, DWORD disp, DWORD flags, HANDLE tmpl);
BOOL ReadFile(HANDLE h, void* buf, DWORD n, DWORD* read, void* ovl);
BOOL WriteFile(HANDLE h, const void* buf, DWORD n, DWORD* written, void* ovl);
DWORD SetFilePointer(HANDLE h, LONG dist, LONG* high, DWORD method);
DWORD GetFileSize(HANDLE h, DWORD* high);
BOOL CloseHandle(HANDLE h);
BOOL FlushFileBuffers(HANDLE h);
BOOL GetFileTime(HANDLE h, FILETIME* c, FILETIME* a, FILETIME* w);
LONG CompareFileTime(const FILETIME* a, const FILETIME* b);
BOOL FileTimeToSystemTime(const FILETIME* f, SYSTEMTIME* s);
BOOL FileTimeToLocalFileTime(const FILETIME* f, FILETIME* l);
#define FindFirstFileA FindFirstFile
#define FindNextFileA FindNextFile
#define GetFileAttributesA GetFileAttributes
#define DeleteFileA DeleteFile
#define CreateDirectoryA CreateDirectory
#define GetModuleFileNameA GetModuleFileName
#define CreateFileA CreateFile

// ---- memory / system info ----------------------------------------------------
#define GMEM_FIXED 0
#define GMEM_MOVEABLE 2
#define GMEM_ZEROINIT 0x40
#define GPTR (GMEM_FIXED | GMEM_ZEROINIT)
inline HGLOBAL GlobalAlloc(UINT flags, size_t n) { return (flags & GMEM_ZEROINIT) ? calloc(1, n) : malloc(n); }
inline HGLOBAL GlobalFree(HGLOBAL p) { free(p); return 0; }
inline void* GlobalLock(HGLOBAL p) { return p; }
inline BOOL GlobalUnlock(HGLOBAL) { return TRUE; }
inline size_t GlobalSize(HGLOBAL) { return 0; }
typedef struct _MEMORYSTATUS {
  DWORD dwLength, dwMemoryLoad; size_t dwTotalPhys, dwAvailPhys, dwTotalPageFile, dwAvailPageFile, dwTotalVirtual, dwAvailVirtual;
} MEMORYSTATUS, *LPMEMORYSTATUS;
void GlobalMemoryStatus(MEMORYSTATUS* ms);
typedef struct _OSVERSIONINFO {
  DWORD dwOSVersionInfoSize, dwMajorVersion, dwMinorVersion, dwBuildNumber, dwPlatformId; char szCSDVersion[128];
} OSVERSIONINFO, *LPOSVERSIONINFO, OSVERSIONINFOA;
#define VER_PLATFORM_WIN32s 0
#define VER_PLATFORM_WIN32_WINDOWS 1
#define VER_PLATFORM_WIN32_NT 2
BOOL GetVersionEx(OSVERSIONINFO* v);
BOOL GetUserName(char* buf, DWORD* len);
BOOL GetComputerName(char* buf, DWORD* len);
#define MAX_COMPUTERNAME_LENGTH 15
UINT GetDoubleClickTime();
inline HMODULE GetModuleHandle(const char*) { return 0; }
inline HMODULE LoadLibrary(const char*) { return 0; }
inline BOOL FreeLibrary(HMODULE) { return TRUE; }
inline FARPROC GetProcAddress(HMODULE, const char*) { return 0; }
#define FORMAT_MESSAGE_ALLOCATE_BUFFER 0x100
#define FORMAT_MESSAGE_IGNORE_INSERTS 0x200
#define FORMAT_MESSAGE_FROM_SYSTEM 0x1000
#define LANG_NEUTRAL 0
#define SUBLANG_DEFAULT 1
#define MAKELANGID(p, s) ((((WORD)(s)) << 10) | (WORD)(p))
DWORD FormatMessage(DWORD flags, const void* src, DWORD id, DWORD lang, char* buf, DWORD size, va_list* args);
typedef void* HLOCAL;
inline HLOCAL LocalFree(HLOCAL p) { free(p); return 0; }

// ---- threads / sync ----------------------------------------------------------
uintptr_t _beginthread(void (*fn)(void*), unsigned stack, void* arg);
uintptr_t _beginthreadex(void* sec, unsigned stack, unsigned (*fn)(void*), void* arg, unsigned flags, unsigned* id);
HANDLE CreateMutex(void* sec, BOOL initialOwner, const char* name);
BOOL ReleaseMutex(HANDLE h);
DWORD WaitForSingleObject(HANDLE h, DWORD ms);
#ifndef INFINITE
#define INFINITE 0xFFFFFFFFu
#endif
#ifndef WAIT_OBJECT_0
#define WAIT_OBJECT_0 0
#endif
#ifndef WAIT_TIMEOUT
#define WAIT_TIMEOUT 258
#endif
#ifndef WAIT_ABANDONED
#define WAIT_ABANDONED 0x80
#endif
#ifndef WAIT_FAILED
#define WAIT_FAILED 0xFFFFFFFFu
#endif
#define ERROR_SUCCESS 0
#define ERROR_ALREADY_EXISTS 183
#define ERROR_FILE_NOT_FOUND 2
#define NO_ERROR 0

// ---- registry: no-op (settings move to files in the SDL layer) -----------------
typedef DWORD REGSAM;
#define HKEY_CLASSES_ROOT ((HKEY)(uintptr_t)0x80000000)
#define HKEY_CURRENT_USER ((HKEY)(uintptr_t)0x80000001)
#define HKEY_LOCAL_MACHINE ((HKEY)(uintptr_t)0x80000002)
#define KEY_READ 0x20019
#define KEY_WRITE 0x20006
#define KEY_ALL_ACCESS 0xF003F
#define KEY_QUERY_VALUE 1
#define KEY_SET_VALUE 2
#define REG_SZ 1
#define REG_BINARY 3
#define REG_DWORD 4
#define REG_OPTION_NON_VOLATILE 0
inline LONG RegOpenKeyEx(HKEY, const char*, DWORD, REGSAM, HKEY*) { return ERROR_FILE_NOT_FOUND; }
inline LONG RegCreateKeyEx(HKEY, const char*, DWORD, char*, DWORD, REGSAM, void*, HKEY*, DWORD*) { return ERROR_FILE_NOT_FOUND; }
inline LONG RegQueryValueEx(HKEY, const char*, DWORD*, DWORD*, BYTE*, DWORD*) { return ERROR_FILE_NOT_FOUND; }
inline LONG RegSetValueEx(HKEY, const char*, DWORD, DWORD, const BYTE*, DWORD) { return ERROR_FILE_NOT_FOUND; }
inline LONG RegDeleteValue(HKEY, const char*) { return ERROR_FILE_NOT_FOUND; }
inline LONG RegDeleteKey(HKEY, const char*) { return ERROR_FILE_NOT_FOUND; }
inline LONG RegEnumKeyEx(HKEY, DWORD, char*, DWORD*, DWORD*, char*, DWORD*, FILETIME*) { return ERROR_FILE_NOT_FOUND; }
inline LONG RegCloseKey(HKEY) { return ERROR_SUCCESS; }
#define RegOpenKeyExA RegOpenKeyEx
#define RegQueryValueExA RegQueryValueEx
#define RegSetValueExA RegSetValueEx
#define RegCreateKeyExA RegCreateKeyEx

// ---- windows / fonts / resources: no-op --------------------------------------
inline BOOL SetWindowText(HWND, const char*) { return TRUE; }
inline int AddFontResource(const char*) { return 1; }
inline BOOL RemoveFontResource(const char*) { return TRUE; }
inline HRSRC FindResource(HMODULE, const char*, const char*) { return 0; }
inline HGLOBAL LoadResource(HMODULE, HRSRC) { return 0; }
inline void* LockResource(HGLOBAL) { return 0; }
inline DWORD SizeofResource(HMODULE, HRSRC) { return 0; }
inline BOOL ShowWindow(HWND, int) { return TRUE; }
inline BOOL SetForegroundWindow(HWND) { return TRUE; }
inline HWND GetForegroundWindow() { return 0; }
inline int ShowCursor(BOOL) { return 0; }
inline BOOL SetCursorPos(int, int) { return TRUE; }
inline BOOL GetCursorPos(POINT* p) { if (p) p->x = p->y = 0; return TRUE; }
inline BOOL ClipCursor(const RECT*) { return TRUE; }
inline BOOL GetClientRect(HWND, RECT* r) { if (r) r->left = r->top = r->right = r->bottom = 0; return TRUE; }
inline BOOL GetWindowRect(HWND, RECT* r) { return GetClientRect(0, r); }
inline LRESULT SendMessage(HWND, UINT, WPARAM, LPARAM) { return 0; }
inline BOOL PostMessage(HWND, UINT, WPARAM, LPARAM) { return TRUE; }
inline int GetSystemMetrics(int) { return 0; }
inline short GetAsyncKeyState(int) { return 0; }
inline short GetKeyState(int) { return 0; }
inline HINSTANCE ShellExecute(HWND, const char*, const char*, const char*, const char*, int) { return 0; }
#define SW_SHOW 5
#define SW_SHOWNORMAL 1
#define SW_HIDE 0
#define SW_MINIMIZE 6
#define SW_RESTORE 9
#define SM_CXSCREEN 0
#define SM_CYSCREEN 1
#define WM_USER 0x400
#define WM_CLOSE 0x10
#define WM_QUIT 0x12
#endif // !_WIN32

#ifndef _WIN32
// ---- batch 3 -------------------------------------------------------------------
inline void DebugBreak() { __builtin_trap(); }
#define LOCALE_SYSTEM_DEFAULT 0x800
#define LOCALE_USER_DEFAULT 0x400
#define THREAD_PRIORITY_IDLE (-15)
#define THREAD_PRIORITY_LOWEST (-2)
#define THREAD_PRIORITY_BELOW_NORMAL (-1)
#define THREAD_PRIORITY_NORMAL 0
#define THREAD_PRIORITY_ABOVE_NORMAL 1
#define THREAD_PRIORITY_HIGHEST 2
#define THREAD_PRIORITY_TIME_CRITICAL 15
inline BOOL SetThreadPriority(HANDLE, int) { return TRUE; }
inline HANDLE GetCurrentThread() { return 0; }
inline HANDLE GetCurrentProcess() { return 0; }
typedef struct tagMSG { HWND hwnd; UINT message; WPARAM wParam; LPARAM lParam; DWORD time; POINT pt; } MSG, *LPMSG;
#define PM_NOREMOVE 0
#define PM_REMOVE 1
inline BOOL PeekMessage(MSG*, HWND, UINT, UINT, UINT) { return FALSE; }
inline BOOL GetMessage(MSG*, HWND, UINT, UINT) { return FALSE; }
inline BOOL TranslateMessage(const MSG*) { return FALSE; }
inline LRESULT DispatchMessage(const MSG*) { return 0; }
inline int TranslateAccelerator(HWND, HACCEL, MSG*) { return 0; }
inline BOOL IsDialogMessage(HWND, MSG*) { return FALSE; }
inline BOOL SetWindowTextW(HWND, const wchar_t*) { return TRUE; }
DWORD FormatMessageW(DWORD flags, const void* src, DWORD id, DWORD lang, wchar_t* buf, DWORD size, va_list* args);
#endif

#ifndef _WIN32
#include "wide16.h"
#endif

#ifndef _WIN32
// ---- batch 4: WideChar (char16_t) variants and date/time formatting ----------
DWORD FormatMessageW(DWORD flags, const void* src, DWORD id, DWORD lang, char16_t* buf, DWORD size, va_list* args);
inline BOOL SetWindowTextW(HWND, const char16_t*) { return TRUE; }
#define DATE_SHORTDATE 0x1
#define DATE_LONGDATE 0x2
#define TIME_NOSECONDS 0x2
#define TIME_NOTIMEMARKER 0x4
#define TIME_FORCE24HOURFORMAT 0x8
// Formats are fixed (YYYY-MM-DD, HH:MM[:SS]); the game passes NULL as the format.
int GetDateFormat(DWORD locale, DWORD flags, const SYSTEMTIME* t, const char* fmt, char* buf, int size);
int GetTimeFormat(DWORD locale, DWORD flags, const SYSTEMTIME* t, const char* fmt, char* buf, int size);
int GetDateFormatW(DWORD locale, DWORD flags, const SYSTEMTIME* t, const char16_t* fmt, char16_t* buf, int size);
int GetTimeFormatW(DWORD locale, DWORD flags, const SYSTEMTIME* t, const char16_t* fmt, char16_t* buf, int size);
#endif

#ifndef _WIN32
// ---- batch 5 ---------------------------------------------------------------------
// FPU control. x87 precision control has no equivalent on ARM/x86-64 SSE; only the
// rounding mode is honoured. (Matters for lockstep multiplayer determinism; see README.)
#include <fenv.h>
#define _MCW_RC 0x00000300u
#define _RC_NEAR 0x00000000u
#define _RC_DOWN 0x00000100u
#define _RC_UP 0x00000200u
#define _RC_CHOP 0x00000300u
#define _MCW_PC 0x00030000u
#define _PC_24 0x00020000u
#define _PC_53 0x00010000u
#define _PC_64 0x00000000u
#define _MCW_EM 0x0008001Fu
unsigned int _controlfp(unsigned int newval, unsigned int mask);
inline unsigned int _statusfp() { return 0; }
inline unsigned int _clearfp() { return 0; }
inline void _fpreset() { fesetround(FE_TONEAREST); }
// Launching external tools (WorldBuilder) is not supported.
#define _P_WAIT 0
#define _P_NOWAIT 1
inline intptr_t _spawnl(int, const char*, const char*, ...) { return -1; }
// Shell folders: report failure so callers fall back to their defaults.
typedef void* LPITEMIDLIST;
#define CSIDL_DESKTOPDIRECTORY 0x10
#define CSIDL_PERSONAL 0x05
inline HRESULT SHGetSpecialFolderLocation(HWND, int, LPITEMIDLIST* p) { if (p) *p = 0; return E_FAIL; }
inline BOOL SHGetPathFromIDList(LPITEMIDLIST, char* path) { if (path) path[0] = 0; return FALSE; }
BOOL SHGetSpecialFolderPath(HWND, char* path, int csidl, BOOL create);
#endif

#ifndef _WIN32
// ---- batch 6 ---------------------------------------------------------------------
typedef struct _EXCEPTION_POINTERS { void* ExceptionRecord; void* ContextRecord; } EXCEPTION_POINTERS, *PEXCEPTION_POINTERS;
inline int MessageBoxW(HWND, const char16_t* text, const char16_t* caption, UINT) {
  for (const char16_t* p = caption; p && *p; ++p) fputc(*p < 0x80 ? (int)*p : '?', stderr);
  fputs(": ", stderr);
  for (const char16_t* p = text; p && *p; ++p) fputc(*p < 0x80 ? (int)*p : '?', stderr);
  fputc('\n', stderr); return 1;
}
#endif

#ifndef _WIN32
// ---- batch 7 ---------------------------------------------------------------------
typedef void* HKL;
inline HKL GetKeyboardLayout(DWORD) { return (HKL)(uintptr_t)0x0409; }   // en-US
#define HWND_TOP ((HWND)0)
#define HWND_TOPMOST ((HWND)(intptr_t)-1)
#define HWND_NOTOPMOST ((HWND)(intptr_t)-2)
#define SWP_NOSIZE 0x1
#define SWP_NOMOVE 0x2
#define SWP_NOZORDER 0x4
#define SWP_SHOWWINDOW 0x40
inline BOOL SetWindowPos(HWND, HWND, int, int, int, int, UINT) { return TRUE; }
#endif

#ifndef _WIN32
// ---- batch 8: events, file information ------------------------------------------------
HANDLE CreateEvent(void* sec, BOOL manualReset, BOOL initialState, const char* name);
HANDLE OpenEvent(DWORD access, BOOL inherit, const char* name);
BOOL SetEvent(HANDLE h);
BOOL ResetEvent(HANDLE h);
#define EVENT_MODIFY_STATE 0x0002
#define EVENT_ALL_ACCESS 0x1F0003
// A running thread cannot be killed safely with pthreads; callers fall back to waiting.
inline BOOL TerminateThread(HANDLE, DWORD) { return FALSE; }
inline int GetThreadPriority(HANDLE) { return THREAD_PRIORITY_NORMAL; }
typedef struct _BY_HANDLE_FILE_INFORMATION {
  DWORD dwFileAttributes; FILETIME ftCreationTime, ftLastAccessTime, ftLastWriteTime;
  DWORD dwVolumeSerialNumber, nFileSizeHigh, nFileSizeLow, nNumberOfLinks, nFileIndexHigh, nFileIndexLow;
} BY_HANDLE_FILE_INFORMATION, *LPBY_HANDLE_FILE_INFORMATION;
BOOL GetFileInformationByHandle(HANDLE h, BY_HANDLE_FILE_INFORMATION* info);
BOOL SetFileTime(HANDLE h, const FILETIME* creation, const FILETIME* access, const FILETIME* write);
BOOL FileTimeToDosDateTime(const FILETIME* f, WORD* date, WORD* time);
BOOL DosDateTimeToFileTime(WORD date, WORD time, FILETIME* f);
typedef BYTE* PBYTE;
#endif

#ifndef _WIN32
// ---- batch 9 ---------------------------------------------------------------------
// Executable (PE) header: only referenced by disabled code; the type is enough.
typedef struct _IMAGE_FILE_HEADER {
  WORD Machine, NumberOfSections; DWORD TimeDateStamp, PointerToSymbolTable, NumberOfSymbols;
  WORD SizeOfOptionalHeader, Characteristics;
} IMAGE_FILE_HEADER, *PIMAGE_FILE_HEADER;
// String resources live in the Windows executable; none exist here.
inline int LoadString(HINSTANCE, UINT, char* buf, int size) { if (size > 0) buf[0] = 0; return 0; }
#endif

#ifndef _WIN32
// ---- batch 10 --------------------------------------------------------------------
extern HINSTANCE ProgramInstance;   // WWLib's module handle; always NULL here
inline LONG RegEnumValue(HKEY, DWORD, char*, DWORD*, DWORD*, DWORD*, BYTE*, DWORD*) { return ERROR_FILE_NOT_FOUND; }
// Wide registry names come as wchar_t (WWLib) or char16_t (game code).
template <class C> inline LONG RegQueryValueExW(HKEY, const C*, DWORD*, DWORD*, BYTE*, DWORD*) { return ERROR_FILE_NOT_FOUND; }
template <class C> inline LONG RegSetValueExW(HKEY, const C*, DWORD, DWORD, const BYTE*, DWORD) { return ERROR_FILE_NOT_FOUND; }
inline LONG RegQueryInfoKey(HKEY, char*, DWORD*, DWORD*, DWORD*, DWORD*, DWORD*, DWORD*, DWORD*, DWORD*, DWORD*, FILETIME*) { return ERROR_FILE_NOT_FOUND; }
#define ERROR_NO_MORE_ITEMS 259
#endif

#ifndef _WIN32
// ---- batch 11 --------------------------------------------------------------------
inline int MulDiv(int a, int b, int c) { if (c == 0) return -1; long long r = (long long)a * b; r += ((r < 0) != (c < 0)) ? -(long long)c / 2 : (long long)c / 2; return (int)(r / c); }
#endif

#ifndef _WIN32
#define SEVERITY_SUCCESS 0
#define SEVERITY_ERROR 1
#define FACILITY_ITF 4
#ifndef MAKE_HRESULT
#define MAKE_HRESULT(sev, fac, code) ((HRESULT)(((unsigned long)(sev) << 31) | ((unsigned long)(fac) << 16) | ((unsigned long)(code))))
#endif
#endif

#ifndef _WIN32
// ---- batch 12 --------------------------------------------------------------------
typedef DWORD (*LPTHREAD_START_ROUTINE)(void*);
// Starts a detached thread; the returned handle only identifies it (waiting on it is
// not supported, and nothing in the engine does).
HANDLE CreateThread(void* sec, size_t stack, LPTHREAD_START_ROUTINE fn, void* arg, DWORD flags, DWORD* id);
#define _chmod chmod
#endif

#ifndef _WIN32
// ---- batch 13 -------------------------------------------------------------------
typedef void* LPDISPATCH;   // COM automation (embedded browser only)
#define VK_F1 0x70
#define VK_F2 0x71
#define VK_F3 0x72
#define VK_F4 0x73
#define VK_F5 0x74
#define VK_F6 0x75
#define VK_F7 0x76
#define VK_F8 0x77
#define VK_F9 0x78
#define VK_F10 0x79
#define VK_F11 0x7A
#define VK_F12 0x7B
#define VK_CAPITAL 0x14
#endif

#ifndef _WIN32
#ifndef D3DPRESENT_RATE_DEFAULT
#define D3DPRESENT_RATE_DEFAULT 0
#endif
inline BOOL ScreenToClient(HWND, POINT*) { return TRUE; }   // SDL already reports window coordinates
inline BOOL ClientToScreen(HWND, POINT*) { return TRUE; }
#endif

#ifndef _WIN32
// ---- batch 14: window styles (the SDL window is managed by port/platform) ---------
#define GWL_STYLE (-16)
#define GWL_EXSTYLE (-20)
#define WS_OVERLAPPED 0x00000000L
#define WS_POPUP 0x80000000L
#define WS_VISIBLE 0x10000000L
#define WS_CAPTION 0x00C00000L
#define WS_SYSMENU 0x00080000L
#define WS_THICKFRAME 0x00040000L
#define WS_MINIMIZEBOX 0x00020000L
#define WS_MAXIMIZEBOX 0x00010000L
#define WS_OVERLAPPEDWINDOW (WS_OVERLAPPED | WS_CAPTION | WS_SYSMENU | WS_THICKFRAME | WS_MINIMIZEBOX | WS_MAXIMIZEBOX)
#define WS_EX_TOPMOST 0x00000008L
inline LONG GetWindowLong(HWND, int) { return 0; }
inline LONG SetWindowLong(HWND, int, LONG) { return 0; }
inline BOOL AdjustWindowRect(RECT*, DWORD, BOOL) { return TRUE; }
inline BOOL AdjustWindowRectEx(RECT*, DWORD, BOOL, DWORD) { return TRUE; }
inline BOOL MoveWindow(HWND, int, int, int, int, BOOL) { return TRUE; }
inline BOOL IsIconic(HWND) { return FALSE; }
inline BOOL IsWindow(HWND h) { return h != 0; }
#endif

#ifndef _WIN32
// ---- batch 15 -------------------------------------------------------------------
#define VK_INSERT 0x2D
#define VK_HOME 0x24
#define VK_END 0x23
#define VK_PRIOR 0x21
#define VK_NEXT 0x22
// BMP file headers (screenshots). Layout of the public BMP file format.
#pragma pack(push, 2)
typedef struct tagBITMAPFILEHEADER {
  WORD bfType; DWORD bfSize; WORD bfReserved1, bfReserved2; DWORD bfOffBits;
} BITMAPFILEHEADER, *LPBITMAPFILEHEADER;
#pragma pack(pop)
typedef struct tagBITMAPINFOHEADER {
  DWORD biSize; LONG biWidth, biHeight; WORD biPlanes, biBitCount; DWORD biCompression, biSizeImage;
  LONG biXPelsPerMeter, biYPelsPerMeter; DWORD biClrUsed, biClrImportant;
} BITMAPINFOHEADER, *LPBITMAPINFOHEADER;
#define BI_RGB 0L
static_assert(sizeof(BITMAPFILEHEADER) == 14 && sizeof(BITMAPINFOHEADER) == 40, "BMP header layout");
#endif

#ifndef _WIN32
typedef BITMAPINFOHEADER* PBITMAPINFOHEADER;
typedef BITMAPFILEHEADER* PBITMAPFILEHEADER;
#ifndef D3DSGR_NO_CALIBRATION
#define D3DSGR_NO_CALIBRATION 0x00000000L
#endif
#ifndef D3DSGR_CALIBRATE
#define D3DSGR_CALIBRATE 0x00000001L
#endif
#endif

#ifndef _WIN32
inline HWND GetDesktopWindow() { return 0; }
#include "gdi_text.h"   // GDI text subset on FreeType (WW3D2 font rasteriser)
#endif

#ifndef _WIN32
#define LMEM_FIXED 0
#define LMEM_ZEROINIT 0x40
#define LPTR (LMEM_FIXED | LMEM_ZEROINIT)
inline HLOCAL LocalAlloc(UINT flags, size_t n) { return (flags & LMEM_ZEROINIT) ? calloc(1, n) : malloc(n); }
// Desktop gamma ramps are not available; the renderer's gamma path reports failure.
inline BOOL SetDeviceGammaRamp(HDC, void*) { return FALSE; }
inline BOOL GetDeviceGammaRamp(HDC, void*) { return FALSE; }
#endif

#ifndef _WIN32
typedef UINT MMRESULT;
#define TIMERR_NOERROR 0
#endif

#ifndef _WIN32
#define HEAP_ZERO_MEMORY 0x00000008
inline HANDLE GetProcessHeap() { static char heap; return &heap; }
inline void* HeapAlloc(HANDLE, DWORD flags, size_t n) { return (flags & HEAP_ZERO_MEMORY) ? calloc(1, n) : malloc(n); }
inline BOOL HeapFree(HANDLE, DWORD, void* p) { free(p); return TRUE; }
#endif
