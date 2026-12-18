package runtime

import intrinsics from "base:intrinsics"

/*
 * What the runtime needs from macOS, through libSystem, which is the system's interface there: its system calls aren't
 * stable, so a program calls the C library's functions for them. Memory, output, the command line, ending the
 * process, clocks, random numbers, threads and waiting.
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
    mmap #foreign(LIBSYSTEM) #writes_nothing : fn(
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
    munmap #foreign(LIBSYSTEM) #writes_nothing : fn(address : rawptr, size : usize) -> i32 : ---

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
     * Each thread's own stack, in bytes, which the runtime maps rather than pthreads, so it knows the stack's bounds.
     * Every thread gets this much, whatever its Thread's stack asks for.
     */
    THREAD_STACK_SIZE : usize : 1048576
    /** Room in bytes left below stack_limit on a thread's own stack, for code that runs where Hemera's doesn't. */
    NATIVE_STACK_RESERVE :: 65536

    /** What a Thread has on macOS: set by os_thread_start, and given back by os_thread_join. */
    ThreadSpecificOS :: struct {
        /** The lowest address of its own stack, THREAD_STACK_SIZE bytes from map_pages. */
        stack_memory : rawptr,
        /**
         * Its alternate signal stack, SIGNAL_STACK_SIZE bytes from map_pages, which faults are reported on; null
         * without one.
         */
        signal_stack : rawptr,
        /** The thread's pthread_t, which pthread_join takes. */
        pthread : u64,
    }

    /** Room for a pthread_attr_t, which is 64 bytes on macOS. */
    PthreadAttributes :: struct #align(16) {
        /** The pthread_attr_t's bytes, only libSystem reads. */
        bytes : u8[64],
    }

    /**
     * Set up a pthread_attr_t with the defaults.
     *
     * @param attributes A PthreadAttributes to set up, which pthread_attr_destroy takes when it's done with.
     * @return 0, or an errno.
     */
    pthread_attr_init #foreign(LIBSYSTEM) : fn(attributes : rawptr) -> i32 : ---
    /**
     * Set the stack a pthread_attr_t's thread runs on, which the caller owns.
     *
     * @param attributes A PthreadAttributes pthread_attr_init set up.
     * @param stack The stack's lowest address, page-aligned, which has to stay mapped until the thread is joined.
     * @param size The stack's size in bytes, a multiple of PAGE_SIZE.
     * @return 0, or an errno.
     */
    pthread_attr_setstack #foreign(LIBSYSTEM) : fn(attributes : rawptr, stack : rawptr, size : usize) -> i32 : ---
    /**
     * Give back what pthread_attr_init set up; the threads made with it aren't affected.
     *
     * @param attributes A PthreadAttributes pthread_attr_init set up.
     * @return 0, or an errno.
     */
    pthread_attr_destroy #foreign(LIBSYSTEM) : fn(attributes : rawptr) -> i32 : ---
    /**
     * Start a thread, calling start(argument) on it.
     *
     * @param thread Where its pthread_t is stored.
     * @param attributes A PthreadAttributes, or null for the defaults.
     * @param start Where the thread starts: a function of the C calling convention taking a pointer and returning one.
     * @param argument What start is given.
     * @return 0 if it started, or an errno.
     */
    pthread_create #foreign(LIBSYSTEM) : fn(
        thread : ptr[mut u64],
        attributes : rawptr,
        start : rawptr,
        argument : rawptr
    ) -> i32 : ---
    /**
     * Wait for a thread pthread_create started to end, then give back its pthreads state.
     *
     * @param thread Its pthread_t, joined only once.
     * @param result Where what its start returned is stored, or null not to.
     * @return 0, or an errno.
     */
    pthread_join #foreign(LIBSYSTEM) : fn(thread : u64, result : rawptr) -> i32 : ---

    /**
     * Sleep while the value at an address is the one expected, os_sync_wait_on_address (macOS 14.4).
     *
     * @param address The value, aligned to its size.
     * @param value The value expected.
     * @param size The value's size in bytes: 4 or 8.
     * @param flags OS_SYNC_WAIT_ON_ADDRESS_NONE for a value only this process's threads wait on.
     * @return How many threads still wait on the address once woken, or -1 with errno set: EINTR, or EFAULT.
     */
    os_sync_wait_on_address #foreign(LIBSYSTEM) : fn(
        address : rawptr,
        value : u64,
        size : usize,
        flags : u32
    ) -> i32 : ---
    /**
     * Wake one thread sleeping on an address with os_sync_wait_on_address.
     *
     * @param address The value waited on.
     * @param size Its size in bytes, as the waiters gave it.
     * @param flags OS_SYNC_WAKE_BY_ADDRESS_NONE, to match OS_SYNC_WAIT_ON_ADDRESS_NONE.
     * @return 0, or -1 with errno set: ENOENT if nothing waited.
     */
    os_sync_wake_by_address_any #foreign(LIBSYSTEM) : fn(address : rawptr, size : usize, flags : u32) -> i32 : ---
    /**
     * Wake every thread sleeping on an address with os_sync_wait_on_address.
     *
     * @param address The value waited on.
     * @param size Its size in bytes, as the waiters gave it.
     * @param flags OS_SYNC_WAKE_BY_ADDRESS_NONE, to match OS_SYNC_WAIT_ON_ADDRESS_NONE.
     * @return 0, or -1 with errno set: ENOENT if nothing waited.
     */
    os_sync_wake_by_address_all #foreign(LIBSYSTEM) : fn(address : rawptr, size : usize, flags : u32) -> i32 : ---

    /** os_sync_wait_on_address's and the wakes' flags for a value only this process's threads wait on. */
    OS_SYNC_PRIVATE : u32 : 0

    /**
     * Store a thread's carrier block in its thread-local storage, where callbacks from foreign code find it
     * (callback_carrier).
     *
     * @param carrier The calling thread's carrier block, which has to last as long as the thread.
     */
    register_carrier #no_context :: fn(carrier : ptr[mut CarrierBlock]) {
        intrinsics.set_thread_carrier(carrier)
    }

    /**
     * Make a carrier block for a thread a callback from foreign code found none on: a thread Hemera didn't start.
     *
     * The block comes from the runtime's heap, zeroed, and is kept for the rest of the thread's life, registered so
     * later callbacks on the thread find it; segments come from PAGES_ALLOCATOR. Its stack's bounds aren't known, so it
     * has no limit. Callback shims call this with a temporary one loaded, counting a foreign call. Without the memory,
     * the program stops with a trap.
     *
     * @return The new carrier block, which the thread keeps; never null.
     */
    callback_carrier #no_context :: fn() -> ptr[mut CarrierBlock] {
        memory :: heap_allocate(size_of(CarrierBlock), align_of(CarrierBlock))
        if memory == null {
            intrinsics.trap()
        }
        carrier :: cast[ptr[mut CarrierBlock]](memory)
        carrier.segment_allocator = PAGES_ALLOCATOR
        register_carrier(carrier)
        return carrier
    }

    /**
     * Run a thread, on its new stack: load its carrier block first, since every prologue reads it, with its stack's
     * limit, then call its function with the context it was created with, and give pthreads back its carrier register.
     *
     * @param parameter The thread's Thread, as os_thread_start gave it.
     * @return Null, which pthread_join is never asked for.
     */
    mac_thread_entry #calling_convention(.c) #no_context :: fn(parameter : rawptr) -> rawptr {
        // pthreads' value of the carrier register, to give back
        callers :: intrinsics.carrier()
        thread :: cast[ptr[mut Thread]](parameter)
        intrinsics.set_carrier(&thread.carrier)
        register_carrier(&thread.carrier)
        thread.carrier.native_stack_limit = cast[rawptr](cast[usize](thread.stack_memory) + NATIVE_STACK_RESERVE)
        use_signal_stack(thread.signal_stack)
        thread.carrier.stack_limit = thread.carrier.native_stack_limit
        thread.carrier.segment_allocator = thread.starting_context.allocator
        data : any
        match thread.data {
            case Some(given) => data = given
            case None => {}
        }
        push_context thread_context from thread.starting_context {
            thread.function(data)
        }
        intrinsics.set_carrier(callers)
        return null
    }

    /**
     * Start a thread through pthreads, on a stack of THREAD_STACK_SIZE bytes mapped for it.
     *
     * Its Thread's stack choice isn't looked at; every thread gets the same stack.
     *
     * @param thread The thread to start, from thread_create, which has to stay where it is until it's joined, since
     *     the new thread runs on its carrier block.
     * @return True if it started; false if its stack couldn't be mapped or the thread wasn't made, and then nothing
     *     is left mapped.
     */
    os_thread_start :: fn(thread #escaping : ptr[mut Thread]) -> bool {
        stack :: map_pages(THREAD_STACK_SIZE)
        if stack == null {
            return false
        }
        thread.stack_memory = stack
        thread.signal_stack = map_pages(SIGNAL_STACK_SIZE)
        attributes : PthreadAttributes
        _ = pthread_attr_init(cast[rawptr](&attributes))
        _ = pthread_attr_setstack(cast[rawptr](&attributes), stack, THREAD_STACK_SIZE)
        created :: pthread_create(
            &thread.pthread,
            cast[rawptr](&attributes),
            cast[rawptr](mac_thread_entry),
            cast[rawptr](thread)
        )
        _ = pthread_attr_destroy(cast[rawptr](&attributes))
        if created != 0 {
            free_thread_stacks(thread)
            return false
        }
        return true
    }

    /**
     * Unmap a thread's own stack and its alternate signal stack, once it has ended or never started.
     *
     * @param thread The thread, whose stack_memory os_thread_start mapped; its signal_stack may be null.
     */
    free_thread_stacks #no_context :: fn(thread : ptr[mut Thread]) {
        unmap_pages(thread.stack_memory, THREAD_STACK_SIZE)
        if thread.signal_stack != null {
            unmap_pages(thread.signal_stack, SIGNAL_STACK_SIZE)
            thread.signal_stack = null
        }
    }

    /**
     * Wait for a thread to end, through pthread_join, then unmap its stack.
     *
     * @param thread A thread os_thread_start started, joined only once; the Thread itself is left for the caller to
     *     free.
     */
    os_thread_join :: fn(thread : ptr[mut Thread]) {
        _ = pthread_join(thread.pthread, null)
        free_thread_stacks(thread)
    }

    /**
     * Sleep until a value isn't the one expected, or spuriously (wait.hsc), with os_sync_wait_on_address.
     *
     * Returns at once if the value already differs. Callers loop, checking the value, since a wake can come without a
     * change, or from a signal.
     *
     * @param address The value to wait on, shared only among this process's threads.
     * @param expected The value it had when the caller decided to wait.
     */
    wait_on_value :: fn(address : ptr[u32], expected : u32) {
        _ = os_sync_wait_on_address(cast[rawptr](address), cast[u64](expected), 4, OS_SYNC_PRIVATE)
    }

    /**
     * Wake one thread waiting on a value with wait_on_value, if any is.
     *
     * @param address The value waited on.
     */
    wake_one :: fn(address : ptr[u32]) {
        _ = os_sync_wake_by_address_any(cast[rawptr](address), 4, OS_SYNC_PRIVATE)
    }

    /**
     * Wake every thread waiting on a value with wait_on_value.
     *
     * @param address The value waited on.
     */
    wake_all :: fn(address : ptr[u32]) {
        _ = os_sync_wake_by_address_all(cast[rawptr](address), 4, OS_SYNC_PRIVATE)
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
