"""
Cross-compiles hosted test programs for macOS with the compiler built here, copies them to a Mac over SSH and runs them
there, checking each the way linux_tests.py does, from its list: an exit code of 42 if everything it checks worked, or
the number of the first check that failed, and output.txt or error.txt where a scenario has them. Exits 0 if every test
passed.

    HEMERA_MAC_HOST=user@address python apps/compiler/test/mac_tests.py

HEMERA_MAC_KEY is the SSH key to log in with (default ~/.ssh/hemera_mac), HEMERA the compiler (default the Release
build if there is one, otherwise Debug), HEMERA_MAC_SYSROOT the macOS SDK, or a copy of its usr/lib folder's parent,
which programs link libSystem's stubs from (default ~/hemera-mac-sysroot), and HEMERA_MAC_ARCH the Mac's architecture,
aarch64 (the default) or x86_64. A test calling C of its own builds it with clang and llvm-ar from the PATH, as in
linux_tests.py. HEMERA_MAC_TESTS, names separated by commas, runs only those. The programs go in
~/hemera-tests on the Mac, which needs nothing but its own system: a test's time limit is kept with Perl's alarm.
"""

import os
import sys
import tempfile
from pathlib import Path

import linux_tests
from linux_tests import ASSERTION_REPORT, REPORTS, RUN_WITH, SCENARIO_OF, SCENARIOS, TESTS, TIME_LIMITS, run

# Tests of Linux alone: under Valgrind, linking Linux's C library, and std/window over X11
LINUX_ONLY = {"ctgrind", "ctgrind_leak", "libc", "window_linux"}

# Tests of macOS alone, as linux_tests.py's TESTS has them: std/window over AppKit, on the logged-in user's screen, whose
# locking covers windows, which skips what needs them seen
MAC_ONLY = [("window_macos", ["--test"], 0)]

# Tests left out, named in HEMERA_MAC_SKIP, separated by commas
NOT_YET = set(filter(None, os.environ.get("HEMERA_MAC_SKIP", "").split(",")))

# What reports say differently on a Mac: on Apple silicon, address 0 is in __PAGEZERO, mapped with no access, which
# SEGV_ACCERR reports, and the trap instruction, brk, raises SIGTRAP rather than SIGILL. x86-64 programs, run by
# Rosetta, report address 0 as unmapped, as on Linux
MAC_REPORTS = {
    "aarch64": {
        "fault_read": ("fault: access not allowed at address 0x0\n    0x", "  fault_report.main+0x"),
        "fault_trap": ("fault: trap instruction\n    0x", ""),
    },
}


def typed_libraries(compiler: str, target: list[str], temporary: Path, ssh: list[str], key: str, host: str, folder: str) -> str:
    """
    docs/compilation.md, Typed Libraries: a library and a program calling it, built by a build package, which loads the
    dylib with dyld beside it and calls through it; then the library built again with add's type changed, which the
    program refuses, naming add. What went wrong, or "" if nothing did.
    """
    scenario = SCENARIOS / "typed_libraries"
    library = temporary / "maths"
    program = temporary / "typed_program"
    built = run([compiler, *target, f"--setting=library={library.as_posix()},program={program.as_posix()}", str(scenario / "build")])
    if built.returncode != 0 or not library.exists() or not program.exists():
        return f"doesn't build\n{built.stdout}{built.stderr}"
    for file in (library, program):
        if run(["scp", "-q", "-i", key, "-o", "IdentitiesOnly=yes", str(file), f"{host}:{folder}/{file.name}"]).returncode != 0:
            return f"couldn't copy {file.name}"
    launch = "perl -e 'alarm shift; exec @ARGV' 120 ./typed_program"
    ran = run(ssh + [f"chmod +x ~/{folder}/typed_program && cd ~/{folder} && {launch}"])
    if ran.returncode != 42:
        return f"exited with {ran.returncode}\n{ran.stdout}{ran.stderr}"
    changed = run([compiler, *target, f"--setting=library={library.as_posix()}", str(scenario / "build_changed")])
    if changed.returncode != 0:
        return f"the changed library doesn't build\n{changed.stdout}{changed.stderr}"
    if run(["scp", "-q", "-i", key, "-o", "IdentitiesOnly=yes", str(library), f"{host}:{folder}/maths"]).returncode != 0:
        return "couldn't copy the changed library"
    refused = run(ssh + [f"cd ~/{folder} && {launch}"])
    if refused.returncode != 1 or "can't bind add from the library maths: it exports it with another type" not in refused.stderr:
        return f"took the changed library: exited with {refused.returncode}\n{refused.stdout}{refused.stderr}"
    return ""


