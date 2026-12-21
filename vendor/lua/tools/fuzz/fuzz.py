"""
Differential fuzzer: random Lua programs run on C Lua and on the port's tools/lua, their outputs compared.

    python -I fuzz.py --c <C lua.exe> --port <port lua.exe> [--port <another build>] [--mode expr|parse|dump]
                      [--seed N] [--programs N | --minutes M] [--jobs N] [--out <findings folder>]

Modes:
- expr (default): programs of random cases (gen.py): expressions over integers and floats at their edges,
  conversions, string.format, tostring/tonumber, the string library with random patterns, string.pack, tables, sort,
  integer division and modulo, comparisons, concatenation, loops. Each case runs in a pcall and prints its results or
  its error message, so a divergence is pinned to one case, which is then shrunk (its expression tree cut down while
  it still diverges) and written to the findings folder.
- parse: programs mutated by bytes and tokens (generated ones, and the suite's files), loaded on both sides; the
  generated ones that load also run, in an environment without os and io and under an instruction limit. The load
  errors and outputs are compared.
- dump: the port alone. Functions are compiled, dumped with string.dump, their bytes flipped, inserted, cut and
  overwritten, and loaded back in binary mode: lverify must refuse a chunk or the chunk must run safely (under an
  instruction limit, in a small environment).

In every mode, on the port's side a timeout where C finishes, an exit code other than 0 or 1, or an abort is a fault,
reported apart from divergences. Program k's seed is seed + k, so `--seed S --programs 1` gives program S again.
A divergence matching an entry of allow.py's list is counted under that entry rather than reported.
"""

import argparse
import concurrent.futures
import hashlib
import os
import random
import re
import subprocess
import sys
import threading
import time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import allow  # noqa: E402
import gen  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
SUITE = os.path.normpath(os.path.join(HERE, "..", "..", "test_suite", "testes"))

TIMEOUT = 20.0


class Run:
    """One interpreter's run of one file: its exit code (None on a timeout), standard output and standard error."""

    def __init__(self, code, out, err, seconds):
        self.code = code
        self.out = out
        self.err = err
        self.seconds = seconds

    def faulted(self):
        """Whether the interpreter hung, aborted or crashed, rather than ending normally or by a Lua error."""
        return self.code not in (0, 1)

    def describe(self):
        if self.code is None:
            return "timeout after %.0f s" % self.seconds
        return "exit %d (0x%08X)" % (self.code, self.code & 0xFFFFFFFF)


def run(exe, path, cwd, args=(), timeout=TIMEOUT, text_mode=False):
    start = time.time()
    try:
        p = subprocess.run([exe, path, *args], cwd=cwd, capture_output=True, timeout=timeout)
        # C's stdout is in text mode on Windows (text_mode): each "\n" written is "\r\n" (the port writes "\n"
        # everywhere; README), a "\r\n" in the data "\r\r\n".
        out, err = p.stdout.decode("latin-1"), p.stderr.decode("latin-1")
        if text_mode and os.name == "nt":
            out, err = out.replace("\r\n", "\n"), err.replace("\r\n", "\n")
        return Run(p.returncode, out, err, time.time() - start)
    except subprocess.TimeoutExpired as e:
        out = (e.stdout or b"").decode("latin-1")
        return Run(None, out, (e.stderr or b"").decode("latin-1"), time.time() - start)


NAN = re.compile(r"-?nan(\(ind\))?", re.IGNORECASE)
# A type name (or a __name) and an address as "%p" writes it: UCRT 16 digits, the port and glibc 0x and digits.
ADDRESS = re.compile(r"\b([A-Za-z_][A-Za-z0-9_.]*): (0x[0-9A-Fa-f]+|[0-9A-F]{16})\b")
FILE_ADDRESS = re.compile(r"file \((0x)?[0-9A-Fa-f]+\)")


