// Implementations for win32_compat.h on POSIX systems (Linux, Android).
#ifndef _WIN32
#include "win32_compat.h"
#include <dirent.h>
#include <fnmatch.h>
#include <errno.h>
#include <limits.h>
#include <pwd.h>
#include <sys/statvfs.h>
#include <sys/time.h>
#include <time.h>
#include <string>
#include <vector>
#if defined(__linux__) || defined(__ANDROID__)
#include <sys/sysinfo.h>
#include <sys/syscall.h>
#endif

static thread_local DWORD g_lastError = 0;
DWORD GetLastError() { return g_lastError; }

// ---- time ------------------------------------------------------------------
static uint64_t mono_ns() { timespec t; clock_gettime(CLOCK_MONOTONIC, &t); return (uint64_t)t.tv_sec * 1000000000ull + t.tv_nsec; }
DWORD timeGetTime() { return (DWORD)(mono_ns() / 1000000ull); }
DWORD GetTickCount() { return timeGetTime(); }
BOOL QueryPerformanceCounter(LARGE_INTEGER* c) { c->QuadPart = (LONGLONG)mono_ns(); return TRUE; }
BOOL QueryPerformanceFrequency(LARGE_INTEGER* f) { f->QuadPart = 1000000000ll; return TRUE; }
void Sleep(DWORD ms) { usleep((useconds_t)ms * 1000); }
void OutputDebugString(const char* s) { if (s) fputs(s, stderr); }
DWORD GetCurrentThreadId() {
#if defined(__linux__) || defined(__ANDROID__)
  return (DWORD)syscall(SYS_gettid);
#else
  return (DWORD)(uintptr_t)pthread_self();
#endif
}
static void fill_systime(const struct tm& t, int ms, SYSTEMTIME* s) {
  s->wYear = (WORD)(t.tm_year + 1900); s->wMonth = (WORD)(t.tm_mon + 1); s->wDayOfWeek = (WORD)t.tm_wday;
  s->wDay = (WORD)t.tm_mday; s->wHour = (WORD)t.tm_hour; s->wMinute = (WORD)t.tm_min;
  s->wSecond = (WORD)t.tm_sec; s->wMilliseconds = (WORD)ms;
}
void GetLocalTime(SYSTEMTIME* s) { timeval tv; gettimeofday(&tv, 0); struct tm t; localtime_r(&tv.tv_sec, &t); fill_systime(t, tv.tv_usec / 1000, s); }
void GetSystemTime(SYSTEMTIME* s) { timeval tv; gettimeofday(&tv, 0); struct tm t; gmtime_r(&tv.tv_sec, &t); fill_systime(t, tv.tv_usec / 1000, s); }

// FILETIME: 100ns ticks since 1601-01-01.
static const uint64_t EPOCH_DIFF = 116444736000000000ull;
static FILETIME to_filetime(time_t sec) { uint64_t v = (uint64_t)sec * 10000000ull + EPOCH_DIFF; FILETIME f; f.dwLowDateTime = (DWORD)v; f.dwHighDateTime = (DWORD)(v >> 32); return f; }
static uint64_t ft64(const FILETIME* f) { return ((uint64_t)f->dwHighDateTime << 32) | f->dwLowDateTime; }
LONG CompareFileTime(const FILETIME* a, const FILETIME* b) { uint64_t x = ft64(a), y = ft64(b); return x < y ? -1 : (x > y ? 1 : 0); }
BOOL FileTimeToSystemTime(const FILETIME* f, SYSTEMTIME* s) {
  uint64_t v = ft64(f); time_t sec = (time_t)((v - EPOCH_DIFF) / 10000000ull); struct tm t; gmtime_r(&sec, &t);
  fill_systime(t, (int)((v / 10000ull) % 1000), s); return TRUE;
}
BOOL FileTimeToLocalFileTime(const FILETIME* f, FILETIME* l) {
  time_t now = time(0); struct tm lt; localtime_r(&now, &lt);
  uint64_t v = ft64(f) + (int64_t)lt.tm_gmtoff * 10000000ll; l->dwLowDateTime = (DWORD)v; l->dwHighDateTime = (DWORD)(v >> 32); return TRUE;
}

