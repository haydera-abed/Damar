// GZH_PORT: the multibyte (DBCS) helpers used by the IME code. Outside Windows
// text input arrives as UTF-8; count characters, not bytes.
#pragma once
#include <cstddef>
inline size_t _mbsnccnt(const unsigned char* s, size_t nbytes) {
  size_t n = 0; for (size_t i = 0; i < nbytes && s[i]; ++i) if ((s[i] & 0xC0) != 0x80) ++n; return n;
}