def normalize(text):
    """
    Takes out what differs between the platforms' C libraries rather than between the implementations: a NaN's sign
    and spelling (UCRT's "-nan(ind)", glibc's "-nan"; lmathlib_tests.hsc lists where the port's signs differ) and
    "%p"'s spelling of addresses.
    """
    text = NAN.sub("nan", text)
    text = ADDRESS.sub(r"\1: ADDR", text)
    return FILE_ADDRESS.sub("file (ADDR)", text)


def case_lines(text):
    """Case number -> its output line, from a program's output."""
    lines = {}
    for line in text.split("\n"):
        if line.startswith("#"):
            n, _, rest = line[1:].partition(" ")
            if n.isdigit():
                lines[int(n)] = rest
    return lines


class Findings:
    """The findings folder and the counts, shared by the workers."""

    def __init__(self, folder):
        self.folder = folder
        os.makedirs(folder, exist_ok=True)
        self.lock = threading.Lock()
        self.seen = set()
        self.allowed = {}
        self.new = []
        self.programs = 0
        self.cases = 0
        self.first_new_at = {}

    def allow_hit(self, name):
        with self.lock:
            self.allowed[name] = self.allowed.get(name, 0) + 1

    def record(self, kind, key, text, started):
        """Writes a finding once per key; gives whether it was new."""
        digest = hashlib.sha1(key.encode("utf-8", "replace")).hexdigest()[:12]
        with self.lock:
            if digest in self.seen:
                return False
            self.seen.add(digest)
            path = os.path.join(self.folder, "%s_%s.lua" % (kind, digest))
            with open(path, "w", encoding="utf-8", newline="\n") as f:
                f.write(text)
            self.new.append(path)
            self.first_new_at[path] = time.time() - started
            print("NEW %s: %s" % (kind, path), flush=True)
            return True


# --- expr mode ---


def program_text(cases, first=0):
    return gen.program(cases, first)


def comment(text):
    return "".join("-- " + line + "\n" for line in text.rstrip("\n").split("\n"))


