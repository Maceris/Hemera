"""
The fuzzer's allow-list: divergences from C Lua that aren't the port's bugs, each with its reason.

An entry matches a divergence when each of its tests that is given passes: `source`, `c` and `port` are regular
expressions searched for (re.search) in the case's Lua text, C's output line and the port's; `check` is a function
of the three. fuzz.py counts the matches under the entry's name.
"""

import re
import struct

FLOAT = re.compile(r"f:(-?[0-9.e+\-]+|-?inf|nan)")


def ulps(a, b):
    """The distance in units of the last place between two finite doubles of one sign; None otherwise."""
    try:
        x, y = float(a), float(b)
    except ValueError:
        return None
    if x != x or y != y or (x < 0) != (y < 0) or x in (float("inf"), float("-inf")) or y in (float("inf"), float("-inf")):
        return None
    ix = struct.unpack("<q", struct.pack("<d", abs(x)))[0]
    iy = struct.unpack("<q", struct.pack("<d", abs(y)))[0]
    return abs(ix - iy)


def floats_within(n):
    """A check: the two lines are the same but for float results at most n ulps apart."""

    def check(source, c_line, port_line):
        if FLOAT.sub("f:#", c_line) != FLOAT.sub("f:#", port_line):
            return False
        for a, b in zip(FLOAT.findall(c_line), FLOAT.findall(port_line)):
            if a != b:
                d = ulps(a, b)
                if d is None or d > n:
                    return False
        return True

    return check


# A subnormal as UCRT writes it (normalized, exponent -1023 to -1074) and as glibc does (0x0.<digits>p-1022). The
# exponents are matched exactly, as a digit may follow one in the line ("%a" .. 12).
UCRT_SUBNORMAL = re.compile(r"0[xX]1(\.[0-9a-fA-F]*)?[pP]-10(2[3-9]|[3-6][0-9]|7[0-4])")
GLIBC_SUBNORMAL = re.compile(r"0[xX]0\.[0-9a-fA-F]+[pP]-1022")


def subnormal_hex(source, c_line, port_line):
    """The lines are the same but for subnormals in hex, the same values written differently."""
    cs = list(UCRT_SUBNORMAL.finditer(c_line))
    ps = list(GLIBC_SUBNORMAL.finditer(port_line))
    if not cs or len(cs) != len(ps):
        return False
    if UCRT_SUBNORMAL.sub("#", c_line) != GLIBC_SUBNORMAL.sub("#", port_line):
        return False
    return all(float.fromhex(a.group(0)) == float.fromhex(b.group(0)) for a, b in zip(cs, ps))


QUOTED = re.compile(r'"([^"]*)"')


def border_choice(source, c_line, port_line):
    """
    gen.py's table block: the traces (the last string of each line) first differ at a length both sides found to
    be a border ('#n' with no '!'), so the two chose different borders, both right; what follows can differ in any
    way, since the block's later positions are #t-relative.
    """
    c, p = QUOTED.findall(c_line), QUOTED.findall(port_line)
    if not c or not p:
        return False
    for a, b in zip(c[-1].split(","), p[-1].split(",")):
        if a != b:
            return bool(re.fullmatch(r"#\d+", a) and re.fullmatch(r"#\d+", b))
    return False


ESCAPE = re.compile(r"\\(\d{1,3})")
ADDRESS = re.compile(r"\b([A-Za-z_][A-Za-z0-9_.]*): (0x[0-9A-Fa-f]+|[0-9A-F]{16})\b")


def address_text(source, c_line, port_line):
    """
    An address ('%p': UCRT's 16 digits, the port's "0x" and glibc's digits) that reaches the output where fuzz.py's
    normalization can't see it: escaped by the prelude's esc (its bytes as \\ddd), or, when a mutation renamed esc's
    loop variable so it repeats the string's first byte, only as the string's length (2 longer for each address).
    """
    c, p = QUOTED.findall(c_line), QUOTED.findall(port_line)
    if len(c) != len(p) or not c:
        return False
    for a, b in zip(c, p):
        if a == b:
            continue
        da = ESCAPE.sub(lambda m: chr(int(m.group(1))), a)
        db = ESCAPE.sub(lambda m: chr(int(m.group(1))), b)
        if ADDRESS.sub(r"\1: ADDR", da) == ADDRESS.sub(r"\1: ADDR", db):
            continue
        if da and set(da) == set(db) and len(set(da)) == 1 and len(db) > len(da) and (len(db) - len(da)) % 2 == 0:
            continue
        return False
    return True


