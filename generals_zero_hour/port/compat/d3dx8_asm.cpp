// GZH_PORT: Direct3D 8 shader assembler. See d3dx8_asm.h.
//
// Token layout (D3D8, shader model 1.x):
//   version   0xFFFE0000 (vs) / 0xFFFF0000 (ps) | major << 8 | minor
//   opcode    bits 0-15, bit 30 = co-issue (ps '+'); no length field before SM2
//   dest      bit 31 | type << 28 | result modifier (20-23) | shift (24-27) | mask (16-19) | reg
//   source    bit 31 | type << 28 | modifier (24-27) | swizzle (16-23) | relative (13) | reg
//   end       0x0000FFFF
#include "d3dx8_asm.h"

#include <cctype>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <map>
#include <sstream>

namespace gzh_asm {
namespace {

// ---- token constants ------------------------------------------------------------------------
enum RegType : uint32_t {
  REG_TEMP = 0, REG_INPUT = 1, REG_CONST = 2, REG_ADDR_TEXTURE = 3,
  REG_RASTOUT = 4, REG_ATTROUT = 5, REG_TEXCRDOUT = 6,
};
const uint32_t PARAM_BIT = 0x80000000u;
const uint32_t COISSUE = 0x40000000u;
const uint32_t RELATIVE = 1u << 13;
const uint32_t RESULT_SAT = 1u << 20;
const uint32_t SWIZZLE_IDENTITY = 0xE4;  // .xyzw

enum SrcMod : uint32_t {
  SM_NONE = 0, SM_NEG, SM_BIAS, SM_BIASNEG, SM_SIGN, SM_SIGNNEG, SM_COMP, SM_X2, SM_X2NEG,
  SM_DZ, SM_DW,
};

enum Stage { VS = 1, PS = 2, BOTH = 3 };

struct OpInfo {
  const char* name;
  uint32_t opcode;
  int stages;
  int minArgs, maxArgs;  // operand count including the destination
};

const OpInfo kOps[] = {
  {"nop", 0, BOTH, 0, 0},       {"mov", 1, BOTH, 2, 2},       {"add", 2, BOTH, 3, 3},
  {"sub", 3, BOTH, 3, 3},       {"mad", 4, BOTH, 4, 4},       {"mul", 5, BOTH, 3, 3},
  {"rcp", 6, VS, 2, 2},         {"rsq", 7, VS, 2, 2},         {"dp3", 8, BOTH, 3, 3},
  {"dp4", 9, BOTH, 3, 3},       {"min", 10, VS, 3, 3},        {"max", 11, VS, 3, 3},
  {"slt", 12, VS, 3, 3},        {"sge", 13, VS, 3, 3},        {"exp", 14, VS, 2, 2},
  {"log", 15, VS, 2, 2},        {"lit", 16, VS, 2, 2},        {"dst", 17, VS, 3, 3},
  {"lrp", 18, PS, 4, 4},        {"frc", 19, VS, 2, 2},        {"m4x4", 20, VS, 3, 3},
  {"m4x3", 21, VS, 3, 3},       {"m3x4", 22, VS, 3, 3},       {"m3x3", 23, VS, 3, 3},
  {"m3x2", 24, VS, 3, 3},       {"texcoord", 64, PS, 1, 2},   {"texcrd", 64, PS, 2, 2},
  {"texkill", 65, PS, 1, 1},    {"tex", 66, PS, 1, 1},        {"texld", 66, PS, 2, 2},
  {"texbem", 67, PS, 2, 2},     {"texbeml", 68, PS, 2, 2},    {"texreg2ar", 69, PS, 2, 2},
  {"texreg2gb", 70, PS, 2, 2},  {"texm3x2pad", 71, PS, 2, 2}, {"texm3x2tex", 72, PS, 2, 2},
  {"texm3x3pad", 73, PS, 2, 2}, {"texm3x3tex", 74, PS, 2, 2}, {"texm3x3spec", 76, PS, 3, 3},
  {"texm3x3vspec", 77, PS, 2, 2}, {"expp", 78, VS, 2, 2},     {"logp", 79, VS, 2, 2},
  {"cnd", 80, PS, 4, 4},        {"texreg2rgb", 82, PS, 2, 2}, {"texdp3tex", 83, PS, 2, 2},
  {"texm3x2depth", 84, PS, 2, 2}, {"texdp3", 85, PS, 2, 2},   {"texm3x3", 86, PS, 2, 2},
  {"texdepth", 87, PS, 1, 1},   {"cmp", 88, PS, 4, 4},        {"bem", 89, PS, 3, 3},
  {"phase", 0xFFFD, PS, 0, 0},
};

std::string lower(std::string s) {
  for (auto& c : s) c = (char)std::tolower((unsigned char)c);
  return s;
}
std::string trim(const std::string& s) {
  size_t a = 0, b = s.size();
  while (a < b && std::isspace((unsigned char)s[a])) ++a;
  while (b > a && std::isspace((unsigned char)s[b - 1])) --b;
  return s.substr(a, b - a);
}
bool isIdentStart(char c) { return std::isalpha((unsigned char)c) || c == '_'; }
bool isIdentChar(char c) { return std::isalnum((unsigned char)c) || c == '_'; }

// ---- preprocessor ---------------------------------------------------------------------------
struct Line {
  int number;
  std::string text;
};

class Preprocessor {
 public:
  Preprocessor(std::string& errors) : errors_(errors) {}
  std::map<std::string, std::string> macros;

