// GZH_PORT: the LZH-Light library behind NoxCompress.cpp is not part of the source
// release. Until a properly licensed copy is added, the NOXLZH method reports
// failure; the game's default method (RefPack) and zlib are unaffected.
#include "Lib/BaseType.h"
#include "LZHCompress/NoxCompress.h"

Bool DecompressFile(char*, char*) { return FALSE; }
Bool CompressFile(char*, char*) { return FALSE; }
Bool CompressPacket(char*, char*) { return FALSE; }
Bool DecompressPacket(char*, char*) { return FALSE; }
UnsignedInt CalcNewSize(UnsignedInt rawSize) { return rawSize; }
Bool DecompressMemory(void*, Int, void*, Int& outSize) { outSize = 0; return FALSE; }
Bool CompressMemory(void*, Int, void*, Int& outSize) { outSize = 0; return FALSE; }
