"""
The fuzzer's allow-list: divergences from C Lua that aren't the port's bugs, each with its reason.

An entry matches a divergence when each of its tests that is given passes: `source`, `c` and `port` are regular
expressions searched for (re.search) in the case's Lua text, C's output line and the port's; `check` is a function
of the three. fuzz.py counts the matches under the entry's name. An entry marked `probe` is decided by fuzz.py, which
runs parts of the case alone (match never gives it); one marked `unfixed` is a bug of C Lua 5.5.1 itself, matched only
when the reference is plain 5.5.1 (fuzz.py --c-551) rather than the build with upstream's fixes.
"""

import re
import struct


def bits_ulps(c_hex, port_hex):
    """
    The distance in units of the last place between two doubles given as string.pack('<d') bytes in hex (16 digits),
    counted across zero (-0.0 and 0.0 are 0 apart, the smallest subnormals of opposite signs 2) and from the largest
    finite double to infinity (1); 0 for two NaNs, whatever their bits; None for a NaN and a number, or text that
    isn't 16 hex digits.
    """
    try:
        a = struct.unpack("<q", bytes.fromhex(c_hex))[0]
        b = struct.unpack("<q", bytes.fromhex(port_hex))[0]
    except (ValueError, struct.error):
        return None
    mask = (1 << 63) - 1
    nan_a = (a & mask) > 0x7FF0000000000000
    nan_b = (b & mask) > 0x7FF0000000000000
    if nan_a or nan_b:
        return 0 if nan_a and nan_b else None
    ka = a if a >= 0 else -(a & mask)
    kb = b if b >= 0 else -(b & mask)
    return abs(ka - kb)


# A subnormal as UCRT writes it (normalized, exponent -1023 to -1074) and as glibc does (0x0.<digits>p-1022). The
# exponents are matched exactly, as a digit may follow one in the line ("%a" .. 12).
UCRT_SUBNORMAL = re.compile(r"0[xX]1(\.[0-9a-fA-F]*)?[pP]-10(2[3-9]|[3-6][0-9]|7[0-4])")
GLIBC_SUBNORMAL = re.compile(r"0[xX]0\.[0-9a-fA-F]+[pP]-1022")


def unescape(text):
    """A line with the prelude's esc undone: each \\ddd its byte."""
    return re.sub(r"\\(\d{1,3})", lambda m: chr(int(m.group(1))), text)


def subnormal_hex(source, c_line, port_line):
    """
    The lines are the same but for subnormals in hex, the same values written differently, directly or escaped by the
    prelude's esc (a packed or mutated string's bytes; tried as the lines are too, since esc's "\\0" before "0x" reads
    back as "\\00").
    """
    return same_but_subnormals(c_line, port_line) or same_but_subnormals(unescape(c_line), unescape(port_line))


