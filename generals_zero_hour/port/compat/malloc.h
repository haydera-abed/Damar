#pragma once
// GZH_PORT: also include the system header of the same name (Android's C library
// relies on <malloc.h>), plus the Win32 compatibility layer.
#include_next <malloc.h>
#include "win32_compat.h"
