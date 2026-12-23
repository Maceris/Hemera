"""
Cross-compiles hosted test programs for Linux with the compiler built here, copies them to a Linux
machine over SSH and runs them there, checking each one's exit code: 42 if everything it checks
worked, or the number of the first check that failed. A scenario with output.txt or error.txt is
also checked for writing exactly that to standard output or error. Exits 0 if every test passed.

    HEMERA_LINUX_HOST=user@address python apps/compiler/test/linux_tests.py

HEMERA_LINUX_KEY is the SSH key to log in with (default ~/.ssh/hemera_linux_vm), HEMERA the
compiler (default the Release build if there is one, otherwise Debug), and HEMERA_LINUX_SYSROOT a folder with the Linux machine's
libc.so (a copy of libc.so.6), libm.so and ld-linux-x86-64.so.2, for the tests that link C. A test calling C of its
own (C_LIBRARIES) builds it with clang and llvm-ar, from the PATH. The programs go in ~/hemera-tests on the Linux
machine.

HEMERA_LINUX_ARCH=aarch64 or riscv64 builds them for AArch64 or RISC-V instead, run on an x86-64 Linux
machine through user-mode QEMU (qemu-user-static and binfmt), with the C library from QEMU_LD_PREFIX
(/usr/aarch64-linux-gnu from libc6-arm64-cross, /usr/riscv64-linux-gnu from libc6-riscv64-cross) and
HEMERA_LINUX_SYSROOT_AARCH64 or HEMERA_LINUX_SYSROOT_RISCV64 for linking it. They go in ~/hemera-tests-aarch64
or ~/hemera-tests-riscv64, and the Valgrind tests are left out. HEMERA_LINUX_TESTS, names separated by
commas, runs only those. HEMERA_LINUX_XVFB is the Linux machine's Xvfb, for the tests that open windows, if it isn't
on its PATH; without one they skip.
"""

import os
import subprocess
import sys
import tempfile
from pathlib import Path

COMPILER_DIR = Path(__file__).resolve().parent.parent
# Where the windows preset (CMakePresets.json) puts the compiler, in a folder per configuration
BUILT = COMPILER_DIR.parent.parent / "build" / "windows" / "bin"
SCENARIOS = COMPILER_DIR / "test" / "back_end" / "scenarios"