  void run(const std::string& source, const std::string& dir, const std::string& file, int depth,
           std::vector<Line>& out) {
    if (depth > 16) {
      error(file, 0, "#include nested too deeply");
      return;
    }
    std::vector<std::string> lines = splitLines(source);
    bool inBlockComment = false;
    size_t condDepth = conds_.size();
    for (size_t i = 0; i < lines.size(); ++i) {
      int lineNo = (int)i + 1;
      std::string text = lines[i];
      // Join backslash continuations.
      while (!text.empty() && text.back() == '\\' && i + 1 < lines.size()) {
        text.pop_back();
        text += " " + lines[++i];
      }
      text = stripComments(text, inBlockComment);
      std::string t = trim(text);
      if (!t.empty() && t[0] == '#') {
        directive(t.substr(1), dir, file, lineNo, depth, out);
        continue;
      }
      if (!active() || t.empty()) continue;
      out.push_back({depth == 0 ? lineNo : 0, expand(t, 0)});
    }
    if (conds_.size() != condDepth) {
      error(file, (int)lines.size(), "missing #endif");
      conds_.resize(condDepth);
    }
  }

 private:
  struct Cond {
    bool parentActive, taken, active;
  };
  std::vector<Cond> conds_;
  std::string& errors_;

  bool active() const { return conds_.empty() || conds_.back().active; }

  void error(const std::string& file, int line, const std::string& msg) {
    std::ostringstream os;
    os << (file.empty() ? "" : file + "(") << line << (file.empty() ? ": " : "): ") << msg << "\n";
    errors_ += os.str();
  }

  static std::vector<std::string> splitLines(const std::string& s) {
    std::vector<std::string> lines;
    std::string cur;
    for (char c : s) {
      if (c == '\n') {
        lines.push_back(cur);
        cur.clear();
      } else if (c != '\r') {
        cur += c;
      }
    }
    if (!cur.empty()) lines.push_back(cur);
    return lines;
  }

  // Removes /* */, // and ; comments (the last two are both line comments in shader asm).
  static std::string stripComments(const std::string& s, bool& inBlock) {
    std::string out;
    for (size_t i = 0; i < s.size(); ++i) {
      if (inBlock) {
        if (s[i] == '*' && i + 1 < s.size() && s[i + 1] == '/') {
          inBlock = false;
          ++i;
        }
        continue;
      }
      if (s[i] == '/' && i + 1 < s.size() && s[i + 1] == '*') {
        inBlock = true;
        ++i;
        out += ' ';
        continue;
      }
      if (s[i] == '/' && i + 1 < s.size() && s[i + 1] == '/') break;
      if (s[i] == ';') break;
      out += s[i];
    }
    return out;
  }