// ---- strings -----------------------------------------------------------------
// Code pages are treated as UTF-8/Latin-1 passthrough via the C library.
int MultiByteToWideChar(UINT, DWORD, const char* src, int srclen, wchar_t* dst, int dstlen) {
  std::string s = srclen < 0 ? std::string(src) : std::string(src, srclen);
  std::vector<wchar_t> out; out.reserve(s.size() + 1);
  for (unsigned char c : s) out.push_back((wchar_t)c);
  if (srclen < 0) out.push_back(0);
  if (dstlen == 0) return (int)out.size();
  int n = (int)out.size() < dstlen ? (int)out.size() : dstlen;
  memcpy(dst, out.data(), n * sizeof(wchar_t)); return n;
}
int WideCharToMultiByte(UINT, DWORD, const wchar_t* src, int srclen, char* dst, int dstlen, const char* def, BOOL* used) {
  int len = srclen < 0 ? (int)wcslen(src) + 1 : srclen;
  if (used) *used = FALSE;
  if (dstlen == 0) return len;
  int n = len < dstlen ? len : dstlen;
  for (int i = 0; i < n; ++i) {
    wchar_t c = src[i];
    if (c > 0xFF) { dst[i] = def ? *def : '?'; if (used) *used = TRUE; } else dst[i] = (char)c;
  }
  return n;
}
void _splitpath(const char* path, char* drive, char* dir, char* fname, char* ext) {
  std::string p(path ? path : "");
  for (auto& c : p) if (c == '\\') c = '/';
  if (drive) drive[0] = 0;
  size_t slash = p.find_last_of('/');
  std::string d = slash == std::string::npos ? "" : p.substr(0, slash + 1);
  std::string f = slash == std::string::npos ? p : p.substr(slash + 1);
  size_t dot = f.find_last_of('.');
  std::string e = dot == std::string::npos ? "" : f.substr(dot);
  if (dot != std::string::npos) f = f.substr(0, dot);
  if (dir) strcpy(dir, d.c_str());
  if (fname) strcpy(fname, f.c_str());
  if (ext) strcpy(ext, e.c_str());
}
void _makepath(char* path, const char* drive, const char* dir, const char* fname, const char* ext) {
  std::string p;
  if (drive) p += drive;
  if (dir && *dir) { p += dir; if (p.back() != '/' && p.back() != '\\') p += '/'; }
  if (fname) p += fname;
  if (ext && *ext) { if (*ext != '.') p += '.'; p += ext; }
  strcpy(path, p.c_str());
}
long _filelength(int fd) { struct stat st; return fstat(fd, &st) == 0 ? (long)st.st_size : -1; }

// ---- paths -------------------------------------------------------------------
// Game data paths use backslashes; convert to the host's separator.
static std::string host_path(const char* p) { std::string s(p ? p : ""); for (auto& c : s) if (c == '\\') c = '/'; return s; }

