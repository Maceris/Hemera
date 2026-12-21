package lua_test_suite

import compiler from "base:compiler"
import runtime from "base:runtime"
import io from "std:io"
import os from "std:os"
import random from "std:random"
import strings from "std:strings"
import testing from "std:testing"
import time from "std:time"
import lua from "vendor:lua"

/*
 * The suite's driver. It copies testes/ into a temporary folder, applies patches/ to the copy, and runs the suite there
 * as upstream's run_tests.sh runs all.lua (D:\Documents\Programming\lua\build), in two modes:
 *
 *     lua -e"_U=true _port=true" all.lua     basic mode: the plain interpreter
 *     lua -e"_port=true" all.lua             full mode: the test build (`--setting=lua_tests=on`: T, the debug
 *                                            allocator, ltests.h's limits), as upstream's ltests build runs it
 *
 * _U skips the non-portable, long and memory-hungry parts (all.lua sets _soft, _port and _nomsg from it), _port what
 * needs a Unix shell or devices. Besides all.lua, each of its files runs alone in each mode, with the flags all.lua
 * would have given it (SUITE_FILES), so a failure names its file. A run passes when the interpreter exits with 0,
 * which it does only if the file ran to its end (each ends by printing "OK", all.lua "final OK"). A run that fails
 * must be in EXPECTED_FAILURES, with the cause it stops at and why, and one that passes mustn't be: an entry is removed
 * as the port catches up. The cause is checked against the first line the run wrote to standard error, so a new,
 * earlier failure fails the test rather than hiding behind the old entry. Each run is a process of its own, since a
 * stub ends the whole program (not_ported), and is stopped once it has run FILE_DEADLINE_MS, so a file that loops
 * waiting for something the port doesn't do fails, "timed out", rather than hanging the run.
 *
 * Each file runs with prelude.lua ahead of it (-e "dofile('prelude.lua')" after the flags): Lua stand-ins for the
 * libraries not merged yet, each used only while its library is missing, so a file runs as far as the port allows
 * rather than stopping at its first require. all.lua runs without it, as upstream's.
 *
 * main.lua needs a Unix shell, and _port skips it whole; it runs on a Linux machine instead (linux_vm.hsc). heavy.lua
 * and verybig.lua's heavy parts run on demand, behind LUA_SUITE_HEAVY.
 *
 * The interpreters are built from vendor/lua/tools/lua with the `hemera` on the PATH, or HEMERA_LUA_INTERPRETER and
 * HEMERA_LUA_TEST_INTERPRETER name ones already built (the test build for the second), and for the Linux runs
 * HEMERA_LUA_LINUX_INTERPRETER and HEMERA_LUA_LINUX_TEST_INTERPRETER (given_variable).
 */

/** all.lua's files, in its order, each run alone too (bwcoercion and tracegc are modules others load). */
SUITE_FILES :: string.[
    "main", "gc", "tracegc", "db", "calls", "strings", "literals", "tpack", "attrib", "gengc", "locals", "constructs",
    "code", "big", "cstack", "nextvar", "pm", "utf8", "api", "memerr", "events", "vararg", "closure", "coroutine",
    "goto",
    "errors", "math", "sort", "bitwise", "verybig", "files"
]

/** The suite's whole run, a "file" of its own in EXPECTED_FAILURES. */
ALL_FILE :: "all"

/**
 * How long a run may take, in milliseconds, before the driver stops it and reports it as timed out: a file that waits
 * for something the port doesn't do yet fails rather than hanging the run. Far above any file's time in the test
 * build: the slowest, gc.lua, takes about 1s in C Lua's.
 */
FILE_DEADLINE_MS : u64 : 120000

/** How long all.lua may take, in milliseconds: C Lua's test build runs it in about 6s, its plain one in about 1s. */
ALL_DEADLINE_MS : u64 : 600000

/** What a timed-out run's cause is, the first line check_file_run sees: "timed out after <seconds>s". */
TIMED_OUT :: "timed out after"

/** How a suite file runs: which interpreter, with which flags (SuiteRun.mode). */
SuiteMode :: enum {
    /** The plain interpreter, with the flags all.lua gives under _U: `_U=true _soft=true _port=true _nomsg=true`. */
    Basic,
    /** The test build, with `_port=true`, as upstream's ltests run: T's tests and the long parts run. */
    Full,
    /** On a Linux machine (linux_vm.hsc), the plain interpreter with no flags: main.lua, which needs a Unix shell. */
    LinuxBasic,
    /** On a Linux machine, the test build with no flags. */
    LinuxFull,
}

/** Bits of ExpectedFailure.modes, one for each SuiteMode. */
IN_BASIC       : u8 : 1
IN_FULL        : u8 : 2
IN_LINUX_BASIC : u8 : 4
IN_LINUX_FULL  : u8 : 8
IN_BOTH        : u8 : IN_BASIC | IN_FULL

/** mode's bit in ExpectedFailure.modes. */
mode_bit :: fn(mode : SuiteMode) -> u8 {
    match mode {
        case .Basic => return IN_BASIC
        case .Full => return IN_FULL
        case .LinuxBasic => return IN_LINUX_BASIC
        case .LinuxFull => return IN_LINUX_FULL
    }
}

/** A suite file that's expected to fail, in which modes, where, and why: what the port lacks, and who owns it. */
ExpectedFailure :: struct {
    /** The file's name without ".lua", or ALL_FILE for all.lua. */
    file : string,
    /** The modes it fails in, IN_ bits. */
    modes : u8,
    /**
     * Text the first line of the run's standard error must hold: the error the file stops at, with its file and line
     * where the message has them. A run that stops anywhere else fails.
     */
    cause : string,
    /** Why it stops there: the piece that's missing, the file and agent that bring it, and what comes after. */
    reason : string,
}

/**
 * The runs that fail for now, each with its cause and reason; remove an entry (or its mode's bit) when its run passes.
 * A file and mode has one entry at most.
 */