 public:
  // D3DX8 also expanded a macro joined to a source modifier: "TEX_NORMALMAP_bx2" with
  // TEX_NORMALMAP = t0 becomes "t0_bx2".
  bool expandWithModifier(const std::string& id, std::string& out) {
    static const char* kSuffixes[] = {"_bx2", "_bias", "_x2", "_dz", "_db", "_dw", "_da"};
    for (const char* suf : kSuffixes) {
      size_t n = std::strlen(suf);
      if (id.size() > n && lower(id.substr(id.size() - n)) == suf) {
        auto it = macros.find(id.substr(0, id.size() - n));
        if (it == macros.end()) continue;
        out += it->second + id.substr(id.size() - n);
        return true;
      }
    }
    return false;
  }

  std::string expand(const std::string& s, int depth) {
    if (depth > 32) return s;
    std::string out;
    bool changed = false;
    for (size_t i = 0; i < s.size();) {
      // Numbers like 1.0e5 or 0x10 must not have their tails treated as identifiers.
      if (std::isdigit((unsigned char)s[i])) {
        while (i < s.size() && (isIdentChar(s[i]) || s[i] == '.')) out += s[i++];
        continue;
      }
      if (isIdentStart(s[i])) {
        size_t j = i;
        while (j < s.size() && isIdentChar(s[j])) ++j;
        std::string id = s.substr(i, j - i);
        // A swizzle/mask after '.' is never a macro (e.g. "r0.x" with "x" defined).
        bool afterDot = !out.empty() && out.back() == '.';
        auto it = afterDot ? macros.end() : macros.find(id);
        if (it != macros.end()) {
          out += it->second;
          changed = true;
        } else if (!afterDot && expandWithModifier(id, out)) {
          changed = true;
        } else {
          out += id;
        }
        i = j;
        continue;
      }
      out += s[i++];
    }
    return changed ? expand(out, depth + 1) : out;
  }

 private:
  void directive(const std::string& body, const std::string& dir, const std::string& file, int line,
                 int depth, std::vector<Line>& out) {
    std::string b = trim(body);
    size_t sp = 0;
    while (sp < b.size() && isIdentChar(b[sp])) ++sp;
    std::string name = b.substr(0, sp);
    std::string rest = trim(b.substr(sp));

    if (name == "ifdef" || name == "ifndef") {
      bool defined = macros.count(firstIdent(rest)) != 0;
      bool cond = (name == "ifdef") ? defined : !defined;
      bool parent = active();
      conds_.push_back({parent, cond, parent && cond});
      return;
    }
    if (name == "if") {
      bool parent = active();
      bool cond = parent ? evalCondition(rest, file, line) : false;
      conds_.push_back({parent, cond, parent && cond});
      return;
    }
    if (name == "elif") {
      if (conds_.empty()) return error(file, line, "#elif without #if");
      Cond& c = conds_.back();
      bool cond = (!c.taken && c.parentActive) ? evalCondition(rest, file, line) : false;
      c.active = c.parentActive && !c.taken && cond;
      c.taken = c.taken || cond;
      return;
    }
    if (name == "else") {
      if (conds_.empty()) return error(file, line, "#else without #if");
      Cond& c = conds_.back();
      c.active = c.parentActive && !c.taken;
      c.taken = true;
      return;
    }
    if (name == "endif") {
      if (conds_.empty()) return error(file, line, "#endif without #if");
      conds_.pop_back();
      return;
    }
    if (!active()) return;

    if (name == "define") {
      std::string id = firstIdent(rest);
      if (id.empty()) return error(file, line, "#define without a name");
      std::string value = trim(rest.substr(id.size()));
      if (!value.empty() && rest[id.size()] == '(') {
        return error(file, line, "function-like macros are not supported: " + id);
      }
      macros[id] = value;
      return;
    }
    if (name == "undef") {
      macros.erase(firstIdent(rest));
      return;
    }
    if (name == "include") {
      if (rest.size() < 2 || (rest[0] != '"' && rest[0] != '<')) {
        return error(file, line, "bad #include");
      }
      char close = rest[0] == '"' ? '"' : '>';
      size_t end = rest.find(close, 1);
      if (end == std::string::npos) return error(file, line, "bad #include");
      std::string inc = rest.substr(1, end - 1);
      for (auto& c : inc) if (c == '\\') c = '/';
      std::string path = dir.empty() ? inc : dir + "/" + inc;
      std::string text;
      if (!readFile(path, text)) return error(file, line, "cannot open include file " + path);
      std::string incDir = path.find('/') == std::string::npos ? "" : path.substr(0, path.rfind('/'));
      run(text, incDir, inc, depth + 1, out);
      return;
    }
    // #pragma, #line, #error and friends: ignored.
    if (name == "error") error(file, line, "#error " + rest);
  }