# Scenario folder, the compiler's extra arguments, and the exit code expected
TESTS = [
    ("hosted", [], 42),
    ("threads", ["--test", "--stack-check=morestack"], 0),
    ("heap", ["--test"], 0),
    ("containers", ["--test"], 0),
    ("slices", ["--test"], 0),
    ("random_generators", ["--test"], 0),
    ("hashing", ["--test"], 0),
    ("mmio", ["--test"], 0),
    ("time_text", ["--test"], 0),
    ("growable", ["--test"], 0),
    ("threaded_dispatch", ["--test"], 0),
    ("coordination", ["--test"], 0),
    ("binary", ["--test"], 0),
    ("strings", ["--test"], 0),
    ("math_numbers", ["--test"], 0),
    ("encoding", ["--test"], 0),
    # Every one of the KDL project's test cases, and std/encoding/kdl's own
    ("kdl", ["--test"], 0),
    ("maps", ["--test"], 0),
    ("code_values", ["--test"], 0),
    ("inserted_code", ["--test"], 0),
    ("macros", ["--test"], 0),
    ("expression_forms", ["--test"], 0),
    ("inserted_member_names", ["--test"], 0),
    ("mutability", ["--test"], 0),
    ("inserted_declarations", ["--test"], 0),
    ("generated_functions", ["--test"], 0),
    ("format", ["--test"], 0),
    ("using_fields", ["--test"], 0),
    ("mut_arguments", ["--test"], 0),
    ("owned", ["--test"], 0),
    ("shared", ["--test"], 0),
    ("arena", ["--test"], 0),
    ("new_defaults", ["--test"], 0),
    ("pointed_defaults", ["--test"], 0),
    ("optional_functions", ["--test"], 0),
    ("large_values", ["--test", "--stack-check=morestack"], 0),
    ("integer_ranges", ["--test"], 0),
    ("vectors", ["--test"], 0),
    ("memory_functions", ["--test"], 0),
    ("reverse_loops", ["--test"], 0),
    ("secrets", ["--test"], 0),
    ("hashes", ["--test"], 0),
    ("aead", ["--test"], 0),
    ("ml_kem", ["--test"], 0),
    ("curves", ["--test"], 0),
    ("argon2", ["--test"], 0),
    ("wycheproof", ["--test"], 0),
    ("wycheproof_tls", ["--test"], 0),
    ("x509", ["--test"], 0),
    # Under Valgrind's Memcheck, which reports anything that depends on a secret (docs/memory.md)
    ("ctgrind", ["--valgrind-secrets"], 42),
    # And a secret leaked past the compiler, which it must report: --error-exitcode
    ("ctgrind_leak", ["--valgrind-secrets"], 99),
    ("processes", [], 42),
    ("output", [], 42),
    ("library", [], 42),
    ("arrays", ["--test"], 0),
    # Every function in base and std, used or not
    ("everything", ["--generate-all"], 42),
    ("files", [], 42),
    ("system", ["--test"], 0),
    ("constraints", ["--test"], 0),
    # Floats in parts, f16 among them, which AArch64 computes natively
    ("composites", ["--test"], 0),
    # runtime.ASSERTION_EXIT_CODE
    ("assertion", [], 134),
    # The same with debug info, its frames named and symbolized from its DWARF
    ("assertion_debug", ["--debug"], 134),
    # Compute blocks, what a function gives back pointers from, ?.member, secrets in optionals and results, generic
    # types inserting code and declared in functions, #union constants, and C strings within a limit
    ("compute_blocks", ["--test"], 0),
    ("returns_from_heap", ["--test"], 0),
    ("unwrap_member", ["--test"], 0),
    ("secret_holders", ["--test"], 0),
    ("generic_type_insertions", ["--test"], 0),
    ("local_generic_types", ["--test"], 0),
    ("union_constants", ["--test"], 0),
    ("constant_views", ["--test"], 0),
    ("c_strings", ["--test"], 0),
    ("schemas", ["--test"], 0),
    ("in_image", ["--test"], 0),
    # The float functions, by instructions on both architectures
    ("float_intrinsics", ["--test"], 0),
    # std/math against its references, the same bits on every architecture
    ("float_math", ["--test"], 0),
    # Arrays as vectors, element by element on each architecture's own instructions
    ("array_arithmetic", ["--test"], 0),
    ("matrices", ["--test"], 0),
    ("linear_algebra", ["--test"], 0),
    # The network protocol's policies, plain code on every OS
    ("network_policy", ["--test"], 0),
    ("tls", ["--test"], 0),
    ("ntp", ["--test"], 0),
    ("ssh", ["--test"], 0),
    ("fonts", ["--test"], 0),
    ("canvas", ["--test"], 0),
    ("unicode_names", ["--test"], 0),
    ("ui", ["--test"], 0),
    ("ui_layout", ["--test"], 0),
    # Float-to-int casts saturating, NaN to 0, and the unchecked conversion; built unoptimized too
    ("float_casts", [], 42),
    ("float_casts_unoptimized", ["-O0"], 42),
    # Overflow told by intrinsics and std:math's checked arithmetic; built unoptimized too
    ("checked_arithmetic", [], 42),
    ("checked_arithmetic_unoptimized", ["-O0"], 42),
    # A struct literal past a selection DAG node's operands, stored a part at a time; built unoptimized too
    ("large_literals", [], 42),
    ("large_literals_unoptimized", ["-O0"], 42),
    # Division by the minimum's -1 and shifts past the width, defined; built unoptimized too
    ("integer_edges", [], 42),
    ("integer_edges_unoptimized", ["-O0"], 42),
    # 128-bit integers divided, converted and written, which base/runtime/wide.hsc does; built unoptimized too
    ("wide_integers", ["--test"], 0),
    ("wide_integers_unoptimized", ["--test", "-O0"], 0),
    # A division by 0 at run time, through the assertion handler
    ("division_by_zero", [], 134),
    # Divisions whose divisors are proven at least 1, without the check for 0
    ("proven_divisors", [], 42),
    ("builtin_helpers", [], 42),
    # Hardware faults reported by the runtime's handler, ending by their signals (SIGSEGV, then SIGILL), which timeout
    # passes on and ssh reports as 255
    ("fault_read", ["--debug"], 255),
    ("fault_trap", [], 255),
    # Instances of a generic whose parameter is an optional of a generic alias, each with its own
    ("generic_alias_arguments", ["--test"], 0),
    # #test(CASES), each case a test of its own
    ("test_cases", [], 42),
    # #tags and property tests, shrinking included
    ("property_tests", [], 42),
    # Fuzz targets run as property tests, then fuzzed with coverage from a fixed seed, which finds the magic bytes
    ("fuzz_targets", [], 42),
    ("fuzz_magic", ["--fuzz=finds_the_magic", "--fuzz-seed=1", "--fuzz-runs=2000000", "--fuzz-folder=fuzz_magic_inputs"], 1),
    # Links C, against HEMERA_LINUX_SYSROOT
    ("libc", ["--test", "--stack-check=morestack", "SYSROOT"], 0),
    # C's variadic arguments, to snprintf, in registers and on the stack; links C too
    ("foreign_variadic", ["--test", "SYSROOT"], 0),
    # Structs to and from C by value, against C built for the target (C_LIBRARIES); links C too
    ("foreign_struct_by_value", ["SYSROOT", "CLIBRARY"], 42),
    ("half_conversions", [], 42),
    # std/window over X11, on an X server of its own (UNDER_XVFB)
    ("window_linux", ["--test"], 0),
    # Skips a pad of the kernel's own making unless it's run by one who may write to /dev/uinput
    ("gamepad", ["--test"], 0),
    ("testing_owned", [], 42),
]