EXPECTED_FAILURES :: ExpectedFailure.[
    .{
        file = "main",
        modes = IN_LINUX_BASIC | IN_LINUX_FULL,
        cause = "main.lua:14: 'os.execute' is not in the prelude (loslib, L5)",
        reason = "os.execute at line 14 (os_lib/loslib.hsc, oslib), the file's start; main.lua runs on Linux only (linux_vm.hsc)",
    },
    .{
        file = "db",
        modes = IN_BOTH,
        cause = "db.lua:434: bad argument #1 to 'setuservalue' (userdata expected, got function)",
        reason = "io.stdin (os_lib/liolib.hsc, oslib): the prelude's io stand-in gives a function where the file's userdata is wanted; the debug library's tests before it pass",
    },
    .{
        file = "strings",
        modes = IN_BOTH,
        cause = "strings.lua:178: assertion failed!",
        reason = "string.format('%p', io.stdin) (os_lib/liolib.hsc, oslib): the prelude's io stand-in gives a function, not the file's userdata; the patterns, formats and conversions before it pass",
    },
    .{
        file = "literals",
        modes = IN_BOTH,
        cause = "literals.lua:299: 'os.setlocale' is not in the prelude (loslib, L5)",
        reason = "os.setlocale at line 299 (os_lib/loslib.hsc, oslib); the escapes, long strings and numerals before it pass",
    },
    .{
        file = "attrib",
        modes = IN_BOTH,
        cause = "attrib.lua:67: assertion failed!",
        reason = "require's message for a missing module, line 67: the prelude's file searcher adds a line of its own, until tools/lua installs os_lib's package functions (os_lib, oslib) and the searcher goes",
    },
    .{
        file = "api",
        modes = IN_FULL,
        cause = "api.lua:406: assertion failed!",
        reason = "T.testC's topointer of io.stdin at line 406 (os_lib/liolib.hsc, oslib), a full userdata the prelude can't give; the C API's tests before it pass",
    },
    .{
        file = "memerr",
        modes = IN_FULL,
        cause = "memerr.lua:204: 'os.tmpname' is not in the prelude (loslib, L5)",
        reason = "os.tmpname at line 204 (os_lib/loslib.hsc, oslib); every memory-error test before it passes; skipped in basic mode (no T)",
    },
    .{
        file = "errors",
        modes = IN_BOTH,
        cause = "errors.lua:30: assertion failed!",
        reason = "the message for 'for i = io.stdin, 10' at line 30 (checkmessage) names io.stdin's type (os_lib/liolib.hsc, oslib), which the prelude can't give",
    },
    .{
        file = "sort",
        modes = IN_BOTH,
        cause = "sort.lua:295: 'os.clock' is not in the prelude (loslib, L5)",
        reason = "os.clock at line 295 (os_lib/loslib.hsc, oslib), timing the sorts; the table functions before it pass",
    },
    .{
        file = "verybig",
        modes = IN_FULL,
        cause = "verybig.lua:141: 'os.tmpname' is not in the prelude (loslib, L5)",
        reason = "os.tmpname at line 141 (os_lib/loslib.hsc, oslib), past the RK tests; in basic mode _soft skips that part",
    },
    .{
        file = "files",
        modes = IN_BOTH,
        cause = "files.lua:10: 'os.getenv' is not in the prelude (loslib, L5)",
        reason = "os.getenv at line 10 (os_lib/loslib.hsc, oslib), the file's start",
    },
    .{
        file = ALL_FILE,
        modes = IN_BOTH,
        cause = "all.lua:68: attempt to index a nil value (global 'os')",
        reason = "os.clock at line 68 (os_lib/loslib.hsc, oslib); all.lua runs without the prelude, as upstream's, and its own dofile round-trips each file through string.dump (ldump.hsc and lundump.hsc, dump)",
    }
]

/** The prelude each file runs with: stand-ins in Lua for the libraries not merged yet (require, table, math, debug). */
PRELUDE :: #file_data("prelude.lua")

/** Where prepare writes PRELUDE in a run's folder, which the interpreter runs from. */
PRELUDE_FILE :: "prelude.lua"

/** Leaves the runs of suite files out unless a run asks: they build the interpreter, and take a while. */
LUA_SUITE :: testing.Tag.{name = "lua_suite", by_default = .Excluded}

/** Leaves out the heavy runs (heavy.lua, verybig.lua without _soft), which take long and much memory. */
LUA_SUITE_HEAVY :: testing.Tag.{name = "lua_suite_heavy", by_default = .Excluded}

/** vendor/lua's folder, where this was compiled from (the vendor:lua it imports). */
LUA_FOLDER :: lua_folder()

/** vendor:lua's folder, as the compiler found it. */
lua_folder :: fn() -> string {
    info :: compiler.package_info("lua") or_else compiler.PackageInfo.{}
    return info.path
}

/** file's entry in entries (EXPECTED_FAILURES) for mode, or null if it's expected to pass there. */
expected_failure_in :: fn(entries : ExpectedFailure[], file : string, mode : SuiteMode) -> ExpectedFailure? {
    for entry in entries {
        if entry.file == file && (entry.modes & mode_bit(mode)) != 0 {
            return entry
        }
    }
    return null
}

/*
 * -------------------------------------------------------------------------------------------------
 * Patches: unified diffs, each hunk's old lines replaced by its new ones where they're found, once
 */

/** Why a patch didn't apply. */
PatchError :: enum {
    /** It has no "+++ b/<file>" line, or no hunk. */
    Malformed,
    /** A hunk's old lines aren't in the text, or are there more than once. */
    NotFound,
    /** No memory for the result. */
    OutOfMemory,
}

/**
 * The line of text starting at at^, without its "\n", moving at^ past it.
 *
 * @return The line, a view of text; null once at^ is at text's end.
 */
next_line :: fn(text : string, at : ptr[mut usize]) -> string? {
    start := at^
    if start >= text.count {
        return null
    }
    end := strings.find(text, "\n", start) or_else text.count
    at^ = end + 1
    return strings.slice(text, start, end)
}

/**
 * The file a patch changes: its "+++ b/<name>" line's name, without the "b/". Text before the first "--- " line is
 * the patch's description, which patch tools skip too.
 *
 * @return The name, a view of patch; null if there's none.
 */
patch_target :: fn(patch : string) -> string? {
    at : usize = 0
    loop {
        line := next_line(patch, &at) or_break
        if strings.starts_with(line, "+++ ") {
            name := strings.trim(strings.slice(line, 4, line.count))
            if strings.starts_with(name, "b/") {
                return strings.slice(name, 2, name.count)
            }
            return name
        }
    }
    return null
}

