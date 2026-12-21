package lua_test_suite

import io from "std:io"
import os from "std:os"
import random from "std:random"
import strings from "std:strings"
import testing from "std:testing"
import time from "std:time"

/*
 * main.lua on a Linux machine. main.lua tests the interpreter's command line through a Unix shell (os.execute with
 * env, echo, pipes and redirections), so _port skips it whole on Windows; upstream runs it in its full-mode run on
 * Linux, with no flags. Here, on Windows, prepare cross-builds tools/lua for Linux (`--os=linux`), the suite's folder
 * (patched, with the interpreter in it) is copied to the machine with scp, and main.lua runs there over ssh:
 *
 *     cd <folder> && ./lua -e"dofile('prelude.lua')" main.lua
 *
 * once with the plain interpreter (LinuxBasic) and once with the test build (LinuxFull), each checked against
 * EXPECTED_FAILURES as the other runs are. On Linux itself the runs are local. The machine is HEMERA_LUA_LINUX_HOST
 * (by default the Linux test VM, claude@192.168.159.128), logged into with the key HEMERA_LUA_LINUX_KEY (by default
 * ~/.ssh/hemera_linux_vm); when it can't be reached, the test is skipped, saying so, never passed.
 */

/** The machine main.lua runs on when HEMERA_LUA_LINUX_HOST isn't set: the Linux test VM. */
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
 * Runs main.lua in run's folder, its interpreter built for Linux (run.mode LinuxBasic or LinuxFull): locally on Linux,
 * on the machine otherwise, in a folder of its own there that's removed afterwards; and checks the run.
 */
run_main_on_linux :: fn(
    t : ptr[mut testing.T],
    run : ptr[mut SuiteRun],
    linux : ptr[mut LinuxHost]
) -> testing.Outcome {
    if OS == .Linux {
        run_files(t, run, string.["main"])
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
    /*
     * The run, under the machine's timeout as well as the driver's deadline, which stops ssh but not what it started;
     * then the folder is removed, whatever the run did
     */
    seconds := FILE_DEADLINE_MS / 1000
    command := strings.format(
        "cd % && chmod +x lua && timeout % ./lua \"-edofile('prelude.lua')\" main.lua; s=$?; cd && rm -rf %; exit $s",
        remote,
        seconds,
        remote
    )
        or_else ""
    defer strings.free_string(command)
    arguments := string.["-o", "BatchMode=yes", "-i", linux.key, linux.host, command]
    start :: time.monotonic()
    result := run_file(t, "ssh", arguments[..], run.folder, FILE_DEADLINE_MS + 30000)?
    io.printf("lua suite: main on % took %ms\n", linux.host, elapsed_ms(start))
    _ = check_file_run(t, "main", run.mode, result.exit_code, result.error_output)
    strings.free_string(result.output)
    strings.free_string(result.error_output)
    return .Ok
}

/**
 * main.lua runs on a Linux machine, through the plain interpreter and the test build, and passes, or fails where
 * EXPECTED_FAILURES says; skipped when the machine can't be reached.
 */
runs_main_on_linux #test #tags(LUA_SUITE) :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    linux := linux_host()
    defer free_linux_host(&linux)
    if OS != .Linux && !is_reachable(t, &linux)? {
        io.printf("lua suite: main on Linux skipped: Linux VM unreachable (%)\n", linux.host)
        return testing.skip(t, "Linux VM unreachable")
    }
    for mode in SuiteMode.[.LinuxBasic, .LinuxFull] {
        run : SuiteRun
        run.mode = mode
        defer clean_up(&run)
        prepare(t, &run)?
        run_main_on_linux(t, &run, &linux)?
    }
    return .Ok
}