  static std::string firstIdent(const std::string& s) {
    size_t i = 0;
    while (i < s.size() && isIdentChar(s[i])) ++i;
    return s.substr(0, i);
  }

  // #if expression: integers, defined(X), ! && || == != < > <= >= + - and parentheses.
  bool evalCondition(const std::string& expr, const std::string& file, int line) {
    // Replace defined(X) / defined X first, so the names survive macro expansion.
    std::string s;
    for (size_t i = 0; i < expr.size();) {
      if (expr.compare(i, 7, "defined") == 0 && (i + 7 >= expr.size() || !isIdentChar(expr[i + 7])) &&
          (i == 0 || !isIdentChar(expr[i - 1]))) {
        size_t j = i + 7;
        while (j < expr.size() && std::isspace((unsigned char)expr[j])) ++j;
        bool paren = j < expr.size() && expr[j] == '(';
        if (paren) ++j;
        while (j < expr.size() && std::isspace((unsigned char)expr[j])) ++j;
        size_t k = j;
        while (k < expr.size() && isIdentChar(expr[k])) ++k;
        s += macros.count(expr.substr(j, k - j)) ? "1" : "0";
        if (paren) {
          while (k < expr.size() && expr[k] != ')') ++k;
          if (k < expr.size()) ++k;
        }
        i = k;
        continue;
      }
      s += expr[i++];
    }
    s = expand(s, 0);
    ExprParser p{s, 0, false};
    long v = p.parseOr();
    if (p.bad) error(file, line, "cannot evaluate #if " + expr);
    return v != 0;
  }

 public:
  static bool readFile(const std::string& path, std::string& text) {
    std::ifstream f(path, std::ios::binary);
    if (!f) return false;
    std::ostringstream ss;
    ss << f.rdbuf();
    text = ss.str();
    return true;
  }

