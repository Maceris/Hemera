package lua_test_suite

import io from "std:io"
import os from "std:os"
import random from "std:random"
import strings from "std:strings"
import testing from "std:testing"
import time from "std:time"

/*
 * main.lua and files.lua on a Linux machine. main.lua tests the interpreter's command line through a Unix shell
 * (os.execute with env, echo, pipes and redirections), so _port skips it whole on Windows; upstream runs it in its
 * full-mode run on Linux, with no flags. files.lua runs everywhere, but its `if not _port` blocks (a seek on standard
 * input, flushing /dev/null and /dev/full, popen and execute through sh, the date and time limits of a Unix time_t)
 * run only without _port, which the Windows runs always set; here they run. Here, on Windows, prepare cross-builds
 * tools/lua for Linux (`--os=linux`), the suite's folder (patched, with the interpreter in it) is copied to the
 * machine with scp, and each of LINUX_FILES runs there over ssh, with no flags:
 *
 *     cd <folder> && ./lua main.lua
 *
 * once with the plain interpreter (LinuxBasic) and once with the test build (LinuxFull), each checked against
 * EXPECTED_FAILURES as the other runs are. On Linux itself the runs are local. The machine is HEMERA_LUA_LINUX_HOST
 * (by default the Linux test VM, claude@192.168.159.128), logged into with the key HEMERA_LUA_LINUX_KEY (by default
 * ~/.ssh/hemera_linux_vm); when it can't be reached, the test is skipped, saying so, never passed.
 */

/** The suite's files that run on the Linux machine, with no flags. */
LINUX_FILES :: string.["main", "files"]

/** The machine LINUX_FILES run on when HEMERA_LUA_LINUX_HOST isn't set: the Linux test VM. */
DEFAULT_LINUX_HOST :: "claude@192.168.159.128"

/** How long ssh waits to connect, in seconds, before the machine counts as unreachable. */
CONNECT_TIMEOUT_S :: "5"

/** The Linux machine, and how to log into it. */
LinuxHost :: struct {
    /** user@host. */
    host : string,
    /** The private key's path. */
    key : string,
}

/** The machine and key from the environment, or the defaults; the caller frees both with free_linux_host. */
linux_host :: fn() -> LinuxHost {
    linux := LinuxHost.{}
    match os.get_environment("HEMERA_LUA_LINUX_HOST") {
        case Ok(given) => linux.host = given
        case Error(error) => linux.host = strings.clone(DEFAULT_LINUX_HOST) or_else ""
    }
    match os.get_environment("HEMERA_LUA_LINUX_KEY") {
        case Ok(given) => linux.key = given
        case Error(error) => linux.key = default_key()
    }
    return linux
}

/** ~/.ssh/hemera_linux_vm, home being USERPROFILE on Windows and HOME elsewhere; a new string. */
default_key :: fn() -> string {
    variable := if OS == .Windows { "USERPROFILE" } else { "HOME" }
    match os.get_environment(variable) {
        case Ok(home) => {
            key := strings.format("%/.ssh/hemera_linux_vm", home) or_else ""
            strings.free_string(home)
            return key
        }
        case Error(error) => return strings.clone("hemera_linux_vm") or_else ""
    }
}

free_linux_host :: fn(linux : ptr[mut LinuxHost]) {
    strings.free_string(linux.host)
    strings.free_string(linux.key)
}

/** Whether ssh can log into the machine and run a command there, within CONNECT_TIMEOUT_S. */
is_reachable :: fn(t : ptr[mut testing.T], linux : ptr[mut LinuxHost]) -> Result[bool, testing.Stopped] {
    timeout := strings.format("ConnectTimeout=%", CONNECT_TIMEOUT_S) or_else ""
    defer strings.free_string(timeout)
    arguments := string.["-o", "BatchMode=yes", "-o", timeout, "-i", linux.key, linux.host, "true"]
    match os.run_process("ssh", arguments[..], null) {
        case Ok(result) => {
            strings.free_string(result.output)
            strings.free_string(result.error_output)
            return .Ok(result.exit_code == 0)
        }
        case Error(error) => return .Ok(false) // no ssh here
    }
}

/**
 * Runs each of LINUX_FILES in run's folder, its interpreter built for Linux (run.mode LinuxBasic or LinuxFull):
 * locally on Linux, on the machine otherwise, in a folder of its own there that's removed afterwards; and checks each
 * run.
 */
run_files_on_linux :: fn(
    t : ptr[mut testing.T],
    run : ptr[mut SuiteRun],
    linux : ptr[mut LinuxHost]
) -> testing.Outcome {
    if OS == .Linux {
        run_files(t, run, LINUX_FILES)
        return .Ok
    }
    remote := strings.format("hemera_lua_suite_%", random.below(1_000_000_000)) or_else ""
    defer strings.free_string(remote)
    target := strings.format("%:%", linux.host, remote) or_else ""
    defer strings.free_string(target)
    copied := run_tool(t, "scp", string.["-q", "-r", "-o", "BatchMode=yes", "-i", linux.key, run.folder, target], null)?
    strings.free_string(copied.output)
    strings.free_string(copied.error_output)
    testing.require_eq(t, copied.exit_code, 0, "the suite's folder copies to the machine")?
    // The folder is removed whatever the runs did, even when the driver's deadline stopped one
    defer {
        removal := strings.format("rm -rf %", remote) or_else ""
        removing := string.["-o", "BatchMode=yes", "-i", linux.key, linux.host, removal]
        match os.run_process("ssh", removing[..], null) {
            case Ok(removed) => {
                strings.free_string(removed.output)
                strings.free_string(removed.error_output)
            }
            case Error(error) => {}
        }
        strings.free_string(removal)
    }
    // Each run under the machine's timeout as well as the driver's deadline, which stops ssh but not what it started
    seconds := FILE_DEADLINE_MS / 1000
    for file in LINUX_FILES {
        command := strings.format("cd % && chmod +x lua && timeout % ./lua %.lua", remote, seconds, file) or_else ""
        defer strings.free_string(command)
        arguments := string.["-o", "BatchMode=yes", "-i", linux.key, linux.host, command]
        start :: time.monotonic()
        result := run_file(t, "ssh", arguments[..], run.folder, FILE_DEADLINE_MS + 30000)?
        io.printf("lua suite: % on % took %ms\n", file, linux.host, elapsed_ms(start))
        _ = check_file_run(t, file, run.mode, result.exit_code, result.error_output)
        strings.free_string(result.output)
        strings.free_string(result.error_output)
    }
    return .Ok
}

/**
 * LINUX_FILES run on a Linux machine, through the plain interpreter and the test build, with no flags, and pass, or
 * fail where EXPECTED_FAILURES says; skipped when the machine can't be reached.
 */
runs_main_and_files_on_linux #test #tags(LUA_SUITE) :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    linux := linux_host()
    defer free_linux_host(&linux)
    if OS != .Linux && !is_reachable(t, &linux)? {
        io.printf("lua suite: main and files on Linux skipped: Linux VM unreachable (%)\n", linux.host)
        return testing.skip(t, "Linux VM unreachable")
    }
    for mode in SuiteMode.[.LinuxBasic, .LinuxFull] {
        run : SuiteRun
        run.mode = mode
        defer clean_up(&run)
        prepare(t, &run)?
        run_files_on_linux(t, &run, &linux)?
    }
    return .Ok
}