/**
 * Applies a unified diff's hunks to text, each where its old lines (context and removed) are, which must be once in
 * text; line numbers aren't used, so a hunk applies wherever its lines moved.
 *
 * @param text The file's text, with "\n" line ends.
 * @param patch The diff, with "\n" line ends.
 * @return The patched text, a new string the caller frees with strings.free_string.
 */
apply_patch :: fn(text : string, patch : string) -> Result[string, PatchError] {
    result := strings.clone(text) or_return .Error(.OutOfMemory)
    at : usize = 0
    hunks := 0
    inhunks := false
    old := strings.make_builder()
    new := strings.make_builder()
    defer strings.free_builder(&old)
    defer strings.free_builder(&new)
    loop {
        next := next_line(patch, &at)
        done := next is_none
        line := next or_else ""
        if done || strings.starts_with(line, "@@") {
            if inhunks && strings.builder_string(&old).count > 0 {
                // The hunk before this one
                replaced := replace_once(result, strings.builder_string(&old), strings.builder_string(&new))
                strings.free_string(result)
                match replaced {
                    case Ok(changed) => result = changed
                    case Error(error) => return .Error(error)
                }
                hunks += 1
            }
            if done {
                break
            }
            inhunks = true
            strings.free_builder(&old)
            strings.free_builder(&new)
            old = strings.make_builder()
            new = strings.make_builder()
            continue
        }
        if !inhunks || line.count == 0 {
            continue
        }
        kind := line[0]
        body := strings.slice(line, 1, line.count)
        if kind == ' ' || kind == '-' {
            strings.builder_append(&old, body)
            strings.builder_append(&old, "\n")
        }
        if kind == ' ' || kind == '+' {
            strings.builder_append(&new, body)
            strings.builder_append(&new, "\n")
        }
        // "\ No newline at end of file", and anything else, says nothing about the lines
    }
    if hunks == 0 {
        strings.free_string(result)
        return .Error(.Malformed)
    }
    return .Ok(result)
}

/** text with its one occurrence of old replaced by new, as a new string; NotFound if old is there 0 or 2+ times. */
replace_once :: fn(text : string, old : string, new : string) -> Result[string, PatchError] {
    found := strings.find(text, old) or_return .Error(.NotFound)
    if strings.find(text, old, found + 1) is_some {
        return .Error(.NotFound)
    }
    out := strings.make_builder(text.count + new.count)
    strings.builder_append(&out, strings.slice(text, 0, found))
    strings.builder_append(&out, new)
    strings.builder_append(&out, strings.slice(text, found + old.count, text.count))
    result := strings.clone(strings.builder_string(&out)) or_else ""
    strings.free_builder(&out)
    return .Ok(result)
}

/*
 * -------------------------------------------------------------------------------------------------
 * Running the suite
 */

/** A folder holding the suite, patched, and the interpreter: what run_files runs in. */
SuiteRun :: struct {
    /**
     * How the files run, set before prepare: Full and LinuxFull take the test build (`--setting=lua_tests=on`, with T
     * and ltests.h's limits), which HEMERA_LUA_TEST_INTERPRETER names when it's built already, as
     * HEMERA_LUA_INTERPRETER does the other; the Linux modes build for Linux (`--os=linux`).
     */
    mode : SuiteMode,
    /** The temporary folder, with the suite's files and the patched ones in it. */
    folder : string,
    /** The interpreter's path. */
    interpreter : string,
    /** Whether the interpreter was built into folder (and isn't HEMERA_LUA_INTERPRETER's). */
    built : bool,
}

/**
 * Copies testes/ into a new temporary folder, applies patches/ there and makes SUITE_FOLDERS, then builds the
 * interpreter.
 */
prepare :: fn(t : ptr[mut testing.T], run : ptr[mut SuiteRun]) -> testing.Outcome {
    run.folder = testing.require_ok(t, os.make_temporary_directory("lua_suite"), "a temporary folder is made")?
    folder := suite_folder()
    defer strings.free_string(folder)
    testes := strings.format("%/test_suite/testes", folder) or_else ""
    defer strings.free_string(testes)
    entries := testing.require_ok(t, os.list_directory(testes), "testes/ lists")?
    defer os.free_directory_listing(entries)
    for entry in entries {
        if entry.is_directory {
            continue
        }
        from := strings.format("%/%", testes, entry.name) or_else ""
        to := strings.format("%/%", run.folder, entry.name) or_else ""
        testing.expect_none(t, os.copy_file(from, to), "a suite file copies")
        strings.free_string(from)
        strings.free_string(to)
    }
    patches := strings.format("%/test_suite/patches", folder) or_else ""
    defer strings.free_string(patches)
    patch_entries := testing.require_ok(t, os.list_directory(patches), "patches/ lists")?
    defer os.free_directory_listing(patch_entries)
    for entry in patch_entries {
        if !strings.ends_with(entry.name, ".patch") {
            continue
        }
        testing.note(t, "applying %", entry.name)
        path := strings.format("%/%", patches, entry.name) or_else ""
        patch := testing.require_ok(t, os.read_entire_file(path), "the patch reads")?
        strings.free_string(path)
        target := testing.require_some(t, patch_target(patch), "the patch names its file")?
        file := strings.format("%/%", run.folder, target) or_else ""
        text := testing.require_ok(t, os.read_entire_file(file), "the patched file reads")?
        patched := testing.require_ok(t, apply_patch(text, patch), "the patch applies")?
        testing.expect_none(t, os.write_entire_file(file, patched), "the patched file writes")
        strings.free_string(patched)
        strings.free_string(text)
        strings.free_string(file)
        strings.free_string(patch)
        testing.end_note(t)
    }
    // Upstream's tarball has libs/ and libs/P1/, empty but for its C modules, which attrib.lua writes files into
    for name in SUITE_FOLDERS {
        made := strings.format("%/%", run.folder, name) or_else ""
        testing.expect_none(t, os.make_directory(made), "a folder the suite uses is made")
        strings.free_string(made)
    }
    prelude := strings.format("%/%", run.folder, PRELUDE_FILE) or_else ""
    defer strings.free_string(prelude)
    testing.require_none(t, os.write_entire_file(prelude, string_of(&PRELUDE[0], PRELUDE.count)), "the prelude writes")?
    linux := run.mode == .LinuxBasic || run.mode == .LinuxFull
    match os.get_environment(given_variable(run.mode)) {
        case Ok(given) => {
            if !linux || OS == .Linux {
                run.interpreter = given
                return .Ok
            }
            // Copied into the folder, which goes to the Linux machine whole
            run.interpreter = strings.format("%/lua", run.folder) or_else ""
            run.built = true
            copied := os.copy_file(given, run.interpreter)
            strings.free_string(given)
            testing.require_none(t, copied, "the Linux interpreter copies into the folder")?
            return .Ok
        }
        case Error(error) => {}
    }
    run.interpreter = strings.format(if linux { "%/lua" } else { "%/lua.exe" }, run.folder) or_else ""
    run.built = true
    vendor := os.path_parent(LUA_FOLDER)
    package_option := strings.format("--package=vendor:%", vendor) or_else ""
    defer strings.free_string(package_option)
    tool := strings.format("%/tools/lua", LUA_FOLDER) or_else ""
    defer strings.free_string(tool)
    target := if linux { "--os=linux" } else { "-O2" } // -O2, the default, stands in for no target flag
    settings := if is_test_build(run.mode) { "--setting=lua_tests=on" } else { "--setting=lua_tests=off" }
    arguments := string.[package_option, tool, target, settings, "-o", run.interpreter]
    built := run_tool(t, "hemera", arguments[..], null)?
    defer strings.free_string(built.output)
    defer strings.free_string(built.error_output)
    testing.note(t, "building tools/lua: %%", built.output, built.error_output)
    testing.require_eq(t, built.exit_code, 0, "tools/lua builds")?
    testing.end_note(t)
    return .Ok
}

