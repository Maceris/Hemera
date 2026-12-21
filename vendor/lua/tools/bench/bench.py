"""Times each benchmark here under several Lua interpreters and checks they all print the same thing.

Usage: python -I bench.py RUNS name=path [name=path ...] [--only=a,b,...] [--timeout=SECONDS]

RUNS is how many timed runs each interpreter gets of each benchmark (at least 1). Each name=path is an interpreter: the
name labels its columns, and the path is its executable: a file at that path from the folder bench.py is run from
(made absolute, since the benchmarks run from bench.py's own folder), else, for a bare name, one found on the PATH.
The first interpreter is the baseline.

For each benchmark, every interpreter first runs it once untimed (a warm-up, so the first timed run doesn't pay for a
cold file cache), then the timed runs go round the interpreters in turn (run 1 of each, then run 2 of each...), so a
drift in the machine's speed falls on all of them alike. The table gives each interpreter's minimum and median wall
time in seconds, then each minimum's ratio to the baseline's.

Every run's output (warm-up included) is compared with the baseline's first, with line endings made the same (C Lua
writes "\\r\\n" on Windows, the port "\\n"). A benchmark whose output differs, or whose run exits nonzero, runs past
the timeout (600 s by default) or can't start, is flagged on its row, and that interpreter's remaining runs of it are
skipped (its times then are of the runs that finished, or "-" if none did). Exits 1 if any row was flagged, 2 for bad
arguments (an unknown --only name, a RUNS under 1, a name=path without "=").

--only=a,b runs only the benchmarks with those names (the file's name without ".lua").
"""
import os
import pathlib
import shutil
import statistics
import subprocess
import sys
import time

here = pathlib.Path(__file__).parent


def usage(message):
    print(f"bench.py: {message}\n", file=sys.stderr)
    print(__doc__, file=sys.stderr)
    return 2


def resolve(path):
    """The executable path names, made absolute: a file at path from the current folder, else (when path has no
    directory in it) one found on the PATH; None if there's neither."""
    p = pathlib.Path(path)
    if p.is_file():
        return str(p.resolve())
    if os.sep in path or (os.altsep and os.altsep in path):
        return None
    return shutil.which(path)


class Interp:
    def __init__(self, name, path):
        self.name = name
        self.path = path
        self.exe = resolve(path)

    def run(self, bench, timeout):
        """Runs bench once: (seconds, normalized output, None) if it ran and exited 0, else (seconds or None, output,
        why it failed)."""
        if self.exe is None:
            return None, b"", f"{self.name}: no executable at {self.path}"
        start = time.perf_counter()
        try:
            proc = subprocess.run([self.exe, bench.name], cwd=here, capture_output=True, timeout=timeout)
        except subprocess.TimeoutExpired:
            return None, b"", f"{self.name} ran past {timeout} s"
        except OSError as e:
            return None, b"", f"{self.name} didn't start: {e}"
        seconds = time.perf_counter() - start
        out = (proc.stdout + proc.stderr).replace(b"\r\n", b"\n")
        if proc.returncode != 0:
            return seconds, out, f"{self.name} exited {proc.returncode}"
        return seconds, out, None


def main(argv):
    only = None
    timeout = 600.0
    rest = []
    for arg in argv:
        if arg.startswith("--only="):
            only = set(n for n in arg[len("--only="):].split(",") if n)
        elif arg.startswith("--timeout="):
            try:
                timeout = float(arg[len("--timeout="):])
            except ValueError:
                return usage(f"bad --timeout: {arg}")
        elif arg.startswith("--"):
            return usage(f"unknown option {arg}")
        else:
            rest.append(arg)
    if len(rest) < 2:
        return usage("give RUNS and at least one name=path")
    try:
        runs = int(rest[0])
    except ValueError:
        return usage(f"RUNS isn't a number: {rest[0]}")
    if runs < 1:
        return usage("RUNS must be at least 1")
    interps = []
    for arg in rest[1:]:
        if "=" not in arg:
            return usage(f"not name=path: {arg}")
        name, path = arg.split("=", 1)
        interps.append(Interp(name, path))
    available = {f.stem: f for f in sorted(here.glob("*.lua"))}
    if only is not None:
        unknown = sorted(only - available.keys())
        if unknown:
            return usage(f"no benchmark named {', '.join(unknown)} (there are {', '.join(available)})")
    files = [f for stem, f in available.items() if only is None or stem in only]

    header = f"{'bench':<13}" + "".join(f"{i.name + ' min':>14}{'median':>9}" for i in interps)
    header += "".join(f"{i.name + '/' + interps[0].name:>16}" for i in interps[1:])
    print(header, flush=True)
    flagged = False
    for f in files:
        times = [[] for _ in interps]
        failures = {}  # interpreter index -> why its runs stopped
        differing = {}  # interpreter index -> its first output that differs from the baseline's
        expected = None  # the baseline's first output

        def one_round(timed):
            nonlocal expected
            for k, interp in enumerate(interps):
                if k in failures:
                    continue
                seconds, out, failure = interp.run(f, timeout)
                if failure is not None:
                    failures[k] = failure
                    continue
                if timed:
                    times[k].append(seconds)
                if k == 0 and expected is None:
                    expected = out
                elif expected is not None and out != expected and k not in differing:
                    differing[k] = out

        one_round(False)
        for _ in range(runs):
            one_round(True)

        def cell(t):
            if not t:
                return f"{'-':>14}{'-':>9}"
            return f"{min(t):>13.3f}s{statistics.median(t):>8.3f}s"

        row = f"{f.stem:<13}" + "".join(cell(t) for t in times)
        for t in times[1:]:
            if t and times[0]:
                row += f"{min(t) / min(times[0]):>15.2f}x"
            else:
                row += f"{'-':>16}"
        if failures:
            row += "  FAILED: " + "; ".join(failures[k] for k in sorted(failures))
            flagged = True
        if differing:
            row += "  OUTPUT DIFFERS (" + ", ".join(interps[k].name for k in sorted(differing)) + "): "
            shown = [expected or b""] + [differing[k] for k in sorted(differing)]
            row += " | ".join(o.decode(errors="replace").strip().replace("\n", " ") for o in shown)
            flagged = True
        print(row, flush=True)
    return 1 if flagged else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
