// GZH_PORT: portable replacement for GameEngine/Source/Common/System/StackDump.cpp
// (which uses the Windows debug-help library). Implements the same API from
// Common/StackDump.h with the unwinder that both Linux and Android provide.
#ifndef _WIN32
#include "PreRTS.h"
#include "Common/StackDump.h"
#include <unwind.h>
#include <dlfcn.h>
#include <cxxabi.h>
#include <cstdio>
#include <cstdlib>

AsciiString g_LastErrorDump;

namespace {
struct Collect { void** out; unsigned count, skip, n; };
_Unwind_Reason_Code step(struct _Unwind_Context* ctx, void* arg) {
  Collect* c = (Collect*)arg;
  uintptr_t pc = _Unwind_GetIP(ctx);
  if (!pc) return _URC_END_OF_STACK;
  if (c->skip) { --c->skip; return _URC_NO_REASON; }
  if (c->n >= c->count) return _URC_END_OF_STACK;
  c->out[c->n++] = (void*)pc;
  return _URC_NO_REASON;
}
void describe(void* addr, char* line, size_t size) {
  Dl_info info;
  if (dladdr(addr, &info) && info.dli_sname) {
    int status = 0;
    char* demangled = abi::__cxa_demangle(info.dli_sname, 0, 0, &status);
    snprintf(line, size, "  %p %s+0x%lx (%s)", addr, status == 0 && demangled ? demangled : info.dli_sname,
             (unsigned long)((char*)addr - (char*)info.dli_saddr), info.dli_fname ? info.dli_fname : "?");
    free(demangled);
  } else {
    snprintf(line, size, "  %p", addr);
  }
}
}

void FillStackAddresses(void** addresses, unsigned int count, unsigned int skip) {
  for (unsigned i = 0; i < count; ++i) addresses[i] = 0;
  Collect c = { addresses, count, skip + 1, 0 };   // +1: this function
  _Unwind_Backtrace(step, &c);
}

void StackDumpFromAddresses(void** addresses, unsigned int count, void (*callback)(const char*)) {
  char line[512];
  for (unsigned i = 0; i < count && addresses[i]; ++i) {
    describe(addresses[i], line, sizeof line);
    if (callback) callback(line);
  }
}

void StackDump(void (*callback)(const char*)) {
  void* addrs[64];
  FillStackAddresses(addrs, 64, 1);
  StackDumpFromAddresses(addrs, 64, callback);
}

void StackDumpFromContext(DWORD, DWORD, DWORD, void (*callback)(const char*)) {
  StackDump(callback);   // register context from a Windows exception is not available here
}

void GetFunctionDetails(void* pointer, char* name, char* filename, unsigned int* linenumber, unsigned int* address) {
  Dl_info info;
  bool ok = dladdr(pointer, &info) != 0;
  if (name) strcpy(name, ok && info.dli_sname ? info.dli_sname : "<unknown>");
  if (filename) strcpy(filename, ok && info.dli_fname ? info.dli_fname : "<unknown>");
  if (linenumber) *linenumber = 0;
  if (address) *address = (unsigned int)(uintptr_t)pointer;
}

void DumpExceptionInfo(unsigned int, EXCEPTION_POINTERS*) {}
#endif
