// GZH_PORT: the DDS loader (WW3D2/ddsfile.cpp) uses its own copies of the DX7
// surface structures and needs only these caps flags from DirectDraw. Values are
// those stored in DDS file headers (the DDS format is publicly documented).
#pragma once
#include "win32_compat.h"
#ifndef DDSCAPS2_CUBEMAP
#define DDSCAPS2_CUBEMAP 0x00000200u
#endif
#ifndef DDSCAPS2_VOLUME
#define DDSCAPS2_VOLUME  0x00200000u
#endif
