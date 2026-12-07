package runtime

import intrinsics from "base:intrinsics"

/*
 * Reporting hardware faults: an access to memory that isn't there, an illegal instruction, a division the CPU refuses.
 * The program would otherwise end with only the system's code for it. A handler installed before main
 * (os_prepare_carrier) writes what the fault was and the stack that led there to standard error, as a failed assertion
 * does, then lets the fault end the process as it would have, with the same exit code or signal, so debuggers and
 * crash reporters see it unchanged.
 *
 *     fault: access violation reading address 0x0
 *         0x1a2b  app.parse+0x4b
 *         0x1c05  app.main+0x35
 *         (hemera --symbolize=app.exe 0x1a2b 0x1c05 for files and lines)
 *
 * The first address is the faulting instruction; the rest are return addresses, found by following frame pointers from
 * the fault's (docs/calling_convention.md, Walking the Stack). Only the first fault is reported, as the process ends
 * with it. On Windows on x86-64, Linux on x86-64, AArch64 and RISC-V, and macOS.
 */

/** The most addresses a fault's report lists. */
FAULT_FRAMES :: 32

/**
 * Write a fault's report to standard error: a line saying what it was, then its stack.
 *
 * Nothing is written when another fault is already being reported (ProcessState.faulting). Everything it calls takes
 * no context, as it runs where the fault happened, whatever was running.
 *
 * @param what What happened, like "integer division by zero" or "access violation".
 * @param access How memory was touched, like "reading", written between what and the address; empty for none.
 * @param has_address Whether the fault concerns a memory address, written as "address 0x...".
 * @param address The memory address the fault concerns, when has_address.
 * @param pc The faulting instruction's address.
 * @param frame The frame pointer when it happened, from which the return addresses are followed; null for none.
 */
report_fault #no_context :: fn(
    what : string,
    access : string,
    has_address : bool,
    address : u64,
    pc : rawptr,
    frame : rawptr
) {
    state :: intrinsics.process_state()
    _, first :: intrinsics.interlocked_compare_exchange_u32_acquire(&state.faulting, 1, 0)
    if !first {
        return void
    }
    buffer := output_buffer(.ERROR)
    output_text(&buffer, "fault: ")
    output_text(&buffer, what)
    if access.count > 0 {
        output_byte(&buffer, cast[u8](' '))
        output_text(&buffer, access)
    }
    if has_address {
        output_text(&buffer, " address ")
        output_address(&buffer, address)
    }
    output_byte(&buffer, cast[u8]('\n'))
    addresses : rawptr[FAULT_FRAMES]
    count :: fault_stack(addresses, pc, frame)
    program := "<program>"
    // The arguments only if they're already there: working them out would allocate
    if intrinsics.atomic_load_u32_acquire(&state.arguments_state) == 2 && state.arguments.count > 0 {
        program = state.arguments[0]
    }
    output_stack_trace(&buffer, addresses, count, true, program)
    output_flush(&buffer)
}

/**
 * Find a fault's stack: the faulting instruction, then each caller's return address, following saved frame pointers.
 *
 * The walk stops at the program's entry, whose saved frame pointer is null and whose return address isn't recorded, as
 * capture_stack_trace's walk doesn't; at a frame pointer that isn't 8-byte aligned or doesn't move outward, which a
 * frame not keeping the chain (like foreign code's) can leave; or when addresses is full. It reads the memory frame
 * pointers point at, so a broken chain can fault again; that ends the process, which was ending anyway.
 *
 * @param addresses Where the addresses go, innermost first.
 * @param pc The faulting instruction's address, written first.
 * @param frame The frame pointer when the fault happened; null for only the instruction.
 * @return How many addresses were written, at least 1 when addresses isn't empty.
 */
fault_stack #no_context :: fn(addresses : mut rawptr[], pc : rawptr, frame : rawptr) -> usize {
    if addresses.count == 0 {
        return 0
    }
    // An address, not a pointer to anything the walk keeps
    addresses[0] = cast[rawptr](cast[usize](pc))
    count : usize = 1
    at := cast[usize](frame)
    loop {
        if count >= addresses.count || at == 0 || at & 7 != 0 {
            break
        }
        /*
         * [frame] is the caller's frame pointer, [frame + 8] the return address into the caller; on RISC-V, where s0
         * points past the frame record, [s0 - 16] and [s0 - 8] (docs/calling_convention.md, Walking the Stack)
         */
        record := at
        #if TARGET_ARCH == .riscv64 {
            if at < 16 {
                break
            }
            record = at - 16
        }
        next :: cast[ptr[usize]](cast[rawptr](record))^
        // The entry's frame, whose saved frame pointer the entry made null: its return address leads out of the program
        if next == 0 {
            break
        }
        back :: cast[ptr[usize]](cast[rawptr](record + 8))^
        if back == 0 {
            break
        }
        addresses[count] = cast[rawptr](back)
        count += 1
        if next <= at {
            break
        }
        at = next
    }
    return count
}

