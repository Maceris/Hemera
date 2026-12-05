package runtime

import intrinsics from "base:intrinsics"

/*
 * What the runtime needs from macOS, through libSystem, which is the system's interface there: its system calls aren't
 * stable, so a program calls the C library's functions for them. Memory, output, the command line, ending the
 * process, clocks and random numbers; threads and waiting aren't here yet (wait.hsc's stand-ins).
 */
#if OS == .Mac && (TARGET_ARCH == .x86_64 || TARGET_ARCH == .arm64) {
    /** libSystem, which every macOS program links: the C library, its maths and threads, and the system's calls. */
    LIBSYSTEM :: #library("System")

    #if TARGET_ARCH == .arm64 {
        /** The size of a page in bytes, which mmap rounds sizes up to: 16 KiB on Apple silicon. */
        PAGE_SIZE : usize : 16384
    }
    #else {
        /** The size of a page in bytes, which mmap rounds sizes up to: 4 KiB on Intel Macs. */
        PAGE_SIZE : usize : 4096
    }

    /** mmap's protection for memory that can be read and written, not run: PROT_READ | PROT_WRITE. */
    PROT_READ_WRITE : i32 : 3
    /** mmap's flags for memory of the process's own, backed by no file: MAP_PRIVATE | MAP_ANON. */
    MAP_PRIVATE_ANONYMOUS : i32 : 0x1002
    /** errno for a call a signal interrupted before it did anything, which is tried again. */
    EINTR : i32 : 4

    /**
     * Map memory, mmap(2).
     *
     * @param address Where it should go, or null for anywhere.
     * @param size How many bytes, rounded up to whole pages; above 0.
     * @param protection PROT_ flags, like PROT_READ_WRITE.
     * @param flags MAP_ flags, like MAP_PRIVATE_ANONYMOUS.
     * @param descriptor The file mapped, or -1 for none.
     * @param offset Where in the file it starts, a multiple of PAGE_SIZE; 0 without one.
     * @return The mapping's first byte, page-aligned; or MAP_FAILED, all ones, with errno set.
     */
    mmap #foreign(LIBSYSTEM) : fn(
        address : rawptr,
        size : usize,
        protection : i32,
        flags : i32,
        descriptor : i32,
        offset : i64
    ) -> rawptr : ---

    /**
     * Unmap memory, munmap(2).
     *
     * @param address The first byte, page-aligned.
     * @param size How many bytes, rounded up to whole pages.
     * @return 0, or -1 with errno set.
     */
    munmap #foreign(LIBSYSTEM) : fn(address : rawptr, size : usize) -> i32 : ---

    /**
     * Write to a descriptor, write(2).
     *
     * @param descriptor Where: 1 for standard output, 2 for standard error.
     * @param bytes The first byte, read during the call.
     * @param count How many bytes.
     * @return How many were written, from 0 to count; or -1 with errno set.
     */
    write #foreign(LIBSYSTEM) : fn(descriptor : i32, bytes : rawptr, count : usize) -> i64 : ---

    /**
     * The calling thread's errno, libSystem's __error.
     *
     * @return Where the thread's errno is, valid as long as the thread is.
     */
    errno_location #foreign(LIBSYSTEM) #link_name("__error") : fn() -> ptr[i32] : ---

    /**
     * End the process at once, _exit(2): every thread, without running atexit handlers or flushing C's streams.
     *
     * @param code The exit status; the parent sees only its low 8 bits.
     */
    exit_now #foreign(LIBSYSTEM) #link_name("_exit") : fn(code : i32) #never_returns : ---

    /**
     * Read a clock, clock_gettime(3).
     *
     * @param clock Which: CLOCK_REALTIME or CLOCK_UPTIME_RAW.
     * @param time Where the time is stored.
     * @return 0, or -1 with errno set.
     */
    clock_gettime #foreign(LIBSYSTEM) : fn(clock : u32, time : ptr[mut TimeSpec]) -> i32 : ---

    /**
     * Fill bytes with random numbers from the kernel's generator, arc4random_buf(3), which never fails.
     *
     * @param bytes The first byte.
     * @param count How many bytes; 0 fills nothing.
     */
    arc4random_buf #foreign(LIBSYSTEM) : fn(bytes : rawptr, count : usize) : ---

    /**
     * Map pages of memory of the process's own, zeroed, readable and writable.
     *
     * @param size How many bytes, rounded up by the system to whole pages; above 0.
     * @return The memory's first byte, page-aligned, which the caller owns until it gives it to unmap_pages; or null if
     *     the system couldn't map it.
     */
    map_pages #no_context :: fn(size : usize) -> rawptr {
        result :: mmap(null, size, PROT_READ_WRITE, MAP_PRIVATE_ANONYMOUS, -1, 0)
        // MAP_FAILED
        if cast[uintptr](result) == ~cast[uintptr](0) {
            return null
        }
        return result
    }

    /**
     * Unmap pages map_pages gave, after which they mustn't be touched. A failure is ignored.
     *
     * @param address The first byte, as map_pages gave it.
     * @param size The size map_pages was asked for, or a part of it from address: what's unmapped is rounded up to
     *     whole pages.
     */
    unmap_pages #no_context :: fn(address : rawptr, size : usize) {
        _ = munmap(address, size)
    }

    /**
     * Write bytes to standard output (descriptor 1) or standard error (2).
     *
     * A write at a time until they're all written, a write interrupted by a signal (EINTR) being tried again; a write
     * that fails otherwise, or writes nothing, ends it there, silently, since there's nowhere left to report it.
     * Written directly, so text from C's stdio, which buffers, can come out after it.
     *
     * @param stream OUTPUT for standard output; anything else for standard error.
     * @param bytes The first byte, which only has to stay valid for the call.
     * @param count How many bytes; 0 writes nothing.
     */
    os_write #no_context :: fn(stream : OutputStream, bytes : rawptr, count : usize) {
        descriptor : i32 = 2
        if stream == OutputStream.OUTPUT {
            descriptor = 1
        }
        done : usize = 0
        loop {
            if done >= count {
                break
            }
            result :: write(descriptor, bytes + done, count - done)
            if result < 0 && errno_location()^ == EINTR {
                continue
            }
            if result <= 0 {
                return void
            }
            done += cast[usize](result)
        }
    }

    /**
     * Give the program's command line, argv from the entry, the program's name first.
     *
     * @param allocator Where the array of strings comes from; the strings themselves aren't copied.
     * @return The arguments, as strings viewing the system's copies, which last as long as the process; the array is
     *     the caller's, from allocator. An argument with no terminating 0 in its first ARGUMENT_TEXT_LIMIT bytes is
     *     empty. Empty if there are none, or if the array couldn't be allocated.
     */
    os_command_line_arguments :: fn(allocator : Allocator) -> string[] {
        empty : string[]
        state :: intrinsics.process_state()
        if state.argument_count == 0 || state.argument_pointers == null {
            return empty
        }
        arguments, error :: new_array(string, state.argument_count, allocator)
        if error != null {
            return empty
        }
        for &argument, index in arguments {
            argument^ = cstring_view(cast[ptr[rawptr]](state.argument_pointers + index * 8)^, ARGUMENT_TEXT_LIMIT)
                or_else ""
        }
        return arguments
    }

    /**
     * End the process at once, every thread of it, running nothing else: for a failed assertion.
     *
     * @param code The exit status; the parent sees only its low 8 bits.
     */
    os_exit_process #no_context :: fn(code : u32) #never_returns {
        exit_now(cast[i32](code))
    }

    /** The system's clocks, from clock_gettime: CLOCK_UPTIME_RAW, and CLOCK_REALTIME for the wall clock. */
    SYSTEM_CLOCK :: Clock.{data = null, monotonic = system_monotonic, wall = system_wall}

    /** clock_gettime's wall clock, which can jump when the system's time is set. */
    CLOCK_REALTIME : u32 : 0
    /**
     * clock_gettime's clock that only goes forward, from the system's boot, not counting time asleep, as Linux's
     * CLOCK_MONOTONIC doesn't.
     */
    CLOCK_UPTIME_RAW : u32 : 8

    /** A time as clock_gettime gives it, C's struct timespec. */
    TimeSpec :: struct {
        /** Whole seconds since the clock's start. */
        seconds : i64,
        /** Nanoseconds past seconds, from 0 to 999,999,999. */
        nanoseconds : i64,
    }

    /**
     * Read the monotonic clock, CLOCK_UPTIME_RAW.
     *
     * @param data Unused: the clock has no state.
     * @return Nanoseconds since the system's boot, not counting time asleep, which never go back; 0 if the clock
     *     couldn't be read, since a monotonic time can't report an error.
     */
    system_monotonic :: fn(data : mut rawptr) -> MonotonicTime {
        now : TimeSpec
        if clock_gettime(CLOCK_UPTIME_RAW, &now) != 0 {
            return 0
        }
        return cast[MonotonicTime](now.seconds * NANOSECONDS_PER_SECOND + now.nanoseconds)
    }

    /**
     * Read the wall clock, CLOCK_REALTIME.
     *
     * @param data Unused: the clock has no state.
     * @return The time since 1970-01-01T00:00:00Z, as the system has it set.
     * @error Unavailable The clock couldn't be read.
     */
    system_wall :: fn(data : mut rawptr) -> Result[Instant, ClockError] {
        now : TimeSpec
        if clock_gettime(CLOCK_REALTIME, &now) != 0 {
            return .Error(.Unavailable)
        }
        return .Ok(Instant.{now.seconds, cast[u32](now.nanoseconds)})
    }

    /** The system's random numbers, from arc4random_buf, which the kernel's generator seeds. */
    SYSTEM_RANDOM :: Random.{data = null, fill = system_random_fill}

    /**
     * Fill bytes with the system's random numbers, which are suitable for keys.
     *
     * @param data Unused: the generator has no state of the program's.
     * @param bytes What's filled, all of it; empty fills nothing.
     */
    system_random_fill :: fn(data : mut rawptr, bytes : mut u8[]) {
        arc4random_buf(cast[rawptr](bytes.data), bytes.count)
    }

    /**
     * What a hosted program's main starts with: memory from the system, the standard logger and
     * assertion handler, and the system's clock and random numbers.
     */
    HOSTED_CONTEXT :: Context.{
        allocator = PAGES_ALLOCATOR,
        logger = &STANDARD_LOGGER,
        log_level = .INFO,
        clock = &SYSTEM_CLOCK,
        random = &SYSTEM_RANDOM,
        assertion_handler = printing_assertion_handler,
        user_data = null,
        extensions = null,
    }
}
