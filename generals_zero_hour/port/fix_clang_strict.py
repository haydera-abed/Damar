#!/usr/bin/env python3
"""Fix two MSVC-only constructs that Clang rejects, using its error locations.

1. "extra qualification on member": 'Class::name' written inside class Class's body.
2. "default arguments can only be specified for parameters in a function declaration":
   defaults on function-pointer typedefs (MSVC accepted them).
Usage: fix_clang_strict.py <clang build log>
"""
import re, sys
from collections import defaultdict

LOC = re.compile(r"^(/[^:\n]+):(\d+):(\d+): error: (extra qualification on member|default arguments can only be specified)", re.M)

def drop_default(line, col):
    # find the '=' after the caret and remove ' = expr' up to the next ',' or ')' at depth 0
    i = line.find('=', col - 1)
    if i < 0: return line
    j, depth = i + 1, 0
    while j < len(line):
        c = line[j]
        if c in '([{': depth += 1
        elif c in ')]}':
            if depth == 0: break
            depth -= 1
        elif c == ',' and depth == 0: break
        j += 1
    k = i
    while k > 0 and line[k - 1] == ' ': k -= 1
    return line[:k] + line[j:]

def main():
    log = open(sys.argv[1], errors="replace").read()
    sites = defaultdict(set)
    for f, ln, col, kind in LOC.findall(log):
        sites[f].add((int(ln), int(col), kind.startswith("extra")))
    fixed = 0
    for f, items in sites.items():
        L = open(f, encoding="latin-1").read().split("\n")
        for ln, col, extra in sorted(items, key=lambda t: (t[0], -t[1])):
            line = L[ln - 1]
            if extra:
                head, tail = line[:col - 1], line[col - 1:]
                m = re.search(r'(?:\w+(?:<[^<>]*>)?\s*::\s*)+$', head)
                if m:
                    L[ln - 1] = head[:m.start()] + tail; fixed += 1
            else:
                new = drop_default(line, col)
                if new != line: L[ln - 1] = new; fixed += 1
        open(f, "w", encoding="latin-1").write("\n".join(L))
    print(f"fixed {fixed} sites in {len(sites)} files")

if __name__ == "__main__":
    main()
