package lua_test_suite

import runtime from "base:runtime"
import os from "std:os"
import strings from "std:strings"

/*
 * Running a process with a deadline, which std:os's run_process doesn't take yet (l3_review.md, libs 12). This file is
 * a workaround until std:os offers it; what run_process should offer to replace it:
 *
 * - A `deadline : Duration?` in its options: null for none, otherwise how long the process may run from its start.
 * - At the deadline it ends the process and everything the process started (on Windows a Job object with
 *   KILL_ON_JOB_CLOSE, ended with TerminateJobObject; on Linux and macOS a process group of its own, killed with
 *   SIGKILL), so a grandchild that inherited the pipes can't keep the run going. Once the process itself exits, what it
 *   left running is ended the same way.
 * - ProcessResult gets `timed_out : bool`, true only when the deadline ended it: never read from the exit code, since
 *   anything can SIGKILL a process (the OOM killer). Its output and error_output are what was written until then, the
 *   pipes read to their end once everything holding them is gone.
 * - It waits on the process's exit, its pipes and the deadline together, never polling: on Windows
 *   WaitForMultipleObjects over the process and overlapped reads of named pipes (anonymous pipes can't be waited on);
 *   on Linux a pidfd in poll with the pipes and the time left; on macOS kqueue's EVFILT_PROC with EVFILT_READ on the
 *   pipes and a timeout. Once the process has exited it isn't waited on again.
 *
 * Until it does, the driver has its own:
 * - On Windows, std:os's own pieces (CreateProcessW, its arguments and handles) with the above: the child starts
 *   suspended, is put in a Job object, then resumed; its output comes through overlapped named pipes.
 * - Elsewhere, through sh (SH_DEADLINE_SCRIPT): the program runs in a process group of its own beside a watchdog that
 *   kills the group once the deadline passes, after writing a marker file, which the script turns into a line on
 *   standard error, DEADLINE_MARK, that sh_run_with_deadline takes off and reports as timed_out.
 */

/** What run_with_deadline gives: the process's result, and whether the deadline stopped it. */
TimedResult :: struct {
    /** The exit code and output, as run_process's, which the caller frees (output and error_output). */
    result : os.ProcessResult,
    /**
     * Whether the process was still running at the deadline and was stopped then; result has what it wrote till then.
     * A process killed some other way (by itself, or the OOM killer) isn't timed out.
     */
    timed_out : bool,
}

/** The exit code a process stopped at its deadline is given on Windows (TerminateJobObject's code). */
TIMED_OUT_EXIT_CODE : u32 : 0x7E7

/**
 * How long, in milliseconds, the pipes are read for once everything is ended (at the deadline, or once the process has
 * exited), before what's left is given up. The pipes close as soon as the processes holding them are gone, so this is
 * only reached when a process outlives its ending.
 */
ENDING_GRACE_MS : u64 : 5000

/**
 * Runs program as run_process does, but stops it, and everything it started, once deadline_ms milliseconds have passed
 * since it started.
 *
 * The run ends when the program exits: whatever it left running (a grandchild still holding its output) is ended
 * then, and its output read to the end. If the program is still running at the deadline, it and everything it started
 * are ended (SIGKILL; on Windows TerminateJobObject, exit code TIMED_OUT_EXIT_CODE) and it's timed out.
 *
 * @param program The program: a path, or a name looked for on the PATH (run_process's rules).
 * @param arguments The arguments after the program's name, each passed as it is; may be empty.
 * @param folder The folder it starts in, or null for the caller's current one.
 * @param deadline_ms How long it may run, in milliseconds, at least 1. On Windows it's kept to the system timer's tick
 *     (about 16 ms); elsewhere sh's sleep rounds it up to whole seconds.
 * @return Its result and whether it timed out; the output is the caller's to free. A program that ran and failed is
 *     still Ok. The child's standard input is empty (/dev/null elsewhere than Windows, none on Windows).
 * @error NotFound The program wasn't found (run_process's rules), or elsewhere than Windows, sh wasn't.
 * @error FailedToStart The OS couldn't start it, as for run_process, or on Windows couldn't make its pipes or Job
 *     object; also for more than SH_MAX_ARGUMENTS arguments elsewhere than Windows.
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
 * The line SH_DEADLINE_SCRIPT writes last to standard error when its watchdog stopped the program, which
 * sh_run_with_deadline takes off.
 */
