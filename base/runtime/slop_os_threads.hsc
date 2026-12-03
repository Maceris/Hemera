package runtime

import intrinsics from "base:intrinsics"
import slop_os_abi from "base:slop_os_abi"

/*
 * Threads on SlopOS: each a kernel thread in the process's address space, on a stack of its own mapped from the startup
 * block's free range, with its carrier block in its Thread, and the program's budget paying for both. Its Hemera code
 * runs on that one stack (a Segmented stack's first segment isn't used yet, so it gets SLOP_OS_THREAD_STACK). Joining
 * waits for the kernel to say the thread ended, then gives its stack back.
 *
 * There's no wait on an address in the kernel yet, so wait_on_value spins once, as without an operating system.
 */
#if OS == .SlopOS && (TARGET_ARCH == .x86_64 || TARGET_ARCH == .arm64 || TARGET_ARCH == .riscv64) {
    /**
     * A thread's stack, in bytes, when it doesn't ask for a fixed one: a Segmented stack gets this much, since its
     * first segment isn't used yet.
     */
    SLOP_OS_THREAD_STACK : usize : 256 * 1024


    /** What a Thread has on SlopOS: set by os_thread_start, and given back by os_thread_join. */
    ThreadSpecificOS :: struct {
        /** The kernel thread's owning handle, which os_thread_join closes. */
        kernel_thread : u64,
        /** The lowest address of the stack the thread runs on, from map_pages. */
        stack_pages : rawptr,
        /** The stack's size in bytes, a whole number of pages. */
        stack_bytes : usize,
        /** The thread's carrier block's address, the word its thread pointer points at (register_carrier). */
        carrier_word : rawptr,
    }

    /**
     * Start a thread as a kernel thread of this process, on a stack mapped for it.
     *
     * A Fixed stack's size is rounded up to whole pages; a Segmented stack gets SLOP_OS_THREAD_STACK bytes. The stack
     * and the kernel thread are paid for from the program's budget.
     *
     * @param thread The thread to start, from thread_create, which has to stay where it is until it's joined, since
     *     the new thread runs on its carrier block.
     * @return True if it started; false if its stack couldn't be mapped or the kernel wouldn't make the thread, and
     *     then nothing is left mapped.
     */
    os_thread_start :: fn(thread #escaping : ptr[mut Thread]) -> bool {
        size := SLOP_OS_THREAD_STACK
        match thread.stack {
            case Fixed(bytes) => size = (bytes + PAGE_SIZE - 1) & ~(PAGE_SIZE - 1)
            case Segmented(_) => {}
        }
        stack :: map_pages(size)
        if stack == null {
            return false
        }
        thread.stack_pages = stack
        thread.stack_bytes = size
        handle :: slop_os_start_thread(
            cast[rawptr](slop_os_thread_entry),
            stack,
            size,
            cast[u64](cast[uintptr](thread))
        )
        if handle == 0 {
            unmap_pages(stack, size)
            return false
        }
        thread.kernel_thread = handle
        return true
    }

    /**
     * Wait for a thread to end, then close its kernel thread's handle and unmap its stack.
     *
     * @param thread A thread os_thread_start started, joined only once; the Thread itself is left for the caller to
     *     free.
     */
    os_thread_join :: fn(thread : ptr[mut Thread]) {
        slop_os_wait_for_thread(thread.kernel_thread)
        slop_os_call(slop_os_abi.CALL_HANDLE_CLOSE, thread.kernel_thread)
        unmap_pages(thread.stack_pages, thread.stack_bytes)
    }

    /**
     * Make a kernel thread of this process that starts at entry.
     *
     * The thread is paid for from the program's budget. Its stack pointer starts at the stack's top, rounded down to 16
     * bytes, as both architectures' calls want it.
     *
     * @param entry Where the thread starts: a function of the C calling convention taking one u64, which never returns
     *     but ends the thread with slop_os_abi.CALL_THREAD_EXIT.
     * @param stack The lowest address of the thread's stack, which the caller owns and has to keep mapped until the
     *     thread has ended.
     * @param size The stack's size in bytes.
     * @param argument What the thread is given in its first argument register.
     * @return The kernel thread's owning handle, which the caller closes, or 0 if the kernel wouldn't make it.
     */
    slop_os_start_thread #no_context :: fn(entry : rawptr, stack : rawptr, size : usize, argument : u64) -> u64 {
        startup :: cast[ptr[slop_os_abi.Startup]](intrinsics.process_state().startup_block)
        /*
         * The top, 16-byte aligned, as both architectures' calls want it; on x86-64, 8 bytes below, where a call's
         * return
         * address would be, as the entry is a function entered as if called: otherwise its frames are 8 bytes off, and
         * an
         * aligned store to one faults
         */
        aligned :: (cast[u64](cast[uintptr](stack)) + cast[u64](size)) & ~cast[u64](15)
        top :: if TARGET_ARCH == .x86_64 { aligned - 8 } else { aligned }
        made :: slop_os_call(
            slop_os_abi.CALL_THREAD_CREATE,
            cast[u64](startup.budget),
            cast[u64](startup.space),
            cast[u64](cast[uintptr](entry)),
            top,
            argument
        )
        return if made.tag == 0 { made.first } else { cast[u64](0) }
    }

    /**
     * Wait until a kernel thread has ended, on a port made for the wait and closed after it.
     *
     * If the port can't be made, it returns at once without waiting; if it can't be bound to the thread, it closes the
     * port and returns without waiting.
     *
     * @param handle A handle of the kernel thread, which stays open; the caller closes it.
     */
    slop_os_wait_for_thread #no_context :: fn(handle : u64) {
        startup :: cast[ptr[slop_os_abi.Startup]](intrinsics.process_state().startup_block)
        port :: slop_os_call(slop_os_abi.CALL_PORT_CREATE, cast[u64](startup.budget))
        if port.tag != 0 {
            return void
        }
        bound :: slop_os_call(
            slop_os_abi.CALL_PORT_BIND,
            port.first,
            0,
            handle,
            slop_os_abi.SIGNAL_TERMINATED,
            slop_os_abi.BIND_ONCE
        )
        if bound.tag == 0 {
            packets : u64[slop_os_abi.PACKET_WORDS]
            slop_os_call(
                slop_os_abi.CALL_PORT_WAIT,
                port.first,
                cast[u64](cast[uintptr](&packets[0])),
                1,
                slop_os_abi.NO_DEADLINE
            )
        }
        slop_os_call(slop_os_abi.CALL_HANDLE_CLOSE, port.first)
    }

    /**
     * Run a thread: load its carrier block, with its stack's limit, call its function with the context it was made
     * with, then end the kernel thread, since there's nothing to return to.
     *
     * @param argument The address of the thread's Thread, as os_thread_start gave it.
     */
    slop_os_thread_entry #calling_convention(.c) #no_context :: fn(argument : u64) #never_returns {
        thread :: cast[ptr[mut Thread]](cast[rawptr](cast[uintptr](argument)))
        intrinsics.set_carrier(&thread.carrier)
        thread.carrier.native_stack_limit = cast[rawptr](cast[u64](cast[uintptr](thread.stack_pages)) + STACK_RESERVE)
        thread.carrier.stack_limit = thread.carrier.native_stack_limit
        thread.carrier.segment_allocator = thread.starting_context.allocator
        thread.carrier_word = cast[rawptr](&thread.carrier)
        register_carrier(&thread.carrier_word)
        data : any
        match thread.data {
            case Some(given) => data = given
            case None => {}
        }
        push_context thread_context from thread.starting_context {
            thread.function(data)
        }
        // Its per-thread page given back, if it had one
        if thread.carrier.thread_page != null {
            slop_os_call(slop_os_abi.CALL_THREAD_SET_PAGE, 0, 0)
            unmap_pages(thread.carrier.thread_page, PAGE_SIZE)
        }
        slop_os_call(slop_os_abi.CALL_THREAD_EXIT)
        loop {
            intrinsics.trap()
        }
    }

    /**
     * Write the calling thread's per-thread page (the SlopOS repository's decisions/0041 and 0185): the fiber running
     * and the CPU budget it's bound to. The page is made the first time it's wanted: a page of memory of its own
     * (map_pages), given to the kernel with slop_os_abi.CALL_THREAD_SET_PAGE; if that fails, it isn't tried again on this
     * thread, and nothing is written.
     *
     * @param carrier The calling thread's carrier block, whose thread_page it is.
     * @param fiber The fiber running, its Fiber's address; 0 for none.
     * @param budget The CPU budget's handle; 0 for the process's own.
     * @return True if the page was written; false if there's none.
     */
    slop_os_note_fiber #no_context :: fn(carrier : ptr[mut CarrierBlock], fiber : u64, budget : u64) -> bool {
        if carrier.thread_page == null {
            // Only a thread with a fiber or a budget to note needs one
            if carrier.thread_page_failed
                || (fiber == 0 && budget == 0)
                || intrinsics.process_state().startup_block == null {
                return false
            }
            page :: map_pages(PAGE_SIZE)
            if page == null {
                carrier.thread_page_failed = true
                return false
            }
            handle :: cast[ptr[u64]](cast[rawptr](cast[u64](cast[uintptr](page)) - cast[u64](PAGE_SIZE)))^
            if slop_os_call(slop_os_abi.CALL_THREAD_SET_PAGE, handle, cast[u64](PAGE_SIZE)).tag != 0 {
                unmap_pages(page, PAGE_SIZE)
                carrier.thread_page_failed = true
                return false
            }
            carrier.thread_page = page
        }
        written :: cast[ptr[mut slop_os_abi.ThreadPage]](carrier.thread_page)
        intrinsics.volatile_store_u64(&written.fiber, fiber)
        intrinsics.volatile_store_u64(&written.budget, budget)
        return true
    }

    /**
     * Wait for a value to change: here, since the kernel has no wait on an address yet, spin once and return, as
     * without an operating system (wait.hsc), so callers loop the same either way.
     *
     * @param address The value to watch, which isn't read here.
     * @param expected The value it had when the caller decided to wait.
     */
    wait_on_value :: fn(address : ptr[u32], expected : u32) {
        deterministic_turn()
        intrinsics.spin_hint()
    }

    /**
     * Tell whether the process runs in the deterministic mode: whether it was given a grant "deterministic", looked
     * up the first time and remembered.
     *
     * @return True in the mode.
     */
    slop_os_deterministic #no_context :: fn() -> bool {
        state :: intrinsics.process_state()
        known :: intrinsics.atomic_load_u32_acquire(&state.deterministic)
        if known != 0 {
            return known == 2
        }
        found :: os_entry_grant("deterministic", "Memory", "", false) != 0
        intrinsics.atomic_store_u32_release(&state.deterministic, if found { 2 } else { 1 })
        return found
    }

    /**
     * Wake one thread waiting on a value: here nothing, since wait_on_value doesn't sleep.
     *
     * @param address The value waited on.
     */
    wake_one :: fn(address : ptr[u32]) {}

    /**
     * Wake every thread waiting on a value: here nothing, since wait_on_value doesn't sleep.
     *
     * @param address The value waited on.
     */
    wake_all :: fn(address : ptr[u32]) {}

    /**
     * Give the program's command line: none on SlopOS, where the kernel's is a grant, for those given it.
     *
     * @param allocator Unused, since nothing is allocated.
     * @return An empty array, always.
     */
    os_command_line_arguments :: fn(allocator : Allocator) -> string[] {
        empty : string[]
        return empty
    }
}