  // Small integer expression parser, shared with register index expressions like c[A + 1].
  struct ExprParser {
    const std::string& s;
    size_t p;
    bool bad;
    void ws() { while (p < s.size() && std::isspace((unsigned char)s[p])) ++p; }
    bool eat(const char* tok) {
      ws();
      size_t n = std::strlen(tok);
      if (s.compare(p, n, tok) == 0) {
        p += n;
        return true;
      }
      return false;
    }
    long parseOr() {
      long v = parseAnd();
      while (eat("||")) { long r = parseAnd(); v = (v || r); }
      return v;
    }
    long parseAnd() {
      long v = parseCmp();
      while (eat("&&")) { long r = parseCmp(); v = (v && r); }
      return v;
    }
    long parseCmp() {
      long v = parseAdd();
      for (;;) {
        if (eat("==")) v = (v == parseAdd());
        else if (eat("!=")) v = (v != parseAdd());
        else if (eat("<=")) v = (v <= parseAdd());
        else if (eat(">=")) v = (v >= parseAdd());
        else if (eat("<")) v = (v < parseAdd());
        else if (eat(">")) v = (v > parseAdd());
        else return v;
      }
    }
    long parseAdd() {
      long v = parseMul();
      for (;;) {
        if (eat("+")) v += parseMul();
        else if (eat("-")) v -= parseMul();
        else return v;
      }
    }
    long parseMul() {
      long v = parseUnary();
      for (;;) {
        if (eat("*")) v *= parseUnary();
        else if (eat("/")) { long d = parseUnary(); v = d ? v / d : (bad = true, 0); }
        else return v;
      }
    }
    long parseUnary() {
      if (eat("!")) return !parseUnary();
      if (eat("-")) return -parseUnary();
      if (eat("+")) return parseUnary();
      if (eat("(")) {
        long v = parseOr();
        if (!eat(")")) bad = true;
        return v;
      }
      ws();
      if (p < s.size() && std::isdigit((unsigned char)s[p])) {
        char* end = nullptr;
        long v = std::strtol(s.c_str() + p, &end, 0);
        p = end - s.c_str();
        while (p < s.size() && (s[p] == 'u' || s[p] == 'U' || s[p] == 'l' || s[p] == 'L')) ++p;
        return v;
      }
      if (p < s.size() && isIdentStart(s[p])) {  // undefined identifier in #if: 0
        while (p < s.size() && isIdentChar(s[p])) ++p;
        return 0;
      }
      bad = true;
      return 0;
    }
  };
};

// ---- assembler ------------------------------------------------------------------------------
class Assembler {
 public:
  Assembler(Result& r) : r_(r) {}

  void run(const std::vector<Line>& lines) {
    bool haveVersion = false;
    for (const Line& l : lines) {
      line_ = l.number;
      std::string text = trim(l.text);
      if (text.empty()) continue;
      if (!haveVersion) {
        if (!parseVersion(text)) {
          error("shader version (vs.1.1 / ps.1.1 ...) expected, found '" + text + "'");
          return;
        }
        haveVersion = true;
        continue;
      }
      instruction(text);
    }
    if (!haveVersion) {
      error("empty shader");
      return;
    }
    r_.code.push_back(0x0000FFFF);
  }

 private:
  Result& r_;
  int line_ = 0;
  bool ps_ = false;
  int major_ = 1, minor_ = 1;

  void error(const std::string& msg) {
    std::ostringstream os;
    os << "line " << line_ << ": " << msg << "\n";
    r_.errors += os.str();
  }

  bool parseVersion(const std::string& text) {
    std::string t = lower(text);
    for (auto& c : t) if (c == '_') c = '.';
    int maj = 0, min = 0;
    char kind[3] = {0};
    if (std::sscanf(t.c_str(), "%2[vsp].%d.%d", kind, &maj, &min) != 3) return false;
    if (std::strcmp(kind, "vs") == 0) ps_ = false;
    else if (std::strcmp(kind, "ps") == 0) ps_ = true;
    else return false;
    if (maj != 1 || (ps_ ? min > 4 : min > 1)) {
      error("unsupported shader version " + text + " (this assembler handles vs.1.x and ps.1.x)");
    }
    major_ = maj;
    minor_ = min;
    r_.code.push_back((ps_ ? 0xFFFF0000u : 0xFFFE0000u) | (uint32_t)(maj << 8) | (uint32_t)min);
    return true;
  }

  static std::vector<std::string> splitOperands(const std::string& s) {
    std::vector<std::string> ops;
    std::string cur;
    int bracket = 0;
    for (char c : s) {
      if (c == '[') ++bracket;
      if (c == ']') --bracket;
      if (c == ',' && bracket == 0) {
        ops.push_back(trim(cur));
        cur.clear();
        continue;
      }
      cur += c;
    }
    if (!trim(cur).empty() || !ops.empty()) ops.push_back(trim(cur));
    return ops;
  }

