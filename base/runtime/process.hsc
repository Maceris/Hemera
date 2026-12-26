package runtime

/**
 * What the runtime keeps for the whole process, in the one global the program has for it
 * (intrinsics.process_state), zeroed when the program starts.
 */
ProcessState :: struct {
    /**
     * One more than the thread-local storage slot that holds each thread's carrier block, for
     * callbacks from foreign code to find it, or 0 until it's allocated (register_carrier, Windows).
     */
    carrier_slot : u32,
    /** The heap on systems where the runtime makes its own from pages (page_heap.hsc); unused elsewhere. */
    heap : PageHeap,
    /** On Linux, argc, as C's main gets it: how many pointers argument_pointers has before its null. 0 elsewhere. */
    argument_count : usize,
    /**
     * On Linux, argv, as C's main is given it: a pointer to null-terminated pointers to the program's arguments, each a
     * null-terminated string, the system's for the whole process. Null elsewhere.
     */
    argument_pointers : rawptr,
    /**
     * On Linux, envp, as C's main is given it: a pointer to null-terminated pointers to the environment's
     * null-terminated NAME=value strings. Null elsewhere.
     */
    environment_pointers : rawptr,
    /** On UEFI, the image's handle the entry was given (uefi.hsc). Null elsewhere. */
    uefi_image : rawptr,
    /** On UEFI, the system table the entry was given (uefi.hsc). Null elsewhere. */
    uefi_system_table : rawptr,
    /**
     * On UEFI, 1 once the program has written to the console (os_write); 0 before, and elsewhere. A plain store, as
     * boot services run on one processor, and an atomic could be an instruction the CPU lacks before the program has
     * said so.
     */
    uefi_console_written : u32,
    /** On SlopOS, the startup block the entry was given. Null elsewhere, or when there was none. */
    startup_block : rawptr,
    /**
     * On SlopOS, whether the process runs in the deterministic mode (deterministic_turn): 0 before it's looked up,
     * 1 off, 2 on. Written atomically; 0 elsewhere, where the mode isn't.
     */
    deterministic : u32,
    /**
     * On SlopOS, how many bytes of the startup block's free range of addresses have been handed out, for the heap and
     * other mappings; only grows, atomically.
     */
    mapped : u64,
    /** On SlopOS, the key of the random generator seeded from the startup block (slop_os.hsc). */
    random_key : u8[32],
    /** On SlopOS, the random generator's last block of output, given out a byte at a time. */
    random_output : u8[32],
    /** On SlopOS, how many of random_output's bytes have been given out, 0 to 32; 32 makes a new block next. */
    random_used : u32,
    /** On SlopOS, 1 once the random generator is seeded, 0 before. */
    random_seeded : u32,
    /** On SlopOS, the random generator's spin lock: 0 when free, 1 when held. */
    random_lock : u32,
    /** For process_arguments: 0 until someone starts on them, 1 while they're worked out, 2 once they're there. */
    arguments_state : u32,
    /**
     * 1 once a thread has started reporting a hardware fault (faults.hsc), so a second fault, in that thread or
     * another, isn't reported over it; 0 before. Set atomically.
     */
    faulting : u32,
    /** The process's arguments, once arguments_state is 2; kept for the rest of the process. */
    arguments : string[],
    /** On SlopOS, the clock page the wall clock is read from (slop_os.hsc), once it's mapped; null before. */
    clock_page : rawptr,
    /** On SlopOS, how far mapping clock_page has got: one of the CLOCK_PAGE_ constants. */
    clock_state : u32,
    /**
     * On SlopOS, what the logger keeps for the events service (slop_os_events.hsc), once its ring is mapped; null
     * before.
     */
    events_log : rawptr,
    /** On SlopOS, how far mapping events_log has got: one of the CLOCK_PAGE_ constants, as clock_state. */
    events_state : u32,
    /**
     * On SlopOS, the first thread's carrier block's address, the word its thread pointer points at (register_carrier);
     * null before the startup code sets it.
     */
    carrier_word : rawptr,
    /** On SlopOS, 1 once the lifecycle channel asked the program to stop (slop_os_lifecycle.hsc), 0 before. */
    stop_requested : u32,
    /** On SlopOS, the port to wake when the program is asked to stop, or 0 for none (slop_os_lifecycle.hsc). */
    stop_port : u64,
    /** On SlopOS, the key the wake on stop_port carries, which slop_os_on_stop was given. */
    stop_key : u64,
    /** On SlopOS, the name of the locale the process was given (its grant "locale"), once it's read. */
    locale_name : u8[LOCALE_NAME_BYTES],
    /** On SlopOS, how many of locale_name's bytes hold the name, at most LOCALE_NAME_BYTES. */
    locale_name_count : usize,
    /** On SlopOS, how far reading locale_name has got: one of the CLOCK_PAGE_ constants, as clock_state. */
    locale_state : u32,
    /**
     * On SlopOS, the grant "arguments" the entry's value parameters are read from (slop_os.hsc, os_entry_value),
     * once it's mapped, by the entry, before main; null before, or when there's none.
     */
    entry_arguments : rawptr,
    /** On SlopOS, how many bytes entry_arguments holds. */
    entry_arguments_bytes : u64,
    /** On SlopOS, whether mapping entry_arguments has been tried, so it's tried only once. */
    entry_arguments_tried : bool,
    /**
     * On Linux, the first of the connections std:window has to the display server, one for each thread with windows,
     * linked to the next; null when there are none. Read and written only while holding desktops_lock.
     */
    desktops : rawptr,
    /** On Linux, desktops' spin lock: 0 when free, 1 when held. */
    desktops_lock : u32,
}

