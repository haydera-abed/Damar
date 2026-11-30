#pragma once
#include "win32_compat.h"
#if defined(GZH_USE_DXVK) && !defined(_WIN32)
// GZH_PORT: also take DXVK Native's version (COM IUnknown etc. for its D3D headers)
#include_next <windows.h>
#endif