DEADLINE_MARK :: "hemera-deadline: stopped at the deadline"

/*
 * The sh script that runs "$@" with a watchdog: $1 is the deadline in whole seconds.
 *
 * - The program runs in a process group of its own: through setsid where there is one (Linux), otherwise with job
 *   control on (set -m; macOS's sh is bash). Its standard error is the script's, kept in descriptor 3; the shell's
 *   own goes to /dev/null, so its messages ("Killed") don't mix in. Its standard input is /dev/null.
 * - The watchdog, a sh in a process group of its own, sleeps with its output on /dev/null, so it doesn't hold the
 *   pipes. Past the deadline it writes to a marker file (mktemp's) and then kills the program's group, or the program
 *   alone when it has no group.
 * - Once the program exits, the watchdog's group is sent TERM, its sleep with it, without waiting for it (a lost
 *   signal can't hang the run), and the program's group is killed, so nothing it left running holds the pipes. The
 *   marker is written before the kill, so once the program is reaped, a killed one's marker is there: then
 *   DEADLINE_MARK goes to standard error. The script exits with the program's status, or 125 when mktemp fails.
 */
SH_DEADLINE_SCRIPT :: "t=$1; shift; exec 3>&2 2>/dev/null; m=$(mktemp) || exit 125; if command -v setsid >/dev/null; then g=setsid; else g=; set -m; fi; $g \"$@\" 2>&3 3>&- </dev/null & p=$!; $g sh -c 'sleep \"$1\" && echo x >\"$3\" && { kill -KILL -$2 || kill -KILL $2; }' sh \"$t\" $p \"$m\" 3>&- >/dev/null </dev/null & w=$!; wait $p; s=$?; kill -TERM -$w || kill -TERM $w; kill -KILL -$p; [ -s \"$m\" ] && echo 'hemera-deadline: stopped at the deadline' >&3; rm -f \"$m\"; exit $s"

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
        case Ok(ran) => {
            result := ran
            timed_out := take_deadline_mark(&result.error_output)
            return .Ok(TimedResult.{result = result, timed_out = timed_out})
        }
        case Error(error) => return .Error(error)
    }
}

/**
 * Takes DEADLINE_MARK's line off the end of a run's standard error, if it ends with it.
 *
 * @param error_output The run's standard error, allocated from the context's allocator; when the mark is taken off,
 *     it's freed and replaced by a copy without it.
 * @return Whether it ended with the mark (and a newline after it), which means the watchdog stopped the program.
 */