# How a test is run, in its folder on the Linux machine, where it isn't just the program: its
# environment and arguments (see each scenario)
RUN_WITH = {
    "fault_read": ("", "read"),
    "fault_trap": ("", "trap"),
    "files": ("HEMERA_FILES_TEST='h\u00e9llo'", "alpha 'two words' ''"),
}

# Seconds a test may run before it's stopped and fails, where 120 isn't enough. canvas takes about 30 on
# x86-64, and ten times that on AArch64 through QEMU; wycheproof_tls close to 120 on RISC-V through it
TIME_LIMITS = {"canvas": 900, "wycheproof_tls": 600}

# Tests that need a display, given one no one sees by Xvfb, when the Linux machine has it: HEMERA_LINUX_XVFB is where,
# if it isn't on its PATH. Without it they skip what needs one
UNDER_XVFB = {"window_linux"}

# Tests run under Valgrind's Memcheck, when the Linux machine has it, failing on any error it reports
UNDER_VALGRIND = {"ctgrind", "ctgrind_leak"}
VALGRIND = "valgrind -q --error-exitcode=99 --track-origins=yes"

# A test that builds another's scenario, with different arguments
SCENARIO_OF = {
    "assertion_debug": "assertion",
    "fuzz_magic": "fuzz_targets",
    "float_casts_unoptimized": "float_casts",
    "checked_arithmetic_unoptimized": "checked_arithmetic",
    "large_literals_unoptimized": "large_literals",
    "integer_edges_unoptimized": "integer_edges",
    "wide_integers_unoptimized": "wide_integers",
    "fault_read": "fault_report",
    "fault_trap": "fault_report",
}

# What hemera --symbolize says about assertion_debug's first frame: assert inlined into check, into main
SYMBOLIZED = [
    "runtime.assert at <base>/runtime/assertion.hsc:",
    "assertion.check at ",
    "assertion.hsc:10:",
    "assertion.main at ",
]

# What a failed assertion's report starts with, on standard error
ASSERTION_REPORT = "assertion failed: count must be positive\n    at "

# What other tests write first on standard error, a failed check or a fault the runtime reported (base's
# runtime/faults.hsc), and something it has to say further on, like the frame it names with debug info
REPORTS = {
    "division_by_zero": ("assertion failed: integer division by zero\n    at ", "division_by_zero.hsc:12:"),
    "fault_read": ("fault: access to unmapped memory at address 0x0\n    0x", "  fault_report.main+0x"),
    "fault_trap": ("fault: illegal instruction\n    0x", ""),
}

# What reports say differently on an architecture: AArch64's trap instruction, brk, raises SIGTRAP rather than SIGILL
ARCHITECTURE_REPORTS = {
    "aarch64": {"fault_trap": ("fault: trap instruction\n    0x", "")},
}

