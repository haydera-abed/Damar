#!/usr/bin/env python3
"""Make #include paths portable: forward slashes and the exact on-disk letter case.

Windows ignores case and accepts backslashes; Linux and Android do not.
Usage: fix_includes.py <Code dir> <search dir>...   (search dirs relative to Code dir)
Only rewrites an include when it resolves to a file inside the source tree.
"""
import os, re, sys

INC = re.compile(rb'^(\s*#\s*include\s*)([<"])([^>"]+)([>"])', re.M)
EXTS = (".h", ".hpp", ".c", ".cpp", ".inl", ".H", ".CPP", ".C", ".INL", ".HPP")

_listing = {}
def listing(d):
    if d not in _listing:
        try:
            _listing[d] = {n.lower(): n for n in os.listdir(d)}
        except OSError:
            _listing[d] = {}
    return _listing[d]

def resolve(base, parts):
    """Return the real-case component list of base/parts, or None."""
    cur, out = base, []
    for p in parts:
        if p in ("", "."):
            continue
        if p == "..":
            cur = os.path.dirname(cur); out.append(".."); continue
        real = listing(cur).get(p.lower())
        if real is None:
            return None
        cur = os.path.join(cur, real); out.append(real)
    return out if os.path.isfile(cur) else None

def main():
    code = os.path.abspath(sys.argv[1])
    search = [os.path.join(code, s) for s in sys.argv[2:]]
    changed = files = 0
    for root, _, names in os.walk(code):
        for n in names:
            if not n.endswith(EXTS):
                continue
            path = os.path.join(root, n)
            data = open(path, "rb").read()
            def fix(m):
                nonlocal changed
                orig = m.group(3).decode("latin-1")
                parts = orig.replace("\\", "/").split("/")
                bases = ([root] if m.group(2) == b'"' else []) + search
                for b in bases:
                    r = resolve(b, parts)
                    if r is not None:
                        new = "/".join(r)
                        if new != orig:
                            changed += 1
                            return m.group(1) + m.group(2) + new.encode("latin-1") + m.group(4)
                        return m.group(0)
                return m.group(0)
            new = INC.sub(fix, data)
            if new != data:
                files += 1
                open(path, "wb").write(new)
    print(f"rewrote {changed} includes in {files} files")

if __name__ == "__main__":
    main()