/**
 * The environment variable naming an interpreter built already for mode: HEMERA_LUA_INTERPRETER and
 * HEMERA_LUA_TEST_INTERPRETER (the test build), and for the Linux modes, built for Linux, HEMERA_LUA_LINUX_INTERPRETER
 * and HEMERA_LUA_LINUX_TEST_INTERPRETER.
 */
given_variable :: fn(mode : SuiteMode) -> string {
    match mode {
        case .Basic => return "HEMERA_LUA_INTERPRETER"
        case .Full => return "HEMERA_LUA_TEST_INTERPRETER"
        case .LinuxBasic => return "HEMERA_LUA_LINUX_INTERPRETER"
        case .LinuxFull => return "HEMERA_LUA_LINUX_TEST_INTERPRETER"
    }
}

/** Whether mode runs the test build of the interpreter. */
is_test_build :: fn(mode : SuiteMode) -> bool {
    return mode == .Full || mode == .LinuxFull
}

/**
 * The folder holding vendor:lua (test_suite/testes and test_suite/patches beneath it): HEMERA_LUA_FOLDER when it's
 * set, for a run on a machine other than the one this was built on (as on the Linux machine), or else LUA_FOLDER.
 *
 * @return A new string the caller frees with strings.free_string.
 */
suite_folder :: fn() -> string {
    match os.get_environment("HEMERA_LUA_FOLDER") {
        case Ok(given) => return given
        case Error(error) => return strings.clone(LUA_FOLDER) or_else ""
    }
}

/** The folders prepare makes in a run's folder, parents first: upstream's libs/, without its C modules. */
SUITE_FOLDERS :: string.["libs", "libs/P1"]

/** Removes what prepare made: the folder and everything in it. */
clean_up :: fn(run : ptr[mut SuiteRun]) {
    if run.folder.count == 0 {
        return void
    }
    remove_tree(run.folder)
    strings.free_string(run.folder)
    strings.free_string(run.interpreter)
}

/** Removes the folder path and everything in it, as far as it can: what's in use stays. */
remove_tree :: fn(path : string) {
    match os.list_directory(path) {
        case Ok(entries) => {
            for entry in entries {
                inner := strings.format("%/%", path, entry.name) or_else ""
                if entry.is_directory {
                    remove_tree(inner)
                }
                else {
                    _ = os.delete_file(inner)
                }
                strings.free_string(inner)
            }
            os.free_directory_listing(entries)
        }
        case Error(error) => {}
    }
    _ = os.remove_directory(path)
}

/** The first line of text that isn't empty, or "" if there's none: the first cause a failed run reported. */
first_line :: fn(text : string) -> string {
    at : usize = 0
    loop {
        line := next_line(text, &at) or_break
        trimmed := strings.trim(line)
        if trimmed.count > 0 {
            return trimmed
        }
    }
    return ""
}

/**
 * Runs program with arguments in folder (the caller's current one for null), failing the test with the reason when it
 * can't be run. Every process the driver starts goes through here: the interpreter on each suite file, and hemera
 * building it.
 *
 * This has no time limit: hemera's build and the interpreter's command lines end. A suite file's run has one, through
 * run_file (deadline.hsc).
 *
 * @return What the process wrote and its exit code, which the caller frees (output and error_output).
 */
run_tool :: fn(
    t : ptr[mut testing.T],
    program : string,
    arguments : string[],
    folder : string?
) -> Result[os.ProcessResult, testing.Stopped] {
    match os.run_process(program, arguments, folder) {
        case Ok(result) => return .Ok(result)
        case Error(error) => {
            testing.note(t, "running %: %", program, error)
            testing.fail(t, "the program runs")
            testing.end_note(t)
            return .Error(.Failed)
        }
    }
}

/**
 * Runs the interpreter on a suite file's arguments in folder, stopping it once it has run deadline_ms (deadline.hsc),
 * and failing the test with the reason when it can't be run.
 *
 * @return What it wrote and its exit code, which the caller frees (output and error_output); when it timed out, its
 *     error_output is "timed out after <seconds>s" followed by what it wrote to standard error, so that's its first
 *     line.
 */
