"""
Random Lua programs for the differential fuzzer (fuzz.py): expressions and small statement blocks, each run inside
a protected call that prints its results or its error, so one program checks many independent cases and a divergence
is pinned to its case.

Every generator draws from one random.Random, so a program is a function of its seed. A case is a tree of Nodes, so a
diverging case can be shrunk (fuzz.py's shrink) by replacing a node with one of its children or a small literal.
"""

import random
import struct

MAXINT = 9223372036854775807
MININT = -9223372036854775808


class Node:
    """
    One expression: `parts` is a list of strings and Nodes, joined to give the Lua text. `kind` is the type the node
    gives ('num', 'int', 'str', 'bool', 'any', 'multi' for several results), so a shrink replaces it only with a node
    of the same kind.
    """

    def __init__(self, kind, parts):
        self.kind = kind
        self.parts = parts

    def text(self):
        return "".join(p if isinstance(p, str) else p.text() for p in self.parts)

    def children(self):
        return [p for p in self.parts if isinstance(p, Node)]


def lit(kind, text):
    return Node(kind, [text])


def join(kind, *parts):
    return Node(kind, list(parts))


# Integers and floats at the edges of their ranges, and around the points where conversions change.
INT_EDGES = [
    "0", "1", "-1", "2", "3", "-3", "7", "-7", "10", "63", "64", "-64", "65", "255", "256", "1000",
    "math.maxinteger", "math.mininteger", "(math.maxinteger - 1)", "(math.mininteger + 1)",
    "9223372036854775807", "0x7fffffffffffffff", "0xffffffffffffffff", "0x8000000000000000",
    "2147483647", "2147483648", "-2147483648", "4294967295", "4294967296", "9007199254740992",
    "9007199254740993", "-9007199254740993", "0x10", "0XfF", "1 << 62", "1 << 63",
]

FLOAT_EDGES = [
    "0.0", "-0.0", "0.5", "-0.5", "1.5", "-2.5", "2.5", "3.0", "-3.0", "0.1", "0.3", "1e15", "1e16", "1e17", "1e100",
    "1e308", "1.7976931348623157e308", "-1.7976931348623157e308", "5e-324", "2.2250738585072014e-308",
    "2.225073858507201e-308", "4.9406564584124654e-324", "9007199254740992.0", "9007199254740993.0",
    "9223372036854775808", "9223372036854775807.0", "-9223372036854775808.0", "-9223372036854775809.0",
    "18446744073709551616", "1e19", "2^53", "2^63", "-2^63", "2^64", "math.huge", "-math.huge", "(0/0)", "(1/3)",
    "(2/3)", "123456789012345678901234567890", "0.1e1", "1E-5", "0x1p4", "0x1.8p1", "0x.1p-3", "0xA.8p0",
    "0x1p-1074", "0x1p1023", "0x1p-2000", "0x1p99999999999", "0x.0000001p-1070", "0x1.fffffffffffffp1023", "1e-310", "100.25", "0.999999999999999999",
    "3.14159265358979", "1e300", "-1e-300", "6.02214076e23", "2^-1074", "2^1023",
]

NUM_STRINGS = [
    '"10"', '" 0x10 "', '"1e2"', '"  -3  "', '"0x1p4"', '"1e"', '"abc"', '""', '"inf"', '"nan"', '"0x"', '"1.5"',
    '"  "', '"9223372036854775807"', '"9223372036854775808"', '"-9223372036854775809"', '"0x7fffffffffffffff"',
    '"1e400"', '".5"', '"5."', '"0x.8"', '"-0"', '"-0.0"', '"0x-1"', '"- 1"', '"1 2"', '"\\t12\\n"', '"0b1"',
    '"1e+"', '"0x1P-2"', '"+5"', '"++5"', '"10\\0"', '"0xffffffffffffffffff"', '"1.e5"', '"e5"', '"00012"',
    '"0x1.8"', '"0x1p-99999999999999999999"', '"0x1p9999999999999999"', '"1_000"', '"١٢"', '"3.0"', '"-0x10"',
]

PLAIN_STRINGS = [
    '"hello"', '"Hello World"', '"a,b,,c"', '"  trim  "', '"abcabc"', '"(foo(bar))baz"', '"x=1, y=22, z=333"',
    '"THE (quick) fox"', '"\\0\\1\\255"', '"\\n\\t\\r"', '"aaa"', '"key = value"', '"[[x]]"', '"%d%%"', '"\\u{7FF}\\u{10FFFF}"',
    '"\\xe4\\xbd\\xa0\\xe5\\xa5\\xbd"', '"a.b.c"', '"123abc456"', '"f(a,b)"', '"  "', '"x"', '""',
]


