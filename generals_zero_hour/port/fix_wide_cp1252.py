#!/usr/bin/env python3
"""Escape non-ASCII Windows-1252 bytes inside WSTR("...")/WCHR('x') literals.

GCC can read the sources as CP1252 (-finput-charset), Clang only as UTF-8, so the
few accented characters in wide literals become \\uXXXX escapes (same code points).
Usage: fix_wide_cp1252.py <dir>...
"""
import os, re, sys
LIT = re.compile(rb'(WSTR|WCHR)\(("(?:[^"\\\n]|\\.)*"|\'(?:[^\'\\\n]|\\.)*\')\)')
def esc(m):
    body = m.group(2)
    if not re.search(rb'[\x80-\xff]', body): return m.group(0)
    out = bytearray()
    for b in body:
        if b < 0x80: out.append(b)
        else: out += ('\\u%04X' % ord(bytes([b]).decode('cp1252'))).encode()
    return m.group(1) + b'(' + bytes(out) + b')'
n = 0
for d in sys.argv[1:]:
    for root, _, names in os.walk(d):
        for f in names:
            if not f.lower().endswith(('.cpp', '.h')): continue
            p = os.path.join(root, f); s = open(p, 'rb').read()
            t, k = LIT.subn(esc, s)
            if t != s: open(p, 'wb').write(t); n += 1
print(n, 'files')
