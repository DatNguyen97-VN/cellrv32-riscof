#!/usr/bin/env python3
"""
sigsummary.py - PASS/FAIL report for every test in a RISCOF work dir, no simulation.

Each test dir has  dut/*.signature  and  ref/*.signature.
  PASS  = both files exist, are non-empty and identical
  FAIL  = different, empty, or one of them missing  (the reason is shown)

Usage
  sigsummary.py [--work-dir riscof_work] [-o summary] [--only-fail] [--group]
One line per test, named like the test dir without ".S" (fadd_b1-01, fmul_b4-01 ...).
--group adds a table per instruction (name up to the first '_' or '-': fadd, fmul ...).
Failed tests list the differing words (line number, DUT hex, ref hex).
Output: table on stdout (also saved as <o>.txt), <o>.html, <o>.csv.  Exit code 1 if any test fails.
"""
import argparse
import html
import sys
from pathlib import Path


def first(d, sub):
    fs = sorted((d / sub).glob("*.signature")) if (d / sub).is_dir() else []
    return fs[0] if fs else None


def check(test_dir):
    dut, ref = first(test_dir, "dut"), first(test_dir, "ref")
    if dut is None:
        return "FAIL", "no DUT signature", None
    if ref is None:
        return "FAIL", "no reference signature", None
    a = [l.strip().lower() for l in open(dut) if l.strip()]
    b = [l.strip().lower() for l in open(ref) if l.strip()]
    if not a or not b:
        return "FAIL", "empty signature (%s)" % ("DUT" if not a else "ref"), None
    if a == b:
        return "PASS", "%d words" % len(a), None
    diffs = [(i + 1, a[i] if i < len(a) else "-", b[i] if i < len(b) else "-")
             for i in range(max(len(a), len(b)))
             if (a[i] if i < len(a) else None) != (b[i] if i < len(b) else None)]
    n = len(diffs)
    first_bad = diffs[0][0] - 1
    why = "%d word(s) differ, first at line %d" % (n, first_bad + 1)
    if len(a) != len(b):
        why += " (length dut=%d ref=%d)" % (len(a), len(b))
    return "FAIL", why, diffs


class Tee:
    """Write everything printed to stdout into the .txt report as well."""
    def __init__(self, stream, path):
        self.stream, self.f = stream, open(path, "w")

    def write(self, data):
        self.stream.write(data)
        self.f.write(data)

    def flush(self):
        self.stream.flush()
        self.f.flush()


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--work-dir", default="riscof_work")
    ap.add_argument("-o", "--out", default="summary")
    ap.add_argument("--only-fail", action="store_true", help="print only failed tests")
    ap.add_argument("--max-words", type=int, default=10,
                    help="differing words listed per failed test (0 = all, default 10)")
    ap.add_argument("--group", action="store_true",
                    help="also print a table grouped by instruction (fadd_b1-01 -> fadd)")
    a = ap.parse_args()

    sys.stdout = Tee(sys.stdout, a.out + ".txt")
    root = Path(a.work_dir)
    tests = sorted({p.parent for p in root.rglob("dut") if p.is_dir()})
    if not tests:
        sys.exit("error: no test dirs (with dut/) found under %s" % root)

    rows, alldiffs = [], {}
    for t in tests:
        res, why, diffs = check(t)
        rows.append((str(t.relative_to(root)), res, why))
        alldiffs[rows[-1][0]] = diffs or []
    short = lambda n: (Path(n).name[:-2] if Path(n).name.lower().endswith(".s") else Path(n).name)

    def group(name):
        base = Path(name).name
        for sep in ("_", "-", "."):
            base = base.split(sep)[0]
        return base

    groups = {}
    for name, res, why in rows:
        g = groups.setdefault(group(name), [0, 0])
        g[0 if res == "PASS" else 1] += 1
    if a.group:
        print("%-14s %6s %6s %6s  result" % ("instruction", "tests", "pass", "fail"))
        for g, (p, f) in sorted(groups.items()):
            print("%-14s %6d %6d %6d  %s" % (g, p + f, p, f, "PASS" if f == 0 else "FAIL"))
        print()
    npass = sum(r[1] == "PASS" for r in rows)
    nfail = len(rows) - npass
    for name, res, why in rows:
        if res == "FAIL" or not a.only_fail:
            print("%-4s %-28s %s" % (res, short(name), why))
            d = alldiffs[name]
            for ln, dv, rv in (d if a.max_words == 0 else d[:a.max_words]):
                print("       line %-6d dut=%-10s ref=%s" % (ln, dv, rv))
            if a.max_words and len(d) > a.max_words:
                print("       ... %d more differing words" % (len(d) - a.max_words))
    print("\n%d tests: %d PASS, %d FAIL" % (len(rows), npass, nfail))

    with open(a.out + ".csv", "w") as f:
        f.write("test,result,detail\n")
        for r in rows:
            f.write('"%s",%s,"%s"\n' % (short(r[0]), r[1], r[2]))
    h = ["<!doctype html><meta charset=utf-8><title>Summary</title><style>body{font:13px monospace;margin:16px}"
         "td,th{border:1px solid #bbb;padding:3px 6px;text-align:left}table{border-collapse:collapse}"
         ".PASS{background:#d8f5d8}.FAIL{background:#f9d0d0}</style>",
         "<h2>%d tests: <span style='color:#080'>%d PASS</span>, <span style='color:#b00'>%d FAIL</span></h2>"
         % (len(rows), npass, nfail), ("<h3>By instruction</h3><table><tr><th>instruction<th>tests<th>pass<th>fail<th>result</tr>"
         + "".join("<tr class=%s><td>%s<td>%d<td>%d<td>%d<td>%s</tr>" % ("PASS" if f == 0 else "FAIL", g, p + f, p, f,
                                                                     "PASS" if f == 0 else "FAIL")
                   for g, (p, f) in sorted(groups.items())) + "</table>" if a.group else "")
         + "<h3>Tests</h3><table><tr><th>test<th>result<th>detail</tr>"]
    for name, res, why in sorted(rows, key=lambda r: r[1]):
        h.append("<tr class=%s><td>%s<td>%s<td>%s%s</tr>" % (
            res, html.escape(short(name)), res, html.escape(why),
            "".join("<br>line %d: dut=%s ref=%s" % d for d in alldiffs[name][:a.max_words or None])))
    Path(a.out + ".html").write_text("\n".join(h) + "</table>")
    print("wrote %s.txt, %s.html and %s.csv" % (a.out, a.out, a.out))
    sys.exit(1 if nfail else 0)


if __name__ == "__main__":
    main()