  void instruction(const std::string& text) {
    std::string t = text;
    uint32_t coissue = 0;
    if (t[0] == '+') {
      if (!ps_) error("co-issue '+' is only valid in pixel shaders");
      coissue = COISSUE;
      t = trim(t.substr(1));
    }
    size_t sp = 0;
    while (sp < t.size() && !std::isspace((unsigned char)t[sp])) ++sp;
    std::string mnemonic = lower(t.substr(0, sp));
    std::vector<std::string> operands = splitOperands(t.substr(sp));

    // Instruction modifiers: mul_x2_sat ...
    uint32_t resultMod = 0, shift = 0;
    std::string base = mnemonic;
    size_t us = mnemonic.find('_');
    if (us != std::string::npos) {
      base = mnemonic.substr(0, us);
      std::string mods = mnemonic.substr(us);
      size_t p = 0;
      while (p < mods.size()) {
        size_t q = mods.find('_', p + 1);
        std::string m = mods.substr(p + 1, (q == std::string::npos ? mods.size() : q) - p - 1);
        if (m == "sat") resultMod |= RESULT_SAT;
        else if (m == "x2") shift = 1;
        else if (m == "x4") shift = 2;
        else if (m == "x8") shift = 3;
        else if (m == "d2") shift = 0xF;
        else if (m == "d4") shift = 0xE;
        else if (m == "d8") shift = 0xD;
        else error("unknown instruction modifier _" + m);
        if (q == std::string::npos) break;
        p = q;
      }
      if (!ps_ && (resultMod || shift)) error("instruction modifiers are only valid in pixel shaders");
    }

    if (base == "def") {
      definition(operands);
      return;
    }

    const OpInfo* op = nullptr;
    for (const OpInfo& o : kOps) {
      if (base == o.name) {
        op = &o;
        break;
      }
    }
    if (!op) {
      error("unknown instruction '" + mnemonic + "'");
      return;
    }
    if (!(op->stages & (ps_ ? PS : VS))) {
      error("'" + base + "' is not valid in a " + std::string(ps_ ? "pixel" : "vertex") + " shader");
      return;
    }
    int n = (int)operands.size();
    // ps.1.4 texld/texcrd take a source; older tex/texcoord only a destination.
    int minArgs = op->minArgs, maxArgs = op->maxArgs;
    if ((base == "tex" || base == "texcoord") && ps_ && minor_ >= 4) minArgs = maxArgs = 2;
    if (n < minArgs || n > maxArgs) {
      std::ostringstream os;
      os << "'" << base << "' takes " << minArgs << (minArgs != maxArgs ? "-" + std::to_string(maxArgs) : "")
         << " operands, got " << n;
      error(os.str());
      return;
    }

    r_.code.push_back(op->opcode | coissue);
    if (n == 0) return;
    r_.code.push_back(destParam(operands[0]) | resultMod | (shift << 24));
    for (int i = 1; i < n; ++i) r_.code.push_back(srcParam(operands[i]));
  }

  void definition(const std::vector<std::string>& operands) {
    if (operands.size() != 5) {
      error("'def' takes a constant register and four values");
      return;
    }
    Reg reg;
    std::string rest;
    if (!parseRegister(operands[0], reg, rest) || reg.type != REG_CONST || !rest.empty()) {
      error("'def' needs a constant register, got '" + operands[0] + "'");
      return;
    }
    uint32_t values[4];
    for (int i = 0; i < 4; ++i) {
      char* end = nullptr;
      float f = std::strtof(operands[i + 1].c_str(), &end);
      if (end == operands[i + 1].c_str() || *end) error("bad number '" + operands[i + 1] + "' in def");
      std::memcpy(&values[i], &f, 4);
    }
    if (ps_) {
      r_.code.push_back(81);
      r_.code.push_back(PARAM_BIT | (REG_CONST << 28) | (0xFu << 16) | reg.index);
      r_.code.insert(r_.code.end(), values, values + 4);
    } else {
      // D3DX8 returns vertex shader defs as declaration tokens: D3DVSD_CONST(reg, 1) + data.
      r_.constants.push_back((4u << 29) | (1u << 25) | reg.index);
      r_.constants.insert(r_.constants.end(), values, values + 4);
    }
  }