run_file :: fn(
    t : ptr[mut testing.T],
    interpreter #escaping : string,
    arguments : string[],
    folder : string,
    deadline_ms : u64
) -> Result[os.ProcessResult, testing.Stopped] {
    match run_with_deadline(interpreter, arguments, folder, deadline_ms) {
        case Ok(timed) => {
            result := timed.result
            if timed.timed_out {
                stderr := strings.format("% %s\n%", TIMED_OUT, deadline_ms / 1000, result.error_output) or_else ""
                strings.free_string(result.error_output)
                result.error_output = stderr
            }
            return .Ok(result)
        }
        case Error(error) => {
            testing.note(t, "running %: %", interpreter, error)
            testing.fail(t, "the interpreter runs")
            testing.end_note(t)
            return .Error(.Failed)
        }
    }
}

/**
 * Checks a run of file in mode against EXPECTED_FAILURES: passed (exit 0) when it has no entry there; otherwise
 * failed, with its entry's cause in the first line of its standard error. A mismatch fails, showing the expected cause
 * and the line.
 *
 * @return Whether the run passed.
 */
check_file_run :: fn(
    t : ptr[mut testing.T],
    file : string,
    mode : SuiteMode,
    exit_code : int,
    error_output : string
) -> bool {
    return check_run_against(t, EXPECTED_FAILURES, file, mode, exit_code, error_output)
}

/** check_file_run against entries, which stand for EXPECTED_FAILURES. */
check_run_against :: fn(
    t : ptr[mut testing.T],
    entries : ExpectedFailure[],
    file : string,
    mode : SuiteMode,
    exit_code : int,
    error_output : string
) -> bool {
    entry := expected_failure_in(entries, file, mode)
    line := first_line(error_output)
    if exit_code == 0 {
        io.printf("lua suite: % (%) passes\n", file, mode)
        testing.note(t, "%.lua, %", file, mode)
        testing.expect(t, entry is_none, "it passes: take it out of EXPECTED_FAILURES")
        testing.end_note(t)
        return true
    }
    io.printf("lua suite: % (%) fails (exit %): %\n", file, mode, exit_code, line)
    match entry {
        case Some(expected) => {
            testing.note(
                t,
                "%.lua, %, exit %: expected the cause '%', got '%'",
                file,
                mode,
                exit_code,
                expected.cause,
                line
            )
            testing.expect(t, strings.contains(line, expected.cause), "it fails where EXPECTED_FAILURES says")
            testing.end_note(t)
        }
        case None => {
            testing.note(t, "%.lua, %, exit %: %", file, mode, exit_code, line)
            testing.fail(t, "it fails, and isn't in EXPECTED_FAILURES")
            testing.end_note(t)
        }
    }
    return false
}

/**
 * The flags a run in mode gives the interpreter ahead of its file, as all.lua would have set them: under _U in basic
 * mode, `_port` in full mode, none on Linux.
 */
mode_flags :: fn(mode : SuiteMode) -> string {
    match mode {
        case .Basic => return "-e_U=true _soft=true _port=true _nomsg=true"
        case .Full => return "-e_port=true"
        case .LinuxBasic => return ""
        case .LinuxFull => return ""
    }
}

/**
 * Runs each of files alone in run's folder, as `lua <flags> -e"dofile('prelude.lua')" <file>.lua` (mode_flags), each
 * stopped at FILE_DEADLINE_MS, writing a line for each with its time, and checks each passes or fails as
 * EXPECTED_FAILURES says.
 */
run_files :: fn(t : ptr[mut testing.T], run : ptr[mut SuiteRun], files : string[]) {
    passed := 0
    flags := mode_flags(run.mode)
    for file in files {
        script := strings.format("%.lua", file) or_else ""
        defer strings.free_string(script)
        if file == "big" && run.mode != .Basic {
            // As all.lua runs it without _soft: in a coroutine, which it yields from
            strings.free_string(script)
            script = strings.clone(BIG_IN_A_COROUTINE) or_else ""
        }
        with_flags := string.[flags, "-edofile('prelude.lua')", script]
        without := string.["-edofile('prelude.lua')", script]
        arguments : string[] = if flags.count > 0 { with_flags[..] } else { without[..] }
        start :: time.monotonic()
        match run_file(t, run.interpreter, arguments, run.folder, FILE_DEADLINE_MS) {
            case Ok(result) => {
                io.printf("lua suite: % took %ms\n", file, elapsed_ms(start))
                if check_file_run(t, file, run.mode, result.exit_code, result.error_output) {
                    passed += 1
                }
                strings.free_string(result.output)
                strings.free_string(result.error_output)
            }
            case Error(stopped) => {}
        }
    }
    io.printf("lua suite: % of % pass (%)\n", passed, files.count, run.mode)
}

/**
 * How run_files runs big.lua outside basic mode, as all.lua does without _soft: in a coroutine, since it yields 'b'
 * halfway, and returns 'a' at its end.
 */
BIG_IN_A_COROUTINE :: "-elocal f = coroutine.wrap(assert(loadfile('big.lua'))) assert(f() == 'b') assert(f() == 'a')"

/**
 * Runs all.lua in run's folder as upstream's run_tests.sh does (`lua <flags> all.lua`, no prelude), stopped at
 * ALL_DEADLINE_MS, and checks it ends in "final OK", or fails as EXPECTED_FAILURES' entry for ALL_FILE says.
 */
run_all :: fn(t : ptr[mut testing.T], run : ptr[mut SuiteRun]) {
    // Upstream's flags: run_tests.sh gives only _U and _port; all.lua sets the rest
    flags := if run.mode == .Basic { "-e_U=true _port=true" } else { "-e_port=true" }
    arguments := string.[flags, "all.lua"]
    start :: time.monotonic()
    match run_file(t, run.interpreter, arguments[..], run.folder, ALL_DEADLINE_MS) {
        case Ok(result) => {
            io.printf("lua suite: all.lua (%) took %ms\n", run.mode, elapsed_ms(start))
            if check_file_run(t, ALL_FILE, run.mode, result.exit_code, result.error_output) {
                testing.expect(t, strings.contains(result.output, "final OK"), "all.lua ends in \"final OK\"")
            }
            strings.free_string(result.output)
            strings.free_string(result.error_output)
        }
        case Error(stopped) => {}
    }
}

