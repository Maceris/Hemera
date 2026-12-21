package lua_test_suite

import runtime from "base:runtime"
import os from "std:os"
import strings from "std:strings"

/*
 * Running a process with a deadline, which std:os's run_process doesn't take yet (l3_review.md, libs 12). What std:os
 * should offer: run_process with a `deadline : Duration?` (null for none) that stops the process once it's passed and
 * says so in ProcessResult (a `timed_out : bool`, with what it wrote until then), waiting on the process's exit and its
 * pipes together rather than polling: on Windows WaitForMultipleObjects over the process and overlapped pipe reads; on
 * Linux a pidfd (or SIGCHLD) in poll with the pipes and a timeout; on macOS kqueue's EVFILT_PROC with the pipes.
 *
 * Until it does, the driver has its own:
 * - On Windows, std:os's own pieces (CreateProcessW, the pipes, drain), with the wait between reads made a wait on
 *   the process's exit for at most a millisecond rather than std:os's Sleep(1), and the deadline checked against
 *   GetTickCount64; past it the process is ended with TerminateProcess, and its pipes read to their end.
 * - Elsewhere, through sh: the program runs in the background with a watchdog that kills it (SIGKILL) once the
 *   deadline passes, and the shell exits with the program's status, 137 when the watchdog killed it.
 */

/** What run_with_deadline gives: the process's result, and whether the deadline stopped it. */
TimedResult :: struct {
    /** The exit code and output, as run_process's, which the caller frees (output and error_output). */
    result : os.ProcessResult,
    /**
     * Whether the process was still running at the deadline and was stopped then; result has what it wrote till then.
     */
    timed_out : bool,
}

/** The exit code a process killed by SIGKILL gives through sh (128 + 9): how the watchdog's stop shows elsewhere. */
KILLED_EXIT_CODE :: 137

/** The exit code a process stopped at its deadline is given on Windows (TerminateProcess's code). */
TIMED_OUT_EXIT_CODE : u32 : 0x7E7

/**
 * Runs program as run_process does, but stops it once deadline_ms milliseconds have passed since it started.
 *
 * @param program The program: a path, or a name looked for on the PATH (run_process's rules).
 * @param arguments The arguments after the program's name, each passed as it is; may be empty.
 * @param folder The folder it starts in, or null for the caller's current one.
 * @param deadline_ms How long it may run, in milliseconds, at least 1. On Windows it's checked about every millisecond;
 *     elsewhere sh's sleep rounds it up to whole seconds.
 * @return Its result and whether it timed out; the output is the caller's to free. A program that ran and failed is
 *     still Ok.
 * @error NotFound The program wasn't found (run_process's rules), or elsewhere than Windows, sh wasn't.
 * @error FailedToStart The OS couldn't start it, as for run_process; also for more than SH_MAX_ARGUMENTS arguments
 *     elsewhere than Windows.
 * @error NotPermitted At compile time without --allow-run, elsewhere than Windows.
 * @error Unsupported The target has no processes to run.
 */
run_with_deadline :: fn(
    program #escaping : string,
    arguments : string[],
    folder : string?,
    deadline_ms : u64
) -> Result[TimedResult, os.ProcessError] {
    #if OS == .Windows {
        result, timed_out, error :: windows_run_with_deadline(program, arguments, folder, deadline_ms)
        match error {
            case Some(failure) => return .Error(failure)
            case None => return .Ok(TimedResult.{result = result, timed_out = timed_out})
        }
    }
    #else {
        return sh_run_with_deadline(program, arguments, folder, deadline_ms)
    }
}

/**
 * The sh script that runs "$@" with a watchdog: $1 is the deadline in whole seconds. The watchdog's output goes to
 * /dev/null so it doesn't hold the pipes open past the program's end, and it's killed once the program ends.
 */
SH_DEADLINE_SCRIPT :: "t=$1; shift; \"$@\" & p=$!; (sleep \"$t\"; kill -9 $p) >/dev/null 2>&1 </dev/null & w=$!; wait $p; s=$?; kill $w 2>/dev/null; exit $s"

/** The most arguments sh_run_with_deadline passes on. */
SH_MAX_ARGUMENTS :: 16

/** run_with_deadline through sh and its watchdog, for Linux and macOS. */
sh_run_with_deadline :: fn(
    program #escaping : string,
    arguments : string[],
    folder : string?,
    deadline_ms : u64
) -> Result[TimedResult, os.ProcessError] {
    seconds := (deadline_ms + 999) / 1000
    deadline := strings.format("%", seconds) or_else "1"
    defer strings.free_string(deadline)
    if arguments.count > SH_MAX_ARGUMENTS {
        return .Error(.FailedToStart)
    }
    all : string[SH_MAX_ARGUMENTS + 5]
    all[0] = "-c"
    all[1] = SH_DEADLINE_SCRIPT
    all[2] = "sh"
    all[3] = deadline
    all[4] = program
    for i in 0..<arguments.count {
        all[5 + i] = arguments[i]
    }
    match os.run_process("sh", all[..<arguments.count + 5], folder) {
        case Ok(result) => return .Ok(TimedResult.{result = result, timed_out = result.exit_code == KILLED_EXIT_CODE})
        case Error(error) => return .Error(error)
    }
}

