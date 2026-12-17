#!/usr/bin/env python3
"""Generate cellrv32_isa.yaml (riscv-config ISA spec) from an ISA string.

Usage:
    gen_isa_yaml.py RV32IF_Zicsr_Zicond
    gen_isa_yaml.py RV32IMACFUZicsr_Zifencei_Zba_Zbb_Zbc_Zbs_Zfh_Zicond -o cellrv32_isa.yaml
    gen_isa_yaml.py --list

Rules
  * Only single-letter extensions that have a bit in `misa` change the misa value
    (A=0, C=2, E=4, F=5, I=8, M=12, U=20). Z* extensions never touch misa.
  * Implied extensions are added automatically (and reported):
        F -> Zicsr,  Zfh -> F (and therefore Zicsr)
  * Anything outside the supported set is rejected, so the generated yaml
    can never claim something the core does not implement.
    Add new names to SUPPORTED_Z (or pass --allow Zxyz) when the core grows.
"""
import argparse
import re
import sys

# ---- what the core can claim ------------------------------------------------
# single-letter extension -> bit position in misa
MISA_BITS = {"a": 0, "c": 2, "e": 4, "f": 5, "i": 8, "m": 12, "u": 20}
SINGLE_ORDER = "iemafcu"                      # canonical output order

# multi-letter extensions, in canonical output order
SUPPORTED_Z = ["Zicsr", "Zifencei", "Zicond", "Zba", "Zbb", "Zbc", "Zbs",
               "Zfh"]
# extensions implied by another one (GCC/spec behaviour)
IMPLIES = {"zfh": ["zicsr"]}          # Z-name -> Z-names (single letters handled in parse())
# extensions that riscv-arch-test needs for almost every test
RECOMMENDED = ["zicsr"]

MXL32 = 0x40000000                           # misa.MXL = 1 (RV32), bits [31:30]

TEMPLATE = """hart_ids: [0]
mtval_update: 0b11110011
hart0:
  ISA: {isa}
  physical_addr_sz: 32
  User_Spec_Version: "2.3"
  Privilege_Spec_Version: "1.11"
  hw_data_misaligned_support: false
  pmp_granularity: 4
  supported_xlen: [32]
  misa:
    reset-val: 0x{reset:08x}
    rv32:
      accessible: true
      mxl:
        implemented: true
        type:
            warl:
               dependency_fields: []
               legal:
                 - mxl[1:0] in [0x1]
               wr_illegal:
                 - unchanged
      extensions:
        implemented: true
        type:
            warl:
               dependency_fields: []
               legal:
                 - extensions[25:0] in [0x{ext:07x}]
               wr_illegal:
                 - unchanged
"""


def fail(msg):
    sys.exit("error: " + msg)


def split_z(text, known):
    """Split 'zicsr_zifencei' / 'zicsrzifencei' into known Z names (longest first)."""
    out = []
    for tok in filter(None, text.split("_")):
        while tok:
            for name in sorted(known, key=len, reverse=True):
                if tok.startswith(name):
                    out.append(name)
                    tok = tok[len(name):]
                    break
            else:
                fail("unknown or unsupported extension near '%s' "
                     "(supported: %s)" % (tok, ", ".join(SUPPORTED_Z)))
    return out


def parse(isa_str, allow):
    s = isa_str.strip().lower()
    m = re.match(r"^rv(32|64)(.*)$", s)
    if not m:
        fail("ISA string must start with RV32 (got '%s')" % isa_str)
    if m.group(1) != "32":
        fail("this core is RV32 only")
    rest = m.group(2)

    head = re.split(r"[_z]", rest, maxsplit=1)[0]     # single-letter part
    ztext = rest[len(head):]

    singles = []
    for ch in head:
        if ch not in MISA_BITS:
            fail("single-letter extension '%s' is not supported (supported: %s)"
                 % (ch.upper(), ", ".join(c.upper() for c in SINGLE_ORDER)))
        if ch in singles:
            fail("duplicate extension '%s'" % ch.upper())
        singles.append(ch)

    if "i" in singles and "e" in singles:
        fail("choose either I or E as base ISA, not both")
    if "i" not in singles and "e" not in singles:
        fail("a base ISA (I or E) is required")

    known = {z.lower() for z in SUPPORTED_Z} | {a.lower() for a in allow}
    zs = split_z(ztext, known)
    if len(set(zs)) != len(zs):
        fail("duplicate Z extension in ISA string")
    zs = set(zs)

    # add implied extensions
    notes = []
    changed = True
    while changed:
        changed = False
        for z in list(zs):
            for imp in IMPLIES.get(z, []):
                if imp not in zs:
                    zs.add(imp)
                    notes.append("note: %s implies %s -> added" % (z.capitalize(), imp.capitalize()))
                    changed = True
    # F / Zfh need Zicsr (fcsr, fflags, frm); Zfh needs the F register file
    if "zfh" in zs and "f" not in singles:
        singles.append("f")
        notes.append("note: Zfh implies F -> added")
    if "f" in singles and "zicsr" not in zs:
        zs.add("zicsr")
        notes.append("note: F implies Zicsr -> added")
    for r in RECOMMENDED:
        if r not in zs:
            notes.append("warning: %s is not in the ISA string; arch-test needs it for "
                         "CSR access in most tests" % r.capitalize())
    return singles, zs, notes, {a.lower(): a for a in allow}


def build(isa_str, allow=()):
    singles, zs, notes, extra_names = parse(isa_str, allow)

    ext = 0
    for ch in singles:
        ext |= 1 << MISA_BITS[ch]

    order = [z.lower() for z in SUPPORTED_Z] + [a.lower() for a in allow if a.lower() not in
                                                  [z.lower() for z in SUPPORTED_Z]]
    names = {z.lower(): z for z in SUPPORTED_Z}
    names.update(extra_names)
    z_out = [names[z] for z in order if z in zs]

    letters = "".join(c.upper() for c in SINGLE_ORDER if c in singles)
    # same style as the existing file: letters, first Z ext glued, rest with '_'
    isa = "RV32" + letters + "_".join(z_out)
    return TEMPLATE.format(isa=isa, reset=MXL32 | ext, ext=ext), isa, ext, notes


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("isa", nargs="?", help="e.g. RV32IF_Zicsr_Zicond")
    ap.add_argument("-o", "--output", default="cellrv32_isa.yaml",
                    help="output file (default cellrv32_isa.yaml; '-' for stdout)")
    ap.add_argument("--allow", action="append", default=[],
                    help="accept an extra Z extension name (no misa bit), repeatable")
    ap.add_argument("--list", action="store_true", help="list supported extensions")
    a = ap.parse_args()

    if a.list:
        print("single-letter (misa bit):",
              ", ".join("%s=%d" % (c.upper(), MISA_BITS[c]) for c in SINGLE_ORDER))
        print("multi-letter (no misa bit):", ", ".join(SUPPORTED_Z))
        return
    if not a.isa:
        ap.error("ISA string required")

    text, isa, ext, notes = build(a.isa, a.allow)
    for n in notes:
        print(n, file=sys.stderr)
    if a.output == "-":
        sys.stdout.write(text)
    else:
        with open(a.output, "w", newline="\n") as f:
            f.write(text)
        print("wrote %s  ISA=%s  misa.reset=0x%08x  extensions=0x%07x"
              % (a.output, isa, MXL32 | ext, ext), file=sys.stderr)


if __name__ == "__main__":
    main()