# Tests of what only x86-64 does so far, left out through QEMU
NATIVE_ONLY: set[str] = set()

# Tests of what an architecture doesn't do yet, left out on it
NOT_ON_ARCHITECTURE: dict[str, set[str]] = {}


# The architectures run through user-mode QEMU: each one's C library folder on the Linux machine, and the variable
# and default folder for the sysroot it's linked against here
EMULATED = {
    "aarch64": ("/usr/aarch64-linux-gnu", "HEMERA_LINUX_SYSROOT_AARCH64", "D:/Programs/System Tools/linux-sysroot-aarch64"),
    "riscv64": ("/usr/riscv64-linux-gnu", "HEMERA_LINUX_SYSROOT_RISCV64", "D:/Programs/System Tools/linux-sysroot-riscv64"),
}


def run(command: list[str]) -> subprocess.CompletedProcess:
    return subprocess.run(command, capture_output=True, text=True)


# Scenarios with C of their own: the library their .c files are built into for the target, by clang and llvm-ar from
# the PATH (with RISC-V for riscv64, which Visual Studio's clang hasn't), which a test's CLIBRARY argument links, as
# --library-path to its folder
C_LIBRARIES = {"foreign_struct_by_value": "hemera_test_structs"}


def c_library(name: str, triple: str, folder: Path) -> tuple[str, str]:
    """
    Scenario name's C library, built for triple (like x86_64-linux-gnu) into folder, made if it isn't there: the
    --library-path argument that links it, and what went wrong, or "" if nothing did.
    """
    folder.mkdir(parents=True, exist_ok=True)
    objects = []
    try:
        for source in sorted((SCENARIOS / name).glob("*.c")):
            built = folder / f"{source.stem}.o"
            compiled = run(["clang", f"--target={triple}", "-O2", "-fPIC", "-fno-stack-protector", "-c", str(source), "-o",
                            str(built)])
            if compiled.returncode != 0:
                return "", f"{source.name} doesn't compile\n{compiled.stderr}"
            objects.append(str(built))
        library = folder / f"lib{C_LIBRARIES[name]}.a"
        library.unlink(missing_ok=True)
        archived = run(["llvm-ar", "rcs", str(library), *objects])
    except FileNotFoundError as missing:
        return "", f"needs clang and llvm-ar on the PATH: {missing}"
    if archived.returncode != 0:
        return "", f"its C library isn't archived\n{archived.stderr}"
    return f"--library-path={folder}", ""


def emulation(architecture: str) -> tuple[list[str], str]:
    """The compiler's architecture argument, and the prefix a program's run needs, for architecture."""
    if architecture not in EMULATED:
        return [], ""
    return [f"--arch={architecture}"], f"QEMU_LD_PREFIX={EMULATED[architecture][0]} "


def openssh_interop(compiler: str, machine: str, temporary: Path, ssh: list[str], key: str, host: str, folder: str) -> str:
    """
    std/ssh against OpenSSH's ssh, sshd and ssh-keygen on the Linux machine, which needs them and sshpass: the
    ssh_openssh scenario's program, run by its interop.sh as a server for ssh and a client of sshd -i, under each
    exchange and cipher, with keys each side wrote. What went wrong, or "" if nothing did.
    """
    scenario = SCENARIOS / "ssh_openssh"
    program = temporary / "ssh_openssh"
    architecture, prefix = emulation(machine)
    built = run([compiler, "--os=linux", *architecture, f"--output={program}", str(scenario)])
    if built.returncode != 0 or not program.exists():
        return f"doesn't build\n{built.stdout}{built.stderr}"
    for file in (program, scenario / "interop.sh"):
        if run(["scp", "-q", "-i", key, str(file), f"{host}:{folder}/{file.name}"]).returncode != 0:
            return f"couldn't copy {file.name}"
    ran = run(ssh + [f"cd ~/{folder} && chmod +x ssh_openssh interop.sh && {prefix}timeout 600 ./interop.sh"])
    if ran.returncode != 42:
        return f"exited with {ran.returncode}\n{ran.stdout}{ran.stderr}"
    return ""