#if OS == .Windows {
    /**
     * Ends a process at once, as if it had exited with code.
     *
     * @param process A handle to it with the right to terminate it, like CreateProcessW's; it stays open.
     * @param code The exit code it's given.
     * @return Nonzero if it worked; 0 if not, as when it has already ended.
     */
    TerminateProcess #foreign(os.KERNEL32) : fn(process : rawptr, code : u32) -> i32 : ---
    /** Milliseconds since the system started, which never goes back. */
    GetTickCount64 #foreign(os.KERNEL32) : fn() -> u64 : ---

    /**
     * run_with_deadline on Windows: std:os's system_run_process, with its wait between reads a wait on the process's
     * exit, and TerminateProcess at the deadline.
     *
     * @return result Its exit code and output, the output allocated from the context's allocator and the caller's;
     *     empty on failure.
     * @return timed_out Whether it was stopped at the deadline.
     * @return error As system_run_process's; null once it ran.
     */
    windows_run_with_deadline :: fn(
        program : string,
        arguments : string[],
        folder : string?,
        deadline_ms : u64
    ) -> (result #unrestricted : os.ProcessResult, timed_out : bool, error : os.ProcessError?) {
        empty : os.ProcessResult
        line : u8[..]
        defer runtime.array_free(&line)
        os.append_argument(&line, program)
        for argument in arguments {
            runtime.array_add(&line, cast[u8](' '))
            os.append_argument(&line, argument)
        }
        command :: os.wide(os.as_text(line))
        defer os.free_wide(command)
        if command.count == 0 {
            return empty, false, os.ProcessError.FailedToStart
        }
        directory : u16[]
        match folder {
            case Some(path) => directory = os.wide(path)
            case None => {}
        }
        defer os.free_wide(directory)

        attributes := os.SecurityAttributes.{
            length = cast[u32](size_of(os.SecurityAttributes)),
            descriptor = null,
            inherit_handle = 1,
        }
        output_read : rawptr = null
        output_write : rawptr = null
        error_read : rawptr = null
        error_write : rawptr = null
        if os.CreatePipe(&output_read, &output_write, cast[rawptr](&attributes), 0) == 0 {
            return empty, false, os.ProcessError.FailedToStart
        }
        if os.CreatePipe(&error_read, &error_write, cast[rawptr](&attributes), 0) == 0 {
            _ = os.CloseHandle(output_read)
            _ = os.CloseHandle(output_write)
            return empty, false, os.ProcessError.FailedToStart
        }
        _ = os.SetHandleInformation(output_read, os.HANDLE_FLAG_INHERIT, 0)
        _ = os.SetHandleInformation(error_read, os.HANDLE_FLAG_INHERIT, 0)

        startup : os.StartupInfo
        startup.size = cast[u32](size_of(os.StartupInfo))
        startup.flags = os.STARTF_USESTDHANDLES
        startup.standard_output = output_write
        startup.standard_error = error_write
        information : os.ProcessInformation
        started :: os.CreateProcessW(
            null,
            cast[rawptr](&command[0]),
            null,
            null,
            1,
            os.CREATE_NO_WINDOW,
            null,
            if directory.count > 0 { cast[rawptr](&directory[0]) } else { null },
            cast[rawptr](&startup),
            cast[rawptr](&information)
        )
        failure :: if started == 0 { os.GetLastError() } else { 0 }
        _ = os.CloseHandle(output_write)
        _ = os.CloseHandle(error_write)
        if started == 0 {
            _ = os.CloseHandle(output_read)
            _ = os.CloseHandle(error_read)
            // FILE_NOT_FOUND, PATH_NOT_FOUND
            not_found :: failure == 2 || failure == 3
            return empty, false, if not_found { os.ProcessError.NotFound } else { os.ProcessError.FailedToStart }
        }

        deadline :: GetTickCount64() + deadline_ms
        stopped := false
        output : u8[..]
        error_output : u8[..]
        output_done := false
        error_done := false
        loop {
            if output_done && error_done {
                break
            }
            any_read := false
            if !output_done {
                read, finished :: os.drain(output_read, &output)
                any_read = any_read || read
                output_done = finished
            }
            if !error_done {
                read, finished :: os.drain(error_read, &error_output)
                any_read = any_read || read
                error_done = finished
            }
            if !stopped && GetTickCount64() >= deadline {
                // Past the deadline: end it, then read what it wrote until the pipes close
                _ = TerminateProcess(information.process, TIMED_OUT_EXIT_CODE)
                stopped = true
            }
            if !any_read {
                // A wait on the process's exit for at most a millisecond, between polls of the pipes
                _ = os.WaitForSingleObject(information.process, 1)
            }
        }
        _ = os.WaitForSingleObject(information.process, os.INFINITE)
        code : u32 = 0
        _ = os.GetExitCodeProcess(information.process, &code)
        _ = os.CloseHandle(information.process)
        _ = os.CloseHandle(information.thread)
        _ = os.CloseHandle(output_read)
        _ = os.CloseHandle(error_read)
        result := os.ProcessResult.{
            exit_code = cast[int](code),
            output = os.as_text(output),
            error_output = os.as_text(error_output),
        }
        return result, stopped, null
    }
}