struct FindState { DIR* dir; std::string base, pattern; };
static bool fill_find(FindState* st, WIN32_FIND_DATA* fd) {
  while (dirent* e = readdir(st->dir)) {
    if (fnmatch(st->pattern.c_str(), e->d_name, FNM_CASEFOLD) != 0) continue;
    memset(fd, 0, sizeof(*fd));
    strncpy(fd->cFileName, e->d_name, MAX_PATH - 1);
    struct stat s;
    std::string full = st->base + e->d_name;
    if (stat(full.c_str(), &s) == 0) {
      fd->dwFileAttributes = S_ISDIR(s.st_mode) ? FILE_ATTRIBUTE_DIRECTORY : FILE_ATTRIBUTE_NORMAL;
      fd->nFileSizeLow = (DWORD)s.st_size; fd->nFileSizeHigh = (DWORD)((uint64_t)s.st_size >> 32);
      fd->ftLastWriteTime = to_filetime(s.st_mtime); fd->ftCreationTime = fd->ftLastWriteTime; fd->ftLastAccessTime = to_filetime(s.st_atime);
    }
    return true;
  }
  return false;
}
HANDLE FindFirstFile(const char* pattern, WIN32_FIND_DATA* fd) {
  std::string p = host_path(pattern);
  size_t slash = p.find_last_of('/');
  FindState* st = new FindState;
  st->base = slash == std::string::npos ? "" : p.substr(0, slash + 1);
  st->pattern = slash == std::string::npos ? p : p.substr(slash + 1);
  if (st->pattern == "*.*") st->pattern = "*";
  st->dir = opendir(st->base.empty() ? "." : st->base.c_str());
  if (!st->dir || !fill_find(st, fd)) { if (st->dir) closedir(st->dir); delete st; g_lastError = ERROR_FILE_NOT_FOUND; return INVALID_HANDLE_VALUE; }
  return st;
}
BOOL FindNextFile(HANDLE h, WIN32_FIND_DATA* fd) { return h != INVALID_HANDLE_VALUE && fill_find((FindState*)h, fd); }
BOOL FindClose(HANDLE h) { if (h == INVALID_HANDLE_VALUE) return FALSE; FindState* st = (FindState*)h; closedir(st->dir); delete st; return TRUE; }
DWORD GetFileAttributes(const char* path) {
  struct stat s; if (stat(host_path(path).c_str(), &s) != 0) return INVALID_FILE_ATTRIBUTES;
  DWORD a = S_ISDIR(s.st_mode) ? FILE_ATTRIBUTE_DIRECTORY : FILE_ATTRIBUTE_NORMAL;
  if (access(host_path(path).c_str(), W_OK) != 0) a |= FILE_ATTRIBUTE_READONLY;
  return a;
}
BOOL DeleteFile(const char* p) { return unlink(host_path(p).c_str()) == 0; }
BOOL CreateDirectory(const char* p, void*) { if (mkdir(host_path(p).c_str(), 0755) == 0) return TRUE; g_lastError = errno == EEXIST ? ERROR_ALREADY_EXISTS : 1; return FALSE; }
BOOL RemoveDirectory(const char* p) { return rmdir(host_path(p).c_str()) == 0; }
BOOL MoveFile(const char* a, const char* b) { return rename(host_path(a).c_str(), host_path(b).c_str()) == 0; }
BOOL CopyFile(const char* a, const char* b, BOOL failIfExists) {
  if (failIfExists && access(host_path(b).c_str(), F_OK) == 0) return FALSE;
  FILE* in = fopen(host_path(a).c_str(), "rb"); if (!in) return FALSE;
  FILE* out = fopen(host_path(b).c_str(), "wb"); if (!out) { fclose(in); return FALSE; }
  char buf[65536]; size_t n; while ((n = fread(buf, 1, sizeof buf, in)) > 0) fwrite(buf, 1, n, out);
  fclose(in); fclose(out); return TRUE;
}
DWORD GetCurrentDirectory(DWORD len, char* buf) { if (!getcwd(buf, len)) return 0; return (DWORD)strlen(buf); }
BOOL SetCurrentDirectory(const char* p) { return chdir(host_path(p).c_str()) == 0; }
DWORD GetModuleFileName(HMODULE, char* buf, DWORD len) {
  ssize_t n = readlink("/proc/self/exe", buf, len ? len - 1 : 0);
  if (n < 0) { if (len) buf[0] = 0; return 0; }
  buf[n] = 0; return (DWORD)n;
}
UINT GetWindowsDirectory(char* buf, UINT len) { const char* h = getenv("HOME"); snprintf(buf, len, "%s", h ? h : "."); return (UINT)strlen(buf); }
DWORD GetTempPath(DWORD len, char* buf) { const char* t = getenv("TMPDIR"); snprintf(buf, len, "%s/", t ? t : "/tmp"); return (DWORD)strlen(buf); }
UINT GetTempFileName(const char* dir, const char* prefix, UINT unique, char* out) {
  snprintf(out, MAX_PATH, "%s/%.3sXXXXXX", dir ? dir : "/tmp", prefix ? prefix : "tmp");
  int fd = mkstemp(out); if (fd < 0) return 0; close(fd); return unique ? unique : 1;
}
BOOL GetDiskFreeSpace(const char* root, DWORD* spc, DWORD* bps, DWORD* freeC, DWORD* totalC) {
  struct statvfs v; if (statvfs(root && *root ? host_path(root).c_str() : ".", &v) != 0) return FALSE;
  // Report in 64 KiB "clusters" so the 32-bit counts don't overflow on big disks.
  uint64_t cluster = 65536;
  if (spc) *spc = (DWORD)(cluster / 512); if (bps) *bps = 512;
  if (freeC) *freeC = (DWORD)((uint64_t)v.f_bavail * v.f_frsize / cluster);
  if (totalC) *totalC = (DWORD)((uint64_t)v.f_blocks * v.f_frsize / cluster);
  return TRUE;
}

