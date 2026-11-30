#!/usr/bin/env python3
"""Rewrite wide literals L"..." / L'x' as WSTR("...") / WCHR('x').

The game stores text as 16-bit characters. wchar_t is 16-bit on Windows but
32-bit on Linux/Android, so outside Windows WideChar becomes char16_t and the
literals must become u"..." (see Lib/BaseType.h for the macros).
Usage: fix_wide_literals.py <dir>...
"""
import os, re, sys

# A C string or char literal body, honouring escapes.
STR = re.compile(r'''(?<![\w])L("(?:[^"\\\n]|\\.)*"|'(?:[^'\\\n]|\\.)*')''')
EXTS = (".cpp", ".h", ".inl", ".CPP", ".H")

def main():
    total = files = 0
    for d in sys.argv[1:]:
        for root, _, names in os.walk(d):
            for n in names:
                if not n.endswith(EXTS):
                    continue
                p = os.path.join(root, n)
                s = open(p, encoding="latin-1").read()
                def sub(m):
                    lit = m.group(1)
                    return ("WSTR(%s)" if lit[0] == '"' else "WCHR(%s)") % lit
                new, k = STR.subn(sub, s)
                if k:
                    open(p, "w", encoding="latin-1").write(new)
                    total += k; files += 1
    print(f"rewrote {total} wide literals in {files} files")

if __name__ == "__main__":
    main()