/** Each of all.lua's files alone, in basic mode, passes, or fails where EXPECTED_FAILURES says. */
runs_each_file_in_basic_mode #test #tags(LUA_SUITE) :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    run : SuiteRun
    run.mode = .Basic
    defer clean_up(&run)
    prepare(t, &run)?
    run_files(t, &run, SUITE_FILES)
    return .Ok
}

/** Each of all.lua's files alone, in full mode (the test build), passes, or fails where EXPECTED_FAILURES says. */
runs_each_file_in_full_mode #test #tags(LUA_SUITE) :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    run : SuiteRun
    run.mode = .Full
    defer clean_up(&run)
    prepare(t, &run)?
    run_files(t, &run, SUITE_FILES)
    return .Ok
}

/** all.lua in basic mode ends in "final OK", or fails where EXPECTED_FAILURES says. */
runs_all_lua_in_basic_mode #test #tags(LUA_SUITE) :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    run : SuiteRun
    run.mode = .Basic
    defer clean_up(&run)
    prepare(t, &run)?
    run_all(t, &run)
    return .Ok
}

/** all.lua in full mode (the test build) ends in "final OK", or fails where EXPECTED_FAILURES says. */
runs_all_lua_in_full_mode #test #tags(LUA_SUITE) :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    run : SuiteRun
    run.mode = .Full
    defer clean_up(&run)
    prepare(t, &run)?
    run_all(t, &run)
    return .Ok
}

/**
 * The heavy runs, on demand: heavy.lua (strings, tables and stacks grown till they fail) through the plain interpreter,
 * as upstream runs it alone, and verybig.lua without _soft, its long parts too.
 */
runs_the_heavy_files #test #tags(LUA_SUITE_HEAVY) :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    run : SuiteRun
    run.mode = .Basic
    defer clean_up(&run)
    prepare(t, &run)?
    heavy := string.["heavy.lua"]
    verybig := string.["-e_port=true", "verybig.lua"]
    for arguments, i in string[].[heavy[..], verybig[..]] {
        name := if i == 0 { "heavy" } else { "verybig (heavy)" }
        start :: time.monotonic()
        result := run_file(t, run.interpreter, arguments, run.folder, ALL_DEADLINE_MS)?
        io.printf("lua suite: % took %ms\n", name, elapsed_ms(start))
        testing.note(t, "%: %", name, first_line(result.error_output))
        testing.expect_eq(t, result.exit_code, 0, "it runs to its end")
        testing.end_note(t)
        strings.free_string(result.output)
        strings.free_string(result.error_output)
    }
    return .Ok
}

/*
 * -------------------------------------------------------------------------------------------------
 * The patches and the driver's own pieces
 */

/** files_windows.patch, as patches/ holds it. */
FILES_WINDOWS_PATCH :: #file_data("patches/files_windows.patch")

/** files.lua as upstream's suite has it. */
FILES_LUA :: #file_data("testes/files.lua")

applies_the_files_patch #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    patch :: string_of(&FILES_WINDOWS_PATCH[0], FILES_WINDOWS_PATCH.count)
    text :: string_of(&FILES_LUA[0], FILES_LUA.count)
    testing.expect_eq(t, patch_target(patch) or_else "", "files.lua", "the patch names files.lua")
    patched := testing.require_ok(t, apply_patch(text, patch), "it applies to upstream's files.lua")?
    defer strings.free_string(patched)
    testing.expect(
        t,
        strings.contains(patched, "\nif not _port then print(\"testing flush\")\n"),
        "the flush block is guarded by _port, as run_tests.sh's copy"
    )
    testing.expect(t, !strings.contains(patched, "\ndo print(\"testing flush\")\n"), "the old line is gone")
    testing.expect_eq(t, patched.count, text.count + 15, "only that line changed: 'do' became 'if not _port then'")
    // Applied again, its old lines aren't there
    testing.expect_error(t, apply_patch(patched, patch), PatchError.NotFound, "it doesn't apply twice")
    return .Ok
}

refuses_a_patch_without_hunks #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    testing.expect_error(t, apply_patch("a\n", "why\n--- a/x.lua\n+++ b/x.lua\n"), PatchError.Malformed, "no hunk")
    testing.expect_none(t, patch_target("only a description\n"), "no +++ line names no file")
    return .Ok
}

applies_hunks_wherever_their_lines_are #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // The line numbers say 1, but the lines are at 3: as patch with fuzz, the hunk goes where its lines are
    patch :: "--- a/x.lua\n+++ b/x.lua\n@@ -1,2 +1,2 @@\n c\n-d\n+D\n@@ -9,1 +9,1 @@\n-f\n+F\n"
    patched := testing.require_ok(t, apply_patch("a\nb\nc\nd\ne\nf\n", patch), "both hunks apply")?
    defer strings.free_string(patched)
    testing.expect_eq(t, patched, "a\nb\nc\nD\ne\nF\n", "each hunk's lines replaced")
    testing.expect_error(t, apply_patch("c\nd\nc\nd\n", patch), PatchError.NotFound, "old lines found twice")
    return .Ok
}

knows_each_expected_failures_file #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    for entry, i in EXPECTED_FAILURES {
        listed := entry.file == ALL_FILE
        for file in SUITE_FILES {
            listed = listed || file == entry.file
        }
        testing.note(t, "% (modes %)", entry.file, entry.modes)
        testing.expect(t, listed, "an expected failure names a suite file the driver runs")
        testing.expect(t, entry.modes != 0 && entry.modes <= 15, "in some of the modes")
        testing.expect(t, entry.cause.count > 0, "and where it stops")
        testing.expect(t, entry.reason.count > 0, "and says why")
        for other in EXPECTED_FAILURES[i + 1..] {
            testing.expect(t, other.file != entry.file || (other.modes & entry.modes) == 0, "once for each mode")
        }
        testing.end_note(t)
    }
    testing.expect(t, LUA_FOLDER.count > 0, "vendor:lua's folder is known")
    return .Ok
}

/** Entries for checks_a_failure_s_cause: errors fails in basic mode only. */
SAMPLE_FAILURES :: ExpectedFailure.[
    .{file = "errors", modes = IN_BASIC, cause = "errors.lua:35: pattern matching", reason = "a sample"}
]