  struct Reg {
    uint32_t type = 0;
    uint32_t index = 0;
    bool relative = false;
  };

  // Parses the register name at the start of `s`; `rest` gets what follows (modifiers, swizzle).
  bool parseRegister(const std::string& s, Reg& reg, std::string& rest) {
    size_t p = 0;
    while (p < s.size() && std::isalpha((unsigned char)s[p])) ++p;
    std::string name = lower(s.substr(0, p));
    size_t numStart = p;
    while (p < s.size() && std::isdigit((unsigned char)s[p])) ++p;
    bool hasNum = p > numStart;
    long num = hasNum ? std::strtol(s.c_str() + numStart, nullptr, 10) : 0;

    // oPos/oFog/oPts and oD#/oT# are spelled with letters before the digit.
    if (name == "opos" || name == "ofog" || name == "opts") {
      if (ps_) return false;
      reg.type = REG_RASTOUT;
      reg.index = name == "opos" ? 0 : name == "ofog" ? 1 : 2;
      rest = s.substr(p);
      return true;
    }
    if (name == "od" || name == "ot") {
      if (ps_ || !hasNum) return false;
      reg.type = name == "od" ? REG_ATTROUT : REG_TEXCRDOUT;
      reg.index = (uint32_t)num;
      rest = s.substr(p);
      return true;
    }
    if (name == "r") reg.type = REG_TEMP;
    else if (name == "v") reg.type = REG_INPUT;
    else if (name == "c") reg.type = REG_CONST;
    else if (name == "t" && ps_) reg.type = REG_ADDR_TEXTURE;
    else if (name == "a" && !ps_) reg.type = REG_ADDR_TEXTURE;
    else return false;

    if (!hasNum && name == "c" && p < s.size() && s[p] == '[') {
      // c[expr], c[a0.x], c[a0.x + expr], c[expr + a0.x]
      size_t close = s.find(']', p);
      if (close == std::string::npos) return false;
      std::string inner = lower(s.substr(p + 1, close - p - 1));
      size_t a = inner.find("a0.x");
      if (a != std::string::npos) {
        if (ps_) return false;
        reg.relative = true;
        inner.replace(a, 4, "0");
      }
      Preprocessor::ExprParser ep{inner, 0, false};
      long v = ep.parseAdd();
      ep.ws();
      if (ep.bad || ep.p != inner.size()) return false;
      reg.index = (uint32_t)v;
      rest = s.substr(close + 1);
      return true;
    }
    if (!hasNum) return false;
    reg.index = (uint32_t)num;
    rest = s.substr(p);
    return true;
  }

  static int component(char c) {
    switch (std::tolower((unsigned char)c)) {
      case 'x': case 'r': return 0;
      case 'y': case 'g': return 1;
      case 'z': case 'b': return 2;
      case 'w': case 'a': return 3;
      default: return -1;
    }
  }

  uint32_t destParam(const std::string& operand) {
    Reg reg;
    std::string rest;
    if (!parseRegister(trim(operand), reg, rest)) {
      error("bad destination register '" + operand + "'");
      return PARAM_BIT;
    }
    uint32_t mask = 0xF;
    rest = trim(rest);
    if (!rest.empty()) {
      if (rest[0] != '.' || rest.size() < 2) {
        error("bad write mask '" + rest + "'");
      } else {
        mask = 0;
        int last = -1;
        for (size_t i = 1; i < rest.size(); ++i) {
          int c = component(rest[i]);
          if (c < 0 || c <= last) {
            error("bad write mask '" + rest + "'");
            break;
          }
          mask |= 1u << c;
          last = c;
        }
      }
    }
    if (reg.relative) error("relative addressing is not allowed on a destination");
    return PARAM_BIT | (reg.type << 28) | (mask << 16) | reg.index;
  }

