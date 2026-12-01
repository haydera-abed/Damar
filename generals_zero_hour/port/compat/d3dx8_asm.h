// GZH_PORT: assembler for Direct3D 8 shader assembly (vs.1.0/1.1, ps.1.0-1.4).
// Produces the same token stream D3DXAssembleShader did, which DXVK's D3D8 front end
// consumes. Independent of Win32/DXVK headers so it can also run as a command-line tool.
#pragma once
#include <cstdint>
#include <string>
#include <vector>

namespace gzh_asm {

struct Result {
  std::vector<uint32_t> code;       // shader tokens: version ... end
  std::vector<uint32_t> constants;  // vs only: D3DVSD_CONST declaration tokens for `def`
  std::string errors;               // "line N: message" lines; empty on success
  bool ok() const { return errors.empty(); }
};

// `source` is assembly text. `includeDir` is where `#include "x"` is looked up
// (empty: the current directory). `defines` are NAME=VALUE pairs set before parsing.
Result assemble(const std::string& source, const std::string& includeDir,
                const std::vector<std::pair<std::string, std::string>>& defines = {});

// Reads `path` and assembles it, resolving includes next to the file.
Result assembleFile(const std::string& path,
                    const std::vector<std::pair<std::string, std::string>>& defines = {});

}  // namespace gzh_asm
