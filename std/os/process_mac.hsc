package os

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"

/*
 * macOS's run_process, through libSystem: the child is forked, points its standard output and error at pipes, and
 * executes the program, looked for on the PATH like execvp. Whether that worked comes back on a third pipe that closes
 * when it does, so a program that isn't there is NotFound rather than an exit code. Everything the child needs is made
 * before it's forked, and the child calls only functions that are async-signal-safe, as a forked child of a threaded
 * process may.
 *
 * macOS has no pipe2, so each pipe's descriptors are marked close-on-exec with fcntl just after they're made: a
 * program another thread starts in between can inherit them.
 */
#if OS == .Mac && (TARGET_ARCH == .x86_64 || TARGET_ARCH == .arm64) {
    /**
     * Make a pipe, pipe(2).
     *
     * @param descriptors Where its reading end, then its writing end, go.
     * @return 0, or -1 with errno set.
     */
    c_pipe #foreign(LIBSYSTEM) #link_name("pipe") : fn(descriptors : ptr[mut i32]) -> i32 : ---
    /**
     * Fork the process, fork(2): the child is a copy of it with only the calling thread.
     *
     * @return The child's process ID in the parent; 0 in the child; or -1 with errno set, when no child was made.
     */
    c_fork #foreign(LIBSYSTEM) #link_name("fork") : fn() -> i32 : ---
    /**
     * Make a descriptor a copy of another, dup2(2), closing what it was first.
     *
     * @param from The descriptor copied, which stays open.
     * @param to The descriptor number it's copied to, which is inherited through execve.
     * @return to, or -1 with errno set.
     */
    c_dup2 #foreign(LIBSYSTEM) #link_name("dup2") : fn(from : i32, to : i32) -> i32 : ---
    /**
     * Run a program in place of the process, execve(2).
     *
     * @param path The program's path, with a 0 after it.
     * @param arguments Its arguments, null after the last.
     * @param environment Its environment, NAME=value entries, null after the last.
     * @return Only on failure: -1 with errno set.
     */
    c_execve #foreign(LIBSYSTEM) #link_name("execve") : fn(
        path : rawptr,
        arguments : rawptr,
        environment : rawptr
    ) -> i32 : ---
    /**
     * End the process at once, _exit(2), running nothing else.
     *
     * @param code The exit status.
     */
    c_exit #foreign(LIBSYSTEM) #link_name("_exit") : fn(code : i32) #never_returns : ---
    /**
     * Wait until one of some descriptors is ready, poll(2).
     *
     * @param descriptors The PollDescriptors, whose returned fields are filled in.
     * @param count How many there are.
     * @param timeout Milliseconds to wait at most, or -1 for as long as it takes.
     * @return How many are ready, or -1 with errno set: EINTR when a signal came first.
     */
    c_poll #foreign(LIBSYSTEM) #link_name("poll") : fn(
        descriptors : ptr[mut PollDescriptor],
        count : u32,
        timeout : i32
    ) -> i32 : ---
    /**
     * Wait for a child to end, waitpid(2).
     *
     * @param child The child's process ID.
     * @param status Where its wait status goes.
     * @param options 0 to wait however long it takes.
     * @return child, or -1 with errno set: EINTR when a signal came first.
     */
    c_waitpid #foreign(LIBSYSTEM) #link_name("waitpid") : fn(
        child : i32,
        status : ptr[mut i32],
        options : i32
    ) -> i32 : ---

    /** fcntl's command to set a descriptor's flags. */
    F_SETFD : i32 : 2
    /** The descriptor flag that closes it in a program execve starts. */
    FD_CLOEXEC : u64 : 1

    /**
     * Make a pipe whose descriptors aren't inherited by programs execve starts.
     *
     * @param descriptors Where its reading end, then its writing end, go: two i32s.
     * @return True once it's made; false if it couldn't be, and then nothing is left open.
     */
    make_pipe :: fn(descriptors : ptr[mut i32]) -> bool {
        if c_pipe(descriptors) != 0 {
            return false
        }
        writing :: cast[ptr[mut i32]](cast[rawptr](descriptors) + 4)
        _ = fcntl_call(descriptors^, F_SETFD, FD_CLOEXEC)
        _ = fcntl_call(writing^, F_SETFD, FD_CLOEXEC)
        return true
    }

    /**
     * Read what's in a pipe, with one read of up to 4096 bytes, into a buffer.
     *
     * @param descriptor The pipe's reading end, which stays open.
     * @param buffer Where the bytes are added, grown with the context's allocator.
     * @return True when the pipe is done: at its end, as when every writer has closed it, or broken, for any error
     *     but EINTR. False when more may come.
     */
    read_some :: fn(descriptor : i32, buffer : ptr[mut u8[..]]) -> bool {
        chunk : u8[4096]
        count :: c_read(descriptor, cast[rawptr](&chunk[0]), 4096)
        if count < 0 {
            return cast[u64](errno_location()^) != EINTR
        }
        if count == 0 {
            return true
        }
        append_bytes(buffer, cast[rawptr](&chunk[0]), cast[usize](count))
        return false
    }

    /**
     * Wait for a child to end, through any signal that interrupts the wait.
     *
     * @param child The child's process ID.
     * @return Its wait status; 0 if it couldn't be waited for.
     */
    wait_for :: fn(child : i32) -> i32 {
        status : i32 = 0
        loop {
            if c_waitpid(child, &status, 0) >= 0 || cast[u64](errno_location()^) != EINTR {
                return status
            }
        }
    }

    /**
     * Run a program, wait for it to end, and give back its exit code and what it wrote, as run_process does.
     *
     * The child shares the caller's standard input and environment. Its exit code is what waitpid gives: the code it
     * exited with, 0 to 255, or 128 plus the signal that killed it.
     *
     * @param program The program: a path if it holds a '/', tried as it is; otherwise a name, tried in each folder of
     *     the PATH in turn (an empty entry being the current folder), or in /usr/bin and then the current folder when
     *     the PATH isn't set. The first that execve can start is run.
     * @param arguments The arguments after the program's name, passed as they are.
     * @param working_directory The folder the child changes to before it starts the program, or null for the
     *     caller's current directory. One the child can't change to is ignored.
     * @param allocator Where the output and the error output are allocated from.
     * @return result The exit code and the output, owned by the caller and allocated from allocator; empty, owning
     *     nothing, on failure.
     * @return error NotFound when no path tried has anything at it; FailedToStart when the pipes or the child couldn't
     *     be made, or what was found couldn't be started, like a file that isn't executable; or null once the
     *     program ran, whatever its exit code.
     */
    system_run_process :: fn(
        program : string,
        arguments : string[],
        working_directory : string?,
        allocator : runtime.Allocator
    ) -> (result #unrestricted : ProcessResult, error : ProcessError?) {
        empty : ProcessResult
        made : u8[..][]
        defer {
            for bytes in made {
                runtime.free_array(bytes)
            }
            runtime.array_free(&made)
        }
        // The arguments, the program's name first, and a null after them
        argument_pointers : rawptr[..]
        defer runtime.array_free(&argument_pointers)
        runtime.array_add(&argument_pointers, c_copy(&made, program))
        for argument in arguments {
            runtime.array_add(&argument_pointers, c_copy(&made, argument))
        }
        runtime.array_add(&argument_pointers, null)
        candidates : rawptr[..]
        defer runtime.array_free(&candidates)
        program_candidates(&made, &candidates, program)
        directory : rawptr = null
        match working_directory {
            case Some(path) => directory = c_copy(&made, path)
            case None => {}
        }
        environment :: intrinsics.process_state().environment_pointers

        pipes : i32[6]
        if !make_pipe(&pipes[0]) {
            return empty, ProcessError.FailedToStart
        }
        if !make_pipe(&pipes[2]) {
            _ = c_close(pipes[0])
            _ = c_close(pipes[1])
            return empty, ProcessError.FailedToStart
        }
        if !make_pipe(&pipes[4]) {
            for index in 0..<4 {
                _ = c_close(pipes[index])
            }
            return empty, ProcessError.FailedToStart
        }
        child :: c_fork()
        if child < 0 {
            for descriptor in pipes {
                _ = c_close(descriptor)
            }
            return empty, ProcessError.FailedToStart
        }
        if child == 0 {
            // The child: async-signal-safe calls only, then the program, or why it couldn't start on the third pipe
            _ = c_dup2(pipes[1], 1)
            _ = c_dup2(pipes[3], 2)
            if directory != null {
                _ = c_chdir(directory)
            }
            reason : u64 = ENOENT
            for candidate in candidates {
                _ = c_execve(candidate, cast[rawptr](argument_pointers.data), environment)
                errno :: cast[u64](errno_location()^)
                if errno != ENOENT {
                    reason = errno
                }
            }
            _ = c_write(pipes[5], cast[rawptr](&reason), 8)
            c_exit(127)
        }
        // The parent keeps the reading ends
        _ = c_close(pipes[1])
        _ = c_close(pipes[3])
        _ = c_close(pipes[5])
        reason : u64 = 0
        reported :: c_read(pipes[4], cast[rawptr](&reason), 8)
        _ = c_close(pipes[4])
        if reported == 8 {
            _ = wait_for(child)
            _ = c_close(pipes[0])
            _ = c_close(pipes[2])
            return empty, if reason == ENOENT { ProcessError.NotFound } else { ProcessError.FailedToStart }
        }

        output : u8[..]
        error_output : u8[..]
        push_context with_allocator (allocator = allocator) {
            watched : PollDescriptor[2]
            watched[0] = PollDescriptor.{descriptor = pipes[0], events = POLLIN, returned = 0}
            watched[1] = PollDescriptor.{descriptor = pipes[2], events = POLLIN, returned = 0}
            loop {
                if watched[0].descriptor < 0 && watched[1].descriptor < 0 {
                    break
                }
                ready :: c_poll(&watched[0], 2, -1)
                if ready < 0 {
                    if cast[u64](errno_location()^) == EINTR {
                        continue
                    }
                    break
                }
                if watched[0].descriptor >= 0 && watched[0].returned != 0 && read_some(watched[0].descriptor, &output) {
                    watched[0].descriptor = -1
                }
                if watched[1].descriptor >= 0
                    && watched[1].returned != 0
                    && read_some(watched[1].descriptor, &error_output) {
                    watched[1].descriptor = -1
                }
            }
        }
        _ = c_close(pipes[0])
        _ = c_close(pipes[2])
        status :: wait_for(child)
        result := ProcessResult.{
            exit_code = exit_code_of(status),
            output = as_text(output),
            error_output = as_text(error_output),
        }
        return result, null
    }
}