class Expr:
    def __init__(self, opts, findings, started):
        self.opts = opts
        self.findings = findings
        self.started = started

    def outputs(self, folder, text):
        path = os.path.join(folder, "p.lua")
        with open(path, "w", encoding="utf-8", newline="\n") as f:
            f.write(text)
        c = run(self.opts.c, "p.lua", folder, text_mode=True)
        ports = [run(p, "p.lua", folder) for p in self.opts.port]
        return c, ports

    def diverges(self, folder, case, port_index):
        """For one case alone: ('fault' | 'diff' | None, C's line, the port's line, the port's run)."""
        c, ports = self.outputs(folder, program_text([case]))
        p = ports[port_index]
        if p.faulted() and not c.faulted():
            return "fault", c, p
        cl = normalize(case_lines(c.out).get(0, "<none> " + c.describe() + " " + c.err.strip()))
        pl = normalize(case_lines(p.out).get(0, "<none> " + p.describe() + " " + p.err.strip()))
        if cl != pl:
            return "diff", c, p
        return None, c, p

    def pow_differs(self, folder, case, port_index):
        """
        Whether one of the case's '^' operations gives a different result on the two sides: std:math's pow is off by
        an ulp now and then (allow.py's pow-last-bit), and later operations (a '%', a floor) can make that ulp any
        difference at all.
        """
        if not isinstance(case, gen.Node):
            return False
        pows = []

        def walk(node):
            if any(isinstance(p, str) and p.strip() == "^" for p in node.parts):
                pows.append(node)
            for ch in node.children():
                walk(ch)

        walk(case)
        for node in pows:
            got, _, _ = self.diverges(folder, node, port_index)
            if got == "diff":
                return True
        return False

    def nan_involved(self, folder, case, port_index):
        """
        Whether one of the case's subexpressions is a NaN on both sides. A NaN's sign and spelling come from the C
        library (UCRT's "-nan(ind)", glibc's "-nan"; the port writes glibc's, and std:math's functions choose their
        own NaN's sign: lmathlib_tests.hsc), and once a NaN is a string (tostring, '..', a format, string.pack's
        bytes) that difference can turn into any other: a length, a position. Each expression inside the case is
        probed on its own (a block's statements aren't).
        """
        nodes = []

        def walk(node):
            if node.kind != "block":
                nodes.append(node)
            for ch in node.children():
                walk(ch)

        walk(case)
        probes = [gen.join("bool", "(function() local v = ", n, " return math.type(v) == 'float' and v ~= v end)()")
                  for n in nodes]
        c, ports = self.outputs(folder, program_text(probes))
        cl = case_lines(c.out)
        pl = case_lines(ports[port_index].out)
        return any(cl.get(i) == "true" and pl.get(i) == "true" for i in range(len(probes)))

    def shrink(self, folder, case, port_index, kind):
        """Cuts the expression tree down while the case still shows `kind`."""
        if not isinstance(case, gen.Node):
            return case
        literals = ["0", "1", "-1", "1.5", "0.0", '""', '"a"', "nil"]
        changed = True
        tries = 0
        while changed and tries < 400:
            changed = False
            slots = []

            def walk(node):
                for i, part in enumerate(node.parts):
                    if isinstance(part, gen.Node):
                        slots.append((node, i))
                        walk(part)

            root = gen.Node(case.kind, [case])
            walk(root)
            for parent, i in slots:
                old = parent.parts[i]
                candidates = old.children() + [gen.lit("any", x) for x in literals]
                for cand in candidates:
                    if cand is old or cand.text() == old.text():
                        continue
                    parent.parts[i] = cand
                    tries += 1
                    got, _, _ = self.diverges(folder, root.parts[0], port_index)
                    if got == kind:
                        changed = True
                        break
                    parent.parts[i] = old
                if changed:
                    break
            case = root.parts[0]
        return case

    def one(self, k, worker):
        folder = os.path.join(self.opts.work, "w%d" % worker)
        os.makedirs(folder, exist_ok=True)
        seed = self.opts.seed + k
        cases = gen.make_cases(seed, self.opts.cases)
        c, ports = self.outputs(folder, program_text(cases))
        with self.findings.lock:
            self.findings.programs += 1
            self.findings.cases += len(cases)
        cl = case_lines(normalize(c.out))
        for pi, p in enumerate(ports):
            pl = case_lines(normalize(p.out))
            suspects = []
            if p.faulted() and not c.faulted():
                # The case that was running: the first one without output.
                missing = [i for i in range(len(cases)) if i not in pl]
                suspects = [("fault", i) for i in missing[:1]] or [("fault", None)]
            for i in range(len(cases)):
                if i in cl and i in pl and cl[i] != pl[i]:
                    suspects.append(("diff", i))
            if c.faulted() and not p.faulted():
                pass  # C hung or crashed: nothing to compare past it.
            for kind, i in suspects:
                if i is None:
                    self.findings.record("fault", "program %d" % seed, comment(
                        "seed %d, port %s: %s\n%s" % (seed, self.opts.port[pi], p.describe(), p.err)) + program_text(cases), self.started)
                    continue
                case = cases[i]
                got, c1, p1 = self.diverges(folder, case, pi)
                if got is None:
                    continue  # Depends on the cases before it.
                small = self.shrink(folder, case, pi, got)
                got, c1, p1 = self.diverges(folder, small, pi)
                if got is None:
                    small = case
                    got, c1, p1 = self.diverges(folder, small, pi)
                    if got is None:
                        continue  # Not reproducible alone.
                src = program_text([small])
                c_line = case_lines(normalize(c1.out)).get(0, c1.describe())
                p_line = case_lines(normalize(p1.out)).get(0, p1.describe())
                text_of_case = small.text() if isinstance(small, gen.Node) else small
                hit = allow.match(text_of_case, c_line, p_line)
                if not hit and got == "diff" and self.pow_differs(folder, small, pi):
                    hit = "pow-last-bit"
                if not hit and got == "diff" and self.nan_involved(folder, small, pi):
                    hit = "nan-sign-and-spelling"
                if hit:
                    self.findings.allow_hit(hit)
                    continue
                key = text_of_case if got == "fault" else text_of_case
                self.findings.record(got, key, comment(
                    "seed %d case %d, port %s\nC:    %s\nport: %s\n%s" % (seed, i, self.opts.port[pi], c_line, p_line,
                                                                       p1.err if got == "fault" else "")) + src, self.started)