#if OS == .Windows && TARGET_ARCH == .x86_64 {
    /**
     * Add a function Windows calls for every exception the process raises, before the handlers of the frames it's
     * raised in. It's kept for the rest of the process.
     *
     * @param first Nonzero to be called before the vectored handlers already added, 0 after them.
     * @param handler The function, taking an ExceptionPointers and giving EXCEPTION_CONTINUE_SEARCH or another verdict.
     * @return A handle to remove it with, or null if it couldn't be added.
     */
    AddVectoredExceptionHandler #foreign(KERNEL32) : fn(first : u32, handler : rawptr) -> rawptr : ---

    /** What an exception handler is given: the exception, and the thread's registers when it was raised. */
    ExceptionPointers :: struct {
        /** What was raised. */
        record : ptr[ExceptionRecord],
        /** A CONTEXT, the x64 registers, read at FAULT_CONTEXT_RIP and FAULT_CONTEXT_RBP. */
        context : rawptr,
    }

    /** An exception, as Windows describes one: EXCEPTION_RECORD. */
    ExceptionRecord :: struct {
        /** What it is, an NTSTATUS like 0xC0000005 for an access violation. */
        code : u32,
        /** Whether it can be continued from, and how it's being dispatched. */
        flags : u32,
        /** An exception raised while handling this one, or null. */
        nested : rawptr,
        /** The instruction it was raised at. */
        address : rawptr,
        /** How many of information mean something, 0 to 15. */
        information_count : u32,
        /** More about it, per code: for an access violation, how memory was touched, then the address. */
        information : u64[15],
    }

    /** Where a CONTEXT, x64's, holds the instruction pointer. */
    FAULT_CONTEXT_RIP :: 0xf8
    /** Where a CONTEXT, x64's, holds the frame pointer. */
    FAULT_CONTEXT_RBP :: 0xa0
    /** A vectored handler's verdict that leaves the exception to the next handler, and in the end to Windows. */
    EXCEPTION_CONTINUE_SEARCH : i32 : 0

    /**
     * Install the fault handler, before main, on the main thread (the entry calls this with its carrier block).
     *
     * @param carrier The main thread's carrier block; unused here.
     */
    os_prepare_carrier #no_context :: fn(carrier : ptr[mut CarrierBlock]) {
        AddVectoredExceptionHandler(1, cast[rawptr](windows_fault_handler))
    }

    /**
     * Report a hardware fault in the program's own code (report_fault), then leave it to Windows to end the process as
     * it would have.
     *
     * Only faults whose instruction is in the program's image are reported: an exception in a DLL may be one its code
     * handles itself, with __try, and so is one that isn't a fault, like a breakpoint or a C++ exception.
     *
     * It takes a context so the compiler gives it a callback's shim (docs/calling_convention.md): Windows calls it with
     * the carrier register as system code left it, and the shim loads the thread's own carrier block, which the foreign
     * calls writing the report need, and puts the register back before returning to Windows.
     *
     * @param pointers The exception and the registers, from Windows.
     * @return EXCEPTION_CONTINUE_SEARCH, always.
     */
    windows_fault_handler #calling_convention(.c) :: fn(pointers : ptr[ExceptionPointers]) -> i32 {
        record :: pointers.record
        if !in_image(record.address) {
            return EXCEPTION_CONTINUE_SEARCH
        }
        what := ""
        access := ""
        has_address := false
        address : u64 = 0
        switch record.code {
            case 0xc0000005:
                what = "access violation"
                has_address = record.information_count >= 2
                address = record.information[1]
                access = "reading"
                if record.information[0] == 1 {
                    access = "writing"
                }
                if record.information[0] == 8 {
                    access = "executing"
                }
            case 0xc0000006:
                what = "page that couldn't be read in at"
                has_address = record.information_count >= 2
                address = record.information[1]
            case 0xc000001d: what = "illegal instruction"
            case 0xc0000094: what = "integer division by zero"
            case 0xc0000095: what = "integer overflow"
            case 0xc0000096: what = "privileged instruction"
            case 0xc00000fd: what = "stack overflow"
            case 0x80000002: what = "misaligned data"
            case _: return EXCEPTION_CONTINUE_SEARCH
        }
        registers :: cast[usize](pointers.context)
        frame :: cast[ptr[rawptr]](cast[rawptr](registers + FAULT_CONTEXT_RBP))^
        report_fault(what, access, has_address, address, record.address, frame)
        return EXCEPTION_CONTINUE_SEARCH
    }
}