checks_a_failure_s_cause #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // A pass is right only for a run with no entry, and a failure only with its entry's cause in the first line
    inner : testing.T
    testing.expect(t, check_run_against(&inner, SAMPLE_FAILURES, "vararg", .Basic, 0, ""), "vararg passes, no entry")
    testing.expect(t, testing.passed(&inner), "as expected")
    cause :: "lua.exe: errors.lua:35: pattern matching is not ported yet\nstack traceback:\n"
    testing.expect(t, !check_run_against(&inner, SAMPLE_FAILURES, "errors", .Basic, 1, cause), "errors fails")
    testing.expect(t, testing.passed(&inner), "where its entry says")
    later : testing.T
    earlier :: "\nlua.exe: errors.lua:20: attempt to call a nil value\n"
    _ = check_run_against(&later, SAMPLE_FAILURES, "errors", .Basic, 1, earlier)
    testing.expect(t, !testing.passed(&later), "an earlier failure doesn't hide behind the entry")
    passing : testing.T
    _ = check_run_against(&passing, SAMPLE_FAILURES, "errors", .Basic, 0, "")
    testing.expect(t, !testing.passed(&passing), "a listed run that passes is reported, to take it out")
    unlisted : testing.T
    _ = check_run_against(&unlisted, SAMPLE_FAILURES, "vararg", .Basic, 1, "lua.exe: vararg.lua:1: boom")
    testing.expect(t, !testing.passed(&unlisted), "an unlisted run that fails is reported")
    other_mode : testing.T
    _ = check_run_against(&other_mode, SAMPLE_FAILURES, "errors", .Full, 1, cause)
    testing.expect(t, !testing.passed(&other_mode), "an entry holds only in its modes")
    testing.expect(t, check_run_against(&inner, SAMPLE_FAILURES, "errors", .Full, 0, ""), "where the run passes")
    testing.expect(t, testing.passed(&inner), "with no entry")
    return .Ok
}

the_prelude_stands_in_only_for_what_is_missing #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    text :: string_of(&PRELUDE[0], PRELUDE.count)
    testing.expect(
        t,
        strings.contains(text, "\nif package and package.searchers then\n"),
        "it adds a searcher for files"
    )
    testing.expect(t, strings.contains(text, "\ndebug = debug or partial("), "and debug")
    testing.expect(t, strings.contains(text, "\nos = os or partial("), "and os")
    testing.expect(t, !strings.contains(text, "collectgarbage ="), "but not the collector, which L4 brings")
    return .Ok
}

/*
 * run_with_deadline stops a run that's still going at its deadline, reporting it timed out with what it wrote till
 * then, and leaves one that ends before it alone: the interpreter looping forever, and printing.
 */
stops_a_run_at_its_deadline #test #tags(LUA_SUITE) :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    run : SuiteRun
    defer clean_up(&run)
    prepare(t, &run)?
    loop_arguments := string.["-eprint('started') while true do end"]
    stopped := testing.require_ok(
        t,
        run_with_deadline(run.interpreter, loop_arguments[..], run.folder, 500),
        "it runs"
    )?
    testing.expect(t, stopped.timed_out, "a loop is stopped at the deadline")
    testing.expect_ne(t, stopped.result.exit_code, 0, "and doesn't exit with 0")
    testing.expect_eq(t, strings.trim(stopped.result.output), "started", "what it wrote before is kept")
    strings.free_string(stopped.result.output)
    strings.free_string(stopped.result.error_output)
    quick := string.["-eprint(1 + 1)"]
    ended := testing.require_ok(t, run_with_deadline(run.interpreter, quick[..], run.folder, 60000), "it runs")?
    testing.expect(t, !ended.timed_out, "a run that ends before its deadline isn't stopped")
    testing.expect_eq(t, ended.result.exit_code, 0, "it exits as it would")
    testing.expect_eq(t, strings.trim(ended.result.output), "2", "with its output")
    strings.free_string(ended.result.output)
    strings.free_string(ended.result.error_output)
    return .Ok
}

/*
 * -------------------------------------------------------------------------------------------------
 * run_with_deadline on its own: commands of the system's, no interpreter
 */

/** How long these tests give a run past the deadline, or a quick one, in milliseconds: far above what either takes. */
DEADLINE_SLACK_MS : i64 : 5000

/** Milliseconds since start, by the monotonic clock. */
elapsed_ms :: fn(start : runtime.MonotonicTime) -> i64 {
    return time.total_milliseconds(time.since(start))
}

/**
 * Whether a process is running: on Windows one whose image name is name (like "x.exe"), from tasklist; elsewhere one
 * whose whole command line is name (like "sleep 3141"), from ps.
 */
is_running :: fn(t : ptr[mut testing.T], name : string) -> Result[bool, testing.Stopped] {
    #if OS == .Windows {
        filter := strings.format("IMAGENAME eq %", name) or_else ""
        defer strings.free_string(filter)
        arguments := string.["/FI", filter, "/NH"]
        listed := run_tool(t, "tasklist", arguments[..], null)?
        found :: strings.contains(listed.output, name)
        strings.free_string(listed.output)
        strings.free_string(listed.error_output)
        return .Ok(found)
    }
    #else {
        arguments := string.["-A", "-o", "args="]
        listed := run_tool(t, "ps", arguments[..], null)?
        found := false
        lines := strings.lines(listed.output)
        loop {
            line := strings.next_line(&lines) or_break
            if strings.equal(strings.trim(line), name) {
                found = true
                break
            }
        }
        strings.free_string(listed.output)
        strings.free_string(listed.error_output)
        return .Ok(found)
    }
}

/**
 * Waits for no process named name to be running (is_running's names), checking again at once until it's gone or
 * DEADLINE_SLACK_MS have passed.
 *
 * @return Whether it's gone.
 */
wait_until_gone :: fn(t : ptr[mut testing.T], name : string) -> Result[bool, testing.Stopped] {
    start :: time.monotonic()
    loop {
        if !is_running(t, name)? {
            return .Ok(true)
        }
        if elapsed_ms(start) > DEADLINE_SLACK_MS {
            return .Ok(false)
        }
    }
}