def same_but_subnormals(c_line, port_line):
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
    gen.py's table block: the traces (the last string of each line) have as many entries, first differ at a length
    both sides found to be a border ('#n' with no '!'), so the two chose different borders, both right, and every
    length the port gave is a border where C's is ('!' only where C has one at the same entry); what follows the
    first difference can differ otherwise, since the block's later positions are #t-relative.
    """
    c, p = QUOTED.findall(c_line), QUOTED.findall(port_line)
    if not c or not p:
        return False
    ct, pt = c[-1].split(","), p[-1].split(",")
    if len(ct) != len(pt):
        return False
    for a, b in zip(ct, pt):
        if b.startswith("#") and b.endswith("!") and not (a.startswith("#") and a.endswith("!")):
            return False
    for a, b in zip(ct, pt):
        if a != b:
            return bool(re.fullmatch(r"#\d+", a) and re.fullmatch(r"#\d+", b))
    return False


ESCAPE = re.compile(r"\\(\d{1,3})")
# The line of gen.py's prelude that makes esc read the string's i-th byte; a mutation that changes it breaks esc.
ESC_LOOP = "local b = string.byte(s, i)"
# An address with its space escaped ("\\32", which a digit after it makes ambiguous to undo).
ESC_ADDRESS = re.compile(r"([A-Za-z_][A-Za-z0-9_.]*):\\32(0x[0-9A-Fa-f]+|[0-9A-F]{16})")
ADDRESS = re.compile(r"([A-Za-z_][A-Za-z0-9_.]*): (0x[0-9A-Fa-f]+|[0-9A-F]{16})\b")


def address_text(source, c_line, port_line):
    """
    An address ('%p': UCRT's 16 digits, the port's "0x" and glibc's digits) that reaches the output where fuzz.py's
    normalization can't see it: escaped by the prelude's esc (its bytes as \\ddd), or, when a mutation broke esc (its
    loop reads another byte than the string's i-th: the first, or the first of i's digits), only as the string's
    length: C's text a prefix of the port's, 2 longer for each address.
    """
    c, p = QUOTED.findall(c_line), QUOTED.findall(port_line)
    if len(c) != len(p) or not c:
        return False
    for a, b in zip(c, p):
        if a == b or ESC_ADDRESS.sub(r"\1: ADDR", a) == ESC_ADDRESS.sub(r"\1: ADDR", b):
            continue
        da = ESCAPE.sub(lambda m: chr(int(m.group(1))), a)
        db = ESCAPE.sub(lambda m: chr(int(m.group(1))), b)
        if ADDRESS.sub(r"\1: ADDR", da) == ADDRESS.sub(r"\1: ADDR", db):
            continue
        if (da and ESC_LOOP not in source and db.startswith(da) and len(db) > len(da)
                and (len(db) - len(da)) % 2 == 0):
            continue
        return False
    return True


# The most units in the last place std:math's functions may be from the reference build's libm (UCRT) for a result
# computed from the same arguments, by the function's name as gen.py writes the call ('^' for the operator). Measured
# over 20,000 random arguments each (finite doubles, small and integral values, the special cases) against the fixed
# reference: at most 1 ulp for each, but math.log with a base other than 2 and 10, log(x) / log(b), up to 3; each limit
# leaves one ulp of room. lmathlib_tests.hsc lists std:math's roundings.
ULP_LIMITS = {
    "^": 2, "math.exp": 2, "math.log": 2, "math.sin": 2, "math.cos": 2, "math.tan": 2, "math.asin": 2,
    "math.acos": 2, "math.atan": 2,
}
ULP_LIMIT_LOG_BASE = 4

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
        "name": "ucrt-subnormal-hex",
        "reason": "'%a' and '%q' write a subnormal as glibc's printf does (0x0.fffffffffffffp-1022, README); the "
                  "reference build's UCRT normalizes it (0x1.ffffffffffffep-1023); the same value",
        "check": subnormal_hex,
    },
    # Told apart by fuzz.py, which runs the case's parts alone (match never gives these).
    {
        "name": "libm-last-bits",
        "reason": "std:math's pow, exp, log and trigonometric functions, which '^' (luai_numpow) and lmathlib call, "
                  "round differently from libm's for some arguments (lmathlib_tests.hsc), by at most ULP_LIMITS; "
                  "fuzz.py runs each such call or '^' of a diverging case alone, printing its result's bits, and "
                  "allows the case only when each that differs is within its limit or has one that differs inside it "
                  "(an ulp in its argument, which a later operation can make any difference at all)",
        "probe": True,
    },
    {
        "name": "nan-sign-and-spelling",
        "reason": "a NaN's sign comes from whichever C library function made it, and once a NaN is a string or "
                  "packed bytes the difference can become any other; fuzz.py allows a case one of whose expressions "
                  "is a NaN on both sides",
        "probe": True,
    },
    {
        "name": "fmod-argument-order",
        "reason": "math.fmod with two bad arguments: upstream checks both as fmod's arguments, in an order C leaves "
                  "unspecified, and the clang-built reference checks #2 first; the port checks #1 first (lmathlib.hsc's "
                  "math_fmod says so). fuzz.py allows it only when C, given the same first argument and 1, blames #1 "
                  "too",
        "probe": True,
    },
    # C Lua 5.5.1's own bugs, which the port fixes (upstream_bugs_tests.hsc). The reference build with upstream's fixes
    # (build_fixed.sh) has them fixed too; these apply only against plain 5.5.1 (fuzz.py --c-551).
    {
        "name": "border-choice",
        "reason": "the length of a table with holes is any of its borders (the manual, 3.4.7); which one depends on "
                  "the table's history, and 5.5.1 bug 5's fix (65c3845d78, ltable's luaH_resize) keeps the length "
                  "hint when a rehash leaves the array part's size, where C 5.5.1 resets it",
        "source": r"local function L\(t\)",
        "check": border_choice,
        "unfixed": True,
    },
    {
        "name": "5.5.1-bug-2",
        "reason": "5.5.1 bug 2 (commit e8533201cd): a numeric for loop with a NaN initial value, limit or step runs "
                  "in C 5.5.1; the port has upstream's fix",
        "source": r"for i = ",
        "check": lambda source, c, port: "nan" in c.lower() or "0/0" in source,
        "unfixed": True,
    },
    {
        "name": "5.5.1-bug-3",
        "reason": "5.5.1 bug 3 (commit b35736b9d7): x - 0 compiled as x + 0 makes (-0.0 - 0) 0.0 in C 5.5.1; the "
                  "port has upstream's fix, -0.0",
        "source": r" - (0|0x0+|-?0\.0+)\)",
        "check": lambda source, c, port: port.replace("-0.0", "0.0") == c.replace("-0.0", "0.0"),
        "unfixed": True,
    },
    {
        "name": "5.5.1-bug-11",
        "reason": "5.5.1 bug 11 (commit 750892d825): a hex float's exponent overflows while it's read in C 5.5.1; "
                  "the port has upstream's fix",
        "source": r"0[xX][0-9a-fA-F.]*[pP][+-]?[0-9]{10,}",
        "unfixed": True,
    },
]


def match(source, c_line, port_line, unfixed=False):
    """
    The name of the first entry matching the divergence, or None. Entries fuzz.py probes for are never matched here;
    the 5.5.1-bug entries only when `unfixed` (the reference is plain 5.5.1).
    """
    for e in ENTRIES:
        if e.get("probe") or (e.get("unfixed") and not unfixed):
            continue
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