def main() -> int:
    host = os.environ.get("HEMERA_MAC_HOST")
    if not host:
        print("HEMERA_MAC_HOST isn't set: user@address of a Mac to run the tests on")
        return 2
    key = os.environ.get("HEMERA_MAC_KEY", str(Path.home() / ".ssh" / "hemera_mac"))
    release = linux_tests.BUILT / "Release" / "hemera.exe"
    compiler = os.environ.get("HEMERA", str(release if release.exists() else linux_tests.BUILT / "Debug" / "hemera-debug.exe"))
    sysroot = os.environ.get("HEMERA_MAC_SYSROOT", str(Path.home() / "hemera-mac-sysroot"))
    machine = os.environ.get("HEMERA_MAC_ARCH", "aarch64")
    if machine not in ("aarch64", "x86_64"):
        print(f"HEMERA_MAC_ARCH is {machine}: aarch64 or x86_64")
        return 2
    target = [f"--arch={machine}", "--vendor=apple", "--os=macosx", f"--sysroot={sysroot}"]
    only = [name for name in os.environ.get("HEMERA_MAC_TESTS", "").split(",") if name]
    tests = [test for test in [*TESTS, *MAC_ONLY] if (not only or test[0] in only) and test[0] not in LINUX_ONLY and test[0] not in NOT_YET]
    ssh = ["ssh", "-i", key, "-o", "BatchMode=yes", "-o", "IdentitiesOnly=yes", host]
    folder = "hemera-tests"
    if run(ssh + [f"mkdir -p ~/{folder}"]).returncode != 0:
        print(f"can't reach {host}")
        return 2
    reports = {**REPORTS, **MAC_REPORTS.get(machine, {})}
    failures = 0
    with tempfile.TemporaryDirectory(prefix="hemera-mac-tests-") as temporary:
        for name, arguments, exit_code in tests:
            output = Path(temporary) / name
            scenario = SCENARIOS / SCENARIO_OF.get(name, name)
            # SYSROOT, a Linux test's for linking C, is target's --sysroot here
            arguments = [argument for argument in arguments if argument != "SYSROOT"]
            if "CLIBRARY" in arguments:
                triple = f"{'arm64' if machine == 'aarch64' else 'x86_64'}-apple-macos11"
                library, problem = linux_tests.c_library(SCENARIO_OF.get(name, name), triple, Path(temporary) / f"{name}_c")
                if problem:
                    print(f"FAILED: {name} {problem}")
                    failures += 1
                    continue
                arguments = [library if argument == "CLIBRARY" else argument for argument in arguments]
            built = run([compiler, *target, f"--output={output}", *arguments, str(scenario)])
            if built.returncode != 0 or not output.exists():
                print(f"FAILED: {name} doesn't build\n{built.stdout}{built.stderr}")
                failures += 1
                continue
            copied = run(["scp", "-q", "-i", key, "-o", "IdentitiesOnly=yes", str(output), f"{host}:{folder}/{name}"])
            if copied.returncode != 0:
                print(f"FAILED: {name} couldn't be copied\n{copied.stderr}")
                failures += 1
                continue
            environment, program_arguments = RUN_WITH.get(name, ("", ""))
            # macOS has no timeout(1): alarm's SIGALRM ends the program past its limit, which exec keeps
            launch = f"perl -e 'alarm shift; exec @ARGV' {TIME_LIMITS.get(name, 120)} ./{name}"
            ran = run(ssh + [f"chmod +x ~/{folder}/{name} && cd ~/{folder} && {environment} {launch} {program_arguments}"])
            problems = []
            if ran.returncode != exit_code:
                problems.append(f"exited with {ran.returncode}")
            for stream, written in (("output.txt", ran.stdout), ("error.txt", ran.stderr)):
                expected = scenario / stream
                if expected.exists() and written != expected.read_text(encoding="utf-8"):
                    problems.append(f"wrote {written!r} rather than {stream}")
            if name.startswith("assertion") and not ran.stderr.startswith(ASSERTION_REPORT):
                problems.append(f"reported {ran.stderr!r}")
            if name in reports and not (ran.stderr.startswith(reports[name][0]) and reports[name][1] in ran.stderr):
                problems.append(f"reported {ran.stderr!r}")
            if not problems:
                print(f"passed: {name}")
            else:
                print(f"FAILED: {name} {', '.join(problems)}\n{ran.stdout}{ran.stderr}")
                failures += 1
        count = len(tests)
        if not only or "typed_libraries" in only:
            count += 1
            problem = typed_libraries(compiler, target, Path(temporary), ssh, key, host, folder)
            if not problem:
                print("passed: typed_libraries")
            else:
                print(f"FAILED: typed_libraries {problem}")
                failures += 1
    print(f"{count - failures} of {count} passed")
    return 0 if failures == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