# --- parse mode ---

TOKENS = ["local", "function", "end", "if", "then", "else", "elseif", "while", "do", "for", "in", "repeat", "until",
          "return", "break", "goto", "::a::", "global", "<const>", "<close>", "and", "or", "not", "nil", "true",
          "false", "...", "..", ".", ":", ";", ",", "=", "==", "~=", "<=", ">=", "<<", ">>", "//", "(", ")", "{", "}",
          "[", "]", "[[", "]]", "[==[", "]==]", "--", "--[[", "'", '"', "\\", "\\z", "\\x", "\\u{", "\\9", "0x",
          "e+", "1e", "0x1p", "9223372036854775808", "\n", " ", "#", "^", "~", "&", "|", "%", "a", "b", "x", "id",
          "T", "@", "$", "`", "\x00", "\xff", "\r", "\r\n", "1.5", "0.", ".5", "--[=[", "]=]", "<", ">", "-"]

SAFE_RUNNER = r"""
-- Loads each file of the list; runs the ones marked runnable in a small environment under an instruction limit.
local dir, n = arg[1], tonumber(arg[2])
for i = 0, n - 1 do
  local name = dir .. '/' .. i .. '.lua'
  local fh = io.open(name, 'rb')
  local src = fh:read('a')
  fh:close()
  local runnable = src:sub(1, 6) == '--RUN\n'
  local env = {io = {write = io.write}, string = string, math = math, table = table, utf8 = utf8, pcall = pcall,
               select = select, type = type, tostring = tostring, tonumber = tonumber, rawlen = rawlen,
               error = error, ipairs = ipairs, rawequal = rawequal, setmetatable = setmetatable}
  local f, e = load(src, '=m' .. i, 't', env)
  io.write('@', i, ' ', f and 'ok' or tostring(e), '\n')
  if f and runnable then
    local steps = 0
    debug.sethook(function() steps = steps + 1 if steps > 200 then error('steps') end end, '', 1000)
    local ok, err = pcall(f)
    debug.sethook()
    io.write('@', i, ' run ', tostring(ok), ' ', tostring(err), '\n')
  end
end
io.write('@done\n')
"""


# What in a source can make a case's results differ for the C library's sake: pow ('^'), fmod (' % ' as gen.py
# writes the operator, math.fmod), sqrt, and NaNs.
LIBM = re.compile(r"\^| % |fmod|sqrt|0/0|nan|-0\.0")


def mutate(rng, src):
    b = bytearray(src)
    for _ in range(rng.randint(1, 4)):
        if not b:
            b = bytearray(b"x")
        r = rng.random()
        i = rng.randrange(len(b))
        if r < 0.2:
            j = min(len(b), i + rng.randint(1, 20))
            del b[i:j]
        elif r < 0.35:
            j = min(len(b), i + rng.randint(1, 30))
            b[i:i] = b[i:j]
        elif r < 0.7:
            b[i:i] = rng.choice(TOKENS).encode("latin-1")
        elif r < 0.85:
            b[i] = rng.randrange(256)
        elif r < 0.92:
            del b[i:]
        else:
            j = rng.randrange(len(b))
            b[i], b[j] = b[j], b[i]
    return bytes(b)