/** The most bytes of a locale's name the process keeps, as "en-GB" is 5. */
LOCALE_NAME_BYTES :: 32

/**
 * Fetch the name of the locale the process was given.
 *
 * On SlopOS it's what the process's grant "locale" holds, which whoever launched it gave it (std/os's
 * LaunchOptions.locale); elsewhere there's none. Only std/locale reads it, for human-facing text: nothing else in base
 * changes with it.
 *
 * @return The name, like "en-GB", at most LOCALE_NAME_BYTES bytes, kept by the process for the rest of its life; or ""
 *     for none.
 */
locale_name :: fn() -> string {
    #if OS == .SlopOS && (TARGET_ARCH == .x86_64 || TARGET_ARCH == .arm64 || TARGET_ARCH == .riscv64) {
        return slop_os_locale_name()
    }
    #else {
        return ""
    }
}

// ProcessState's clock_state, events_state and locale_state: not looked for yet, being mapped, mapped, or there's none.
/** Not looked for yet: the first to claim it, moving it to CLOCK_PAGE_MAPPING, maps it. */
CLOCK_PAGE_UNTRIED : u32 : 0
/** Being mapped by whoever claimed it; others wanting it spin until it's MAPPED or NONE. */
CLOCK_PAGE_MAPPING : u32 : 1
/** Mapped, and there to read for the rest of the process. */
CLOCK_PAGE_MAPPED : u32 : 2
/** There's none, or mapping it failed; it isn't tried again. */
CLOCK_PAGE_NONE : u32 : 3

/**
 * The number of size classes of PageHeap's blocks (heap_class): 16 to 128 bytes in steps of 16, then four to each
 * doubling, to 32 KiB.
 */
PAGE_HEAP_CLASSES :: 40
/** The biggest small block in bytes, the last class's; a bigger one gets pages of its own. */
PAGE_HEAP_LARGEST : usize : 32768
/**
 * The size in bytes of a class's first chunk, which its blocks are carved from; each chunk after it is twice the last,
 * up to PAGE_HEAP_CHUNK_MOST (page_heap_chunk).
 *
 * Small, as every class a program uses has a chunk of its own, and a system may count a mapped page against the program
 * whether it's touched or not.
 */
PAGE_HEAP_CHUNK :: 4096
/** The size in bytes a class's chunks stop doubling at. */
PAGE_HEAP_CHUNK_MOST :: 1048576

/**
 * One size class of a PageHeap: its free blocks, and the part of its newest chunk no block has been carved from yet.
 * All zero until the class's first block.
 */
PageHeapClass :: struct {
    /** The spin lock guarding the rest: 0 when free, 1 when held. */
    lock : u32,
    /** The free blocks, linked through their first word (FreeBlock), which may hold anything else; null for none. */
    free : rawptr,
    /** The address of the newest chunk's first byte no block has been carved from, which is still zero. */
    unused : usize,
    /** The address just past the newest chunk; unused == end when there's no room left in it, or no chunk. */
    end : usize,
    /** The size in bytes of the class's last chunk, or 0 before its first. */
    chunk : usize,
}

/**
 * A heap made from pages the system maps (page_heap.hsc). Blocks of up to PAGE_HEAP_LARGEST bytes, aligned to at most
 * a page, belong to a size class, worked out from their size and alignment, and have no header: the size and alignment
 * given back when they're freed or resized say their class. A class's blocks come from its free list, else are carved
 * from its newest chunk of mapped pages, so they're zero until first used. Each class has a lock of its own, held for a
 * few instructions, or while a chunk is mapped. Chunks are kept for the rest of the process. Bigger blocks get pages of
 * their own, with 16 bytes in front of them (PagesBlockHeader).
 */
PageHeap :: struct {
    /** The size classes, by heap_class. */
    classes : PageHeapClass[PAGE_HEAP_CLASSES],
}