def typed_libraries(compiler: str, machine: str, temporary: Path, ssh: list[str], key: str, host: str, folder: str) -> str:
    """
    docs/compilation.md, Typed Libraries: a library and a program calling it, built by a build package, which loads it
    with base's own ELF loader and calls through it; then the library built again with add's type changed, which the
    program refuses, naming add. What went wrong, or "" if nothing did.
    """
    scenario = SCENARIOS / "typed_libraries"
    library = temporary / "maths"
    program = temporary / "typed_program"
    architecture, prefix = emulation(machine)
    built = run([compiler, "--os=linux", *architecture, f"--setting=library={library.as_posix()},program={program.as_posix()}",
                 str(scenario / "build")])
    if built.returncode != 0 or not library.exists() or not program.exists():
        return f"doesn't build\n{built.stdout}{built.stderr}"
    for file in (library, program):
        if run(["scp", "-q", "-i", key, str(file), f"{host}:{folder}/{file.name}"]).returncode != 0:
            return f"couldn't copy {file.name}"
    ran = run(ssh + [f"chmod +x ~/{folder}/typed_program && cd ~/{folder} && {prefix}timeout 120 ./typed_program"])
    if ran.returncode != 42:
        return f"exited with {ran.returncode}\n{ran.stdout}{ran.stderr}"
    changed = run([compiler, "--os=linux", *architecture, f"--setting=library={library.as_posix()}", str(scenario / "build_changed")])
    if changed.returncode != 0:
        return f"the changed library doesn't build\n{changed.stdout}{changed.stderr}"
    if run(["scp", "-q", "-i", key, str(library), f"{host}:{folder}/maths"]).returncode != 0:
        return "couldn't copy the changed library"
    refused = run(ssh + [f"cd ~/{folder} && {prefix}timeout 120 ./typed_program"])
    if refused.returncode != 1 or "can't bind add from the library maths: it exports it with another type" not in refused.stderr:
        return f"took the changed library: exited with {refused.returncode}\n{refused.stdout}{refused.stderr}"
    return ""