ENTRIES = [
    {
        "name": "address-text",
        "reason": "a table's or function's address, which differs between runs and in form between UCRT's '%p' and "
                  "the port's, reached the output escaped or as a string's length (address_text)",
        "check": address_text,
    },
    {
        "name": "ucrt-hex-modifiers",
        "reason": "the reference build's UCRT has no flags, width or precision for '%a' (C Lua passes them to its "
                  "printf); the port writes them as glibc does, so the format goes on to an error or result C never "
                  "reaches",
        "c": r"modifiers for format '%a'/'%A' not implemented",
    },
    {
        "name": "border-choice",
        "reason": "the length of a table with holes is any of its borders (the manual, 3.4.7); which one depends on "
                  "the table's history, and 5.5.1 bug 5's fix (65c3845d78, ltable's luaH_resize) keeps the length "
                  "hint when a rehash leaves the array part's size, where C 5.5.1 resets it",
        "source": r"local function L\(t\)",
        "check": border_choice,
    },
    # C Lua 5.5.1's own bugs, which the port fixes (upstream_bugs_tests.hsc); the reference build still has them.
    {
        "name": "5.5.1-bug-2",
        "reason": "5.5.1 bug 2 (commit e8533201cd): a numeric for loop with a NaN initial value, limit or step runs "
                  "in C 5.5.1; the port has upstream's fix",
        "source": r"for i = ",
        "check": lambda source, c, port: "nan" in c.lower() or "0/0" in source,
    },
    {
        "name": "5.5.1-bug-3",
        "reason": "5.5.1 bug 3 (commit b35736b9d7): x - 0 compiled as x + 0 makes (-0.0 - 0) 0.0 in C 5.5.1; the "
                  "port has upstream's fix, -0.0",
        "source": r" - (0|0x0+|-?0\.0+)\)",
        "check": lambda source, c, port: port.replace("-0.0", "0.0") == c.replace("-0.0", "0.0"),
    },
    {
        "name": "5.5.1-bug-11",
        "reason": "5.5.1 bug 11 (commit 750892d825): a hex float's exponent overflows while it's read in C 5.5.1; "
                  "the port has upstream's fix",
        "source": r"0[xX][0-9a-fA-F.]*[pP][+-]?[0-9]{10,}",
    },
    {
        "name": "fmod-argument-order",
        "reason": "math.fmod with two bad arguments, or a bad first one and none second: upstream checks both as "
                  "fmod's arguments, in an order C leaves unspecified, and the clang-built reference checks #2 first; "
                  "the port checks #1 first (lmathlib.hsc's math_fmod says so)",
        "source": r"math\.fmod",
        "c": r"bad argument #2 to '(math\.)?fmod'",
        "port": r"bad argument #1 to '(math\.)?fmod'",
    },
    {
        "name": "ucrt-subnormal-hex",
        "reason": "'%a' and '%q' write a subnormal as glibc's printf does (0x0.fffffffffffffp-1022, README); the "
                  "reference build's UCRT normalizes it (0x1.ffffffffffffep-1023); the same value",
        "check": subnormal_hex,
    },
    {
        "name": "pow-last-bit",
        "reason": "std:math's pow, which the VM's '^' calls (luai_numpow), is off by an ulp from libm's for some "
                  "arguments (lmathlib_tests.hsc lists it with the other std:math roundings); not lvm's",
        "source": r"\^",
        "check": floats_within(2),
    },
]


def match(source, c_line, port_line):
    """The name of the first entry matching the divergence, or None."""
    for e in ENTRIES:
        if "source" in e and not re.search(e["source"], source):
            continue
        if "c" in e and not re.search(e["c"], c_line):
            continue
        if "port" in e and not re.search(e["port"], port_line):
            continue
        if "check" in e and not e["check"](source, c_line, port_line):
            continue
        return e["name"]
    return None