#if OS == .Linux && (TARGET_ARCH == .x86_64 || TARGET_ARCH == .arm64 || TARGET_ARCH == .riscv64) {
    /**
     * SA_SIGINFO, SA_ONSTACK, SA_RESETHAND and SA_NODEFER: given a siginfo and the registers, on the alternate stack,
     * once.
     */
    FAULT_SIGNAL_BASE_FLAGS : u64 : 0x4 | 0x08000000 | 0x80000000 | 0x40000000
    /** The bytes of each thread's alternate signal stack, which fault handlers run on. */
    SIGNAL_STACK_SIZE : usize : 65536

    #if TARGET_ARCH == .x86_64 {
        /** rt_sigaction's number: set what a signal does. */
        SYS_RT_SIGACTION : u64 : 13
        /** sigaltstack's number: set the stack the calling thread's signal handlers run on. */
        SYS_SIGALTSTACK : u64 : 131
        /** getpid's number. */
        SYS_GETPID : u64 : 39
        /** gettid's number. */
        SYS_GETTID : u64 : 186
        /** tgkill's number: send a signal to one thread. */
        SYS_TGKILL : u64 : 234

        /** The handler's flags, with SA_RESTORER, which x86-64 requires. */
        FAULT_SIGNAL_FLAGS : u64 : FAULT_SIGNAL_BASE_FLAGS | 0x04000000
        /** Where a ucontext_t holds the instruction pointer: uc_mcontext, at 40, then rip, the 17th register. */
        FAULT_UCONTEXT_PC :: 168
        /** Where a ucontext_t holds the frame pointer: uc_mcontext, at 40, then rbp, the 11th register. */
        FAULT_UCONTEXT_FRAME :: 120

        /** The kernel's struct sigaction, for rt_sigaction. */
        KernelSignalAction :: struct {
            /** The handler, or 0 for the signal's default. */
            handler : u64,
            /** SA_ flags. */
            flags : u64,
            /** What the handler returns to, which x86-64 requires; linux_fault_handler never returns. */
            restorer : u64,
            /** Signals blocked while the handler runs. */
            mask : u64,
        }
    }
    #else {
        // SPEC: the generic system call table, include/uapi/asm-generic/unistd.h, which AArch64 and RISC-V use
        /** rt_sigaction's number: set what a signal does. */
        SYS_RT_SIGACTION : u64 : 134
        /** sigaltstack's number: set the stack the calling thread's signal handlers run on. */
        SYS_SIGALTSTACK : u64 : 132
        /** getpid's number. */
        SYS_GETPID : u64 : 172
        /** gettid's number. */
        SYS_GETTID : u64 : 178
        /** tgkill's number: send a signal to one thread. */
        SYS_TGKILL : u64 : 131

        /** The handler's flags: no SA_RESTORER, as the kernel returns through its own trampoline, which isn't used. */
        FAULT_SIGNAL_FLAGS : u64 : FAULT_SIGNAL_BASE_FLAGS

        /*
         * SPEC: arch/arm64/include/uapi/asm/ucontext.h and arch/riscv/include/uapi/asm/ucontext.h: uc_flags, uc_link,
         * a 24-byte stack_t, an 8-byte sigset_t and 120 bytes reserved for a larger one, then uc_mcontext, aligned to
         * 16, at 176.
         */
        #if TARGET_ARCH == .arm64 {
            /** Where a ucontext_t holds the pc: struct sigcontext's fault_address, x0 to x30 and sp come first. */
            FAULT_UCONTEXT_PC :: 176 + 8 + 31 * 8 + 8
            /** Where a ucontext_t holds the frame pointer, x29. */
            FAULT_UCONTEXT_FRAME :: 176 + 8 + 29 * 8

            /** The kernel's struct sigaction, for rt_sigaction: AArch64 has SA_RESTORER, so a restorer field. */
            KernelSignalAction :: struct {
                /** The handler, or 0 for the signal's default. */
                handler : u64,
                /** SA_ flags. */
                flags : u64,
                /** What the handler returns to without the vDSO's; 0, as linux_fault_handler never returns. */
                restorer : u64,
                /** Signals blocked while the handler runs. */
                mask : u64,
            }
        }
        #else {
            /** Where a ucontext_t holds the pc, the first of struct user_regs_struct's words. */
            FAULT_UCONTEXT_PC :: 176
            /** Where a ucontext_t holds the frame pointer, s0, which is x8: pc, then x1 onward. */
            FAULT_UCONTEXT_FRAME :: 176 + 8 * 8

            /** The kernel's struct sigaction, for rt_sigaction: RISC-V has no SA_RESTORER, nor its field. */
            KernelSignalAction :: struct {
                /** The handler, or 0 for the signal's default. */
                handler : u64,
                /** SA_ flags. */
                flags : u64,
                /** Signals blocked while the handler runs. */
                mask : u64,
            }
        }
    }

    /** A thread's alternate signal stack, stack_t, for sigaltstack, its address as a number. */
    SignalStack :: struct {
        /** Its lowest address. */
        base : u64,
        /** SS_ flags; 0 to use it. */
        flags : i32,
        /** Its size in bytes. */
        size : usize,
    }

    /** The start of a siginfo_t: the signal, the error, the reason, and for a fault, the address. */
    SignalInformation :: struct {
        /** The signal's number. */
        signal : i32,
        /** An errno, usually 0. */
        error : i32,
        /** Why it was sent, like SEGV_MAPERR (1) for an address that isn't mapped. */
        code : i32,
        /** For SIGSEGV, SIGBUS, SIGILL and SIGFPE, the address involved, at 16. */
        address : u64,
    }

    /**
     * Install the fault handler for SIGSEGV, SIGBUS, SIGFPE, SIGILL and SIGTRAP, and the main thread's alternate signal
     * stack, before main (the entry calls this with its carrier block).
     *
     * @param carrier The main thread's carrier block; unused here.
     */
    os_prepare_carrier #no_context :: fn(carrier : ptr[mut CarrierBlock]) {
        use_signal_stack(map_pages(SIGNAL_STACK_SIZE))
        action := KernelSignalAction.{
            handler = cast[u64](cast[rawptr](linux_fault_handler)),
            flags = FAULT_SIGNAL_FLAGS,
        }
        #if TARGET_ARCH == .x86_64 {
            action.restorer = cast[u64](cast[rawptr](no_signal_return))
        }
        // SIGSEGV, SIGBUS, SIGFPE, SIGILL and SIGTRAP, which AArch64's trap instruction, brk, raises
        for signal in u64.[11, 7, 8, 4, 5] {
            linux_syscall(SYS_RT_SIGACTION, signal, cast[u64](cast[rawptr](&action)), 0, 8)
        }
    }

    /**
     * Make memory the calling thread's alternate signal stack, which the fault handler runs on, so it has room even
     * when the fault is on a fiber's small stack segment or the thread's stack is used up.
     *
     * @param memory SIGNAL_STACK_SIZE bytes, which have to last as long as the thread; null to leave the thread without
     *     one, when they couldn't be mapped, and the handler then runs where the fault happened.
     */
    use_signal_stack #no_context :: fn(memory : rawptr) {
        if memory == null {
            return void
        }
        stack := SignalStack.{base = cast[u64](cast[usize](memory)), flags = 0, size = SIGNAL_STACK_SIZE}
        linux_syscall(SYS_SIGALTSTACK, cast[u64](cast[rawptr](&stack)), 0)
    }

    /**
     * Report a fault signal (report_fault), then send it again: the handler was reset to the default as it was called,
     * so the process ends by the signal as it would have, with its core dump and exit status.
     *
     * @param signal The signal's number.
     * @param information What the kernel says about it, a siginfo_t.
     * @param registers The thread's registers when it was raised, a ucontext_t.
     */
    linux_fault_handler #calling_convention(.c) #no_context :: fn(
        signal : i32,
        information : ptr[SignalInformation],
        registers : rawptr
    ) {
        what := "fault"
        access := ""
        has_address := false
        switch signal {
            case 11:
                what = "access to unmapped memory"
                if information.code == 2 {
                    what = "access not allowed"
                }
                access = "at"
                has_address = true
            case 7:
                what = "bus error"
                access = "at"
                has_address = true
            case 8:
                what = "arithmetic fault"
                if information.code == 1 {
                    what = "integer division by zero"
                }
                if information.code == 2 {
                    what = "integer overflow"
                }
            case 4: what = "illegal instruction"
            case 5: what = "trap instruction"
        }
        at :: cast[usize](registers)
        pc :: cast[ptr[rawptr]](cast[rawptr](at + FAULT_UCONTEXT_PC))^
        frame :: cast[ptr[rawptr]](cast[rawptr](at + FAULT_UCONTEXT_FRAME))^
        report_fault(what, access, has_address, information.address, pc, frame)
        linux_syscall(SYS_TGKILL, linux_syscall(SYS_GETPID), linux_syscall(SYS_GETTID), cast[u64](signal))
        // Only if the signal didn't end the process
        linux_syscall(SYS_EXIT_GROUP, 128 + cast[u64](signal))
    }

    #if TARGET_ARCH == .x86_64 {
        /** The restorer rt_sigaction needs on x86-64; never reached, as linux_fault_handler doesn't return. */
        no_signal_return #calling_convention(.c) #no_context :: fn() {
            linux_syscall(SYS_EXIT_GROUP, 134)
        }
    }
}
#else_if OS == .Mac && (TARGET_ARCH == .x86_64 || TARGET_ARCH == .arm64) {
    /**
     * SA_ONSTACK, SA_RESETHAND, SA_NODEFER and SA_SIGINFO: given a siginfo and the registers, on the alternate stack,
     * once.
     */
    FAULT_SIGNAL_FLAGS : i32 : 0x1 | 0x4 | 0x10 | 0x40
    /** The bytes of each thread's alternate signal stack, which fault handlers run on. */
    SIGNAL_STACK_SIZE : usize : 65536
    /** Where a ucontext_t holds its uc_mcontext, a pointer to the thread's registers. */
    FAULT_UCONTEXT_MCONTEXT :: 48
    #if TARGET_ARCH == .arm64 {
        /**
         * Where an AArch64 __darwin_mcontext64 holds the pc: after the 16-byte exception state, past x0-x28, fp, lr and
         * sp.
         */
        FAULT_MCONTEXT_PC :: 272
        /** Where an AArch64 __darwin_mcontext64 holds the frame pointer, x29. */
        FAULT_MCONTEXT_FRAME :: 248
    }
    #else {
        /** Where an x86-64 __darwin_mcontext64 holds rip: after the 16-byte exception state, the 17th register. */
        FAULT_MCONTEXT_PC :: 144
        /** Where an x86-64 __darwin_mcontext64 holds rbp, the 7th register. */
        FAULT_MCONTEXT_FRAME :: 64
    }

    /** libc's struct sigaction on macOS, for sigaction. */
    SignalAction :: struct {
        /** The handler, or null for the signal's default. */
        handler : rawptr,
        /** Signals blocked while the handler runs. */
        mask : u32,
        /** SA_ flags. */
        flags : i32,
    }
    #assert size_of(SignalAction) == 16

    /** A thread's alternate signal stack, stack_t, for sigaltstack, in macOS's order, its address as a number. */
    SignalStack :: struct {
        /** Its lowest address. */
        base : u64,
        /** Its size in bytes. */
        size : usize,
        /** SS_ flags; 0 to use it. */
        flags : i32,
    }
    #assert size_of(SignalStack) == 24

    /** The start of macOS's siginfo_t: the signal, the error, the reason, then the sender, and the address. */
    SignalInformation :: struct {
        /** The signal's number. */
        signal : i32,
        /** An errno, usually 0. */
        error : i32,
        /** Why it was sent, like SEGV_MAPERR (1) for an address that isn't mapped. */
        code : i32,
        /** The sending process, for a signal one sent. */
        process : i32,
        /** The sending user, for a signal one sent. */
        user : u32,
        /** The exit value, for SIGCHLD. */
        status : i32,
        /** For SIGSEGV, SIGBUS, SIGILL, SIGFPE and SIGTRAP, the address involved. */
        address : u64,
    }

    /**
     * Set what a signal does, sigaction(2).
     *
     * @param signal The signal.
     * @param action What it's to do, read during the call.
     * @param previous Where what it did is stored, or null.
     * @return 0, or -1 with errno set.
     */
    sigaction #foreign(LIBSYSTEM) : fn(signal : i32, action : ptr[SignalAction], previous : rawptr) -> i32 : ---

    /**
     * Set the calling thread's alternate signal stack, sigaltstack(2).
     *
     * @param stack The stack, read during the call.
     * @param previous Where the one before is stored, or null.
     * @return 0, or -1 with errno set.
     */
    sigaltstack #foreign(LIBSYSTEM) : fn(stack : ptr[SignalStack], previous : rawptr) -> i32 : ---

    /**
     * Install the fault handler for SIGSEGV, SIGBUS, SIGFPE, SIGILL and SIGTRAP, and the main thread's alternate signal
     * stack, before main (the entry calls this with its carrier block).
     *
     * @param carrier The main thread's carrier block; unused here.
     */
    os_prepare_carrier #no_context :: fn(carrier : ptr[mut CarrierBlock]) {
        use_signal_stack(map_pages(SIGNAL_STACK_SIZE))
        action := SignalAction.{handler = cast[rawptr](mac_fault_handler), mask = 0, flags = FAULT_SIGNAL_FLAGS}
        // SIGSEGV, SIGBUS, SIGFPE, SIGILL and SIGTRAP, which AArch64's brk raises
        for signal in i32.[11, 10, 8, 4, 5] {
            _ = sigaction(signal, &action, null)
        }
    }

    /**
     * Make memory the calling thread's alternate signal stack, which the fault handler runs on, so it has room even
     * when the fault is on a fiber's small stack segment or the thread's stack is used up.
     *
     * @param memory SIGNAL_STACK_SIZE bytes, which have to last as long as the thread; null to leave the thread without
     *     one, when they couldn't be mapped, and the handler then runs where the fault happened.
     */
    use_signal_stack #no_context :: fn(memory : rawptr) {
        if memory == null {
            return void
        }
        stack := SignalStack.{base = cast[u64](cast[usize](memory)), size = SIGNAL_STACK_SIZE, flags = 0}
        _ = sigaltstack(&stack, null)
    }

    /**
     * Report a fault signal in the program's own code (report_fault), then return, the signal's handler set back to the
     * default, so the faulting instruction faults again and the process ends by the signal as it would have, with its
     * crash report and exit status.
     *
     * SA_RESETHAND has done that already for every signal but SIGILL and SIGTRAP, which macOS never resets, so it's
     * done here, with a temporary carrier block loaded for sigaction's foreign call, as the carrier register may hold
     * anything when the fault is in foreign code. Only faults whose instruction is in the program's image are reported,
     * as only there does the carrier register hold the thread's carrier block, which writing the report needs.
     *
     * @param signal The signal's number.
     * @param information What the kernel says about it, a siginfo_t.
     * @param registers The thread's registers when it was raised, a ucontext_t.
     */
    mac_fault_handler #calling_convention(.c) #no_context :: fn(
        signal : i32,
        information : ptr[SignalInformation],
        registers : rawptr
    ) {
        callers :: intrinsics.carrier()
        // Counting a foreign call, so sigaction's shim stays on this stack
        temporary := CarrierBlock.{}
        temporary.foreign_depth = 1
        intrinsics.set_carrier(&temporary)
        default := SignalAction.{handler = null, mask = 0, flags = 0}
        _ = sigaction(signal, &default, null)
        intrinsics.set_carrier(callers)
        machine :: cast[ptr[usize]](cast[rawptr](cast[usize](registers) + FAULT_UCONTEXT_MCONTEXT))^
        pc :: cast[ptr[rawptr]](cast[rawptr](machine + FAULT_MCONTEXT_PC))^
        frame :: cast[ptr[rawptr]](cast[rawptr](machine + FAULT_MCONTEXT_FRAME))^
        if !in_image(pc) {
            return void
        }
        what := "fault"
        access := ""
        has_address := false
        switch signal {
            case 11:
                what = "access to unmapped memory"
                if information.code == 2 {
                    what = "access not allowed"
                }
                access = "at"
                has_address = true
            case 10:
                what = "bus error"
                access = "at"
                has_address = true
            case 8:
                what = "arithmetic fault"
                if information.code == 7 {
                    what = "integer division by zero"
                }
                if information.code == 8 {
                    what = "integer overflow"
                }
            case 4: what = "illegal instruction"
            case 5: what = "trap instruction"
        }
        report_fault(what, access, has_address, information.address, pc, frame)
    }
}
#else_if OS == .Linux {
    /** No alternate signal stacks where faults aren't reported yet. */
    SIGNAL_STACK_SIZE : usize : 0

    /**
     * Nothing, where faults aren't reported yet.
     *
     * @param memory Ignored.
     */
    use_signal_stack #no_context :: fn(memory : rawptr) {}
}
