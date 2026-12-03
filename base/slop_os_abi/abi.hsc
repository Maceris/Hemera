package slop_os_abi

/*
 * SlopOS's ABI as base/runtime uses it: the system calls it makes, by number, the startup block and
 * grants it reads, and how a process ends before its entry runs. Declared for every OS, with nothing
 * that makes code, so a tool on another system can read what a SlopOS program wrote, and SlopOS's own
 * ABI package (std/os/slop_os) can check its declarations against these.
 */

/*
 * The calls base/runtime's slop_os.hsc makes, by number, and the part of the startup block it reads. SlopOS's ABI
 * package (std/os/slop_os) has them all, and checks these against its own when it's compiled, which is
 * why they're declared for every OS.
 */
/** The system call that closes a handle: its one argument is the handle. */
CALL_HANDLE_CLOSE : u64 : 0
/** The system call that reads the kernel's monotonic clock, in nanoseconds, in its answer's first result. */
CALL_CLOCK_MONOTONIC : u64 : 7
/** The system call that makes a memory object: from a memory budget's handle, of a size in bytes. */
CALL_MEMORY_CREATE : u64 : 26
/**
 * The system call that maps a memory object: its handle, an address space's, the address, the offset into the
 * object, the size in bytes, and a protection.
 */
CALL_MEMORY_MAP : u64 : 27
/**
 * The system call that gives the calling thread its per-thread page: a memory object's handle, and the page's offset
 * in it; NO_HANDLE (0) for none.
 */
CALL_THREAD_SET_PAGE : u64 : 92

/**
 * The system call that sets the calling thread's thread pointer, which x86-64's user mode can't set itself: fs base
 * there, TPIDR_EL0 on AArch64, tp on RISC-V.
 */
CALL_THREAD_SET_POINTER : u64 : 99

/**
 * A thread's per-thread page, which the thread writes and the kernel reads (std/os/slop_os's ThreadPage, which has to
 * match it).
 */
ThreadPage :: struct {
    /** The CPU budget the thread runs on, a handle; 0 for its process's own. */
    budget : u64,
    /** The fiber running, its Fiber's address; 0 for none. */
    fiber : u64,
}

/** The system call that unmaps what was mapped: an address space's handle and the address it was mapped at. */
CALL_MEMORY_UNMAP : u64 : 28
/** The system call that ends the process, with an exit code. */
CALL_PROCESS_EXIT : u64 : 45
/** The system call that copies bytes into anonymous memory: its handle, an offset, the bytes' address and count. */
CALL_MEMORY_WRITE : u64 : 70
/** The system call that gives a channel end's protocol tag, in its answer's first result. */
CALL_CHANNEL_TAG : u64 : 50
/** The system call that writes a message to a channel end: its handle, the bytes' address, their count, a batch. */
CALL_CHANNEL_WRITE : u64 : 18
/** The batch argument of a channel write that isn't part of a batch. */
NO_BATCH : u64 : 0xffff
/** A mapping's protection: readable only. */
PROTECTION_READ : u64 : 1
/** A mapping's protection: readable and writable, not executable. */
PROTECTION_READ_WRITE : u64 : 3
// The startup block's version, and a grant's kinds by name (os_entry_grant): ObjectKind's values
/**
 * The startup block's ABI version this runtime was built for; a block of an earlier version, a kernel older than the
 * program, ends the process with EXIT_WRONG_ABI before main (os_prepare_carrier). A later one is read.
 */
ABI_VERSION : u32 : 16
/** A grant's kind: a memory budget, which memory objects are made from. */
KIND_MEMORY_BUDGET : u32 : 1
/** A grant's kind: a CPU budget. */
KIND_CPU_BUDGET : u32 : 2
/** A grant's kind: a memory object, which can be mapped. */
KIND_MEMORY : u32 : 3
/** A grant's kind: an address space. */
KIND_ADDRESS_SPACE : u32 : 4
/** A grant's kind: a thread. */
KIND_THREAD : u32 : 5
/** A grant's kind: a process. */
KIND_PROCESS : u32 : 6
/** A grant's kind: a channel end, which a Channel, Listener, Config, AppData, Stream or Sink parameter is. */
KIND_CHANNEL : u32 : 7
/** A grant's kind: a port. */
KIND_PORT : u32 : 8
/** A grant's kind: an interrupt line. */
KIND_IRQ : u32 : 9
/** A grant's kind: a range of I/O ports. */
KIND_IO_PORT_RANGE : u32 : 10
/** A grant's kind: a DMA domain. */
KIND_DMA_DOMAIN : u32 : 11
/** A grant's kind: the platform. */
KIND_PLATFORM : u32 : 12
/** A grant's kind: an intercept. */
KIND_INTERCEPT : u32 : 13
/** A grant's kind: the kernel's debug log. */
KIND_DEBUG_LOG : u32 : 14
/** A grant's kind: a device. */
KIND_DEVICE : u32 : 15
/*
 * How a process ends before its entry runs: started by a kernel of an earlier ABI version, or without a
 * grant its entry needs (os_entry_grant). Both are above 255, so no C program's own exit status is taken for them
 */
