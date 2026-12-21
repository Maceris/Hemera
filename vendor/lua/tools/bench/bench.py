"""Times each benchmark here under several Lua interpreters and checks they all print the same thing.

Usage: python -I bench.py RUNS name=path/to/lua [name=path ...] [--only=a,b,...]

Each interpreter runs each benchmark RUNS times, one after another, from this folder. The table gives each run's
minimum and median wall time in seconds, then the minimum's ratio to the first interpreter's, which is the baseline.
Outputs are compared with line endings made the same (C Lua writes "\\r\\n" on Windows, the port "\\n"); a benchmark
whose output differs from the baseline's, or whose run fails, is flagged on its row. Exits 1 if any was.

--only=a,b runs only the benchmarks with those names (the file's name without ".lua").
"""
import pathlib
import statistics
import subprocess
import sys
import time

here = pathlib.Path(__file__).parent


def main(argv):
    only = None
    rest = []
    for arg in argv:
        if arg.startswith("--only="):
            only = set(arg[len("--only="):].split(","))
        else:
            rest.append(arg)
    if len(rest) < 2:
        print(__doc__)
        return 2
    runs = int(rest[0])
    interps = [arg.split("=", 1) for arg in rest[1:]]
    files = [f for f in sorted(here.glob("*.lua")) if only is None or f.stem in only]

    header = f"{'bench':<13}" + "".join(f"{name + ' min':>14}{'median':>9}" for name, _ in interps)
    header += "".join(f"{name + '/' + interps[0][0]:>16}" for name, _ in interps[1:])
    print(header, flush=True)
    flagged = False
    for f in files:
        mins = []
        medians = []
        outputs = []
        failures = []
        for name, exe in interps:
            times = []
            out = b""
            for _ in range(runs):
                start = time.perf_counter()
                proc = subprocess.run([exe, f.name], cwd=here, capture_output=True, timeout=600)
                times.append(time.perf_counter() - start)
                out = (proc.stdout + proc.stderr).replace(b"\r\n", b"\n")
                if proc.returncode != 0:
                    failures.append(f"{name} exited {proc.returncode}")
                    break
            mins.append(min(times))
            medians.append(statistics.median(times))
            outputs.append(out)
        row = f"{f.stem:<13}" + "".join(f"{m:>13.3f}s{d:>8.3f}s" for m, d in zip(mins, medians))
        row += "".join(f"{m / mins[0]:>15.2f}x" for m in mins[1:])
        if failures:
            row += "  FAILED: " + "; ".join(failures)
            flagged = True
        differing = [interps[i][0] for i in range(1, len(outputs)) if outputs[i] != outputs[0]]
        if differing:
            row += "  OUTPUT DIFFERS (" + ", ".join(differing) + "): "
            row += " | ".join(o.decode(errors="replace").strip().replace("\n", " ") for o in outputs)
            flagged = True
        print(row, flush=True)
    return 1 if flagged else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