def main() -> int:
    host = os.environ.get("HEMERA_LINUX_HOST")
    if not host:
        print("HEMERA_LINUX_HOST isn't set: user@address of a Linux machine to run the tests on")
        return 2
    key = os.environ.get("HEMERA_LINUX_KEY", str(Path.home() / ".ssh" / "hemera_linux_vm"))
    release = BUILT / "Release" / "hemera.exe"
    compiler = os.environ.get("HEMERA", str(release if release.exists() else BUILT / "Debug" / "hemera-debug.exe"))
    machine = os.environ.get("HEMERA_LINUX_ARCH", "x86_64")
    emulated = machine in EMULATED
    if machine != "x86_64" and not emulated:
        print(f"HEMERA_LINUX_ARCH is {machine}: x86_64, aarch64 or riscv64")
        return 2
    if emulated:
        sysroot = os.environ.get(EMULATED[machine][1], EMULATED[machine][2])
    else:
        sysroot = os.environ.get("HEMERA_LINUX_SYSROOT", "D:/Programs/System Tools/linux-sysroot")
    folder = f"hemera-tests-{machine}" if emulated else "hemera-tests"
    architecture, prefix = emulation(machine)
    only = [name for name in os.environ.get("HEMERA_LINUX_TESTS", "").split(",") if name]
    tests = [test for test in TESTS if (not only or test[0] in only)
             and not (emulated and (test[0] in UNDER_VALGRIND or test[0] in NATIVE_ONLY))
             and test[0] not in NOT_ON_ARCHITECTURE.get(machine, set())]
    ssh = ["ssh", "-i", key, "-o", "BatchMode=yes", host]
    if run(ssh + [f"mkdir -p ~/{folder}"]).returncode != 0:
        print(f"can't reach {host}")
        return 2
    failures = 0
    with tempfile.TemporaryDirectory(prefix="hemera-linux-tests-") as temporary:
        for name, arguments, exit_code in tests:
            output = Path(temporary) / name
            arguments = [f"--sysroot={sysroot}" if argument == "SYSROOT" else argument for argument in arguments]
            if "CLIBRARY" in arguments:
                library, problem = c_library(SCENARIO_OF.get(name, name), f"{machine}-linux-gnu", Path(temporary) / f"{name}_c")
                if problem:
                    print(f"FAILED: {name} {problem}")
                    failures += 1
                    continue
                arguments = [library if argument == "CLIBRARY" else argument for argument in arguments]
            arguments = [*architecture, *arguments]
            scenario = SCENARIOS / SCENARIO_OF.get(name, name)
            built = run([compiler, "--os=linux", f"--output={output}", *arguments, str(scenario)])
            if built.returncode != 0 or not output.exists():
                print(f"FAILED: {name} doesn't build\n{built.stdout}{built.stderr}")
                failures += 1
                continue
            copied = run(["scp", "-q", "-i", key, str(output), f"{host}:{folder}/{name}"])
            if copied.returncode != 0:
                print(f"FAILED: {name} couldn't be copied\n{copied.stderr}")
                failures += 1
                continue
            environment, program_arguments = RUN_WITH.get(name, ("", ""))
            environment = f"{prefix}{environment}"
            launch = f"timeout {TIME_LIMITS.get(name, 120)} ./{name}"
            if name in UNDER_XVFB:
                xvfb = os.environ.get("HEMERA_LINUX_XVFB", "Xvfb")
                # The server writes its display's number once it's ready, so reading it waits for that
                launch = (f"bash -c 'if command -v {xvfb} > /dev/null; then exec 3< <(exec {xvfb} -displayfd 1 "
                          f"-screen 0 1280x800x24 -nolisten tcp 2> /dev/null); server=$!; read -r -u 3 display; "
                          f"export DISPLAY=:$display; else unset DISPLAY; echo no Xvfb; fi; {launch}; code=$?; "
                          f"[ -z \"$server\" ] || kill $server; exit $code'")
            if name in UNDER_VALGRIND:
                launch = (f"if command -v valgrind > /dev/null; then timeout 1200 {VALGRIND} ./{name}; "
                          f"else echo 'valgrind not installed' >&2; exit {exit_code}; fi")
            ran = run(ssh + [f"chmod +x ~/{folder}/{name} && cd ~/{folder} && "
                             f"{environment} {launch} {program_arguments}"])
            problems = []
            if ran.returncode != exit_code:
                problems.append(f"exited with {ran.returncode}")
            for stream, written in (("output.txt", ran.stdout), ("error.txt", ran.stderr)):
                expected = scenario / stream
                if expected.exists() and written != expected.read_text(encoding="utf-8"):
                    problems.append(f"wrote {written!r} rather than {stream}")
            if name.startswith("assertion") and not ran.stderr.startswith(ASSERTION_REPORT):
                problems.append(f"reported {ran.stderr!r}")
            report = ARCHITECTURE_REPORTS.get(machine, {}).get(name, REPORTS.get(name))
            if report is not None and not (ran.stderr.startswith(report[0]) and report[1] in ran.stderr):
                problems.append(f"reported {ran.stderr!r}")
            if name == "assertion_debug":
                offsets = [line.split()[0] for line in ran.stderr.splitlines() if line.startswith("    0x")]
                if "  assertion.main+0x" not in ran.stderr or not offsets:
                    problems.append("didn't name its frames")
                else:
                    symbolized = run([compiler, f"--symbolize={output}", *offsets])
                    missing = [part for part in SYMBOLIZED if part not in symbolized.stdout]
                    if missing:
                        problems.append(f"symbolized without {missing}:\n{symbolized.stdout}")
            if not problems and "valgrind not installed" in ran.stderr:
                print(f"passed: {name}, but not under Valgrind, which isn't installed")
            elif not problems:
                print(f"passed: {name}")
            else:
                print(f"FAILED: {name} {', '.join(problems)}\n{ran.stdout}{ran.stderr}")
                failures += 1
        count = len(tests)
        if not only or "openssh_interop" in only:
            count += 1
            problem = openssh_interop(compiler, machine, Path(temporary), ssh, key, host, folder)
            if problem:
                print(f"FAILED: openssh_interop {problem}")
                failures += 1
            else:
                print("passed: openssh_interop")
        if not only or "typed_libraries" in only:
            count += 1
            problem = typed_libraries(compiler, machine, Path(temporary), ssh, key, host, folder)
            if problem:
                print(f"FAILED: typed_libraries {problem}")
                failures += 1
            else:
                print("passed: typed_libraries")
    print(f"{count - failures} of {count} passed")
    return 0 if failures == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