take_deadline_mark :: fn(error_output : ptr[mut string]) -> bool {
    text :: error_output^
    without_newline :: strings.cut_suffix(text, "\n") or_else text
    kept :: strings.cut_suffix(without_newline, DEADLINE_MARK) or_return false
    match strings.clone(kept) {
        case Ok(copy) => {
            strings.free_string(text)
            error_output^ = copy
        }
        // Out of memory: the mark stays, and it's still timed out
        case Error(_) => {}
    }
    return true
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
    /** Milliseconds since the system started, which never goes back; it moves in the system timer's ticks. */
    GetTickCount64 #foreign(os.KERNEL32) : fn() -> u64 : ---
    /** The calling process's ID. */
    GetCurrentProcessId #foreign(os.KERNEL32) : fn() -> u32 : ---
    /** The calling thread's ID, unique among the system's running threads. */
    GetCurrentThreadId #foreign(os.KERNEL32) : fn() -> u32 : ---
    /**
     * Make a Job object, which processes are put in to be limited and ended together.
     *
     * @param attributes Security attributes for its handle, or null for the defaults.
     * @param name Its name as UTF-16 with a terminator, or null for one without.
     * @return Its handle, which CloseHandle closes; null on failure.
     */
    CreateJobObjectW #foreign(os.KERNEL32) : fn(attributes : rawptr, name : rawptr) -> rawptr : ---
    /**
     * Set a Job object's limits.
     *
     * @param job The Job object's handle.
     * @param class Which limits, like JOB_OBJECT_EXTENDED_LIMIT_INFORMATION.
     * @param information The limits, the structure class names.
     * @param length The structure's size in bytes.
     * @return Nonzero if it worked; 0 if not.
     */
    SetInformationJobObject #foreign(os.KERNEL32) : fn(
        job : rawptr,
        class : i32,
        information : rawptr,
        length : u32
    ) -> i32 : ---
    /**
     * Put a process in a Job object; the processes it starts from then on are in it too.
     *
     * @param job The Job object's handle.
     * @param process The process's handle, with the rights CreateProcessW's has.
     * @return Nonzero if it worked; 0 if not.
     */
    AssignProcessToJobObject #foreign(os.KERNEL32) : fn(job : rawptr, process : rawptr) -> i32 : ---
    /**
     * End every process in a Job object, as TerminateProcess does each.
     *
     * @param job The Job object's handle, which stays open.
     * @param code The exit code each is given.
     * @return Nonzero if it worked; 0 if not.
     */
    TerminateJobObject #foreign(os.KERNEL32) : fn(job : rawptr, code : u32) -> i32 : ---
    /**
     * Let a suspended thread run (CREATE_SUSPENDED's), once its suspend count reaches 0.
     *
     * @param thread The thread's handle.
     * @return Its suspend count before, or 0xffffffff on failure.
     */
    ResumeThread #foreign(os.KERNEL32) : fn(thread : rawptr) -> u32 : ---
    /**
     * Make a named pipe's server end.
     *
     * @param name `\\.\pipe\<name>`, UTF-16 with a terminator.
     * @param open_mode Its direction and flags, like PIPE_ACCESS_INBOUND | FILE_FLAG_OVERLAPPED.
     * @param pipe_mode Byte or message mode, like PIPE_TYPE_BYTE.
     * @param instances The most instances of the name.
     * @param output_size The outgoing buffer's size in bytes, a hint.
     * @param input_size The incoming buffer's size in bytes, a hint.
     * @param timeout The default wait for WaitNamedPipe in milliseconds, 0 for 50.
     * @param attributes Security attributes for its handle, or null for the defaults (not inherited).
     * @return Its handle, which CloseHandle closes; INVALID_HANDLE on failure.
     */
    CreateNamedPipeW #foreign(os.KERNEL32) : fn(
        name : rawptr,
        open_mode : u32,
        pipe_mode : u32,
        instances : u32,
        output_size : u32,
        input_size : u32,
        timeout : u32,
        attributes : rawptr
    ) -> rawptr : ---
    /**
     * Make an event to wait on.
     *
     * @param attributes Security attributes for its handle, or null for the defaults.
     * @param manual_reset Nonzero for one that stays set until reset (as overlapped reads need), 0 for one reset by the
     *     wait that sees it.
     * @param initial_state Nonzero to start set.
     * @param name Its name as UTF-16 with a terminator, or null for one without.
     * @return Its handle, which CloseHandle closes; null on failure.
     */
    CreateEventW #foreign(os.KERNEL32) : fn(
        attributes : rawptr,
        manual_reset : i32,
        initial_state : i32,
        name : rawptr
    ) -> rawptr : ---
    /**
     * Wait for any (or all) of several handles to be signaled, for at most a time.
     *
     * @param count How many handles, 1 to 64.
     * @param handles The handles' array.
     * @param wait_all Nonzero to wait for all of them, 0 for any.
     * @param milliseconds How long to wait at most, or INFINITE.
     * @return WAIT_OBJECT_0 plus the index of the first signaled handle; WAIT_TIMEOUT; or WAIT_FAILED.
     */
    WaitForMultipleObjects #foreign(os.KERNEL32) : fn(
        count : u32,
        handles : rawptr,
        wait_all : i32,
        milliseconds : u32
    ) -> u32 : ---
    /**
     * An overlapped operation's result.
     *
     * @param file The handle it was started on.
     * @param overlapped Its Overlapped.
     * @param transferred Where the bytes it moved are stored.
     * @param wait Nonzero to wait for it to finish, 0 to fail with ERROR_IO_INCOMPLETE if it hasn't.
     * @return Nonzero if it succeeded; 0 if not, with GetLastError saying why, ERROR_BROKEN_PIPE for a pipe whose
     *     writers have all closed it, ERROR_OPERATION_ABORTED for one CancelIoEx stopped.
     */
    GetOverlappedResult #foreign(os.KERNEL32) : fn(
        file : rawptr,
        overlapped : rawptr,
        transferred : ptr[mut u32],
        wait : i32
    ) -> i32 : ---
    /**
     * Cancel an overlapped operation; it still finishes, as aborted, and its Overlapped mustn't go before it does.
     *
     * @param file The handle it was started on.
     * @param overlapped Its Overlapped, or null for all on the handle.
     * @return Nonzero if one was found to cancel; 0 if not.
     */
    CancelIoEx #foreign(os.KERNEL32) : fn(file : rawptr, overlapped : rawptr) -> i32 : ---

    /** OVERLAPPED, for an overlapped read: zeroed apart from its event when it starts. */
    Overlapped :: struct {
        /** The status, the system's. */
        internal : usize,
        /** The bytes moved, the system's. */
        internal_high : usize,
        /** The file offset's low half: 0, as pipes have none. */
        offset : u32,
        /** The file offset's high half: 0. */
        offset_high : u32,
        /** A manual-reset event that's set when it finishes. */
        event : rawptr,
    }

    /** JOBOBJECT_BASIC_LIMIT_INFORMATION. */
    JobBasicLimits :: struct {
        /** Each process's user-mode time limit in 100 ns units, under JOB_OBJECT_LIMIT_PROCESS_TIME. */
        process_user_time : i64,
        /** The job's user-mode time limit in 100 ns units, under JOB_OBJECT_LIMIT_JOB_TIME. */
        job_user_time : i64,
        /** Which limits hold, like JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE. */
        flags : u32,
        /** Each process's least working set in bytes, under JOB_OBJECT_LIMIT_WORKINGSET. */
        minimum_working_set : usize,
        /** Each process's most working set in bytes, under JOB_OBJECT_LIMIT_WORKINGSET. */
        maximum_working_set : usize,
        /** The most processes at once, under JOB_OBJECT_LIMIT_ACTIVE_PROCESS. */
        active_processes : u32,
        /** The processors they run on, under JOB_OBJECT_LIMIT_AFFINITY. */
        affinity : usize,
        /** Their priority class, under JOB_OBJECT_LIMIT_PRIORITY_CLASS. */
        priority_class : u32,
        /** Their scheduling class, 0 to 9, under JOB_OBJECT_LIMIT_SCHEDULING_CLASS. */
        scheduling_class : u32,
    }

    /** JOBOBJECT_EXTENDED_LIMIT_INFORMATION: the basic limits, then counts and memory limits this file leaves at 0. */
    JobExtendedLimits :: struct {
        /** The basic limits. */
        basic : JobBasicLimits,
        /** IO_COUNTERS (read, write and other operations, then bytes), the system's. */
        io_counters : u64[6],
        /** A process's memory limit in bytes, under JOB_OBJECT_LIMIT_PROCESS_MEMORY. */
        process_memory_limit : usize,
        /** The job's memory limit in bytes, under JOB_OBJECT_LIMIT_JOB_MEMORY. */
        job_memory_limit : usize,
        /** The most memory a process has used, in bytes, the system's. */
        peak_process_memory : usize,
        /** The most memory the job has used, in bytes, the system's. */
        peak_job_memory : usize,
    }

    /** SetInformationJobObject's class for a JobExtendedLimits. */
    JOB_OBJECT_EXTENDED_LIMIT_INFORMATION : i32 : 9
    /** The limit that ends a Job object's processes when its last handle closes. */
    JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE : u32 : 0x2000
    /** CreateProcessW's flag to make the process with its first thread suspended, for ResumeThread. */
    CREATE_SUSPENDED : u32 : 0x4
    /** CreateNamedPipeW's open mode: the server end only reads. */
    PIPE_ACCESS_INBOUND : u32 : 0x1
    /** CreateNamedPipeW's flag to fail if the name is taken, rather than making another instance. */
    FILE_FLAG_FIRST_PIPE_INSTANCE : u32 : 0x00080000
    /** CreateNamedPipeW's and CreateFileW's flag for a handle whose reads and writes are overlapped. */
    FILE_FLAG_OVERLAPPED : u32 : 0x40000000
    /** CreateNamedPipeW's pipe mode: bytes, waiting, and no clients from other machines. */
    PIPE_BYTE_LOCAL : u32 : 0x8
    /** The error for an overlapped operation that's started and not yet finished. */
    ERROR_IO_PENDING : u32 : 997
    /** WaitForMultipleObjects's result when the time ran out. */
    WAIT_TIMEOUT : u32 : 258
    /** The bytes one read of a pipe asks for. */
    PIPE_CHUNK : u32 : 4096
    /** How many names run_with_deadline tries for a pipe before it gives up. */
    PIPE_NAME_TRIES : u32 : 64

    /** One pipe's reading end, read with overlapped reads; it mustn't move while a read is pending. */
    PipeReader :: struct {
        /** The named pipe's server end, opened overlapped; null once closed. */
        handle : rawptr,
        /** The manual-reset event its reads set. */
        event : rawptr,
        /** The pending read's. */
        overlapped : Overlapped,
        /** Where the pending read puts its bytes. */
        chunk : u8[PIPE_CHUNK],
        /** Whether a read is started and not yet taken in by finish_read. */
        pending : bool,
        /** Whether the pipe is done: its writers have all closed it, it failed, or it was given up. */
        done : bool,
    }

    /**
     * Makes a pipe for a child's output: a named pipe's server end the caller reads with overlapped reads, and a client
     * end the child inherits.
     *
     * @param which A number that tells this pipe from the call's others, in its name.
     * @return read The server end, overlapped and not inherited; null on failure.
     * @return write The client end, inheritable, for the child; the caller closes it once the child has it. Null on
     *     failure.
     */
    make_pipe :: fn(which : u32) -> (read : rawptr, write : rawptr) {
        for attempt in 0..<PIPE_NAME_TRIES {
            name := strings.format(
                "\\\\.\\pipe\\hemera-deadline-%-%-%-%-%",
                GetCurrentProcessId(),
                GetCurrentThreadId(),
                GetTickCount64(),
                which,
                attempt
            )
                or_else ""
            if name.count == 0 {
                return null, null
            }
            wide_name :: os.wide(name)
            strings.free_string(name)
            defer os.free_wide(wide_name)
            if wide_name.count == 0 {
                return null, null
            }
            server :: CreateNamedPipeW(
                cast[rawptr](&wide_name[0]),
                PIPE_ACCESS_INBOUND | FILE_FLAG_OVERLAPPED | FILE_FLAG_FIRST_PIPE_INSTANCE,
                PIPE_BYTE_LOCAL,
                1,
                0,
                65536,
                0,
                null
            )
            if cast[u64](server) == os.INVALID_HANDLE {
                // The name is taken: try the next
                continue
            }
            client :: os.CreateFileW(cast[rawptr](&wide_name[0]), os.GENERIC_WRITE, 0, null, os.OPEN_EXISTING, 0, null)
            if cast[u64](client) == os.INVALID_HANDLE {
                _ = os.CloseHandle(server)
                return null, null
            }
            if os.SetHandleInformation(client, os.HANDLE_FLAG_INHERIT, os.HANDLE_FLAG_INHERIT) == 0 {
                _ = os.CloseHandle(server)
                _ = os.CloseHandle(client)
                return null, null
            }
            return server, client
        }
        return null, null
    }

    /**
     * Starts an overlapped read of up to PIPE_CHUNK bytes into reader.chunk, unless the pipe is done.
     *
     * @param reader A pipe not done and with no read pending; afterwards its read is pending, or it's done (its writers
     *     have all closed it, or it failed).
     */
    start_read :: fn(reader : ptr[mut PipeReader]) {
        reader.overlapped = Overlapped.{event = reader.event}
        read : u32 = 0
        started :: os.ReadFile(
            reader.handle,
            cast[rawptr](&reader.chunk[0]),
            PIPE_CHUNK,
            &read,
            cast[rawptr](&reader.overlapped)
        )
        // Finished at once or not, its event is set when it finishes, and finish_read takes it in
        if started != 0 || os.GetLastError() == ERROR_IO_PENDING {
            reader.pending = true
        }
        else {
            reader.done = true
        }
        return void
    }

    /**
     * Takes in a finished read (its event is set) and starts the next.
     *
     * @param reader A pipe whose read is pending and has finished.
     * @param buffer Where its bytes are added, grown with the context's allocator.
     */
    finish_read :: fn(reader : ptr[mut PipeReader], buffer : ptr[mut u8[..]]) {
        reader.pending = false
        read : u32 = 0
        if GetOverlappedResult(reader.handle, cast[rawptr](&reader.overlapped), &read, 0) == 0 {
            // ERROR_BROKEN_PIPE: its writers have all closed it
            reader.done = true
            return void
        }
        os.append_bytes(buffer, cast[rawptr](&reader.chunk[0]), cast[usize](read))
        start_read(reader)
        return void
    }

    /**
     * Gives up a pipe: cancels its pending read, if it has one, and waits for that to finish, keeping what it read.
     *
     * @param reader Any pipe; afterwards it's done, with no read pending.
     * @param buffer Where the cancelled read's bytes are added, if it had finished first.
     */
    give_up_read :: fn(reader : ptr[mut PipeReader], buffer : ptr[mut u8[..]]) {
        if reader.pending {
            _ = CancelIoEx(reader.handle, cast[rawptr](&reader.overlapped))
            read : u32 = 0
            if GetOverlappedResult(reader.handle, cast[rawptr](&reader.overlapped), &read, 1) != 0 {
                os.append_bytes(buffer, cast[rawptr](&reader.chunk[0]), cast[usize](read))
            }
            reader.pending = false
        }
        reader.done = true
        return void
    }

    /** Closes a reader's handles, those it has. */
    close_reader :: fn(reader : ptr[mut PipeReader]) {
        if reader.handle != null {
            _ = os.CloseHandle(reader.handle)
            reader.handle = null
        }
        if reader.event != null {
            _ = os.CloseHandle(reader.event)
            reader.event = null
        }
        return void
    }

    /**
     * run_with_deadline on Windows: std:os's system_run_process with the child in a Job object, its output through
     * overlapped named pipes, and one wait over the process, the pipes and the deadline.
     *
     * The child starts suspended, is put in a Job object that ends its processes when its handle closes, and is
     * resumed, so everything it starts is in the job. At the deadline TerminateJobObject ends them all; once the child
     * exits by itself, it ends what it left running. Then the pipes are read until they close, for at most
     * ENDING_GRACE_MS. Nothing is waited on once it's finished: the process once it's exited, a pipe once it's done.
     *
     * @return result Its exit code and output, the output allocated from the context's allocator and the caller's;
     *     empty on failure.
     * @return timed_out Whether it was stopped at the deadline.
     * @return error As system_run_process's, or FailedToStart when the pipes or Job object couldn't be made; null once
     *     it ran.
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

        output_reader : PipeReader
        error_reader : PipeReader
        defer close_reader(&output_reader)
        defer close_reader(&error_reader)
        output_reader.event = CreateEventW(null, 1, 0, null)
        error_reader.event = CreateEventW(null, 1, 0, null)
        if output_reader.event == null || error_reader.event == null {
            return empty, false, os.ProcessError.FailedToStart
        }
        output_read, output_write :: make_pipe(1)
        output_reader.handle = output_read
        if output_read == null {
            return empty, false, os.ProcessError.FailedToStart
        }
        error_read, error_write :: make_pipe(2)
        error_reader.handle = error_read
        if error_read == null {
            _ = os.CloseHandle(output_write)
            return empty, false, os.ProcessError.FailedToStart
        }

        job :: CreateJobObjectW(null, null)
        if job == null {
            _ = os.CloseHandle(output_write)
            _ = os.CloseHandle(error_write)
            return empty, false, os.ProcessError.FailedToStart
        }
        // Closing it, at the end or on a failure, ends whatever is still in it
        defer _ = os.CloseHandle(job)
        limits : JobExtendedLimits
        limits.basic.flags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
        limited :: SetInformationJobObject(
            job,
            JOB_OBJECT_EXTENDED_LIMIT_INFORMATION,
            cast[rawptr](&limits),
            cast[u32](size_of(JobExtendedLimits))
        )
        if limited == 0 {
            _ = os.CloseHandle(output_write)
            _ = os.CloseHandle(error_write)
            return empty, false, os.ProcessError.FailedToStart
        }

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
            os.CREATE_NO_WINDOW | CREATE_SUSPENDED,
            null,
            if directory.count > 0 { cast[rawptr](&directory[0]) } else { null },
            cast[rawptr](&startup),
            cast[rawptr](&information)
        )
        failure :: if started == 0 { os.GetLastError() } else { 0 }
        _ = os.CloseHandle(output_write)
        _ = os.CloseHandle(error_write)
        if started == 0 {
            // FILE_NOT_FOUND, PATH_NOT_FOUND
            not_found :: failure == 2 || failure == 3
            return empty, false, if not_found { os.ProcessError.NotFound } else { os.ProcessError.FailedToStart }
        }
        defer _ = os.CloseHandle(information.process)
        defer _ = os.CloseHandle(information.thread)
        if AssignProcessToJobObject(job, information.process) == 0 {
            _ = TerminateProcess(information.process, TIMED_OUT_EXIT_CODE)
            return empty, false, os.ProcessError.FailedToStart
        }
        _ = ResumeThread(information.thread)

        deadline :: GetTickCount64() + deadline_ms
        output : u8[..]
        error_output : u8[..]
        stopped := false
        exited := false
        ending := false
        give_up_at : u64 = 0
        start_read(&output_reader)
        start_read(&error_reader)
        loop {
            now :: GetTickCount64()
            if !ending && (exited || now >= deadline) {
                // The deadline, or the child's exit: end everything in the job, so the pipes close
                _ = TerminateJobObject(job, TIMED_OUT_EXIT_CODE)
                stopped = !exited
                ending = true
                give_up_at = now + ENDING_GRACE_MS
            }
            if ending && now >= give_up_at {
                break
            }
            // What's still to finish: the pipes' pending reads, and the child's exit
            handles : rawptr[3]
            count : u32 = 0
            if output_reader.pending {
                handles[count] = output_reader.event
                count += 1
            }
            if error_reader.pending {
                handles[count] = error_reader.event
                count += 1
            }
            if !exited {
                handles[count] = information.process
                count += 1
            }
            if count == 0 {
                break
            }
            until :: if ending { give_up_at } else { deadline }
            waited :: WaitForMultipleObjects(
                count,
                cast[rawptr](&handles[0]),
                0,
                cast[u32](min(until - now, 0xfffffffe))
            )
            if waited == WAIT_TIMEOUT {
                continue
            }
            if waited >= count {
                // WAIT_FAILED: end everything and give up what's left
                _ = TerminateJobObject(job, TIMED_OUT_EXIT_CODE)
                break
            }
            signaled :: handles[waited]
            if output_reader.pending && signaled == output_reader.event {
                finish_read(&output_reader, &output)
            }
            else if error_reader.pending && signaled == error_reader.event {
                finish_read(&error_reader, &error_output)
            }
            else {
                exited = true
            }
        }
        give_up_read(&output_reader, &output)
        give_up_read(&error_reader, &error_output)
        // Ended by the job if not by itself; the wait is bounded in case it outlives that
        _ = os.WaitForSingleObject(information.process, cast[u32](ENDING_GRACE_MS))
        code : u32 = 0
        _ = os.GetExitCodeProcess(information.process, &code)
        result := os.ProcessResult.{
            exit_code = cast[int](code),
            output = os.as_text(output),
            error_output = os.as_text(error_output),
        }
        return result, stopped, null
    }
}
