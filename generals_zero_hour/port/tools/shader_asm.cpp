// GZH_PORT: command-line front end for the D3D8 shader assembler (compat/d3dx8_asm.*).
//   gzh_shader_asm [-DNAME[=VALUE]]... input.nvp|.nvv|.vsh|.psh [output.pso|.vso]
// Without an output file it prints the tokens, one instruction per line.
#include "../compat/d3dx8_asm.h"

#include <cstdio>
#include <cstring>
#include <string>
#include <vector>

int main(int argc, char** argv) {
  std::vector<std::pair<std::string, std::string>> defines;
  std::vector<std::string> files;
  for (int i = 1; i < argc; ++i) {
    if (std::strncmp(argv[i], "-D", 2) == 0) {
      std::string d = argv[i] + 2;
      size_t eq = d.find('=');
      defines.push_back(eq == std::string::npos ? std::make_pair(d, std::string("1"))
                                                : std::make_pair(d.substr(0, eq), d.substr(eq + 1)));
    } else {
      files.push_back(argv[i]);
    }
  }
  if (files.empty() || files.size() > 2) {
    std::fprintf(stderr, "usage: %s [-DNAME[=VALUE]]... input [output]\n", argv[0]);
    return 2;
  }
  gzh_asm::Result r = gzh_asm::assembleFile(files[0], defines);
  if (!r.ok()) {
    std::fprintf(stderr, "%s:\n%s", files[0].c_str(), r.errors.c_str());
    return 1;
  }
  if (files.size() == 2) {
    FILE* f = std::fopen(files[1].c_str(), "wb");
    if (!f || std::fwrite(r.code.data(), 4, r.code.size(), f) != r.code.size()) {
      std::fprintf(stderr, "cannot write %s\n", files[1].c_str());
      return 1;
    }
    std::fclose(f);
    return 0;
  }
  for (size_t i = 0; i < r.code.size(); ++i) {
    bool newLine = i == 0 || !(r.code[i] & 0x80000000u) || r.code[i] == 0x0000FFFFu;
    std::printf("%s%08x", i == 0 ? "" : newLine ? "\n" : " ", r.code[i]);
  }
  std::printf("\n");
  if (!r.constants.empty()) {
    std::printf("constants:");
    for (uint32_t t : r.constants) std::printf(" %08x", t);
    std::printf("\n");
  }
  return 0;
}
