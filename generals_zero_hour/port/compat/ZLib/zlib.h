// GZH_PORT: use the system zlib (Linux) / NDK zlib (Android) instead of the bundled
// 1.1.4 copy, which is not part of the source release.
// The game was built with Z_PREFIX (z_-prefixed names) and has its own 'Byte' type;
// keep zlib's typedef out of the way and map the prefixed names to the plain ones.
#pragma once
#define Byte zlib_Byte
#include <zlib.h>
#undef Byte
#define z_compress compress
#define z_compress2 compress2
#define z_compressBound compressBound
#define z_uncompress uncompress