  uint32_t srcParam(const std::string& operand) {
    std::string s = trim(operand);
    bool neg = false, comp = false;
    if (!s.empty() && s[0] == '-') {
      neg = true;
      s = trim(s.substr(1));
    }
    if (s.size() > 2 && s[0] == '1' && trim(s.substr(1))[0] == '-') {
      comp = true;
      s = trim(trim(s.substr(1)).substr(1));
    }
    Reg reg;
    std::string rest;
    if (!parseRegister(s, reg, rest)) {
      error("bad source register '" + operand + "'");
      return PARAM_BIT;
    }
    // Modifier suffix (_bias, _bx2, _x2) and swizzle, in either order.
    uint32_t mod = SM_NONE;
    uint32_t swizzle = SWIZZLE_IDENTITY;
    rest = lower(trim(rest));
    while (!rest.empty()) {
      if (rest[0] == '_') {
        size_t e = 1;
        while (e < rest.size() && std::isalnum((unsigned char)rest[e])) ++e;
        std::string m = rest.substr(1, e - 1);
        if (m == "bias") mod = SM_BIAS;
        else if (m == "bx2") mod = SM_SIGN;
        else if (m == "x2") mod = SM_X2;
        else if (m == "dz" || m == "db") mod = SM_DZ;
        else if (m == "dw" || m == "da") mod = SM_DW;
        else error("unknown source modifier _" + m);
        rest = rest.substr(e);
      } else if (rest[0] == '.') {
        size_t e = 1;
        int comps[4];
        int n = 0;
        while (e < rest.size() && component(rest[e]) >= 0 && n < 4) comps[n++] = component(rest[e++]);
        if (n == 0) {
          error("bad swizzle in '" + operand + "'");
          break;
        }
        swizzle = 0;
        for (int i = 0; i < 4; ++i) swizzle |= (uint32_t)comps[i < n ? i : n - 1] << (2 * i);
        rest = rest.substr(e);
      } else {
        error("unexpected '" + rest + "' in source operand '" + operand + "'");
        break;
      }
    }
    if (comp) {
      if (neg || mod != SM_NONE) error("'1-' cannot be combined with other source modifiers");
      mod = SM_COMP;
    } else if (neg) {
      switch (mod) {
        case SM_NONE: mod = SM_NEG; break;
        case SM_BIAS: mod = SM_BIASNEG; break;
        case SM_SIGN: mod = SM_SIGNNEG; break;
        case SM_X2: mod = SM_X2NEG; break;
        default: error("negation cannot be combined with this modifier"); break;
      }
    }
    if (!ps_ && mod != SM_NONE && mod != SM_NEG) error("source modifiers other than '-' need a pixel shader");
    return PARAM_BIT | (reg.type << 28) | (mod << 24) | (swizzle << 16) | (reg.relative ? RELATIVE : 0) |
           reg.index;
  }
};

}  // namespace

Result assemble(const std::string& source, const std::string& includeDir,
                const std::vector<std::pair<std::string, std::string>>& defines) {
  Result r;
  Preprocessor pp(r.errors);
  for (auto& d : defines) pp.macros[d.first] = d.second;
  std::vector<Line> lines;
  pp.run(source, includeDir, "", 0, lines);
  if (!r.errors.empty()) return r;
  Assembler a(r);
  a.run(lines);
  if (!r.errors.empty()) {
    r.code.clear();
    r.constants.clear();
  }
  return r;
}

Result assembleFile(const std::string& path, const std::vector<std::pair<std::string, std::string>>& defines) {
  std::string text;
  std::string p = path;
  for (auto& c : p) if (c == '\\') c = '/';
  if (!Preprocessor::readFile(p, text)) {
    Result r;
    r.errors = "cannot open " + p + "\n";
    return r;
  }
  std::string dir = p.find('/') == std::string::npos ? "" : p.substr(0, p.rfind('/'));
  return assemble(text, dir, defines);
}

}  // namespace gzh_asm