/** The exit code of a process started with a startup block of an earlier ABI version, or one too small to read. */
EXIT_WRONG_ABI : u32 : 256
/**
 * The exit code of a process without a grant or value its entry requires, or with one of the wrong kind, protocol
 * or type (os_entry_grant, os_entry_value).
 */
EXIT_MISSING_GRANT : u32 : 257
/**
 * The exit code of a program whose entry gave back a Result's Error (os_entry_result); its value is in the grant
 * "result", for a launcher that gave one.
 */
EXIT_ERROR : u32 : 1
/** The grant "result"'s first four bytes, "HRES" read as a little-endian u32, once os_entry_result has written it. */
RESULT_MAGIC : u32 : 0x53455248

/**
 * The header at the start of the grant "result" (docs/compilation.md, Entry Results), which the value's bytes follow,
 * written as schema_write_value writes one.
 */
ResultHeader :: struct {
    /** RESULT_MAGIC. */
    magic : u32,
    /** 1 if the value is a Result's Error, 0 otherwise. */
    error : u32,
    /** How many bytes of value follow the header. */
    size : u64,
    /** The schema hash of the entry's result type (schema_hash). */
    schema : u8[32],
}

#assert size_of(ResultHeader) == 48

/**
 * The start of SlopOS's StartupBlock, which the process's entry is given.
 *
 * Only the part the runtime reads is declared; the kernel's block may be longer, which size says.
 */
Startup :: struct {
    /** The block's ABI version, which has to be ABI_VERSION or later for the rest to be read. */
    abi_version : u32,
    /** The block's size in bytes, at least this struct's, through cpu_count, for it to be read. */
    size : u32,
    /** A handle to the process itself. */
    process : u32,
    /** A handle to the process's address space, which every mapping is made in. */
    space : u32,
    /** A handle to the process's memory budget, which every memory object the runtime makes comes from. */
    budget : u32,
    /** How many SlopOsGrants are at grants. */
    grant_count : u32,
    /** The address of the range the runtime maps its own memory in, which nothing else uses (reserve_addresses). */
    free_base : u64,
    /** The size of that range, in bytes. */
    free_size : u64,
    /** The address of the first thread's stack, its lowest. */
    stack_base : u64,
    /** The size of the first thread's stack, in bytes. */
    stack_size : u64,
    /** Where the grants are, as bytes from the block's start. */
    grants : u64,
    /** A random seed for the process, which SYSTEM_RANDOM's bytes come from; all zeros means there's none. */
    seed : u8[32],
    /**
     * The CPU's features, 1024 bits, a feature n bit n % 64 of word n / 64, which the runtime doesn't read itself but
     * std's has_feature does, so a block has to be big enough to hold them.
     */
    cpu_features : u64[16],
    /** The most bytes one memory object may have, a limit of the kernel's, which the runtime doesn't read. */
    max_memory_size : u64,
    /** The most message-signaled IRQs one device may have. */
    max_device_msis : u32,
    /** How many CPUs there are, by index from 0, which a set of CPUs' bits stand for. */
    cpu_count : u32,
}

/**
 * The clock page: a page of memory a process is given read-only as its grant "clock", which the wall clock is read
 * from. It holds the UTC time at a monotonic reading, which its writer keeps as the system's time is read and set,
 * under a sequence it makes odd while it writes and even again once it's done; the sequence is 0 until the time is
 * known.
 */
ClockPage :: struct {
    /** Odd while the writer writes, even once it's done, and 0 until the time is known. */
    sequence : u64,
    /** Nanoseconds since 1970-01-01T00:00:00Z, at the monotonic reading at. */
    utc : i64,
    /** The monotonic clock's reading, in nanoseconds, when the time was utc. */
    at : u64,
}

/** One of the startup block's grants: a label, padded with zeros, its kind, and the handle. */
Grant :: struct {
    /** The grant's label, like "clock" or "library:name", its bytes followed by zeros; all 32 may be used. */
    label : u8[32],
    /** What the handle is: one of the KIND_ values. */
    kind : u8,
    /** Unused, zero. */
    reserved : u8[3],
    /** The handle the grant gives, which the process owns. */
    handle : u32,
}

/*
 * The grant "arguments" (docs/compilation.md, Entry Parameters): the values of an entry's parameters that aren't
 * handles, which whoever launched the program wrote (std/os's launch). Its header, then each value: the header of
 * its parameter, the parameter's name, and the value as schema_write_value writes one, each padded to 8 bytes.
 */
