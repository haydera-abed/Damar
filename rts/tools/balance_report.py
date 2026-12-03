#!/usr/bin/env python3
"""يلخّص نتائج معارك التوازن الآلية (ملفات g_A_B_MAP.txt من --autotest --faction=A --enemy-faction=B --map=MAP).

يطبع نسبة فوز كل جيش، وجدول المواجهات، ومتوسط مدة المعركة، والحصاد والخسائر.
الاستخدام:  python3 tools/balance_report.py DIR
"""
import collections
import glob
import os
import re
import sys

NAMES = ["الصقر", "الحديدي", "الصحراء", "العقاب", "البرق", "الجبلي"]


def main() -> None:
    d = sys.argv[1]
    wins = collections.Counter()
    games = collections.Counter()
    pair = collections.defaultdict(lambda: [0, 0])
    stats = collections.defaultdict(lambda: collections.Counter())
    times = []
    timeouts = 0
    for f in sorted(glob.glob(os.path.join(d, "g_*.txt"))):
        a, b, m = map(int, re.findall(r"g_(\d+)_(\d+)_(\d+)", f)[0])
        t = open(f, encoding="utf-8", errors="replace").read()
        g = re.search(r"GAME OVER winner_alliance=(-?\d+) time=(\d+)", t)
        last = {}
        for ln in t.splitlines():
            mm = re.match(r"t=\s*\d+ team(\d) .*built=(\d+) lost=(\d+) kills=(\d+) harvested=(\d+)", ln)
            if mm:
                last[int(mm.group(1))] = list(map(int, mm.groups()[1:]))
        fac = {0: a, 1: b}
        for tm, v in last.items():
            s = stats[fac[tm]]
            s["built"] += v[0]
            s["lost"] += v[1]
            s["kills"] += v[2]
            s["harv"] += v[3]
            s["n"] += 1
        if not g:
            timeouts += 1
            print("no result:", os.path.basename(f), "TIMEOUT" if "TIMEOUT" in t else "crash?")
            continue
        w = int(g.group(1))
        times.append(int(g.group(2)))
        games[a] += 1
        games[b] += 1
        if w in (0, 1):
            win = a if w == 0 else b
            wins[win] += 1
            k = (min(a, b), max(a, b))
            pair[k][0 if win == k[0] else 1] += 1
    print("\nنسبة الفوز:")
    for f in sorted(range(6), key=lambda x: -wins[x] / max(games[x], 1)):
        s = stats[f]
        n = max(s["n"], 1)
        print("  %-8s %2d/%2d  %3.0f%%   حصاد %6d  إنتاج %3d  خسائر %3d  قتل %3d" % (
            NAMES[f], wins[f], games[f], 100 * wins[f] / max(games[f], 1),
            s["harv"] / n, s["built"] / n, s["lost"] / n, s["kills"] / n))
    print("\nالمواجهات (فوز الأول-فوز الثاني):")
    for (x, y), (p, q) in sorted(pair.items()):
        print("  %s × %s: %d-%d" % (NAMES[x], NAMES[y], p, q))
    if times:
        print("\nمتوسط المدة %.0f ث (أقل %d، أكثر %d)، بلا نتيجة: %d" % (sum(times) / len(times), min(times), max(times), timeouts))


if __name__ == "__main__":
    main()