class Parse:
    PER = 40

    def __init__(self, opts, findings, started):
        self.opts = opts
        self.findings = findings
        self.started = started
        self.suite = []
        for name in sorted(os.listdir(SUITE)):
            if name.endswith(".lua"):
                with open(os.path.join(SUITE, name), "rb") as f:
                    self.suite.append(f.read().decode("latin-1"))

    def one(self, k, worker):
        folder = os.path.join(self.opts.work, "q%d" % worker)
        os.makedirs(os.path.join(folder, "m"), exist_ok=True)
        with open(os.path.join(folder, "runner.lua"), "w", newline="\n") as f:
            f.write(SAFE_RUNNER)
        seed = self.opts.seed + k
        rng = random.Random(seed)
        sources = []
        for i in range(self.PER):
            if rng.random() < 0.6:
                src = gen.program(gen.make_cases(rng.randrange(1 << 30), rng.randint(1, 6)))
                body = mutate(rng, src.encode("utf-8"))
                body = b"--RUN\n" + body
            else:
                src = rng.choice(self.suite)
                # A window of a suite file, so the mutations land in many places.
                lines = src.split("\n")
                a = rng.randrange(len(lines))
                piece = "\n".join(lines[a:a + rng.randint(5, 80)])
                body = mutate(rng, piece.encode("latin-1"))
                if body.startswith(b"--RUN\n"):
                    body = b" " + body
            sources.append(body)
            with open(os.path.join(folder, "m", "%d.lua" % i), "wb") as f:
                f.write(body)
        c = run(self.opts.c, "runner.lua", folder, ["m", str(self.PER)], timeout=60, text_mode=True)
        ports = [run(p, "runner.lua", folder, ["m", str(self.PER)], timeout=60) for p in self.opts.port]
        with self.findings.lock:
            self.findings.programs += 1
            self.findings.cases += self.PER
        cl = normalize(c.out).split("\n")
        for pi, p in enumerate(ports):
            if p.faulted() and not c.faulted():
                last = [l for l in p.out.split("\n") if l.startswith("@") and l[1:].split(" ")[0].isdigit()]
                # The source that was loading or running: the last one named if it loaded and was running, else the
                # next.
                bad = 0
                if last:
                    idx = int(last[-1][1:].split(" ")[0])
                    running = last[-1].endswith(" ok") and sources[idx].startswith(b"--RUN\n")
                    bad = idx if running else idx + 1
                if bad < self.PER:
                    self.findings.record("parsefault", sources[bad].decode("latin-1"), comment(
                        "parse seed %d source %d, port %s: %s\n%s" % (seed, bad, self.opts.port[pi], p.describe(), p.err))
                        + sources[bad].decode("latin-1"), self.started)
                continue
            pl = normalize(p.out).split("\n")
            if c.faulted():
                continue
            i = -1  # the source whose output this is
            for a, b in zip(cl, pl):
                if a.startswith("@") and a[1:].split(" ")[0].isdigit():
                    i = int(a[1:].split(" ")[0])
                if a != b:
                    src = sources[i].decode("latin-1") if 0 <= i < self.PER else ""
                    if a.startswith("#") and b.startswith("#") and LIBM.search(src):
                        # A case's results, where pow, fmod or sqrt may have made the difference (expr mode tells
                        # those apart; a mutated program isn't a tree): only the load and the run's end are compared.
                        continue
                    hit = allow.match(src, a, b)
                    if hit:
                        self.findings.allow_hit(hit)
                    else:
                        self.findings.record("parsediff", src, comment(
                            "parse seed %d source %d, port %s\nC:    %s\nport: %s" % (seed, i, self.opts.port[pi], a, b)) + src,
                            self.started)
                    break


# --- dump mode ---