class Gen:
    """The generators of one program, sharing its random source."""

    def __init__(self, rng):
        self.r = rng

    def pick(self, xs):
        return self.r.choice(xs)

    def chance(self, p):
        return self.r.random() < p

    # --- leaves ---

    def wrap_leaf(self, node):
        """Puts a literal behind a call now and then, so the operation runs in the VM instead of the constant folder."""
        if self.chance(0.35):
            return join(node.kind, "id(", node, ")")
        return node

    def int_leaf(self):
        r = self.r.random()
        if r < 0.55:
            text = self.pick(INT_EDGES)
        elif r < 0.8:
            text = str(self.r.randint(-300, 300))
        else:
            bits = self.r.randint(1, 64)
            v = self.r.getrandbits(bits)
            if v > MAXINT:
                v -= 1 << 64
            text = str(v) if v >= 0 else "(" + str(v) + ")" if v != MININT else "math.mininteger"
        if text.startswith("-") or " " in text:
            text = "(" + text + ")"
        return self.wrap_leaf(lit("int", text))

    def float_leaf(self):
        r = self.r.random()
        if r < 0.55:
            text = self.pick(FLOAT_EDGES)
        elif r < 0.75:
            text = repr(self.r.uniform(-1000, 1000))
        elif r < 0.9:
            # Any double, written exactly as a hex float.
            while True:
                bits = self.r.getrandbits(64)
                f = struct.unpack("<d", struct.pack("<Q", bits))[0]
                if f == f and f not in (float("inf"), float("-inf")):
                    break
            text = f.hex()
        else:
            digits = "".join(self.pick("0123456789") for _ in range(self.r.randint(1, 25)))
            frac = "".join(self.pick("0123456789") for _ in range(self.r.randint(0, 25)))
            text = digits + "." + frac
            if self.chance(0.4):
                text += "e" + str(self.r.randint(-330, 330))
        if text.startswith("-") or " " in text or "^" in text or "/" in text:
            text = "(" + text + ")"
        return self.wrap_leaf(lit("num", text))

    def num_leaf(self):
        return self.int_leaf() if self.chance(0.5) else self.float_leaf()

    def str_leaf(self):
        r = self.r.random()
        if r < 0.35:
            text = self.pick(NUM_STRINGS)
        elif r < 0.7:
            text = self.pick(PLAIN_STRINGS)
        else:
            text = self.random_string_literal()
        return self.wrap_leaf(lit("str", text))

    def random_string_literal(self):
        alphabet = "abcABC xyz019.,;()[]%-+*?^$_\t"
        n = self.r.randint(0, 16)
        out = []
        for _ in range(n):
            c = self.pick(alphabet) if self.chance(0.92) else chr(self.r.randint(0, 255))
            if c == "\\" or c == '"':
                out.append("\\" + c)
            elif c == "\t":
                out.append("\\t")
            elif ord(c) < 32 or ord(c) > 126:
                # Three digits, so a following digit doesn't join the escape.
                out.append("\\%03d" % ord(c))
            else:
                out.append(c)
        return '"' + "".join(out) + '"'

    # --- numbers ---

    ARITH = ["+", "-", "*", "/", "//", "%", "^"]
    BITW = ["&", "|", "~", "<<", ">>"]

    def num(self, d):
        if d <= 0 or self.chance(0.25):
            return self.num_leaf()
        r = self.r.random()
        if r < 0.35:
            op = self.pick(self.ARITH)
            if op == "^":
                # Exponents at the edges of pow's special cases; std:math's pow is off by an ulp from libm's now
                # and then (lmathlib_tests.hsc), which fuzz.py tells apart (allow.py's pow-last-bit).
                e = lit("num", self.pick(["0", "1", "2", "3", "-1", "-2", "0.5", "10", "0.0", "-0.0", "(1/0)", "(-1/0)", "(0/0)", "64", "63", "-1074"]))
                return join("num", "(", self.num(d - 1), " ^ ", e, ")")
            return join("num", "(", self.num(d - 1), " ", op, " ", self.num(d - 1), ")")
        if r < 0.5:
            return join("int", "(", self.int_expr(d - 1), " ", self.pick(self.BITW), " ", self.int_expr(d - 1), ")")
        if r < 0.58:
            return join("num", "(", self.pick(["-", "~", "- -"]), self.num(d - 1), ")")
        if r < 0.85:
            return self.num_call(d)
        if r < 0.93:
            # String coercion in arithmetic.
            return join("num", "(", self.str_leaf(), " ", self.pick(self.ARITH[:6] + self.BITW), " ", self.num(d - 1), ")")
        return join("num", "#", self.str_expr(d - 1))

    def int_expr(self, d):
        if d <= 0 or self.chance(0.4):
            return self.int_leaf()
        return self.num(d)

    def num_call(self, d):
        f = self.r.randint(0, 17)
        a = lambda: self.num(d - 1)
        if f == 0:
            return join("num", "math.floor(", a(), ")")
        if f == 1:
            return join("num", "math.ceil(", a(), ")")
        if f == 2:
            return join("num", "math.abs(", a(), ")")
        if f == 3:
            return join("num", "math.fmod(", a(), ", ", a(), ")")
        if f == 4:
            return join("multi", "math.modf(", a(), ")")
        if f == 5:
            return join("any", "math.tointeger(", self.any(d - 1), ")")
        if f == 6:
            return join("num", "math." + self.pick(["max", "min"]), "(", a(), ", ", a(), ")")
        if f == 7:
            return join("bool", "math.ult(", self.int_expr(d - 1), ", ", self.int_expr(d - 1), ")")
        if f == 8:
            return join("any", "tonumber(", self.str_expr(d - 1), ")")
        if f == 9:
            base = str(self.pick([2, 8, 10, 16, 36, 7, 1, 37]))
            s = self.pick(['"ff"', '"FF"', '"zz"', '"777"', '"-101"', '" 11 "', '"1.5"', '"8"', '"7fffffffffffffff"',
                           '"8000000000000000"', '"ffffffffffffffff"', '"10000000000000000"', '"z"', '""', '"-"',
                           '"1e1"', '"  -zZ  "', '"0x10"'])
            return join("any", "tonumber(", lit("str", s), ", " + base + ")")
        if f == 10:
            return join("any", "tonumber(", self.num(d - 1), ")")
        if f == 11:
            return join("num", "math.sqrt(", a(), ")")
        if f == 12:
            return join("multi", "string.byte(", self.str_expr(d - 1), ", ", self.small_int(), ", ", self.small_int(), ")")
        if f == 13:
            return join("multi", "select(", self.small_int(), ", ", a(), ", ", a(), ", ", a(), ")")
        if f == 14:
            return join("num", "(", a(), " // ", self.pick(["0", "0.0", "-0.0", "1", "-1", "2", "-2", "3.5"]), ")")
        if f == 15:
            return join("num", "(", a(), " % ", self.pick(["0", "0.0", "-0.0", "1", "-1", "math.huge", "-math.huge", "3", "-3", "0.5"]), ")")
        if f == 16:
            return join("num", "utf8.len(", self.str_expr(d - 1), ")")
        return join("num", "(", self.num_leaf(), " + 0.0)")

    def small_int(self):
        return lit("int", str(self.pick([-100, -10, -3, -2, -1, 0, 1, 2, 3, 4, 5, 8, 10, 100,
                                          "math.maxinteger", "math.mininteger"])))

    # --- strings ---

    def str_expr(self, d):
        if d <= 0 or self.chance(0.25):
            return self.str_leaf()
        f = self.r.randint(0, 15)
        s = lambda: self.str_expr(d - 1)
        if f == 0:
            return join("str", "tostring(", self.num(d - 1), ")")
        if f == 1:
            return join("str", "(", s(), " .. ", self.pick([s, lambda: self.num(d - 1)])(), ")")
        if f == 2:
            return self.format_expr(d)
        if f == 3:
            return join("str", "string.rep(", s(), ", ", self.pick(["0", "1", "2", "3", "-1", "5"]), ", ", self.str_leaf(), ")")
        if f == 4:
            return join("str", "string.sub(", s(), ", ", self.small_int(), ", ", self.small_int(), ")")
        if f == 5:
            return join("str", "string." + self.pick(["upper", "lower", "reverse"]), "(", s(), ")")
        if f == 6:
            return join("str", "(string.gsub(", s(), ", ", self.pattern(), ", ", self.repl(d - 1), self.gsub_n(), "))")
        if f == 7:
            args = ", ".join(str(self.pick([0, 1, 9, 10, 32, 65, 97, 127, 128, 255, 256, -1])) for _ in range(self.r.randint(0, 4)))
            return join("str", "string.char(" + args + ")")
        if f == 8:
            return join("any", "string.match(", s(), ", ", self.pattern(), self.init_arg(), ")")
        if f == 9:
            items = [self.pick([s, lambda: self.num(d - 1)])() for _ in range(self.r.randint(0, 4))]
            parts = ["table.concat({"]
            for i, x in enumerate(items):
                if i:
                    parts.append(", ")
                parts.append(x)
            parts.append("}, ")
            parts.append(self.str_leaf())
            parts.append(")")
            return join("str", *parts)
        if f == 10:
            return self.pack_expr(d)
        if f == 11:
            return join("str", "(", self.num(d - 1), " .. ", self.pick([s, lambda: self.num(d - 1)])(), ")")
        if f == 12:
            return join("str", "utf8.char(", self.pick(["0", "65", "0x7FF", "0x800", "0xFFFF", "0x10FFFF", "0x7FFFFFFF", "0x110000", "-1"]), ")")
        if f == 13:
            return join("str", "string.format(\"%q\", ", self.pick([s, lambda: self.num(d - 1)])(), ")")
        if f == 14:
            return join("str", "gm(", s(), ", ", self.pattern(), ")")
        return join("str", "tostring(", self.any(d - 1), ")")

    def init_arg(self):
        if self.chance(0.6):
            return ""
        return ", " + self.pick(["1", "2", "-1", "-3", "0", "100", "-100", "math.mininteger"])

    def gsub_n(self):
        if self.chance(0.7):
            return ""
        return ", " + self.pick(["0", "1", "2", "-1", "100"])

    def repl(self, d):
        r = self.r.random()
        if r < 0.5:
            return lit("str", self.pick(['"x"', '"%0"', '"%1"', '"<%1>"', '"%2%1"', '"%%"', '""', '"[%0]"', '"%a"', '"%"', '"\\0"']))
        if r < 0.7:
            return lit("any", self.pick(["{a=\"A\", b=1, c=false, [\"1\"]=2.5}", "{}", "{x = true}"]))
        return lit("any", self.pick(["function(a) return a .. a end", "function(a, b) return b end", "function() return false end",
                                     "function(a) return #a end", "function(a) return {} end", "function(a) return 1.5 end"]))

    # --- patterns ---

    PAT_ATOMS = [".", "%a", "%d", "%l", "%s", "%u", "%w", "%x", "%p", "%c", "%g", "%A", "%D", "%S", "%W", "a", "b", "c",
                 "x", "1", " ", ",", "%.", "%%", "[abc]", "[^abc]", "[a-z]", "[%d.]", "[^%s]", "[]]", "[^]]", "[a-]",
                 "%(", "%)", "[%a_][%w_]*", "%z", "\\0"]

    def pattern(self):
        n = self.r.randint(0, 5)
        out = []
        if self.chance(0.2):
            out.append("^")
        open_caps = 0
        ncaps = 0
        for _ in range(n):
            r = self.r.random()
            if r < 0.6:
                out.append(self.pick(self.PAT_ATOMS))
                if self.chance(0.5):
                    out.append(self.pick(["*", "+", "-", "?"]))
            elif r < 0.7 and open_caps < 3:
                out.append("(")
                open_caps += 1
            elif r < 0.8 and open_caps > 0:
                out.append(")")
                open_caps -= 1
                ncaps += 1
            elif r < 0.85:
                out.append("()")
            elif r < 0.9:
                out.append(self.pick(["%b()", "%b[]", "%bxy"]))
            elif r < 0.95:
                out.append("%f[" + self.pick(["%w", "%a", "%s", "a-z", "^%w", "%z"]) + "]")
            else:
                out.append("%" + str(self.r.randint(0, 3)))
        if self.chance(0.95):
            out.extend(")" * open_caps)
        if self.chance(0.15):
            out.append("$")
        if self.chance(0.03):
            out.append(self.pick(["[a", "%", "(", "%g(", "[%"]))
        text = "".join(out)
        return lit("str", '"' + text.replace("\\", "\\\\").replace('"', '\\"').replace("\\\\0", "\\0") + '"')

    # --- formatting ---

    CONV_ARG = {"d": "int", "i": "int", "u": "int", "c": "char", "x": "int", "X": "int", "o": "int", "e": "num",
                "E": "num", "f": "num", "F": "num", "g": "num", "G": "num", "a": "num", "A": "num", "q": "any",
                "s": "any"}

    def format_expr(self, d):
        n = self.r.randint(1, 3)
        specs = []
        args = []
        for _ in range(n):
            conv = self.pick(list(self.CONV_ARG))
            spec = "%"
            if self.chance(0.4):
                spec += "".join(self.pick("-+ #0") for _ in range(self.r.randint(1, 3)))
            if self.chance(0.4):
                spec += str(self.pick([1, 2, 5, 10, 20, 30, 99, 100]))
            if self.chance(0.4):
                spec += "." + str(self.pick([0, 1, 3, 10, 17, 20, 30, 99, 100]))
            if conv in "aA" and spec != "%":
                # The reference build's UCRT printf has no modifiers for %a: plain %a only. The port writes glibc's
                # output (README); lstrlib_tests check the modifiers against it.
                spec = "%"
            spec += conv
            specs.append(spec)
            if self.chance(0.08):
                specs.append(self.pick(["%%", " ", "x", "%", "%y", "%5"]))
            kind = self.CONV_ARG[conv]
            if self.chance(0.1):
                kind = "any"
            if kind == "int":
                args.append(self.int_expr(d - 1) if self.chance(0.8) else self.num(d - 1))
            elif kind == "char":
                args.append(lit("int", self.pick(["65", "0", "255", "10", "256", "-1"])))
            elif kind == "num":
                args.append(self.num(d - 1))
            else:
                args.append(self.any(d - 1))
        fmt = "".join(specs)
        parts = ["string.format(\"" + fmt + "\""]
        for a in args:
            parts.append(", ")
            parts.append(a)
        parts.append(")")
        return join("str", *parts)

    # --- string.pack ---

    def pack_expr(self, d):
        items = []
        vals = []
        if self.chance(0.5):
            items.append(self.pick(["<", ">", "=", "!", "!4", "!8", "!2", "!16", "!3"]))
        for _ in range(self.r.randint(1, 4)):
            opt = self.pick(["b", "B", "h", "H", "i", "I", "l", "L", "j", "J", "T", "f", "d", "n", "s", "z", "x", "i3",
                             "I5", "i8", "I16", "i1", "s1", "s2", "c3", "Xi4", "i17", "c", "X", " "])
            items.append(opt)
            if opt[0] in "bBhHiIlLjJT":
                vals.append(self.int_expr(d - 1) if self.chance(0.85) else self.num(d - 1))
            elif opt[0] in "fdn":
                vals.append(self.num(d - 1))
            elif opt[0] in "szc":
                vals.append(self.str_expr(d - 1) if self.chance(0.8) else self.str_leaf())
        fmt = "".join(items)
        parts = ["pk(\"" + fmt + "\""]
        for v in vals:
            parts.append(", ")
            parts.append(v)
        parts.append(")")
        return join("str", *parts)

    # --- the rest ---

    CMP = ["<", "<=", ">", ">=", "==", "~="]

    def bool_expr(self, d):
        r = self.r.random()
        if r < 0.45:
            return join("bool", "(", self.num(d - 1), " " + self.pick(self.CMP) + " ", self.num(d - 1), ")")
        if r < 0.6:
            return join("bool", "(", self.str_expr(d - 1), " " + self.pick(self.CMP) + " ", self.str_expr(d - 1), ")")
        if r < 0.7:
            return join("bool", "(", self.any(d - 1), " " + self.pick(self.CMP) + " ", self.any(d - 1), ")")
        if r < 0.8:
            return join("any", "(", self.any(d - 1), " " + self.pick(["and", "or"]) + " ", self.any(d - 1), ")")
        if r < 0.9:
            return join("bool", "(not ", self.any(d - 1), ")")
        return join("any", "string.find(", self.str_expr(d - 1), ", ", self.pattern(), self.init_arg(), self.pick(["", ", true", ", false"]), ")")

    def any(self, d):
        r = self.r.random()
        if r < 0.4:
            return self.num(d)
        if r < 0.75:
            return self.str_expr(d)
        if r < 0.9:
            return self.bool_expr(d)
        # No tables or functions: tostring and "%s" would print their addresses.
        return lit("any", self.pick(["nil", "true", "false"]))

    # Library functions called with arguments of any type, so their argument checks and messages are compared too.
    # None that reads or writes outside the program, and not string.rep and table.move, whose work a random count can
    # make gigabytes or billions of steps (str_expr and table_block call them with small ones). An address printed is
    # normalized and a NaN made through libm told apart (fuzz.py's normalize and nan_involved).
    LIBCALLS = [
        "string.byte", "string.char", "string.find", "string.format", "string.gmatch", "string.gsub", "string.len",
        "string.lower", "string.match", "string.pack", "string.packsize", "string.reverse", "string.sub",
        "string.unpack", "string.upper", "table.concat", "table.insert", "table.remove", "table.unpack",
        "table.pack", "table.sort", "math.abs", "math.ceil", "math.floor", "math.fmod", "math.max", "math.min",
        "math.modf", "math.tointeger", "math.type", "math.ult", "math.sqrt", "tonumber", "tostring", "select",
        "type", "rawlen", "rawequal", "rawget", "utf8.char", "utf8.codepoint", "utf8.len", "utf8.offset",
        "utf8.codes", "next", "ipairs", "setmetatable", "getmetatable", "assert", "error", "pcall",
    ]

    def arg_any(self, d):
        r = self.r.random()
        if r < 0.3:
            return self.num(d)
        if r < 0.6:
            return self.str_expr(d)
        if r < 0.7:
            return lit("any", self.pick(["nil", "true", "false"]))
        if r < 0.85:
            return lit("any", self.pick(["{}", "{1, 2, 3}", "{'a', 'b', n = 2}", "{1, nil, 3}", "{[1] = 'x', [3] = 'y'}",
                                         "{1.5, -0.0, 2^63}", "{'b', 'a', 'c'}"]))
        return self.small_int()

    def libcall(self, d):
        f = self.pick(self.LIBCALLS)
        args = [self.arg_any(d - 1) for _ in range(self.r.randint(0, 4))]
        parts = [f + "("]
        for i, a in enumerate(args):
            if i:
                parts.append(", ")
            parts.append(a)
        parts.append(")")
        call = join("multi", *parts)
        # Iterators and tables come back as functions and tables: show() prints their type only. Call an
        # iterator once, to see its first values.
        if f in ("string.gmatch", "utf8.codes", "ipairs"):
            return join("multi", "(function(it, s, c) if type(it) ~= 'function' then return it end return it(s, c) end)(", call, ")")
        return call

    def case(self):
        """One expression case: a Node whose results the program prints."""
        d = self.r.randint(1, 4)
        r = self.r.random()
        if r < 0.15:
            return self.libcall(d)
        if r < 0.4:
            return self.num(d)
        if r < 0.75:
            return self.str_expr(d)
        if r < 0.9:
            return self.bool_expr(d)
        return self.any(d)

    # --- statement blocks ---

    def block(self):
        """
        A statement case: a Node of kind 'block', the body of a function returning what it computed. Its
        expressions are Nodes inside it, so fuzz.py shrinks them and looks into them as it does an expression case's.
        """
        f = self.r.randint(0, 9)
        if f == 6:
            return self.meta_block()
        if f == 7:
            return self.coroutine_block()
        if f == 8:
            return self.vararg_block()
        if f == 9:
            return self.error_block()
        if f == 0:
            return self.for_block()
        if f == 1:
            return self.table_block()
        if f == 2:
            return self.gmatch_block()
        if f == 3:
            return self.unpack_block()
        if f == 4:
            return self.sort_block()
        return self.loop_block()

    def for_operand(self):
        if self.chance(0.5):
            return self.num(self.r.randint(0, 1))
        return lit("num", "(" + self.pick(INT_EDGES + FLOAT_EDGES) + ")")

    def for_block(self):
        a = self.for_operand()
        b = self.for_operand()
        c = self.for_operand() if self.chance(0.3) else lit("num", self.pick(
            ["1", "-1", "2", "0.5", "-0.25", "0", "0.0", "math.maxinteger", "math.mininteger", "3", "1e300", "(0/0)"]))
        return join("block", "local r = {} local n = 0\nfor i = ", a, ", ", b, ", ", c,
                    " do n = n + 1 r[#r + 1] = i if n >= 12 then break end end\nreturn n, table.concat(r, ' ')")

    def table_block(self):
        """
        Table library calls on a table that may have holes. Its length is any border (lua.org's manual), and which
        one a table gives depends on its history (5.5.1 bug 5's fix changed it: allow.py's border-choice), so after
        each operation the trace records #t and whether it is a border ('!' when not), and the result is the
        contents by index, not up to #t.
        """
        lines = ["local out = {}\nlocal function L(t) local n = #t local ok = (n == 0 or t[n] ~= nil) and t[n + 1] == nil "
                 "out[#out + 1] = '#' .. n .. (ok and '' or '!') end\nlocal t = {%s} L(t)" % ", ".join(
                     self.pick(["1", "2", "nil", "'a'", "3.5", "false", "-0.0"]) for _ in range(self.r.randint(0, 8)))]
        for _ in range(self.r.randint(1, 8)):
            op = self.r.randint(0, 5)
            i = self.pick(["1", "2", "#t", "#t + 1", "#t + 2", "0", "-1", "10", "math.maxinteger"])
            if op == 0:
                lines.append("table.insert(t, %s)" % self.pick(["'x'", "7", "2.5"]))
            elif op == 1:
                lines.append("table.insert(t, %s, %s)" % (i, self.pick(["'y'", "8"])))
            elif op == 2:
                lines.append("out[#out + 1] = tostring(table.remove(t%s))" % self.pick(["", ", " + i]))
            elif op == 3:
                lines.append("t[%s] = %s" % (i, self.pick(["nil", "'z'", "9"])))
            elif op == 4:
                lines.append("table.move(t, %s, %s, %s)" % (self.pick(["1", "2", "0", "-1"]), self.pick(["#t", "1", "3", "0"]),
                                                          self.pick(["1", "2", "3", "#t"])))
            else:
                lines.append("out[#out + 1] = select('#', table.unpack(t, 1, 3))")
            lines[-1] += " L(t)"
        lines.append("local s = {} for k = -1, 12 do s[#s + 1] = tostring(rawget(t, k)) end")
        lines.append("return table.concat(s, ','), table.concat(out, ',')")
        return lit("block", "\n".join(lines))

    def gmatch_block(self):
        return join("block", "local r = {} local n = 0\nfor a, b in string.gmatch(", self.str_expr(2), ", ",
                    self.pattern(), self.init_arg(),
                    ") do n = n + 1 r[#r + 1] = tostring(a) .. '/' .. tostring(b) if n > 20 then break end end\n"
                    "return n, table.concat(r, '|')")

    def unpack_block(self):
        fmt = self.pack_expr(1)
        # pk gives the packed string escaped: string.pack gives it raw, to unpack.
        fmt.parts[0] = fmt.parts[0].replace("pk(", "string.pack(", 1)
        f = fmt.parts[0][len("string.pack("):]
        if self.chance(0.5):
            return join("block", "local s = ", fmt, "\nreturn string.packsize(%s), string.unpack(%s, s)" % (f, f))
        return join("block", "local s = ", fmt, "\nreturn #s, string.unpack(%s, s, %s)" % (f, self.pick(["1", "2", "-1", "-100", "0"])))

    def sort_block(self):
        n = self.r.randint(0, 30)
        vals = [str(self.r.randint(-20, 20)) if self.chance(0.7) else self.pick(FLOAT_EDGES[:20]) for _ in range(n)]
        cmp = self.pick(["", ", function(a, b) return a > b end", ", function(a, b) return a <= b end",
                         ", function(a, b) return math.abs(a) < math.abs(b) end"])
        return lit("block", "local t = {%s}\ntable.sort(t%s)\nlocal s = {} for k = 1, #t do s[k] = tostring(t[k]) end\n"
                            "return table.concat(s, ' ')" % (", ".join(vals), cmp))

    META_EVENTS = {
        "__add": "function(a, b) return 'add' end", "__sub": "function(a, b) return 7 end",
        "__mul": "function(a, b) return nil end", "__div": "function(a, b) return a == b end",
        "__mod": "function(a, b) return 'mod' end", "__idiv": "function(a, b) return -1 end",
        "__pow": "function(a, b) return 2.5 end", "__unm": "function(a) return 'unm' end",
        "__band": "function(a, b) return 3 end", "__shl": "function(a, b) return 'shl' end",
        "__bnot": "function(a) return 'bnot' end", "__concat": "function(a, b) return 'cat' end",
        "__len": "function(a) return 42 end", "__eq": "function(a, b) return 1 end",
        "__lt": "function(a, b) return nil end", "__le": "function(a, b) return 'le' end",
        "__index": "function(t, k) return k end", "__newindex": "function(t, k, v) rawset(t, k, v .. '!') end",
        "__call": "function(self, ...) return select('#', ...) end", "__tostring": "function() return 'TS' end",
        "__name": "'MyType'", "__close": "function() end",
    }
    META_USES = [
        "a + 1", "1 - a", "a * b", "a / 2", "a % a", "a // 1.5", "a ^ 2", "-a", "a & 1", "1 << a", "~a", "a .. 'x'",
        "'x' .. a", "#a", "a == b", "a ~= b", "a < b", "a <= b", "a > 1", "a.x", "a[1]", "a(1, nil, 3)", "tostring(a)",
        "(function() a.y = 'v' return rawget(a, 'y') end)()", "a + b", "a .. b .. 'c'", "rawlen(a)", "rawequal(a, b)",
        "string.format('%s', a)", "math.type(a)", "a and b", "#'abc' + a",
    ]

    def meta_block(self):
        events = self.r.sample(list(self.META_EVENTS), self.r.randint(0, 5))
        mt = ", ".join("%s = %s" % (e, self.META_EVENTS[e]) for e in events)
        uses = self.r.sample(self.META_USES, self.r.randint(1, 4))
        body = " ".join("r[#r + 1] = tostring(select(2, pcall(function() return %s end)))" % u for u in uses)
        b = self.pick(["setmetatable({}, mt)", "{}", "1", "'s'", "a"])
        return lit("block", "local mt = {%s}\nlocal a = setmetatable({}, mt) local b = %s local r = {}\n%s\n"
                            "return table.concat(r, ' | ')" % (mt, b, body))

    def coroutine_block(self):
        y = self.pick(["coroutine.yield(i)", "coroutine.yield(i, i * 2)", "coroutine.yield()",
                       "if i == 2 then error('boom') end coroutine.yield(i)", "coroutine.yield(coroutine.isyieldable())",
                       "coroutine.yield(coroutine.status(coroutine.running()))"])
        return lit("block", "local co = coroutine.create(function(a) for i = 1, %d do %s end return 'done', a end)\n"
                            "local r = {} for k = 1, 6 do local t = table.pack(coroutine.resume(co, k)) "
                            "for j = 1, t.n do r[#r + 1] = tostring(t[j]) end r[#r + 1] = coroutine.status(co) end\n"
                            "return table.concat(r, ' ')" % (self.r.randint(0, 4), y))

    def vararg_block(self):
        args = ", ".join(self.pick(["1", "nil", "'a'", "2.5", "nil, nil", "true"]) for _ in range(self.r.randint(0, 5)))
        use = self.pick(["select('#', ...)", "select(-1, ...)", "select(2, ...)", "...", "{...}",
                         "table.pack(...).n", "#{...}", "(...)", "select('#', table.unpack({...}))"])
        return lit("block", "local function f(...) local t = table.pack(%s) local s = {} for i = 1, t.n do s[i] = "
                            "tostring(t[i]) end return t.n, table.concat(s, ',') end\nreturn f(%s)" % (use, args))

    def error_block(self):
        e = self.pick(["error('m')", "error('m', 0)", "error('m', 2)", "error({})", "error()", "error(nil)", "error(12)",
                       "local x = nil; return x.y", "local t = {} return t.a.b", "return ('x')()", "return #5",
                       "return {} < {}", "return 1 < 'x'", "return math.floor('a')", "return ('abc'):bad()",
                       "return string.rep()", "return nil .. 'x'", "local up = 3 return function() return up() end",
                       "return -{}", "return 1 & 1.5", "return '1.5' | 0", "return 2^53 | 0", "return (2^63) | 0",
                       "return math.huge // 0 | 0", "return setmetatable({}, {__index = function(t, k) return t[k] end}).x",
                       "assert(false)", "assert(nil, 'msg')", "assert(false, {})", "return select(0)",
                       "return tostring()", "return ipairs()", "return xpcall()", "return load('x =')()"])
        return lit("block", "local ok, m = pcall(function() %s end)\nreturn ok, type(m) == 'string' and m or type(m)" % e)

    def loop_block(self):
        step = self.pick(["x * 2", "x // 3", "x / 3", "x - 1.5", "x % 7", "-x", "x << 9", "x ~ 255", "x .. ''", "x * x"])
        return join("block", "local x = ", self.num(2), " local r = {} local n = 0\n"
                    "while n < 8 do n = n + 1 x = " + step + " r[#r + 1] = tostring(x) end\nreturn table.concat(r, ' ')")


