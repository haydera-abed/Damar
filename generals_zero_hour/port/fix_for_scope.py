#!/usr/bin/env python3
"""Fix MSVC6 'for' scoping: a variable declared in a for-init stayed visible after the loop.

Reads a compiler log, and for each "'v' was not declared in this scope" at file:line,
hoists the nearest preceding 'for (TYPE v = ...' declaration out of the loop.
Usage: fix_for_scope.py <build log>
"""
import re, sys

ERR = re.compile(r"^(/[^:\n]+):(\d+):\d+: error: '(\w+)' was not declared in this scope", re.M)

def main():
    log = open(sys.argv[1], encoding="utf-8", errors="replace").read()
    sites = {}
    for f, line, var in ERR.findall(log):
        sites.setdefault(f, set()).add((int(line), var))
    fixed = 0
    for f, items in sites.items():
        lines = open(f, encoding="latin-1").read().split("\n")
        for line, var in sorted(items, reverse=True):
            for i in range(line - 2, max(-1, line - 400), -1):
                m = re.search(r'\bfor\s*\(\s*((?:const\s+)?[A-Za-z_][\w:<>,\s\*&]*?[\s\*&])' + var + r'\s*([=;])', lines[i])
                if m:
                    typ = m.group(1).strip()
                    indent = re.match(r'\s*', lines[i]).group(0)
                    lines[i] = lines[i][:m.start(1)] + var + lines[i][m.end(1) + len(var):] \
                        if m.group(2) == '=' else lines[i][:m.start(1)] + lines[i][m.end(1) + len(var):]
                    lines.insert(i, f"{indent}{typ} {var}; // GZH_PORT: MSVC6 for-scope")
                    fixed += 1
                    break
        open(f, "w", encoding="latin-1").write("\n".join(lines))
    print(f"hoisted {fixed} loop variables in {len(sites)} files")

if __name__ == "__main__":
    main()