DUMP_RUNNER = r"""
-- arg: sources folder, count, seed, first iteration, iterations. Prints '@i' before each, so a fault is pinned.
local dir, n, seed, first, iters = arg[1], tonumber(arg[2]), tonumber(arg[3]), tonumber(arg[4]), tonumber(arg[5])
local protos = {}
for i = 0, n - 1 do
  local fh = io.open(dir .. '/' .. i .. '.lua', 'rb')
  local f = load(fh:read('a'), '=d' .. i, 't')
  fh:close()
  if f then protos[#protos + 1] = f end
end
local srep = string.rep
local safe_string = {}
for k, v in pairs(string) do safe_string[k] = v end
safe_string.rep = function(s, k, sep) if k > 1000 then error('rep') end return srep(s, k, sep) end
-- Methods on strings too ("x"):rep(n): a mutated chunk shouldn't take the machine's memory.
getmetatable('').__index = safe_string
for it = first, first + iters - 1 do
  math.randomseed(seed, it)
  io.write('@', it, '\n') io.stdout:flush()
  local f = protos[math.random(#protos)]
  local b = string.dump(f, math.random(2) == 1)
  local t = {string.byte(b, 1, -1)}
  -- Mostly one change, mostly past the header, so most chunks get as far as the code and its constants.
  for _ = 1, math.random(3) == 1 and math.random(2, 6) or 1 do
    local r = math.random(5)
    local i = math.random(4) == 1 and math.random(#t) or math.random(math.min(#t, 32), #t)
    if r == 1 then t[i] = math.random(0, 255)
    elseif r == 2 then t[i] = ({0, 255, 127, 128, 1, 0xfe})[math.random(6)]
    elseif r == 3 then table.insert(t, i, math.random(0, 255))
    elseif r == 4 then table.remove(t, i)
    else for j = i, math.min(#t, i + math.random(0, 7)) do t[j] = math.random(0, 255) end end
  end
  if math.random(10) == 1 then for j = #t, math.random(#t), -1 do t[j] = nil end end
  local parts = {}
  for i = 1, #t, 4000 do parts[#parts + 1] = string.char(table.unpack(t, i, math.min(#t, i + 3999))) end
  local m = table.concat(parts)
  local env = {string = safe_string, math = math, select = select, type = type, tostring = tostring, pcall = pcall,
               error = error, tonumber = tonumber, rawlen = rawlen, setmetatable = setmetatable, id = function(...) return ... end,
               io = {write = function() end}}
  if arg[6] then
    -- Rerunning one iteration: keep the chunk, and the function it came from, for a regression test.
    local out = io.open(arg[6], 'wb') out:write(m) out:close()
    out = io.open(arg[6] .. '.orig', 'wb') out:write(b) out:close()
  end
  local g, e = load(m, '=mut', 'b', env)
  if g then
    local steps = 0
    local co = coroutine.create(function() return g() end)
    debug.sethook(co, function() steps = steps + 1 if steps > 100 then error('steps') end end, '', 1000)
    local ok, err = coroutine.resume(co)
    io.write('@', it, ' ran ', tostring(ok), '\n')
  else
    io.write('@', it, ' refused ', (tostring(e):gsub('\n', ' ')), '\n')
  end
end
io.write('@done\n')
"""