/*
 * A child that leaves a grandchild holding its output pipe: the run is stopped near the deadline, not when the
 * grandchild ends, and the grandchild is gone afterwards. On Windows cmd starts a copy of ping under a name of its
 * own, to find it by; elsewhere sh starts a sleep of a length of its own.
 */
ends_a_grandchild_holding_the_pipe #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    deadline_ms : u64 : 500
    #if OS == .Windows {
        system_root := testing.require_ok(t, os.get_environment("SystemRoot"), "SystemRoot is set")?
        defer strings.free_string(system_root)
        ping_path := strings.format("%\\System32\\PING.EXE", system_root) or_else ""
        defer strings.free_string(ping_path)
        ping := testing.require_ok(t, os.read_entire_file(ping_path), "ping is read")?
        defer strings.free_string(ping)
        folder := testing.require_ok(t, os.make_temporary_directory("deadline"), "a temporary folder is made")?
        defer strings.free_string(folder)
        defer _ = os.remove_directory(folder)
        name := strings.format("deadline_ping_%.exe", random.below(1_000_000_000)) or_else ""
        defer strings.free_string(name)
        path := strings.format("%\\%", folder, name) or_else ""
        defer strings.free_string(path)
        testing.expect_eq(t, os.write_entire_file(path, ping), null, "ping is copied")
        defer _ = os.delete_file(path)
        program :: "cmd"
        arguments := string.["/c", path, "-n", "30", "127.0.0.1"]
    }
    #else {
        name := strings.format("sleep %", random.between(3000, 9999)) or_else ""
        defer strings.free_string(name)
        script := strings.format("%; echo late", name) or_else ""
        defer strings.free_string(script)
        program :: "sh"
        arguments := string.["-c", script]
    }
    start :: time.monotonic()
    ran := testing.require_ok(t, run_with_deadline(program, arguments[..], null, deadline_ms), "it runs")?
    took :: elapsed_ms(start)
    testing.expect(t, ran.timed_out, "it's stopped at its deadline")
    testing.expect_ge(t, took, cast[i64](deadline_ms) - 100, "not before it")
    testing.expect_lt(t, took, DEADLINE_SLACK_MS, "but soon after, not when the grandchild would end")
    testing.expect(t, !strings.contains(ran.result.output, "late"), "the grandchild didn't get to its end")
    strings.free_string(ran.result.output)
    strings.free_string(ran.result.error_output)
    testing.expect(t, wait_until_gone(t, name)?, "and the grandchild is gone")
    return .Ok
}

/*
 * A command that ends at once isn't held to its deadline, which is far off: it returns at once, not timed out, with
 * its output. Elsewhere than Windows the deadline's length is one of its own, and the watchdog's sleep of that length
 * isn't left behind.
 */
returns_a_quick_command_at_once #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    #if OS == .Windows {
        program :: "cmd"
        arguments := string.["/c", "echo quick"]
        deadline_ms : u64 = 600_000
    }
    #else {
        program :: "sh"
        arguments := string.["-c", "echo quick"]
        seconds :: random.between(3000, 9999)
        deadline_ms : u64 = cast[u64](seconds) * 1000
        sleep := strings.format("sleep %", seconds) or_else ""
        defer strings.free_string(sleep)
    }
    start :: time.monotonic()
    ran := testing.require_ok(t, run_with_deadline(program, arguments[..], null, deadline_ms), "it runs")?
    took :: elapsed_ms(start)
    testing.expect(t, !ran.timed_out, "it isn't timed out")
    testing.expect_lt(t, took, DEADLINE_SLACK_MS, "it returns at once")
    testing.expect_eq(t, ran.result.exit_code, 0, "it exits as it would")
    testing.expect_eq(t, strings.trim(ran.result.output), "quick", "with its output")
    testing.expect_eq(t, ran.result.error_output, "", "and nothing on standard error")
    strings.free_string(ran.result.output)
    strings.free_string(ran.result.error_output)
    #if OS != .Windows {
        testing.expect(t, wait_until_gone(t, sleep)?, "the watchdog's sleep is gone")
    }
    return .Ok
}

/* A command that writes without end is stopped near its deadline, with what it wrote till then and no more. */
cuts_off_output_past_the_deadline #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    #if OS == .Windows {
        program :: "cmd"
        arguments := string.["/c", "for /L %i in (1,0,2) do @echo xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx"]
    }
    #else {
        program :: "sh"
        arguments := string.["-c", "while :; do echo xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx; done"]
    }
    start :: time.monotonic()
    ran := testing.require_ok(t, run_with_deadline(program, arguments[..], null, 500), "it runs")?
    took :: elapsed_ms(start)
    testing.expect(t, ran.timed_out, "it's stopped at its deadline")
    testing.expect_lt(t, took, DEADLINE_SLACK_MS, "soon after it")
    testing.expect_ne(t, ran.result.exit_code, 0, "it doesn't exit with 0")
    testing.expect_gt(t, ran.result.output.count, cast[usize](0), "what it wrote till then is kept")
    testing.expect(t, strings.starts_with(ran.result.output, "xxxx"), "as it wrote it")
    strings.free_string(ran.result.output)
    strings.free_string(ran.result.error_output)
    return .Ok
}

/*
 * A run that ends with the exit code a deadline's stop gives, by itself, isn't timed out: TIMED_OUT_EXIT_CODE on
 * Windows; elsewhere a SIGKILL (137 through sh) that isn't the watchdog's, as from the OOM killer.
 */
tells_a_deadline_from_a_look_alike_exit #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    #if OS == .Windows {
        program :: "cmd"
        exit := strings.format("exit %", TIMED_OUT_EXIT_CODE) or_else ""
        defer strings.free_string(exit)
        arguments := string.["/c", exit]
        expected :: cast[int](TIMED_OUT_EXIT_CODE)
    }
    #else {
        program :: "sh"
        arguments := string.["-c", "kill -KILL $$"]
        expected :: 128 + 9
    }
    ran := testing.require_ok(t, run_with_deadline(program, arguments[..], null, 60_000), "it runs")?
    testing.expect_eq(t, ran.result.exit_code, expected, "it exits with the look-alike code")
    testing.expect(t, !ran.timed_out, "but isn't timed out")
    strings.free_string(ran.result.output)
    strings.free_string(ran.result.error_output)
    return .Ok
}
