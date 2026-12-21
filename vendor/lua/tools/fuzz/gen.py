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
                # and then (lmathlib_tests.hsc), which fuzz.py tells apart (allow.py's libm-last-bits).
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
        f = self.r.randint(0, 19)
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
        if f == 17:
            # libm's functions: std:math's round differently now and then (fuzz.py tells those apart, allow.py's
            # libm-last-bits).
            name = self.pick(["exp", "log", "sin", "cos", "tan", "asin", "acos", "atan"])
            return join("num", "math." + name + "(", a(), ")")
        if f == 18:
            if self.chance(0.5):
                base = lit("num", self.pick(["2", "10", "3", "0.5", "1", "0", "-2", "math.huge", "2.0", "10.0"]))
            else:
                base = a()
            return join("num", "math." + self.pick(["log", "atan"]) + "(", a(), ", ", base, ")")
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
        "utf8.codes", "next", "ipairs", "setmetatable", "getmetatable", "assert", "error", "pcall", "math.exp",
        "math.log", "math.sin", "math.cos", "math.tan", "math.asin", "math.acos", "math.atan",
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

    # --- blocks for what the expressions above don't reach ---
    #
    # Each is the text of a chunk loaded and run by its case ('chunk' below), so a syntax error in one (5.5's syntax
    # cases make some on purpose) is that case's result, not the program's end. Based on the L7 review's gen2.py.

    GAP_VALUES = ["0", "1", "-1", "2", "3", "7", "10", "100", "math.maxinteger", "math.mininteger",
                  "(math.maxinteger - 1)", "(math.mininteger + 1)", "2^53", "-2^63", "2^63", "1.5", "-0.0", "0.0", "3.0",
                  "1e308", "(1/0)", "(-1/0)", "0x7fffffff", "4294967296"]
    GAP_STRINGS = ['"abc"', '""', '"\\0a\\0"', '"10"', '"0x10"', '" 5 "', '"1e1"', '"x y"', '"\\xff\\xfe"',
                   '"\\u{10FFFF}"', '"\\xF4\\x90\\x80\\x80"', '"\\xED\\xA0\\x80"', '"\\xC0\\x80"', '"a\\u{7FF}b\\u{800}c"',
                   '"\\xF0\\x9F\\x98\\x80z"', '"\\x80"', '"\\xE4\\xBD"', '"\\u{7FFFFFFF}"', '"\\xFD\\xBF\\xBF\\xBF\\xBF\\xBF"']

    def chunk(self, body):
        """A block running `body` as a chunk of its own: its syntax error, if any, is its result."""
        return lit("block", "local f, e = load([=====[%s]=====], '=c') if not f then return 'SYNTAX', e end\nreturn f()"
                   % body)

    def random_block(self):
        """math.random's results after math.randomseed: xoshiro256**'s sequence, its ranges and its errors."""
        seed = self.pick(["0", "1", "42", "-1", "math.maxinteger", "math.mininteger", "1.5", "2^53", "-0.0",
                          "123456789012", "'7'", "{}"])
        seed2 = self.pick(["", ", 0", ", 7", ", math.mininteger", ", -1", ", 2.5"])
        ints = self.GAP_VALUES[:12]
        calls = []
        for _ in range(self.r.randint(1, 8)):
            calls.append(self.pick(["math.random()", "math.random(0)", "math.random(%s)" % self.pick(ints),
                                    "math.random(%s, %s)" % (self.pick(ints), self.pick(ints)), "math.random(3.0)",
                                    "math.random(1, 2, 3)", "math.random(1.5)", "math.random(-10, -1)",
                                    "math.random(math.mininteger, math.maxinteger)", "math.random('5')"]))
        # A seed math.randomseed refuses leaves the state it had, which the interpreter seeded at random: seed again.
        body = ("local s = table.pack(pcall(math.randomseed, %s%s)) local r = {tostring(s[1]), select('#', s[2], s[3])} "
                "if not s[1] then math.randomseed(1) end " % (seed, seed2))
        body += " ".join("r[#r + 1] = select(2, pcall(function() return %s end))" % c for c in calls)
        body += (" local o = {} for i = 1, #r do o[i] = (math.type(r[i]) or type(r[i])) .. ':' .. tostring(r[i]) end "
                 "return table.concat(o, ' ')")
        return self.chunk(body)

    def closure_block(self):
        """Closures over loop variables and block locals, each iteration's its own; goto backward and past blocks."""
        n = self.r.randint(1, 5)
        kind = self.r.randint(0, 4)
        if kind == 0:
            body = ("local fs = {} for i = 1, %d do local j = i * 2 fs[#fs + 1] = function() j = j + 1 return i, j end end "
                    "local o = {} for k = 1, #fs do local a, b = fs[k]() local c, d = fs[k]() o[#o + 1] = a .. ':' .. b .. ':' .. d end "
                    "return table.concat(o, ' ')" % n)
        elif kind == 1:
            body = ("local fs = {} local i = 1 repeat local x = i * 3 fs[#fs + 1] = function() x = x + 1 return x end i = i + 1 "
                    "until x > %d or i > 50 local o = {} for k = 1, #fs do o[#o + 1] = fs[k]() + fs[k]() end "
                    "return #fs, table.concat(o, ',')" % (n * 4))
        elif kind == 2:
            body = ("local o = {} for i = 1, %d do if i %% 2 == 0 then goto cont end do local v = i o[#o + 1] = function() return v end end "
                    "::cont:: end local s = 0 for _, f in ipairs(o) do s = s * 10 + f() end return s" % (n * 3))
        elif kind == 3:
            body = ("local a = 0 local fs = {} ::top:: a = a + 1 local b = a fs[#fs + 1] = function() b = b + 10 return b end "
                    "if a < %d then goto top end local o = {} for k = 1, #fs do o[k] = fs[k]() end return a, table.concat(o, ',')" % n)
        else:
            body = ("local fs = {} for k, v in ipairs({%s}) do fs[#fs + 1] = function() return k, v end end "
                    "local o = {} for _, f in ipairs(fs) do local k, v = f() o[#o + 1] = k .. '=' .. tostring(v) end "
                    "while #o < 10 do local w = #o fs[#fs + 1] = function() return w end o[#o + 1] = fs[#fs]() end "
                    "return table.concat(o, ' ')" % ", ".join(self.pick(["'a'", "1", "2.5", "true"]) for _ in range(n)))
        return self.chunk(body)

    def load_block(self):
        """load with a string or a reader, an environment and a mode, and what the loaded function then sees."""
        src = self.pick(["return x", "x = 5 return x", "return ...", "local a <const> = 1 return a + (y or 0)", "return _ENV",
                         "return function() return x end", "x =", "\\27Lua", "return 1 .. ", "goto nope", "return #arg",
                         "local x <close> = nil return 1", "return select('#', ...)", "return y, z", "return x.y",
                         "local _ENV = {x = 3} return x"])
        env = self.pick(["", ", nil", ", {x = 1, y = 2}", ", setmetatable({}, {__index = function(t, k) return k end})",
                         ", 3", ", {}"])
        mode = self.pick(["nil", "'t'", "'b'", "'bt'", "'x'", "'tb'"])
        how = self.r.randint(0, 2)
        quoted = "'" + src.replace("\\", "\\\\").replace("'", "\\'") + "'"
        if how == 0:
            loader = "load(%s, '=c', %s%s)" % (quoted.replace("\\\\27", "\\27"), mode, env)
        elif how == 1:
            pieces = [src[i:i + 3] for i in range(0, len(src), 3)] + [self.pick(["nil", "''"])]
            loader = ("(function() local p = {%s} local i = 0 return load(function() i = i + 1 return p[i] end, '=r', %s%s) end)()"
                      % (", ".join(x if x in ("nil", "''") else "'" + x.replace("\\27", "\\27").replace("'", "\\'") + "'"
                                   for x in pieces), mode, env))
        else:
            # A reader that gives one odd value, then nothing (a number is a string to it).
            first = self.pick(["1", "{}", "nil", "''", "error('in reader')", "'return 7'", "true"])
            loader = ("(function() local k = 0 return load(function() k = k + 1 if k == 1 then return %s end end, %s) end)()"
                      % (first, self.pick(["'=e'", "nil", "{}"])))
        return self.chunk("local f, e = %s if not f then return 'E', e end local res = table.pack(pcall(f, 7, 8)) "
                          "local o = {} for i = 1, res.n do local v = res[i] o[i] = type(v) == 'table' and (v == _G and 'G' or 'tbl') "
                          "or tostring(v) end return table.concat(o, ' ')" % loader)

    def xpcall_block(self):
        """Error objects of every type (one with __tostring), error levels, and xpcall's handlers, from deep inside."""
        obj = self.pick(["'msg'", "{code = 1}", "setmetatable({}, {__tostring = function() return 'OBJ' end})", "nil",
                         "42", "true", "2^63", "function() end", "coroutine.running()", "1.5"])
        lvl = self.pick(["", ", 0", ", 1", ", 2", ", 3", ", -1", ", 'x'"])
        handler = self.pick(["function(m) return 'H:' .. type(m) end", "function(m) error('again') end",
                             "function(m) return m end", "false", "function(m) return select('#', m) end",
                             "function(m) return tostring(m) end", "function(m) return m, 2, 3 end",
                             "function(m) local t = setmetatable({}, {__index = function() error('deeper') end}) return t.x end"])
        deep = self.pick(["", "local function rec(n) if n == 0 then error(%s%s) end return rec(n - 1) + 1 end return rec(5)",
                          "return setmetatable({}, {__index = function() error(%s%s) end}).x",
                          "local x <close> = setmetatable({}, {__close = function(o, e) error(%s%s) end}) return 1",
                          "return coroutine.wrap(function() error(%s%s) end)()",
                          "return string.gsub('ab', '.', function() error(%s%s) end)",
                          "return table.sort({3, 2, 1}, function() error(%s%s) end)",
                          "return tostring(setmetatable({}, {__tostring = function() error(%s%s) end}))"])
        inner = "error(%s%s)" % (obj, lvl) if deep == "" else deep % (obj, lvl)
        fn = "function() %s end" % inner
        call = "pcall(%s)" % fn if self.chance(0.4) else "xpcall(%s, %s)" % (fn, handler)
        return self.chunk("local res = table.pack(%s) local o = {} for i = 1, res.n do local v = res[i] "
                          "o[i] = type(v) == 'string' and (v:gsub('\\n.*', '')) or "
                          "(type(v) == 'table' and getmetatable(v) and tostring(v)) or type(v) end "
                          "return table.concat(o, ' | ')" % call)

    def close_block(self):
        """To-be-closed variables left by return, error, break, goto and a coroutine's close; __close erring and
        yielding."""
        n = self.r.randint(1, 3)
        decls = []
        for k in range(n):
            cl = self.pick(["function(o, e) log[#log + 1] = 'c%d:' .. tostring(e) end" % k,
                            "function(o, e) log[#log + 1] = 'c%d' error('x%d', 0) end" % (k, k),
                            "function(o, e) log[#log + 1] = 'c%d' coroutine.yield('y%d') end" % (k, k),
                            "function(o, e) log[#log + 1] = 'c%d' error(setmetatable({}, {__tostring = function() return 'E%d' end})) end" % (k, k)])
            v = self.pick(["setmetatable({}, {__close = %s})" % cl, "nil", "false", "{}", "setmetatable({}, {__close = 1})"])
            decls.append("local v%d <close> = %s" % (k, v))
        exitway = self.pick(["return 'r'", "error('boom', 0)", "do end", "goto out", "break"])
        body = " ".join(decls) + " " + exitway
        if exitway == "break":
            body = "for _ = 1, 2 do %s end" % body
        elif exitway == "goto out":
            body = "do %s end ::out::" % body
        else:
            body = "do %s end" % body
        wrap = self.r.randint(0, 2)
        if wrap == 0:
            run = "local ok, e = pcall(function() %s end) log[#log + 1] = tostring(ok) .. '/' .. tostring(e)" % body
        elif wrap == 1:
            run = ("local co = coroutine.create(function() %s return 'end' end) for i = 1, 5 do local ok, a = coroutine.resume(co) "
                   "log[#log + 1] = tostring(ok) .. '/' .. tostring(a) .. '/' .. coroutine.status(co) end" % body)
        else:
            run = ("local co = coroutine.create(function() %s coroutine.yield('mid') return 'end' end) local ok, a = coroutine.resume(co) "
                   "log[#log + 1] = tostring(a) local r = table.pack(coroutine.close(co)) "
                   "log[#log + 1] = tostring(r[1]) .. '/' .. tostring(r[2]) .. '/' .. coroutine.status(co)" % body)
        return self.chunk("local log = {} %s return table.concat(log, ' ')" % run)

    def yield_block(self):
        """Yields across pcall, xpcall, sort, gsub and from inside metamethods, resumed until the coroutine ends."""
        where = self.pick([
            "local t = setmetatable({}, {__index = function(t, k) return coroutine.yield(k) end}) return t.a .. t.b",
            "local t = setmetatable({}, {__add = function(a, b) return coroutine.yield('add') end}) return t + 1",
            "local t = setmetatable({}, {__lt = function(a, b) return coroutine.yield('lt') end}) return t < t",
            "local t = setmetatable({}, {__le = function(a, b) return coroutine.yield('le') end}) return 1 <= t",
            "local t = setmetatable({}, {__concat = function(a, b) return coroutine.yield('cat') end}) return 'x' .. t .. 'y'",
            "local t = setmetatable({}, {__eq = function(a, b) return coroutine.yield('eq') end}) return t == setmetatable({}, getmetatable(t))",
            "local t = setmetatable({}, {__len = function(a) return coroutine.yield('len') end}) return #t",
            "local t = setmetatable({}, {__call = function(self, a) return coroutine.yield(a) end}) return t('call')",
            "local t = setmetatable({}, {__unm = function(a) return coroutine.yield('unm') end}) return -t",
            "local t = setmetatable({}, {__close = function() coroutine.yield('close') end}) do local x <close> = t end return 'after'",
            "return pcall(function() return coroutine.yield('inpcall') end)",
            "return pcall(pcall, function() coroutine.yield('pp') error('e2') end)",
            "return select(2, xpcall(function() return coroutine.yield('inxpcall') end, print))",
            "return xpcall(function() error('x') end, function(m) return coroutine.yield('inhandler') end)",
            "return table.sort({3, 1, 2}, function(a, b) coroutine.yield('sort') return a < b end)",
            "return string.gsub('ab', '.', function(c) return coroutine.yield(c) end)",
            "for i = 1, 3 do coroutine.yield(i) end return 'fin'",
            "local t = setmetatable({}, {__newindex = function(t, k, v) coroutine.yield('ni') rawset(t, k, v) end}) t.a = 1 return t.a",
            "return coroutine.wrap(function() coroutine.yield('inner') end)(), coroutine.yield('outer')",
            "return coroutine.isyieldable(), coroutine.status(coroutine.running())",
            "local co = coroutine.running() return coroutine.resume(co)",
            "return coroutine.close(coroutine.running())",
            "for k, v in function(s, c) if c < 3 then return coroutine.yield(c) or c + 1 end end, nil, 0 do end return 'gf'",
        ])
        vals = self.pick(["", ", 1", ", 'v'", ", nil, 2"])
        return self.chunk("local co = coroutine.create(function() %s end) local o = {} for i = 1, 5 do "
                          "local res = table.pack(coroutine.resume(co%s)) for j = 1, res.n do o[#o + 1] = tostring(res[j]) end "
                          "o[#o + 1] = coroutine.status(co) end return table.concat(o, ' ')" % (where, vals))

    def syntax55_block(self):
        """5.5's syntax: global declarations, named varargs (...t), const and close locals, read-only loop variables."""
        src = self.pick([
            "local function f(...t) return t.n, #t, t[1], t[t.n] end return f(%s)",
            "local function f(a, ...t) t.n = 99 return select('#', ...), t.n end return f(%s)",
            "local function f(...t) local u = t return function() return u.n end end return f(%s)()",
            "local function f(...t) t = nil return select('#', ...) end return f(%s)",
            "local function f(...t) return ... end return f(%s)",
            "global x x = %s return x",
            "global<const> y return y, %s",
            "global none local function g() return %s end return g()",
            "global none return math, %s",
            "for i = 1, 3 do i = i + 1 end return %s",
            "for k, v in pairs({}) do k = 1 end return %s",
            "for i = 1, 2 do local f = function() i = 5 end end return %s",
            "global<const> * return math.max(%s)",
            "local a <const> = %s a = 1 return a",
            "local a <const> = %s return function() a = 2 end",
            "global function gf() return %s end return gf()",
            "local x <close>, y = nil, %s return y",
            "local x <close>, y <close> = nil, nil return %s",
            "global a, b = %s return a, b",
            "global<close> c = nil return %s",
            "local a <foo> = %s",
            "global *; x = %s return x",
        ])
        args = ", ".join(self.pick(["1", "nil", "'s'", "2.5", "nil, nil"]) for _ in range(self.r.randint(0, 4)))
        code = src % (args if args else "nil")
        return self.chunk("local f, e = load(%s, '=s', 't', setmetatable({}, {__index = _G})) if not f then return 'E', e end "
                          "local res = table.pack(pcall(f)) local o = {} for i = 1, res.n do o[i] = tostring(res[i]) end "
                          "return table.concat(o, ' ')" % ("[==[" + code + "]==]"))

    def keys_block(self):
        """Float keys and their normalisation to integers (2^53, -0.0, 3.0), NaN and nil keys, and the keys pairs
        sees, sorted."""
        values = self.GAP_VALUES + ['"1"', '"a"', "true", "false", "0/0", "nil", "2^63 - 1024", "1e15", "-(2^53)"]
        ks = [self.pick(values) for _ in range(self.r.randint(1, 8))]
        lines = ["local t = {}"]
        for i, k in enumerate(ks):
            lines.append("pcall(function() t[%s] = %d end)" % (k, i))
        if self.chance(0.3):
            lines.append("t = {%s}" % ", ".join("[%s] = %d" % (k, i) for i, k in enumerate(ks) if k not in ("0/0", "nil")))
        probes = [self.pick(values) for _ in range(4)]
        lines.append("local o = {} for _, k in ipairs({%s}) do o[#o + 1] = tostring(t[k]) end" % ", ".join(probes))
        lines.append("local ks = {} for k, v in pairs(t) do ks[#ks + 1] = (math.type(k) or type(k)) .. ':' .. tostring(k) .. '=' .. v end table.sort(ks)")
        lines.append("o[#o + 1] = table.concat(ks, ',') o[#o + 1] = select(2, pcall(rawset, t, 0/0, 1)) "
                     "o[#o + 1] = select(2, pcall(rawset, t, nil, 1)) o[#o + 1] = (pcall(next, t, %s))" % self.pick(values))
        lines.append("for i = 1, #o do o[i] = tostring(o[i]) end return table.concat(o, ' ')")
        return self.chunk(" ".join(lines))

    def utf8_block(self):
        """utf8's functions on strict and lax input: surrogates, overlongs, sequences past 10FFFF, 6-byte forms."""
        s = self.pick(self.GAP_STRINGS)
        f = self.pick(["utf8.len(%s, %s, %s, %s)", "utf8.codepoint(%s, %s, %s, %s)", "utf8.offset(%s, %s, %s)",
                       "(function(s, lax) local o = {} for p, c in utf8.codes(s, lax) do o[#o + 1] = p .. '=' .. c end "
                       "return table.concat(o, ',') end)(%s, %s)", "utf8.char(%s, %s)", "string.match(%s, utf8.charpattern)",
                       "(function(s) local o = {} for c in string.gmatch(s, utf8.charpattern) do o[#o + 1] = #c end "
                       "return table.concat(o, ',') end)(%s)"])
        n = f.count("%s")
        args = [s] + [self.pick(["1", "-1", "2", "0", "3", "-3", "10", "nil", "true", "false", "math.mininteger", "0x7FFFFFFF",
                                 "0x80000000"]) for _ in range(n - 1)]
        return self.chunk("local res = table.pack(pcall(function() return %s end)) local o = {} for i = 1, res.n do "
                          "o[i] = tostring(res[i]) end return table.concat(o, ' ')" % (f % tuple(args)))

    def strmeta_block(self):
        """Arithmetic on strings through the string metatable, and its metamethods called directly."""
        pool = self.GAP_STRINGS + self.GAP_VALUES[:10]
        a, b = self.pick(pool + ["{}", "nil", "true"]), self.pick(pool + ["{}"])
        op = self.pick(["+", "-", "*", "/", "//", "%", "^", "&", "|", "~", "<<", ">>"])
        direct = self.pick(["__add", "__sub", "__unm", "__mod", "__idiv", "__div", "__pow", "__mul", "__index"])
        r = self.r.random()
        if r < 0.5:
            e = "(%s) %s (%s)" % (a, op, b)
        elif r < 0.65:
            e = "-(%s)" % a
        else:
            e = "getmetatable('').%s(%s%s)" % (direct, a, self.pick(["", ", " + b, ", " + b + ", 3"]))
        return self.chunk("local res = table.pack(pcall(function() return %s end)) local o = {} for i = 1, res.n do "
                          "local v = res[i] o[i] = (math.type(v) or type(v)) .. ':' .. tostring(v) end "
                          "return table.concat(o, ' ')" % e)

    def gap_block(self):
        return self.pick([self.random_block, self.closure_block, self.load_block, self.xpcall_block, self.close_block,
                          self.yield_block, self.syntax55_block, self.keys_block, self.utf8_block,
                          self.strmeta_block])()

    TOP_ENDINGS = [
        "error('top')", "error({})", "error(setmetatable({}, {__tostring = function() return 'OBJ' end}))",
        "error(setmetatable({}, {__tostring = function() return 42 end}))", "error(nil)", "error(12)", "error(true)",
        "error('x', 0)", "error(setmetatable({}, {__name = 'NN'}))", "local t = nil; t.x = 1",
        "coroutine.wrap(function() error('in co') end)()", "os.exit(3)", "os.exit(true)", "os.exit(false)",
        "io.write('partial') error('after')", "error(2^63)", "local function f() return f() + 1 end f()",
    ]

    def top_ending(self):
        """A program's last statement, outside any pcall: an uncaught error (lua.c's message) or os.exit's code."""
        return lit("top", self.pick(self.TOP_ENDINGS))

    def block(self):
        """
        A statement case: a Node of kind 'block', the body of a function returning what it computed. Its
        expressions are Nodes inside it, so fuzz.py shrinks them and looks into them as it does an expression case's.
        """
        if self.chance(0.5):
            return self.gap_block()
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
    """
    The program text of one case: an expression Node, a Node of kind 'block' (a function's body), or one of kind
    'top' (a program's last statement, run as it is).
    """
    if case.kind == "top":
        return case.text() + "\n"
    if case.kind == "block":
        return "T(%d, function()\n%s\nend)\n" % (index, case.text())
    return "T(%d, function() return %s end)\n" % (index, case.text())


def program(cases, first_index=0):
    """The program of `cases`, numbered from `first_index`; its last line, "@done", says it ran to its end."""
    return PRELUDE + "".join(case_text(first_index + i, c) for i, c in enumerate(cases)) + "io.write('@done\\n')\n"


def make_cases(seed, count):
    """The cases of program `seed`: about three expressions to each statement block."""
    g = Gen(random.Random(seed))
    out = []
    for _ in range(count):
        out.append(g.case() if g.chance(0.75) else g.block())
    if count > 1 and g.chance(0.1):
        out[-1] = g.top_ending()
    return out