class Dump:
    PER = 2000

    def __init__(self, opts, findings, started):
        self.opts = opts
        self.findings = findings
        self.started = started
        self.ran = 0
        self.refused = 0

    def one(self, k, worker):
        folder = os.path.join(self.opts.work, "d%d" % worker)
        os.makedirs(os.path.join(folder, "s"), exist_ok=True)
        with open(os.path.join(folder, "dump.lua"), "w", newline="\n") as f:
            f.write(DUMP_RUNNER)
        seed = self.opts.seed + k
        rng = random.Random(seed)
        nsrc = 8
        for i in range(nsrc):
            if rng.random() < 0.7:
                src = gen.program(gen.make_cases(rng.randrange(1 << 30), rng.randint(1, 5)))
            else:
                src = "local a, b = ...\n" + rng.choice([
                    "local t = {} for i = 1, 10 do t[i] = i * 2 end return #t",
                    "local function f(x) if x < 2 then return x end return f(x - 1) + f(x - 2) end return f(10)",
                    "local s = '' for w in string.gmatch('a b c', '%a') do s = s .. w end return s",
                    "local x <close> = nil local y <const> = 5 goto l ::l:: return y, ...",
                    "return function(...) local a, b, c = ... return select('#', ...), a and b or c end",
                    "local co = coroutine and coroutine.wrap(function() end) return tostring(1.5) .. 3",
                    "local t = setmetatable({}, {__index = function(t, k) return k end}) return t.x, t[1]",
                ])
            with open(os.path.join(folder, "s", "%d.lua" % i), "w", newline="\n", encoding="utf-8") as f:
                f.write(src)
        for pi, exe in enumerate(self.opts.port):
            p = run(exe, "dump.lua", folder, ["s", str(nsrc), str(seed), "0", str(self.PER)], timeout=120)
            with self.findings.lock:
                self.findings.cases += self.PER
                self.ran += p.out.count(" ran ")
                self.refused += p.out.count(" refused ")
            if p.code != 0 or "@done" not in p.out:
                marks = [l for l in p.out.split("\n") if l.startswith("@") and l[1:].split(" ")[0].isdigit()]
                it = int(marks[-1][1:].split(" ")[0]) if marks else 0
                self.findings.record("dumpfault", "%s %d %d" % (exe, seed, it), comment(
                    "dump seed %d iteration %d, port %s: %s\n%s\nrerun: %s dump.lua s %d %d %d 1 [file to save the chunk in] in a copy of %s"
                    % (seed, it, exe, p.describe(), p.err[-3000:], exe, nsrc, seed, it, folder)), self.started)
        with self.findings.lock:
            self.findings.programs += 1


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--c", required=True, help="C Lua's lua.exe, the reference")
    ap.add_argument("--port", action="append", required=True, help="the port's tools/lua; give it again for more builds")
    ap.add_argument("--mode", default="expr", choices=["expr", "parse", "dump"])
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--programs", type=int, default=0, help="programs to run (0: until --minutes)")
    ap.add_argument("--minutes", type=float, default=0.0)
    ap.add_argument("--cases", type=int, default=60, help="cases per program (expr)")
    ap.add_argument("--jobs", type=int, default=6)
    ap.add_argument("--out", required=True, help="the findings folder (and the programs' scratch under it)")
    opts = ap.parse_args()
    opts.c = os.path.abspath(opts.c)
    opts.port = [os.path.abspath(p) for p in opts.port]
    opts.work = os.path.join(opts.out, "work")
    if not opts.programs and not opts.minutes:
        opts.programs = 100
    started = time.time()
    findings = Findings(opts.out)
    mode = {"expr": Expr, "parse": Parse, "dump": Dump}[opts.mode](opts, findings, started)
    deadline = started + opts.minutes * 60 if opts.minutes else None
    counter = [0]
    counter_lock = threading.Lock()

    def worker(w):
        while True:
            with counter_lock:
                k = counter[0]
                if opts.programs and k >= opts.programs:
                    return
                if deadline and time.time() > deadline:
                    return
                counter[0] += 1
            mode.one(k, w)

    with concurrent.futures.ThreadPoolExecutor(opts.jobs) as pool:
        futures = [pool.submit(worker, w) for w in range(opts.jobs)]
        for f in futures:
            f.result()
    elapsed = time.time() - started
    print("mode %s seed %d: %d programs, %d cases in %.0f s; %d new findings; allowed: %s" % (
        opts.mode, opts.seed, findings.programs, findings.cases, elapsed, len(findings.new),
        ", ".join("%s %d" % kv for kv in sorted(findings.allowed.items())) or "none"))
    if opts.mode == "dump":
        print("dump: %d chunks ran, %d refused" % (mode.ran, mode.refused))
    for path in findings.new:
        print("  %s (after %.0f s)" % (path, findings.first_new_at[path]))
    return 1 if findings.new else 0


if __name__ == "__main__":
    sys.exit(main())
