#!/usr/bin/env python3
"""Give forward-declared enums an explicit ': int' underlying type.

MSVC accepts 'enum Foo;' as a forward declaration; standard C++ only allows it
when the underlying type is fixed, and then the definition must match.
MSVC's implicit underlying type is int, so this keeps the same layout.
Usage: fix_enums.py <Code dir>
"""
import os, re, sys

FWD = re.compile(rb'^(\s*enum\s+)(\w+)(\s*;)', re.M)
EXTS = (".h", ".cpp", ".H", ".CPP", ".inl")

def files(code):
    for root, _, names in os.walk(code):
        for n in names:
            if n.endswith(EXTS):
                yield os.path.join(root, n)

def main():
    code = sys.argv[1]
    names = set()
    for p in files(code):
        names.update(m.group(2) for m in FWD.finditer(open(p, "rb").read()))
    alt = b"|".join(re.escape(n) for n in sorted(names))
    fwd = re.compile(rb'^(\s*enum\s+)(' + alt + rb')(\s*;)', re.M)
    # definition: 'enum Name' (optionally after typedef) followed by '{' possibly on next lines
    dfn = re.compile(rb'(\benum\s+)(' + alt + rb')(\s*(?://[^\n]*)?\s*\{)')
    nf = nd = 0
    for p in files(code):
        data = open(p, "rb").read()
        new, a = fwd.subn(rb'\1\2 : int\3', data)
        new, b = dfn.subn(rb'\1\2 : int\3', new)
        if new != data:
            open(p, "wb").write(new); nf += a; nd += b
    print(f"{len(names)} enums: {nf} forward declarations, {nd} definitions updated")
    defined = set()
    for p in files(code):
        defined.update(m.group(2) for m in re.finditer(rb'enum\s+(\w+)\s*:\s*int(\s*(?://[^\n]*)?\s*\{)', open(p, "rb").read()) for _ in [0])
    # report forward-declared enums whose definition was not found
    found = set()
    for p in files(code):
        for m in re.finditer(rb'enum\s+(\w+)\s*:\s*int\s*(?://[^\n]*)?\s*\{', open(p, "rb").read()):
            found.add(m.group(1))
    missing = sorted(n.decode() for n in names - found)
    if missing:
        print("definition not found for:", ", ".join(missing))

if __name__ == "__main__":
    main()