/** The grant "arguments"' first four bytes, "HARG" read as a little-endian u32; anything else isn't read. */
ARGUMENTS_MAGIC : u32 : 0x47524148
/** The header at the start of the grant "arguments", which a Argument and its bytes follow for each value. */
Arguments :: struct {
    /** ARGUMENTS_MAGIC. */
    magic : u32,
    /** How many values follow. */
    count : u32,
    /** Every byte of it, the header's too; more than 16 MiB, rounded up to pages, isn't mapped. */
    total : u64,
}

/** A value's header: its parameter's name's bytes, its own, and its type's schema hash. */
Argument :: struct {
    /** How many bytes the parameter's name has, which follow this header, padded to 8. */
    name_bytes : u32,
    /** How many bytes the value has, as schema_write_value writes it, which follow the name, padded to 8. */
    value_bytes : u32,
    /** The schema hash of the type the value was written as (schema_hash). */
    hash : u8[32],
}

#assert size_of(Arguments) == 16
#assert size_of(Argument) == 40

// Loading a typed library (base/runtime's slop_os_libraries.hsc)
/** The system call that gives a memory object's size in bytes, in its answer's first result. */
CALL_MEMORY_SIZE : u64 : 49
/** A mapping's protection: readable and executable, not writable, for a library's text. */
PROTECTION_READ_EXECUTE : u64 : 5

// Threads, ports and their signals (base/runtime's slop_os_threads.hsc)
/** The kernel call that ends the calling thread; it doesn't return. */
CALL_THREAD_EXIT : u64 : 3
/**
 * The kernel call that makes a thread: from a budget, in an address space, at an entry, on a stack, with a word.
 */
CALL_THREAD_CREATE : u64 : 4
/** The kernel call that makes a port, paid for from a budget. */
CALL_PORT_CREATE : u64 : 8
/** The kernel call that queues a User packet for a key on a port, through the port's wake binding for the key. */
CALL_PORT_WAKE : u64 : 10
/** The kernel call that waits for packets on a port, until a deadline. */
CALL_PORT_WAIT : u64 : 13
/** The kernel call that reads a message from a channel, failing at once when there's none. */
CALL_CHANNEL_READ : u64 : 19
/** The kernel call that binds a handle's signals to a port, so they come to it as packets. */
CALL_PORT_BIND : u64 : 23
/** The signal of a channel with a message to read. */
SIGNAL_READABLE : u64 : 1
/** The signal of a channel whose other end has closed. */
SIGNAL_PEER_CLOSED : u64 : 4
/** The signal of a thread that has ended. */
SIGNAL_TERMINATED : u64 : 8
/** A binding that gives one packet, then is gone. */
BIND_ONCE : u64 : 1
/** A binding that gives a packet each time its signals are raised, for as long as it lasts. */
BIND_PERSISTENT : u64 : 2
/** A wait's deadline that never comes: wait as long as it takes. */
NO_DEADLINE : u64 : 0xffffffffffffffff
/** The words (u64s) of a port packet, as the kernel writes it: its key, kind, and two words. */
PACKET_WORDS :: 4

// The lifecycle channel's messages (base/runtime's slop_os_lifecycle.hsc; std/os/slop_os's lifecycle is the other end)
/** The kernel's error for a channel read whose other end has closed, which ends the lifecycle thread's serving. */
ERROR_PEER_CLOSED : u64 : 12

/** A message on the lifecycle channel, either way: 8 bytes, written and read whole through the kernel's copy. */
LifecycleMessage :: struct {
    /** What the message is: one of the LIFECYCLE_ constants; one of any other kind is ignored. */
    kind : u32,
    /**
     * The asker's number for the message, chosen by the other end; an answer carries its question's, so the other
     * end can tell which question a Pong or Stopping answers.
     */
    sequence : u32,
}

/** A question from the other end: is the program still answering? Answered with LIFECYCLE_PONG. */
LIFECYCLE_PING : u32 : 1
/**
 * A request from the other end that the program end. Remembered for runtime.slop_os_stop_requested, and answered with
 * LIFECYCLE_STOPPING.
 */
LIFECYCLE_STOP : u32 : 2
/** The runtime's answer to LIFECYCLE_PING, with the ping's sequence. */
LIFECYCLE_PONG : u32 : 3
/**
 * The runtime's answer to LIFECYCLE_STOP, with the stop's sequence. It says the request was passed on to
 * the program, not that the program has stopped or will.
 */
LIFECYCLE_STOPPING : u32 : 4
/**
 * From the program, unasked: how far along its work is, its sequence the thousandths done, 0 to 1000. Written by
 * the program's own code (std/os/slop_os's lifecycle.report_progress), never by the lifecycle thread.
 */
LIFECYCLE_PROGRESS : u32 : 5