// File handles wrap a POSIX fd.
static HANDLE fd_handle(int fd) { return (HANDLE)(intptr_t)(fd + 1); }
static int handle_fd(HANDLE h) { return (int)(intptr_t)h - 1; }
HANDLE CreateFile(const char* name, DWORD access, DWORD, void*, DWORD disp, DWORD, HANDLE) {
  int fl = (access & GENERIC_WRITE) ? ((access & GENERIC_READ) ? O_RDWR : O_WRONLY) : O_RDONLY;
  switch (disp) {
    case CREATE_NEW: fl |= O_CREAT | O_EXCL; break;
    case CREATE_ALWAYS: fl |= O_CREAT | O_TRUNC; break;
    case OPEN_ALWAYS: fl |= O_CREAT; break;
    case TRUNCATE_EXISTING: fl |= O_TRUNC; break;
    default: break;
  }
  int fd = open(host_path(name).c_str(), fl, 0644);
  if (fd < 0) { g_lastError = ERROR_FILE_NOT_FOUND; return INVALID_HANDLE_VALUE; }
  return fd_handle(fd);
}
BOOL ReadFile(HANDLE h, void* buf, DWORD n, DWORD* r, void*) { ssize_t k = read(handle_fd(h), buf, n); if (r) *r = k < 0 ? 0 : (DWORD)k; return k >= 0; }
BOOL WriteFile(HANDLE h, const void* buf, DWORD n, DWORD* w, void*) { ssize_t k = write(handle_fd(h), buf, n); if (w) *w = k < 0 ? 0 : (DWORD)k; return k >= 0; }
DWORD SetFilePointer(HANDLE h, LONG dist, LONG* high, DWORD method) {
  off_t off = high ? (off_t)(((uint64_t)(uint32_t)*high << 32) | (uint32_t)dist) : (off_t)dist;
  int wh = method == FILE_BEGIN ? SEEK_SET : (method == FILE_END ? SEEK_END : SEEK_CUR);
  off_t r = lseek(handle_fd(h), off, wh); if (r < 0) return INVALID_FILE_SIZE;
  if (high) *high = (LONG)((uint64_t)r >> 32); return (DWORD)r;
}
DWORD GetFileSize(HANDLE h, DWORD* high) { struct stat s; if (fstat(handle_fd(h), &s) != 0) return INVALID_FILE_SIZE; if (high) *high = (DWORD)((uint64_t)s.st_size >> 32); return (DWORD)s.st_size; }
BOOL FlushFileBuffers(HANDLE h) { return fsync(handle_fd(h)) == 0; }
BOOL GetFileTime(HANDLE h, FILETIME* c, FILETIME* a, FILETIME* w) {
  struct stat s; if (fstat(handle_fd(h), &s) != 0) return FALSE;
  if (c) *c = to_filetime(s.st_mtime); if (a) *a = to_filetime(s.st_atime); if (w) *w = to_filetime(s.st_mtime); return TRUE;
}

