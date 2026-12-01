#!/usr/bin/env python3
"""Make deliberate pointer -> 32-bit integer casts explicit for 64-bit builds.

The 2003 code often stores small integers in pointer-sized slots (list item data,
INI userData, window user data) and reads them back with '(Int)ptr'. On 64-bit
targets Clang rejects that cast; '(Int)(intptr_t)ptr' keeps the original meaning.
Only use this after reviewing the sites: a real pointer stored in a 32-bit field must
be fixed by hand instead (see README).
Usage: fix_pointer_casts.py <clang build log>
"""
import re, sys
from collections import defaultdict

LOC = re.compile(r"^(/[^:\n]+):(\d+):(\d+): error: cast from pointer to smaller type", re.M)

def main():
    log = open(sys.argv[1], errors="replace").read()
    sites = defaultdict(set)
    for f, ln, col in LOC.findall(log):
        sites[f].add((int(ln), int(col)))
    fixed = 0
    for f, items in sites.items():
        L = open(f, encoding="latin-1").read().split("\n")
        for ln, col in sorted(items, key=lambda t: (t[0], -t[1])):
            line = L[ln - 1]
            i = col - 1
            if i >= len(line) or line[i] != '(':
                continue
            depth, j = 0, i
            while j < len(line):
                if line[j] == '(':
                    depth += 1
                elif line[j] == ')':
                    depth -= 1
                    if depth == 0:
                        break
                j += 1
            if j >= len(line) or 'intptr_t' in line[i:j + 12]:
                continue
            L[ln - 1] = line[:j + 1] + '(intptr_t)' + line[j + 1:]
            fixed += 1
        open(f, "w", encoding="latin-1").write("\n".join(L))
    print(f"made {fixed} casts explicit in {len(sites)} files")

if __name__ == "__main__":
    main()
