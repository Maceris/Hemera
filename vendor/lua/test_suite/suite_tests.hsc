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
 * The suite's driver. It copies testes/ into a temporary folder, applies patches/ to the copy, and runs each file there
 * as upstream's run_tests.sh runs all.lua's (D:\Documents\Programming\lua\build), in basic mode:
 *
 *     lua -e"_U=true _port=true" constructs.lua
 *
 * _U skips the non-portable and memory-hungry parts, and _port what needs a Unix shell or devices. A file passes when
 * the interpreter exits with 0, which it does only if the file ran to its end (each ends by printing "OK"). A file
 * that fails must be in EXPECTED_FAILURES, with the cause it stops at and why, and one that passes mustn't be: an
 * entry is removed as the port catches up. The cause is checked against the first line the run wrote to standard
 * error, so a new, earlier failure fails the test rather than hiding behind the old entry. Each file runs in a process
 * of its own, since a stub ends the whole program (not_ported), and is stopped once it has run FILE_DEADLINE_MS, so a
 * file that loops waiting for something the port doesn't do fails, "timed out", rather than hanging the run.
 *
 * L4's files run as upstream's ltests build runs them, through a test build of the interpreter
 * (`--setting=lua_tests=on`: T, the debug allocator, ltests.h's limits), without _U, so T's tests and the heavy parts
 * run:
 *
 *     lua -e"_port=true" gc.lua
 *
 * L3's and L4's files run with prelude.lua ahead of them (-e "dofile('prelude.lua')" after the -e above): Lua
 * stand-ins for require, table, math and debug, which L5 brings, so a file runs its L3 and L4 parts rather than
 * stopping at its first require. A name the prelude doesn't stand in for raises an error naming it and its milestone.
 *
 * The interpreters are built from vendor/lua/tools/lua with the `hemera` on the PATH, or HEMERA_LUA_INTERPRETER and
 * HEMERA_LUA_TEST_INTERPRETER name ones already built (the test build for the second).
 */

/** The files run by default: L3's targets (plan.md, section 6), the language and the core libraries. */
L3_FILES :: string.["constructs", "calls", "closure", "vararg", "goto", "locals", "coroutine", "errors"]

/**
 * L4's targets (plan.md, section 6), the collector's files and those that need T, in all.lua's order (tracegc is a
 * module gc.lua and cstack.lua load, run alone too): run through the test build, as upstream's ltests build runs them.
 */
L4_FILES :: string.["gc", "tracegc", "gengc", "cstack", "api", "memerr"]

/** The rest of what all.lua runs, in its order (bwcoercion is a module the others load). */
LATER_FILES :: string.[
    "main", "db", "strings", "literals", "tpack", "attrib", "code", "big", "nextvar", "pm", "utf8", "events", "math",
    "sort", "bitwise", "verybig", "files"
]

/**
 * How long a suite file may run, in milliseconds, before the driver stops it and reports it as timed out: a file that
 * waits for something the port doesn't do yet (closure.lua's loop until a collection frees a weak value) fails rather
 * than hanging the run. Far above any file's time in the test build: the slowest, gc.lua, takes about 1s in C Lua's.
 */
FILE_DEADLINE_MS : u64 : 120000

/** What a timed-out run's cause is, the first line check_file_run sees: "timed out after <seconds>s". */
TIMED_OUT :: "timed out after"

/** A suite file that's expected to fail, where, and why: what the port doesn't do yet, and which file owns it. */
ExpectedFailure :: struct {
    /** The file's name without ".lua". */
    file : string,
    /**
     * Text the first line of the run's standard error must hold: the error the file stops at, with its file and line
     * where the message has them. A run that stops anywhere else fails.
     */
    cause : string,
    /** Why it stops there: the piece that's missing, the milestone or file that brings it, and what comes after. */
    reason : string,
}

/**
 * The suite files that fail for now, with the prelude ahead of L3's and L4's, each with its cause and reason; remove an
 * entry when its file passes.
 */
EXPECTED_FAILURES :: ExpectedFailure.[
    .{
        file = "constructs",
        cause = "constructs.lua:269: pattern matching is not ported yet",
        reason = "string.gsub's patterns at line 269 (lstrlib's matcher, L5); the operators, priorities and constructs before it pass, with the prelude's require, debug and math.sin",
    },
    .{
        file = "calls",
        cause = "calls.lua:211: 'debug.getinfo' is not in the prelude (ldblib, L5)",
        reason = "debug.getinfo at line 211 (ldblib, L5); the calls, varargs, closures and '__call' chains before it pass",
    },
    .{
        file = "closure",
        cause = "closure.lua:252: 'debug.upvalueid' is not in the prelude (ldblib, L5)",
        reason = "debug.upvalueid at line 252 (ldblib, L5); the closures before it pass, the collections at lines 26 and 32 and the loop at 38 until one frees a weak value among them",
    },
    .{
        file = "goto",
        cause = "goto.lua:14: pattern matching is not ported yet",
        reason = "string.find's patterns at line 14 (lstrlib's matcher, L5), in errmsg, which most of the file uses; the collection at line 10 before it runs",
    },
    .{
        file = "locals",
        cause = "locals.lua:78: 'debug.getupvalue' is not in the prelude (ldblib, L5)",
        reason = "debug.getupvalue at line 78 (ldblib, L5); the scoping, shadowing and _ENV tests before it pass",
    },
    .{
        file = "coroutine",
        cause = "coroutine.lua:248: assertion failed!",
        reason = "the __close at line 241 calls debug.getinfo (ldblib, L5), whose raise replaces the error 43 that line 248 checks; the resumes, yields, wraps, closes and to-be-closed variables before it pass",
    },
    .{
        file = "errors",
        cause = "errors.lua:35: pattern matching is not ported yet",
        reason = "string.find's patterns at line 35 (lstrlib's matcher, L5), in checksyntax, which most of the file uses",
    },
    // L4's files, through the test build
    .{
        file = "gc",
        cause = "gc.lua:139: pattern matching is not ported yet",
        reason = "string.gsub's patterns at line 139 (lstrlib's matcher, L5); the modes, parameters, steps and collections before it pass; with its two gsub calls stubbed it runs on to line 381's string.match (the matcher again), where C Lua with the same stubs stops too",
    },
    .{
        file = "gengc",
        cause = "gengc.lua:142: 'debug.setuservalue' is not in the prelude (ldblib, L5)",
        reason = "debug.setuservalue at line 142 (ldblib, L5); the generational ages before it pass, checked with T.gcage, and in basic mode the whole file passes",
    },
    .{
        file = "cstack",
        cause = "cstack.lua:39: pattern matching is not ported yet",
        reason = "string.match's patterns at line 39 (lstrlib's matcher, L5), its recursion test; the deep calls and stack overflows before it pass",
    },
    .{
        file = "api",
        cause = "api.lua:40: 'string.pack' is not ported yet",
        reason = "string.pack at line 40 (lstrlib, L5); T.testC's registry and absindex tests and T.d2s before it pass (debug.getregistry stood in for through T.testC)",
    },
    .{
        file = "memerr",
        cause = "memerr.lua:204: 'os.tmpname' is not in the prelude (loslib, L5)",
        reason = "os.tmpname at line 204 (loslib, L5); every memory-error test before it passes, by allocation count and by bytes under T's limits: states, tables, strings, coroutines, varargs, to-be-closed variables, threads, external strings, load",
    }
]

/** The prelude L3's and L4's files run with: stand-ins in Lua for what L5 brings (require, table, math, debug). */
PRELUDE :: #file_data("prelude.lua")

/** Where prepare writes PRELUDE in a run's folder, which the interpreter runs from. */
PRELUDE_FILE :: "prelude.lua"

/** Leaves the runs of suite files out unless a run asks: they build the interpreter, and take a while. */
LUA_SUITE :: testing.Tag.{name = "lua_suite", by_default = .Excluded}

/** Leaves out the files past L3, whose failures aren't listed yet. */
LUA_SUITE_REST :: testing.Tag.{name = "lua_suite_rest", by_default = .Excluded}

/** vendor/lua's folder, where this was compiled from (the vendor:lua it imports). */
LUA_FOLDER :: lua_folder()

/** vendor:lua's folder, as the compiler found it. */
lua_folder :: fn() -> string {
    info :: compiler.package_info("lua") or_else compiler.PackageInfo.{}
    return info.path
}

/** file's entry in EXPECTED_FAILURES, or null if it's expected to pass. */
expected_failure :: fn(file : string) -> ExpectedFailure? {
    for entry in EXPECTED_FAILURES {
        if entry.file == file {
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
     * Whether the interpreter is the test build (`--setting=lua_tests=on`, with T and ltests.h's limits), set before
     * prepare; HEMERA_LUA_TEST_INTERPRETER names one built already, as HEMERA_LUA_INTERPRETER does the other.
     */
    tests_build : bool,
    /** The temporary folder, with the suite's files and the patched ones in it. */
    folder : string,
    /** The interpreter's path. */
    interpreter : string,
    /** Whether the interpreter was built into folder (and isn't HEMERA_LUA_INTERPRETER's). */
    built : bool,
}

/** Copies testes/ into a new temporary folder and applies patches/ there, then builds the interpreter (or finds it). */
prepare :: fn(t : ptr[mut testing.T], run : ptr[mut SuiteRun]) -> testing.Outcome {
    run.folder = testing.require_ok(t, os.make_temporary_directory("lua_suite"), "a temporary folder is made")?
    testes := strings.format("%/test_suite/testes", LUA_FOLDER) or_else ""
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
    patches := strings.format("%/test_suite/patches", LUA_FOLDER) or_else ""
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
    prelude := strings.format("%/%", run.folder, PRELUDE_FILE) or_else ""
    defer strings.free_string(prelude)
    testing.require_none(t, os.write_entire_file(prelude, string_of(&PRELUDE[0], PRELUDE.count)), "the prelude writes")?
    given_variable := if run.tests_build { "HEMERA_LUA_TEST_INTERPRETER" } else { "HEMERA_LUA_INTERPRETER" }
    match os.get_environment(given_variable) {
        case Ok(given) => {
            run.interpreter = given
            return .Ok
        }
        case Error(error) => {}
    }
    run.interpreter = strings.format("%/lua.exe", run.folder) or_else ""
    run.built = true
    vendor := os.path_parent(LUA_FOLDER)
    package_option := strings.format("--package=vendor:%", vendor) or_else ""
    defer strings.free_string(package_option)
    tool := strings.format("%/tools/lua", LUA_FOLDER) or_else ""
    defer strings.free_string(tool)
    plain := string.[package_option, tool, "-o", run.interpreter]
    tests := string.[package_option, tool, "--setting=lua_tests=on", "-o", run.interpreter]
    built := run_tool(t, "hemera", if run.tests_build { tests[..] } else { plain[..] }, null)?
    defer strings.free_string(built.output)
    defer strings.free_string(built.error_output)
    testing.note(t, "building tools/lua: %%", built.output, built.error_output)
    testing.require_eq(t, built.exit_code, 0, "tools/lua builds")?
    testing.end_note(t)
    return .Ok
}

/** Removes what prepare made: the folder's files, then the folder. */
clean_up :: fn(run : ptr[mut SuiteRun]) {
    if run.folder.count == 0 {
        return void
    }
    match os.list_directory(run.folder) {
        case Ok(entries) => {
            for entry in entries {
                path := strings.format("%/%", run.folder, entry.name) or_else ""
                if entry.is_directory {
                    _ = os.remove_directory(path)
                }
                else {
                    _ = os.delete_file(path)
                }
                strings.free_string(path)
            }
            os.free_directory_listing(entries)
        }
        case Error(error) => {}
    }
    _ = os.remove_directory(run.folder)
    strings.free_string(run.folder)
    strings.free_string(run.interpreter)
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
 * Runs the interpreter on a suite file's arguments in folder, stopping it at FILE_DEADLINE_MS (deadline.hsc), and
 * failing the test with the reason when it can't be run.
 *
 * @return What it wrote and its exit code, which the caller frees (output and error_output); when it timed out, its
 *     error_output is "timed out after <seconds>s" followed by what it wrote to standard error, so that's its first
 *     line.
 */
run_file :: fn(
    t : ptr[mut testing.T],
    interpreter #escaping : string,
    arguments : string[],
    folder : string
) -> Result[os.ProcessResult, testing.Stopped] {
    match run_with_deadline(interpreter, arguments, folder, FILE_DEADLINE_MS) {
        case Ok(timed) => {
            result := timed.result
            if timed.timed_out {
                stderr := strings.format("% %s\n%", TIMED_OUT, FILE_DEADLINE_MS / 1000, result.error_output) or_else ""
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
 * Checks a suite file's run against EXPECTED_FAILURES: passed (exit 0) when it has no entry; otherwise failed, with
 * its entry's cause in the first line of its standard error. A mismatch fails, showing the expected cause and the
 * line.
 *
 * @return Whether the file passed.
 */
check_file_run :: fn(t : ptr[mut testing.T], file : string, exit_code : int, error_output : string) -> bool {
    entry := expected_failure(file)
    line := first_line(error_output)
    if exit_code == 0 {
        io.printf("lua suite: % passes\n", file)
        testing.note(t, "%.lua", file)
        testing.expect(t, entry is_none, "it passes: take it out of EXPECTED_FAILURES")
        testing.end_note(t)
        return true
    }
    io.printf("lua suite: % fails (exit %): %\n", file, exit_code, line)
    match entry {
        case Some(expected) => {
            testing.note(t, "%.lua, exit %: expected the cause '%', got '%'", file, exit_code, expected.cause, line)
            testing.expect(t, strings.contains(line, expected.cause), "it fails where EXPECTED_FAILURES says")
            testing.end_note(t)
        }
        case None => {
            testing.note(t, "%.lua, exit %: %", file, exit_code, line)
            testing.fail(t, "it fails, and isn't in EXPECTED_FAILURES")
            testing.end_note(t)
        }
    }
    return false
}

/**
 * Runs each of files in run's folder, as `lua -e"_U=true _port=true" <file>.lua`, or in the test build as upstream's
 * ltests run, `lua -e"_port=true" <file>.lua`, so T's tests and the heavy parts run (with `-e"dofile('prelude.lua')"`
 * before the file when prelude is true), each stopped at FILE_DEADLINE_MS, writing a line for each, and checks each
 * passes or fails as EXPECTED_FAILURES says.
 */
run_files :: fn(t : ptr[mut testing.T], run : ptr[mut SuiteRun], files : string[], prelude : bool) {
    passed := 0
    flags := if run.tests_build { "-e_port=true" } else { "-e_U=true _port=true" }
    for file in files {
        script := strings.format("%.lua", file) or_else ""
        defer strings.free_string(script)
        with_prelude := string.[flags, "-edofile('prelude.lua')", script]
        alone := string.[flags, script]
        arguments : string[] = if prelude { with_prelude[..] } else { alone[..] }
        match run_file(t, run.interpreter, arguments, run.folder) {
            case Ok(result) => {
                if check_file_run(t, file, result.exit_code, result.error_output) {
                    passed += 1
                }
                strings.free_string(result.output)
                strings.free_string(result.error_output)
            }
            case Error(stopped) => {}
        }
    }
    io.printf("lua suite: % of % pass\n", passed, files.count)
}

/** L3's target files, with the prelude ahead of each, pass, or fail where EXPECTED_FAILURES says. */
runs_the_l3_files #test #tags(LUA_SUITE) :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    run : SuiteRun
    defer clean_up(&run)
    prepare(t, &run)?
    run_files(t, &run, L3_FILES, true)
    return .Ok
}

/**
 * L4's target files, through the test build (T, ltests.h's limits) with the prelude ahead of each, pass, or fail where
 * EXPECTED_FAILURES says.
 */
runs_the_l4_files #test #tags(LUA_SUITE) :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    run : SuiteRun
    run.tests_build = true
    defer clean_up(&run)
    prepare(t, &run)?
    run_files(t, &run, L4_FILES, true)
    return .Ok
}

/**
 * The rest of all.lua's files, for the milestones after L4, without the prelude: listed as they fail, not yet checked.
 */
runs_the_later_files #test #tags(LUA_SUITE_REST) :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    run : SuiteRun
    defer clean_up(&run)
    prepare(t, &run)?
    run_files(t, &run, LATER_FILES, false)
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
    for entry in EXPECTED_FAILURES {
        listed := false
        for file in L3_FILES {
            listed = listed || file == entry.file
        }
        for file in L4_FILES {
            listed = listed || file == entry.file
        }
        for file in LATER_FILES {
            listed = listed || file == entry.file
        }
        testing.note(t, "%", entry.file)
        testing.expect(t, listed, "an expected failure names a suite file the driver runs")
        testing.expect(t, entry.cause.count > 0, "and where it stops")
        testing.expect(t, entry.reason.count > 0, "and says why")
        testing.end_note(t)
    }
    testing.expect(t, LUA_FOLDER.count > 0, "vendor:lua's folder is known")
    return .Ok
}

checks_a_failure_s_cause #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    // A pass is right only for a file with no entry, and a failure only with its entry's cause in the first line
    inner : testing.T
    testing.expect(t, check_file_run(&inner, "vararg", 0, ""), "vararg passes, with no entry")
    testing.expect(t, testing.passed(&inner), "as expected")
    cause :: "lua.exe: errors.lua:35: pattern matching is not ported yet\nstack traceback:\n"
    testing.expect(t, !check_file_run(&inner, "errors", 1, cause), "errors fails")
    testing.expect(t, testing.passed(&inner), "where its entry says")
    later : testing.T
    _ = check_file_run(&later, "errors", 1, "\nlua.exe: errors.lua:20: attempt to call a nil value\n")
    testing.expect(t, !testing.passed(&later), "an earlier failure doesn't hide behind the entry")
    passing : testing.T
    _ = check_file_run(&passing, "errors", 0, "")
    testing.expect(t, !testing.passed(&passing), "a listed file that passes is reported, to take it out")
    unlisted : testing.T
    _ = check_file_run(&unlisted, "vararg", 1, "lua.exe: vararg.lua:1: boom")
    testing.expect(t, !testing.passed(&unlisted), "an unlisted file that fails is reported")
    return .Ok
}

the_prelude_is_lua_for_the_l3_files #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    text :: string_of(&PRELUDE[0], PRELUDE.count)
    testing.expect(t, strings.contains(text, "\nfunction require (name)\n"), "it stands in for require")
    testing.expect(t, strings.contains(text, "\ntable = partial("), "and table")
    testing.expect(t, strings.contains(text, "\nmath = partial("), "and math")
    testing.expect(t, strings.contains(text, "\ndebug = partial("), "and debug")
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