// ---- system info -------------------------------------------------------------
void GlobalMemoryStatus(MEMORYSTATUS* ms) {
  memset(ms, 0, sizeof(*ms)); ms->dwLength = sizeof(*ms);
#if defined(__linux__) || defined(__ANDROID__)
  struct sysinfo si; if (sysinfo(&si) == 0) {
    ms->dwTotalPhys = (size_t)si.totalram * si.mem_unit; ms->dwAvailPhys = (size_t)si.freeram * si.mem_unit;
    ms->dwTotalVirtual = ms->dwTotalPhys; ms->dwAvailVirtual = ms->dwAvailPhys;
  }
#endif
}
BOOL GetVersionEx(OSVERSIONINFO* v) { // pretend to be Windows XP (NT 5.1): the code paths the game expects
  v->dwMajorVersion = 5; v->dwMinorVersion = 1; v->dwBuildNumber = 2600; v->dwPlatformId = VER_PLATFORM_WIN32_NT; v->szCSDVersion[0] = 0; return TRUE;
}
BOOL GetUserName(char* buf, DWORD* len) {
  const char* u = getenv("USER"); if (!u) { passwd* pw = getpwuid(getuid()); u = pw ? pw->pw_name : "player"; }
  snprintf(buf, *len, "%s", u); *len = (DWORD)strlen(buf) + 1; return TRUE;
}
BOOL GetComputerName(char* buf, DWORD* len) { if (gethostname(buf, *len) != 0) snprintf(buf, *len, "localhost"); *len = (DWORD)strlen(buf); return TRUE; }
DWORD FormatMessageW(DWORD, const void*, DWORD id, DWORD, wchar_t* buf, DWORD size, va_list*) { swprintf(buf, size, L"error %u", (unsigned)id); return (DWORD)wcslen(buf); }
DWORD FormatMessageW(DWORD, const void*, DWORD id, DWORD, char16_t* buf, DWORD size, va_list*) {
  // 'size' is in characters for the W variant; callers in the game pass sizeof(buffer), so stay well inside it.
  char tmp[64]; snprintf(tmp, sizeof tmp, "error %u", (unsigned)id);
  DWORD n = 0; for (; tmp[n] && n + 1 < size / 2; ++n) buf[n] = (char16_t)tmp[n]; if (size) buf[n] = 0; return n;
}
static int fmt_date(DWORD flags, const SYSTEMTIME* t, char* out, int size) {
  SYSTEMTIME now; if (!t) { GetLocalTime(&now); t = &now; }
  return snprintf(out, size, "%04u-%02u-%02u", t->wYear, t->wMonth, t->wDay);
}
static int fmt_time(DWORD flags, const SYSTEMTIME* t, char* out, int size) {
  SYSTEMTIME now; if (!t) { GetLocalTime(&now); t = &now; }
  if (flags & TIME_NOSECONDS) return snprintf(out, size, "%02u:%02u", t->wHour, t->wMinute);
  return snprintf(out, size, "%02u:%02u:%02u", t->wHour, t->wMinute, t->wSecond);
}
int GetDateFormat(DWORD, DWORD flags, const SYSTEMTIME* t, const char*, char* buf, int size) { char tmp[64]; int n = fmt_date(flags, t, tmp, sizeof tmp); if (!size) return n + 1; snprintf(buf, size, "%s", tmp); return n + 1; }
int GetTimeFormat(DWORD, DWORD flags, const SYSTEMTIME* t, const char*, char* buf, int size) { char tmp[64]; int n = fmt_time(flags, t, tmp, sizeof tmp); if (!size) return n + 1; snprintf(buf, size, "%s", tmp); return n + 1; }
static int widen_out(const char* tmp, int n, char16_t* buf, int size) {
  // The game passes sizeof(buffer) (bytes); never write past size/2 characters.
  int cap = size / 2; if (cap <= 0) return n + 1; int k = 0; for (; k < n && k + 1 < cap; ++k) buf[k] = (char16_t)tmp[k]; buf[k] = 0; return k + 1;
}
int GetDateFormatW(DWORD, DWORD flags, const SYSTEMTIME* t, const char16_t*, char16_t* buf, int size) { char tmp[64]; int n = fmt_date(flags, t, tmp, sizeof tmp); return widen_out(tmp, n, buf, size); }
int GetTimeFormatW(DWORD, DWORD flags, const SYSTEMTIME* t, const char16_t*, char16_t* buf, int size) { char tmp[64]; int n = fmt_time(flags, t, tmp, sizeof tmp); return widen_out(tmp, n, buf, size); }
unsigned int _controlfp(unsigned int newval, unsigned int mask) {
  if (mask & _MCW_RC) {
    unsigned int rc = newval & _MCW_RC;
    fesetround(rc == _RC_DOWN ? FE_DOWNWARD : rc == _RC_UP ? FE_UPWARD : rc == _RC_CHOP ? FE_TOWARDZERO : FE_TONEAREST);
  }
  int r = fegetround();
  return r == FE_DOWNWARD ? _RC_DOWN : r == FE_UPWARD ? _RC_UP : r == FE_TOWARDZERO ? _RC_CHOP : _RC_NEAR;
}
// "My Documents" equivalent: $XDG_DATA_HOME or ~/.local/share (Android: set HOME to app storage).
BOOL SHGetSpecialFolderPath(HWND, char* path, int, BOOL create) {
  const char* x = getenv("XDG_DATA_HOME"); const char* h = getenv("HOME");
  if (x && *x) snprintf(path, MAX_PATH, "%s", x); else snprintf(path, MAX_PATH, "%s/.local/share", h ? h : ".");
  if (create) mkdir(path, 0755);
  return TRUE;
}
// Reading the PE header of a Windows executable: not applicable; report "no header".
bool Get_Image_File_Header(const char*, IMAGE_FILE_HEADER* h) { if (h) memset(h, 0, sizeof(*h)); return false; }
UINT GetDoubleClickTime() { return 500; }
DWORD FormatMessage(DWORD, const void*, DWORD id, DWORD, char* buf, DWORD size, va_list*) { snprintf(buf, size, "error %u", (unsigned)id); return (DWORD)strlen(buf); }