PRELUDE = r"""
local function id(...) return ... end
local function esc(s)
  local out = {}
  for i = 1, #s do
    local b = string.byte(s, i)
    if b < 32 or b > 126 or b == 92 then out[#out + 1] = '\\' .. b else out[#out + 1] = string.char(b) end
  end
  return table.concat(out)
end
local function show(v)
  local t = type(v)
  if t == 'number' then
    return (math.type(v) == 'integer' and 'i:' or 'f:') .. tostring(v)
  elseif t == 'string' then
    return '"' .. esc(v) .. '"'
  elseif t == 'boolean' or t == 'nil' then
    return tostring(v)
  else
    return t
  end
end
local function pk(fmt, ...)
  return esc(string.pack(fmt, ...))
end
local function gm(s, p)
  local r = {} local n = 0
  for a in string.gmatch(s, p) do n = n + 1 r[n] = tostring(a) if n > 20 then break end end
  return table.concat(r, '|')
end
local function T(n, f)
  local res = table.pack(pcall(f))
  local parts = {}
  if res[1] then
    for i = 2, res.n do parts[#parts + 1] = show(res[i]) end
  else
    parts[1] = 'E:' .. show(res[2])
  end
  io.write('#', n, ' ', table.concat(parts, ' '), '\n')
end
"""


def case_text(index, case):
    """The program text of one case: an expression Node, or a Node of kind 'block' (a function's body)."""
    if case.kind == "block":
        return "T(%d, function()\n%s\nend)\n" % (index, case.text())
    return "T(%d, function() return %s end)\n" % (index, case.text())


def program(cases, first_index=0):
    return PRELUDE + "".join(case_text(first_index + i, c) for i, c in enumerate(cases))


def make_cases(seed, count):
    """The cases of program `seed`: about three expressions to each statement block."""
    g = Gen(random.Random(seed))
    out = []
    for _ in range(count):
        out.append(g.case() if g.chance(0.75) else g.block())
    return out