// ---- threads / sync ----------------------------------------------------------
struct ThreadStart { void (*fn)(void*); unsigned (*fnx)(void*); void* arg; };
static void* thread_tramp(void* p) { ThreadStart s = *(ThreadStart*)p; delete (ThreadStart*)p; if (s.fn) s.fn(s.arg); else s.fnx(s.arg); return 0; }
uintptr_t _beginthread(void (*fn)(void*), unsigned stack, void* arg) {
  pthread_t t; pthread_attr_t a; pthread_attr_init(&a); if (stack) pthread_attr_setstacksize(&a, stack);
  int r = pthread_create(&t, &a, thread_tramp, new ThreadStart{fn, 0, arg}); pthread_attr_destroy(&a);
  if (r) return (uintptr_t)-1; pthread_detach(t); return (uintptr_t)t;
}
uintptr_t _beginthreadex(void*, unsigned stack, unsigned (*fn)(void*), void* arg, unsigned, unsigned* id) {
  pthread_t t; pthread_attr_t a; pthread_attr_init(&a); if (stack) pthread_attr_setstacksize(&a, stack);
  int r = pthread_create(&t, &a, thread_tramp, new ThreadStart{0, fn, arg}); pthread_attr_destroy(&a);
  if (r) return 0; if (id) *id = (unsigned)(uintptr_t)t; pthread_detach(t); return (uintptr_t)t;
}
namespace { struct CreateThreadStart { LPTHREAD_START_ROUTINE fn; void* arg; }; }
static void* create_thread_tramp(void* p) { CreateThreadStart s = *(CreateThreadStart*)p; delete (CreateThreadStart*)p; s.fn(s.arg); return 0; }
HANDLE CreateThread(void*, size_t stack, LPTHREAD_START_ROUTINE fn, void* arg, DWORD, DWORD* id) {
  pthread_t t; pthread_attr_t a; pthread_attr_init(&a); if (stack) pthread_attr_setstacksize(&a, stack);
  int r = pthread_create(&t, &a, create_thread_tramp, new CreateThreadStart{fn, arg}); pthread_attr_destroy(&a);
  if (r) return 0;
  pthread_detach(t);
  if (id) *id = (DWORD)(uintptr_t)t;
  static char token; return &token;   // non-NULL "success" handle; CloseHandle ignores it
}
// Kernel sync objects. Named mutexes are used only to detect a second running
// instance; one process per device on Android makes that moot, so names are ignored.
// Every object is a SyncObj so WaitForSingleObject can tell mutexes and events apart.
namespace {
struct SyncObj {
  enum Kind { MUTEX = 0x4D555458, EVENT = 0x45564E54 } kind;
  pthread_mutex_t m; pthread_cond_t c;
  bool signaled, manualReset;        // events
  pthread_t owner; int depth;        // mutexes (recursive, like Win32)
};
SyncObj* sync_new(SyncObj::Kind k) {
  SyncObj* o = new SyncObj(); o->kind = k;
  pthread_mutex_init(&o->m, 0); pthread_cond_init(&o->c, 0); return o;
}
bool is_sync(HANDLE h) { if (!h || (intptr_t)h < 4096) return false; SyncObj* o = (SyncObj*)h; return o->kind == SyncObj::MUTEX || o->kind == SyncObj::EVENT; }
bool try_take(SyncObj* o) {   // call with o->m held
  if (o->kind == SyncObj::EVENT) { if (!o->signaled) return false; if (!o->manualReset) o->signaled = false; return true; }
  if (o->depth == 0 || pthread_equal(o->owner, pthread_self())) { o->owner = pthread_self(); ++o->depth; return true; }
  return false;
}
}
HANDLE CreateMutex(void*, BOOL owner, const char*) {
  SyncObj* o = sync_new(SyncObj::MUTEX); if (owner) { o->owner = pthread_self(); o->depth = 1; } g_lastError = 0; return o;
}
BOOL ReleaseMutex(HANDLE h) {
  if (!is_sync(h)) return FALSE; SyncObj* o = (SyncObj*)h;
  pthread_mutex_lock(&o->m);
  BOOL ok = o->depth > 0 && pthread_equal(o->owner, pthread_self());
  if (ok && --o->depth == 0) pthread_cond_broadcast(&o->c);
  pthread_mutex_unlock(&o->m); return ok;
}
HANDLE CreateEvent(void*, BOOL manualReset, BOOL initialState, const char*) {
  SyncObj* o = sync_new(SyncObj::EVENT); o->manualReset = manualReset; o->signaled = initialState; g_lastError = 0; return o;
}
HANDLE OpenEvent(DWORD, BOOL, const char*) { g_lastError = ERROR_FILE_NOT_FOUND; return 0; }   // no cross-process events
BOOL SetEvent(HANDLE h) { if (!is_sync(h)) return FALSE; SyncObj* o = (SyncObj*)h; pthread_mutex_lock(&o->m); o->signaled = true; pthread_cond_broadcast(&o->c); pthread_mutex_unlock(&o->m); return TRUE; }
BOOL ResetEvent(HANDLE h) { if (!is_sync(h)) return FALSE; SyncObj* o = (SyncObj*)h; pthread_mutex_lock(&o->m); o->signaled = false; pthread_mutex_unlock(&o->m); return TRUE; }
DWORD WaitForSingleObject(HANDLE h, DWORD ms) {
  if (!is_sync(h)) return WAIT_FAILED;
  SyncObj* o = (SyncObj*)h;
  pthread_mutex_lock(&o->m);
  timespec deadline; clock_gettime(CLOCK_REALTIME, &deadline);
  deadline.tv_sec += ms / 1000; deadline.tv_nsec += (long)(ms % 1000) * 1000000L;
  if (deadline.tv_nsec >= 1000000000L) { deadline.tv_sec++; deadline.tv_nsec -= 1000000000L; }
  DWORD r = WAIT_OBJECT_0;
  while (!try_take(o)) {
    if (ms == 0) { r = WAIT_TIMEOUT; break; }
    if (ms == INFINITE) pthread_cond_wait(&o->c, &o->m);
    else if (pthread_cond_timedwait(&o->c, &o->m, &deadline) == ETIMEDOUT) { if (!try_take(o)) r = WAIT_TIMEOUT; break; }
  }
  pthread_mutex_unlock(&o->m); return r;
}
BOOL CloseHandle(HANDLE h) {
  if (!h || h == INVALID_HANDLE_VALUE) return FALSE;
  if ((intptr_t)h < 4096) return close(handle_fd(h)) == 0;          // file handle (fd + 1)
  if (is_sync(h)) { SyncObj* o = (SyncObj*)h; o->kind = (SyncObj::Kind)0; pthread_mutex_destroy(&o->m); pthread_cond_destroy(&o->c); delete o; }
  return TRUE;
}
// ---- file information ----------------------------------------------------------
BOOL GetFileInformationByHandle(HANDLE h, BY_HANDLE_FILE_INFORMATION* info) {
  struct stat s; if (fstat(handle_fd(h), &s) != 0) return FALSE;
  memset(info, 0, sizeof(*info));
  info->dwFileAttributes = S_ISDIR(s.st_mode) ? FILE_ATTRIBUTE_DIRECTORY : FILE_ATTRIBUTE_NORMAL;
  info->ftCreationTime = to_filetime(s.st_mtime); info->ftLastAccessTime = to_filetime(s.st_atime); info->ftLastWriteTime = to_filetime(s.st_mtime);
  info->nFileSizeLow = (DWORD)s.st_size; info->nFileSizeHigh = (DWORD)((uint64_t)s.st_size >> 32); info->nNumberOfLinks = (DWORD)s.st_nlink;
  return TRUE;
}
BOOL SetFileTime(HANDLE h, const FILETIME*, const FILETIME* access, const FILETIME* write) {
  timespec ts[2];
  const FILETIME* f[2] = { access, write };
  for (int i = 0; i < 2; ++i) {
    if (!f[i]) { ts[i].tv_sec = 0; ts[i].tv_nsec = UTIME_OMIT; continue; }
    uint64_t v = ft64(f[i]) - EPOCH_DIFF; ts[i].tv_sec = (time_t)(v / 10000000ull); ts[i].tv_nsec = (long)(v % 10000000ull) * 100;
  }
  return futimens(handle_fd(h), ts) == 0;
}
// MS-DOS date/time: date = (year-1980)<<9 | month<<5 | day ; time = hour<<11 | min<<5 | sec/2 (local time).
BOOL FileTimeToDosDateTime(const FILETIME* f, WORD* date, WORD* tm) {
  time_t sec = (time_t)((ft64(f) - EPOCH_DIFF) / 10000000ull); struct tm t; localtime_r(&sec, &t);
  if (t.tm_year < 80) return FALSE;
  *date = (WORD)(((t.tm_year - 80) << 9) | ((t.tm_mon + 1) << 5) | t.tm_mday);
  *tm = (WORD)((t.tm_hour << 11) | (t.tm_min << 5) | (t.tm_sec / 2)); return TRUE;
}
BOOL DosDateTimeToFileTime(WORD date, WORD tm, FILETIME* f) {
  struct tm t; memset(&t, 0, sizeof t);
  t.tm_year = ((date >> 9) & 0x7F) + 80; t.tm_mon = ((date >> 5) & 0xF) - 1; t.tm_mday = date & 0x1F;
  t.tm_hour = (tm >> 11) & 0x1F; t.tm_min = (tm >> 5) & 0x3F; t.tm_sec = (tm & 0x1F) * 2; t.tm_isdst = -1;
  time_t sec = mktime(&t); if (sec == (time_t)-1) return FALSE; *f = to_filetime(sec); return TRUE;
}
#endif
