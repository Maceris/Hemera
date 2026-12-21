package lua

import compiler from "base:compiler"
import runtime from "base:runtime"
import text_buffer from "std:text_buffer"

/*
 * ltests.c and ltests.h from the Lua 5.5.1 test suite, translated to Hemera (README.md). Under LICENSE.txt, as
 * upstream is (test_suite/LICENSE.txt).
 * Internal Module for Debugging of the Lua Implementation
 *
 * The test build is the setting `--setting=lua_tests=on` (LUA_TESTS, port.hsc), standing for upstream's ltests.h:
 * its limits are constants where upstream defines them, each following the setting, and the rest is here: the
 * lua_lock checks and the user-state hooks that keep them, the debug allocator (debug_realloc) with its counts and
 * limits (Memcontrol), luai_tracegc's hook, the heap checker (lua_checkmemory), and the T library (luaB_opentests).
 * This file is compiled in every build; outside the test build its hooks do nothing and the library isn't opened.
 *
 * testC and runC, the stack language api.lua is written in, and the functions only they use (newstate, closestate,
 * doremote, loadlib, checkpanic, the C functions, sethook's hook, coresume, statcodes) are in ltests_testc.hsc; their
 * luaL_Reg list, testc_funcs, is set into T after tests_funcs.
 *
 * Upstream's differences, each marked where it is:
 * - No mutable globals: upstream's l_memcontrol and its statics (warnf's buffer and mode, tracinggc, l_Trick) are a
 *   Memcontrol on the heap, the debug allocator's data, made by luaL_newstate in the test build and freed when the
 *   last state on it closes, after checkfinalmem (which upstream runs at exit).
 * - What upstream prints with printf goes to the state's write function (lua_writestring), as everything the package
 *   writes does; badexit can't exit with a status from a package at the Allocating tier, so it ends the program as
 *   abort_state does.
 * - The heap checker's asserts can count failures rather than end the program (Checker), and so can the debug
 *   allocator's (DebugReport), so a test can see them fail.
 */

/** Whether all of ltests.c but testC and runC (ltests_testc.hsc) is ported. */
LTESTS_PORTED :: true

/*
 * {======================================================================
 * The lock checks (ltests.h)
 * =======================================================================
 */

/**
 * The lock's count and where it is, in each thread's LX before its extra space (struct L_EXTRA): plock is the main
 * thread's lock, which a new thread's, a copy of the main thread's, points to too.
 *
 * Upstream: in the extra space itself (LUA_EXTRASPACE is sizeof(struct L_EXTRA)); here in room of its own, LX's
 * lock_ (LUAI_LOCKSPACE bytes), so the host's extra space is the same in every build.
 */
L_EXTRA :: struct {
    /** The main thread's count of lua_lock calls not yet unlocked: 1 inside the core, 0 in C code. */
    lock : i32,
    /** The main thread's lock, which every thread of the state shares. */
    plock : ptr[mut i32]?,
}

/** Thread l's L_EXTRA, its LX's lock_ (getlock); only the test build makes the room for it. */
getlock :: fn(l : ptr[mut lua_State]) -> ptr[mut L_EXTRA] {
    return cast[ptr[mut L_EXTRA]](cast[rawptr](&fromstate(l).lock_))
}

/**
 * Enters the core from C code (lua_lock): in the test build, asserts the state isn't already inside it and counts
 * it in; nothing otherwise, as upstream's empty lua_lock.
 *
 * A raise leaves the core locked, as upstream's longjmp skips the lua_unlock after it: so a function returning a
 * Thrown with `?` from inside a lock/unlock pair leaves the count at 1, which is where the protected call that catches
 * it (inside its own pair) expects it.
 */
lua_lock :: fn(l : ptr[mut lua_State]) {
    if LUA_TESTS {
        plock := bit_cast[ptr[mut i32]](getlock(l).plock)
        lua_assert(plock^ == 0)
        plock^ += 1
    }
}

/**
 * Leaves the core for C code (lua_unlock): in the test build, asserts the state was inside it once, and counts it out.
 */
lua_unlock :: fn(l : ptr[mut lua_State]) {
    if LUA_TESTS {
        plock := bit_cast[ptr[mut i32]](getlock(l).plock)
        plock^ -= 1
        lua_assert(plock^ == 0)
    }
}

/*
 ** macro executed during Lua functions at points where the
 ** function can yield.
 */
/** Where the VM may let another thread in (luai_threadyield): unlocks and locks again. */
luai_threadyield :: fn(L : ptr[mut lua_State]) {
    lua_unlock(L)
    lua_lock(L)
}

/** A new state's lock, unlocked and its own (luai_userstateopen); nothing outside the test build. */
luai_userstateopen :: fn(l : ptr[mut lua_State]) {
    if LUA_TESTS {
        // l's LX is on the heap: as a handle, the lock's address can be kept there
        e := getlock(cast[ptr[mut lua_State]](onheap(l)))
        e.lock = 0
        e.plock = &e.lock
    }
}

/** Asserts a state being closed is locked once, by lua_close, and its lock its own (luai_userstateclose). */
luai_userstateclose :: fn(l : ptr[mut lua_State]) {
    if LUA_TESTS {
        e := getlock(l)
        lua_assert(e.lock == 1 && e.plock == &e.lock)
    }
}

/** Asserts new thread l1 shares l's lock (luai_userstatethread): its extra space is a copy of the main thread's. */
luai_userstatethread :: fn(l : ptr[mut lua_State], l1 : ptr[mut lua_State]) {
    if LUA_TESTS {
        lua_assert(getlock(l1).plock == getlock(l).plock)
    }
}

/** Asserts thread l1, being freed, shares l's lock (luai_userstatefree). */
luai_userstatefree :: fn(l : ptr[mut lua_State], l1 : ptr[mut lua_State]) {
    if LUA_TESTS {
        lua_assert(getlock(l).plock == getlock(l1).plock)
    }
}

/* }====================================================================== */

/** Upstream's obj_at: the value at stack index k of the running function, 0 being the function itself. */
obj_at :: fn(L : ptr[mut lua_State], k : i32) -> ptr[mut TValue] {
    ci := bit_cast[ptr[mut CallInfo]](L.ci)
    return s2v(L, ci.func.p + cast[u32](k))
}

/** Sets field name of the table on top to val (setnameval). Raises a memory error. */
setnameval :: fn(L : ptr[mut lua_State], name : string, val : int) -> Result[void, Thrown] {
    lua_pushinteger(L, cast[lua_Integer](val))
    return lua_setfield(L, -2, name)
}

/** Pushes o, any value (pushobject). */
pushobject :: fn(L : ptr[mut lua_State], o : ptr[TValue]) {
    setobj2s(L, L.top.p, o)
    api_incr_top(L)
}

/**
 * Writes pre, s1 (up to its first '\0'), post, and s2 as extra info when given, to the error output, then ends the
 * program (badexit, whose fmt is pre "%s" post). Upstream: zeroes l_memcontrol's counts and exits with EXIT_FAILURE;
 * the package can't exit with a status, so it ends as abort_state does.
 *
 * @param L A state to write through: the message goes to its write function.
 */
badexit :: fn(L : ptr[mut lua_State], pre : string, s1 : string, post : string, s2 : string?) #never_returns {
    lua_writestringerror(L, pre)
    lua_writestringerror(L, cstr_string(string_bytes(s1)))
    lua_writestringerror(L, post)
    if s2 is_some {
        lua_writestringerror(L, "extra info: ")
        lua_writestringerror(L, cstr_string(string_bytes(s2 or_else "")))
        lua_writestringerror(L, "\n")
    }
    // avoid assertion failures when exiting
    if isdebugalloc(G(L).allocator) {
        mc := getmemcontrol(L)
        mc.numblocks = 0
        mc.total = 0
    }
    abort_state("badexit") // Upstream: exit(EXIT_FAILURE)
}

/**
 * The test build's panic function (tpanic): writes the error object, or a note when it isn't a string, and ends the
 * program (badexit).
 */
tpanic :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    msg : string = "error object is not a string"
    if lua_type(L, -1) == LUA_TSTRING {
        msg = lua_tostring(L, -1)? or_else ""
    }
    badexit(L, "PANIC: unprotected error in call to Lua API (", msg, ")\n", null) // do not return to Lua
}

/*
 ** Warning function for tests. First, it concatenates all parts of
 ** a warning in buffer 'buff'. Then, it has three modes:
 ** - 0.normal: messages starting with '#' are shown on standard output;
 ** - other messages abort the tests (they represent real warning
 ** conditions; the standard tests should not generate these conditions
 ** unexpectedly);
 ** - 1.allow: all messages are shown;
 ** - 2.store: all warnings go to the global '_WARN';
 */
/**
 * The test build's warning function (warnf). ud is the state. Upstream's statics (the buffer, on/off, the mode and
 * whether the last part was continued) are the state's Memcontrol's; control messages are "@on", "@off", "@normal",
 * "@allow" and "@store", any other "@..." ends the program, as does an unexpected warning in normal mode.
 */
warnf :: fn(ud : rawptr, msg : string, tocont : i32) {
    L := cast[ptr[mut lua_State]](ud)
    w := &getmemcontrol(L).warn
    if w.lasttocont == 0 && tocont == 0 && cstr_at(msg, 0) == cast[i32]('@') {
        // control message?
        if w.n != 0 {
            badexit(L, "Control warning during warning: ", msg, "\naborting...\n", warnbuff(w))
        }
        // Upstream: strcmp, up to msg's first '\0'
        control := cstr_string(string_bytes(msg))
        if control == "@off" {
            w.onoff = 0
        }
        else if control == "@on" {
            w.onoff = 1
        }
        else if control == "@normal" {
            w.mode = 0
        }
        else if control == "@allow" {
            w.mode = 1
        }
        else if control == "@store" {
            w.mode = 2
        }
        else {
            badexit(L, "Invalid control warning in test mode: ", msg, "\naborting...\n", null)
        }
        return void
    }
    w.lasttocont = tocont
    part := string_bytes(cstr_string(string_bytes(msg))) // Upstream: strlen(msg), up to its first '\0'
    if part.count >= w.buff.count - w.n {
        badexit(L, "warnf-buffer overflow (", msg, ")\n", warnbuff(w))
    }
    // add new message to current warning
    for i in 0..<part.count {
        at := w.n + i
        if at >= w.buff.count {
            break // Bounds: the check above keeps at below the buffer's count
        }
        w.buff[at] = part[i]
    }
    w.n += part.count
    if tocont == 0 {
        // message finished?
        lua_unlock(L)
        warnfinish(L, w)
        lua_lock(L)
        w.n = 0 // prepare buffer for next warning
    }
}

/** What warnf's buffer holds: the warning so far. */
warnbuff :: fn(w : ptr[mut WarnState]) -> string {
    n := if w.n <= w.buff.count { w.n } else { w.buff.count } // Bounds: warnf keeps n within the buffer
    return bytes_string(w.buff[..<n])
}

/**
 * warnf's ending of a finished warning, outside the lock: checks no stored warning is unhandled, then shows or stores
 * the warning as its mode says. A raise from the API ends the program, since a warning function can't raise
 * (Upstream: the API would longjmp out of the warning function).
 */
warnfinish :: fn(L : ptr[mut lua_State], w : ptr[mut WarnState]) {
    result := warnfinish_(L, w)
    match compiler.take(&result) {
        case Ok => {}
        case Error(thrown) => {
            Thrown_release(thrown)
            badexit(L, "Error in the test warning function: ", "a raise", "\naborting...\n", null)
        }
    }
}

/** warnfinish's body, which raises what the API raises. */
warnfinish_ :: fn(L : ptr[mut lua_State], w : ptr[mut WarnState]) -> Result[void, Thrown] {
    luaL_checkstack(L, 1, "warn stack space")?
    lua_getglobal(L, "_WARN")?
    if lua_toboolean(L, -1) == 0 {
        lua_pop(L, 1)? // ok, no previous unexpected warning
    }
    else {
        stored := lua_tostring(L, -1)? or_else ""
        badexit(L, "Unhandled warning in store mode: ", stored, "\naborting...\n", warnbuff(w))
    }
    buff := warnbuff(w)
    if w.mode == 0 {
        // normal
        if cstr_at(buff, 0) != cast[i32]('#') && w.onoff != 0 {
            // unexpected warning?
            badexit(L, "Unexpected warning in test mode: ", buff, "\naborting...\n", null)
        }
    }
    // Upstream: case 0 falls through to case 1
    if w.mode == 0 || w.mode == 1 {
        // allow
        if w.onoff != 0 {
            // print warning
            lua_writestringerror(L, "Lua warning: ")
            lua_writestringerror(L, buff)
            lua_writestringerror(L, "\n")
        }
    }
    else if w.mode == 2 {
        // store
        luaL_checkstack(L, 1, "warn stack space")?
        lua_pushstring(L, buff)?
        lua_setglobal(L, "_WARN")? // assign message to global '_WARN'
    }
    return .Ok
}

/*
 ** {======================================================================
 ** Controlled version for realloc.
 ** =======================================================================
 */

MARK :: 0x55 // 01010101 (a nice pattern)

/**
 * The header before each block the debug allocator gives (memHeader): the block's size and the type it was asked for
 * with, padded to LUAI_MAXALIGN (16 bytes), so the block after it keeps its alignment.
 */
memHeader :: struct {
    /** The block's size in bytes, as asked for. */
    size : usize,
    /** The LUA_T* type it was made for, or 0 when unknown. */
    type_ : i32,
    // Upstream: LUAI_MAXALIGN in a union pads it to the strictest alignment
    pad_ : i32,
}

// full memory check
MARKSIZE :: 16 // size of marks after each block

/** The alignment the debug allocator asks its inner allocator for, and so gives: a block's, after its header. */
DEBUG_ALIGN :: 16

/**
 * fillmem: fills size bytes at mem with -MARK, so a freed block reads as garbage.
 *
 * Upstream also fills a new block's new part with it; the port zeroes that instead, as every allocator's new memory
 * must be (runtime.AllocatorFn) and the port relies on (README, Writing the Code: a new block is zeroed).
 */
fillmem :: fn(mem : rawptr, size : usize) {
    bytes := view_of(cast[ptr[mut u8]](mem), size)
    for i in 0..<bytes.count {
        bytes[i] = cast[u8](0x100 - MARK)
    }
}

/** No limit on the count of allocations (upstream's ~0UL). */
MEMCONTROL_NOLIMIT : u64 : 0xFFFF_FFFF_FFFF_FFFF

/** warnf's statics (Upstream: static locals of warnf). */
WarnState :: struct {
    /** The warning so far (static char buff[200]): its first n bytes. */
    buff : u8[200],
    n : usize,
    /** Whether warnings are on (onoff): 0 or 1. */
    onoff : i32,
    /** 0 normal, 1 allow, 2 store (mode). */
    mode : i32,
    /** Whether the last part was continued (lasttocont). */
    lasttocont : i32,
}

/**
 * memory-allocator control variables
 *
 * The debug allocator's state, its runtime.Allocator's data: upstream's Memcontrol (the global l_memcontrol), plus the
 * test library's statics, which upstream keeps in globals and the port can't. Counts are in bytes or blocks, u64 where
 * upstream's are unsigned long.
 */
Memcontrol :: struct {
    /** Whether the next allocation fails (failnext): 0 or 1, cleared by that allocation. */
    failnext : i32,
    /** Blocks given and not freed (numblocks). */
    numblocks : u64,
    /** Bytes in those blocks, headers and marks not counted (total). */
    total : u64,
    /** The most total has been (maxmem). */
    maxmem : u64,
    /** The most total may be; a growth past it fails (memlimit). Upstream: 0 until the first call reads MEMLIMIT. */
    memlimit : u64,
    /** How many more allocations that change a size may succeed, or MEMCONTROL_NOLIMIT (countlimit). */
    countlimit : u64,
    /*
     * Upstream: added after 5.5.1 (commits 361c09007a, 7e5df65b1e, 02e4dddfa3), for the tests of 5.5.1 bugs 8 and 9
     */
    /**
     * The failure history T.allocfailhist set, or null for none (failhist): each allocation reads its next byte, 'f'
     * failing it, 'g' forcing a collector step at the next check, anything else nothing; the one after the last
     * ends it. A view of the Lua string T.allocfailhist was given, which the caller keeps alive while it's read, as
     * upstream's pointer into it.
     */
    failhist : string?,
    /** The next byte of failhist to read. */
    failhistpos : usize,
    /** The state whose debt 'g' sets (upstream's Memcontrol.g): the one that last called T.allocfailhist. */
    g : ptr[mut global_State]?,
    /** Blocks given and not freed, by the LUA_T* type they were made for (objcount). */
    objcount : u64[LUA_NUMTYPES],
    // Upstream: an addition, the allocator blocks come from (upstream's malloc and free)
    inner : runtime.Allocator,
    // Upstream: the static locals of warnf
    warn : WarnState,
    // Upstream: the static tracinggc, whether luai_tracegctest calls the registry's "tracegc"
    tracinggc : i32,
    // Upstream: the global l_Trick, "generic variable for debug tricks", which T.trick sets
    l_Trick : ptr[mut GCObject]?,
    /*
     * Upstream: an addition, the states on it (lua_newstate counts one in, close_state one out) and holds
     * (debug_newstate's, while it makes one); at 0 it's checked and freed (releasememcontrol)
     */
    nstates : u64,
    // Upstream: an addition, where the checks' failures are counted rather than asserted; null to assert
    report : ptr[mut DebugReport]?,
}

/**
 * What the debug allocator's checks found, when a Memcontrol's report points to one: for the port's tests, which break
 * them on purpose. Upstream: the checks assert, as they do here without a report.
 */
DebugReport :: struct {
    /** How many blocks were freed with a mark after them overwritten (freeblock's check). */
    badmarks : int,
    /** Whether checkfinalmem ran, as the last state on the Memcontrol closed. */
    finalchecked : bool,
    /** The blocks given and not freed when checkfinalmem ran: 0 unless something leaked. */
    leakedblocks : u64,
    /** The bytes in them, headers and marks not counted. */
    leakedbytes : u64,
}

/** Frees block, a header the debug allocator made, after checking its marks and erasing it (freeblock). */
freeblock :: fn(mc : ptr[mut Memcontrol], block : ptr[mut memHeader]?) {
    if block is_some {
        b := bit_cast[ptr[mut memHeader]](block)
        size := b.size
        after := view_of(cast[ptr[mut u8]](cast[rawptr](b) + size_of(memHeader) + size), MARKSIZE)
        marked := true
        for i in 0..<after.count {
            // check marks after block
            marked = marked && after[i] == MARK
        }
        // Upstream: lua_assert of each mark; counted once per block with a report
        if mc.report is_some {
            if !marked {
                bit_cast[ptr[mut DebugReport]](mc.report).badmarks += 1
            }
        }
        else {
            lua_assert(marked)
        }
        mc.objcount[cast[usize](cast[u32](b.type_)) % LUA_NUMTYPES] -= 1 // Bounds: type_ is below LUA_NUMTYPES
        realsize := size_of(memHeader) + size + MARKSIZE
        fillmem(cast[rawptr](b), realsize) // erase block
        mc.inner.function(mc.inner.data, 0, DEBUG_ALIGN, cast[rawptr](b), realsize) // actually free block
        mc.numblocks -= 1 // update counts
        mc.total -= cast[u64](size)
    }
}

/**
 * The debug allocator (debug_realloc), a lua_Alloc over ud, a Memcontrol: every block has a header before it and
 * MARKSIZE marks after it, checked when it's freed; a resize always moves the block; blocks, bytes and blocks of each
 * type are counted; and allocations fail when asked (failnext), past a count (countlimit), or past a total
 * (memlimit).
 *
 * @param ud The Memcontrol.
 * @param b The block to free or resize, or null for a new one.
 * @param oldsize0 b's size; with b null, the LUA_T* type the block is for when below LUA_NUMTYPES (else none, 0).
 * @param size The size wanted; 0 frees.
 * @return The block, its new part zeroed; null when freeing or failing.
 */
debug_realloc :: fn(ud : rawptr, b : rawptr, oldsize0 : usize, size : usize) -> rawptr {
    mc := cast[ptr[mut Memcontrol]](ud)
    oldsize := oldsize0
    type_ : i32 = 0
    block : ptr[mut memHeader]? = null
    if mc.memlimit == 0 {
        /*
         * first time?
         * Upstream: getenv("MEMLIMIT") gives the limit; the package reads no environment
         */
        mc.memlimit = MEMCONTROL_NOLIMIT
    }
    if b == null {
        type_ = if oldsize < LUA_NUMTYPES { cast[i32](oldsize) } else { 0 }
        oldsize = 0
    }
    else {
        h := cast[ptr[mut memHeader]](b - size_of(memHeader)) // go to real header
        block = h
        type_ = h.type_
        lua_assert(oldsize == h.size)
    }
    if size == 0 {
        freeblock(mc, block)
        return null
    }
    if mc.failnext != 0 {
        mc.failnext = 0
        return null // fake a single memory allocation error
    }
    if mc.failhist is_some {
        hist :: string_bytes(mc.failhist or_else "")
        pos :: mc.failhistpos
        if pos >= hist.count {
            // end of history? (Upstream: its '\0')
            mc.failhist = null
        }
        else {
            c := hist[pos]
            mc.failhistpos += 1
            if c == cast[u8]('f') {
                return null // fake a single memory allocation error
            }
            else if c == cast[u8]('g') && mc.g is_some {
                // force a GC step in the next check
                luaE_setdebt(bit_cast[ptr[mut global_State]](mc.g), -10)
            }
        }
    }
    if mc.countlimit != MEMCONTROL_NOLIMIT && size != oldsize {
        // count limit in use?
        if mc.countlimit == 0 {
            return null // fake a memory allocation error
        }
        mc.countlimit -= 1
    }
    if size > oldsize && mc.total + cast[u64](size) - cast[u64](oldsize) > mc.memlimit {
        return null // fake a memory allocation error
    }
    commonsize := if oldsize < size { oldsize } else { size }
    realsize := size_of(memHeader) + size + MARKSIZE
    if realsize < size {
        return null // arithmetic overflow!
    }
    memory, error :: mc.inner.function(mc.inner.data, realsize, DEBUG_ALIGN, null, 0) // alloc a new block
    if error is_some || memory.count < realsize {
        return null // really out of memory?
    }
    newblock := cast[ptr[mut memHeader]](cast[rawptr](memory.data))
    user := cast[rawptr](newblock) + size_of(memHeader)
    if block is_some {
        // copy old contents
        to := view_of(cast[ptr[mut u8]](user), commonsize)
        from := view_of(cast[ptr[u8]](b), commonsize)
        for i in 0..<to.count {
            to[i] = from[i]
        }
        freeblock(mc, block) // erase (and check) old copy
    }
    /*
     * initialize new part of the block with something weird
     * Upstream: fillmem, -MARK; zeros here, as every allocator's new memory (runtime.AllocatorFn)
     */
    fresh := view_of(cast[ptr[mut u8]](user + commonsize), size - commonsize)
    for i in 0..<fresh.count {
        fresh[i] = 0
    }
    // initialize marks after block
    marks := view_of(cast[ptr[mut u8]](user + size), MARKSIZE)
    for i in 0..<marks.count {
        marks[i] = MARK
    }
    newblock.size = size
    newblock.type_ = type_
    mc.total += cast[u64](size)
    if mc.total > mc.maxmem {
        mc.maxmem = mc.total
    }
    mc.numblocks += 1
    mc.objcount[cast[usize](cast[u32](type_)) % LUA_NUMTYPES] += 1 // Bounds: type_ is below LUA_NUMTYPES
    return user
}

/**
 * The debug allocator as a runtime.Allocator's function, for a state's global_State.allocator: debug_realloc. The
 * core passes a new block's type where upstream does: callfrealloc calls debug_realloc itself, and lua_newstate
 * passes it as old_size.
 *
 * @param allocator_data The Memcontrol.
 * @param alignment At most DEBUG_ALIGN, which every block has; more is InvalidArgument.
 * @param old_size old_memory's size; with old_memory null, the LUA_T* type the block is for, as upstream's lua_Alloc
 *     takes it (0, runtime.AllocatorFn's old size for a new block, is LUA_TNIL's, and counted as upstream counts
 *     untyped blocks).
 */
debug_allocfn :: fn(
    allocator_data : rawptr,
    size : usize,
    alignment : usize,
    old_memory : rawptr,
    old_size : usize,
    location := #caller_location
) -> (mut u8[], runtime.AllocatorError?) {
    empty : mut u8[]
    if alignment > DEBUG_ALIGN || (alignment & (alignment - 1)) != 0 {
        return empty, runtime.AllocatorError.InvalidArgument
    }
    block := debug_realloc(allocator_data, old_memory, old_size, size)
    if size == 0 {
        return empty, null
    }
    if block == null {
        return empty, runtime.AllocatorError.OutOfMemory
    }
    return view_of(cast[ptr[mut u8]](block), size), null
}

/** Whether a is the debug allocator, its data a Memcontrol. */
isdebugalloc :: fn(a : runtime.Allocator) -> bool {
    return a.function == debug_allocfn
}

/** The Memcontrol of L's state, which must run on the debug allocator (upstream's l_memcontrol). */
getmemcontrol :: fn(L : ptr[lua_State]) -> ptr[mut Memcontrol] {
    a := G(L).allocator
    lua_assert(isdebugalloc(a))
    return cast[ptr[mut Memcontrol]](a.data)
}

/**
 * A new Memcontrol over inner, its counts 0 and no limits: the debug allocator's data. Upstream: the global
 * l_memcontrol, {0, 0UL, 0UL, 0UL, 0UL, (~0UL), {0UL...}}.
 *
 * @return The Memcontrol, no state on it yet: the last state on it frees it when it closes (debug_closed), and one
 *     no state ever uses is freed with releasememcontrol after holding it (nstates 1); null without memory.
 */
newmemcontrol :: fn(inner : runtime.Allocator) -> ptr[mut Memcontrol]? {
    memory, error :: inner.function(inner.data, size_of(Memcontrol), DEBUG_ALIGN, null, 0)
    if error is_some || memory.count < size_of(Memcontrol) {
        return null
    }
    mc := cast[ptr[mut Memcontrol]](cast[rawptr](memory.data))
    mc.countlimit = MEMCONTROL_NOLIMIT
    mc.failhist = null
    mc.failhistpos = 0
    mc.g = null
    mc.inner = inner
    return mc
}

/** Frees mc, from newmemcontrol, through its inner allocator. */
freememcontrol :: fn(mc : ptr[mut Memcontrol]) {
    inner := mc.inner
    inner.function(inner.data, 0, DEBUG_ALIGN, cast[rawptr](mc), size_of(Memcontrol))
}

/** The debug allocator over mc, a runtime.Allocator a state can be made with. */
debug_allocator :: fn(mc #escaping : ptr[mut Memcontrol]) -> runtime.Allocator {
    return runtime.Allocator.{function = debug_allocfn, data = cast[rawptr](mc)}
}

/**
 * The test build's luaL_newstate's state (ltests.h's luaL_newstate): a state on the debug allocator, over a new
 * Memcontrol from inner, with seed. The Memcontrol is held while lua_newstate runs, so a failed one, whose close_state
 * counts its state out, doesn't free it before this does.
 *
 * @return The state, or null without memory (the Memcontrol checked and freed, every block given back to inner).
 */
debug_newstate :: fn(inner : runtime.Allocator, seed : u32) -> ptr[mut lua_State]? {
    return debug_newstatelimit(inner, seed, 0)
}

/**
 * debug_newstate with the Memcontrol's memlimit set first: the most bytes the state's blocks may total, 0 for none.
 * Upstream: debug_realloc's first call reads the limit from the environment variable MEMLIMIT, which the package can't
 * read; tools/lua reads it and calls this (main.lua's "not enough memory to create a state").
 */
debug_newstatelimit :: fn(inner : runtime.Allocator, seed : u32, memlimit : u64) -> ptr[mut lua_State]? {
    mc := newmemcontrol(inner) or_return null
    if memlimit > 0 {
        mc.memlimit = memlimit
    }
    mc.nstates = 1 // held while the state is made
    L := lua_newstate(debug_allocator(mc), seed)
    releasememcontrol(mc) // the state, if made, holds it now
    return L
}

/*
 ** Upstream's atexit(checkfinalmem): every block freed.
 */
/**
 * Asserts every block mc counted was freed (checkfinalmem); with a report, records what's left there instead.
 */
checkfinalmem :: fn(mc : ptr[mut Memcontrol]) {
    if mc.report is_some {
        // Upstream: always asserts
        report := bit_cast[ptr[mut DebugReport]](mc.report)
        report.finalchecked = true
        report.leakedblocks = mc.numblocks
        report.leakedbytes = mc.total
        return void
    }
    lua_assert(mc.numblocks == 0)
    lua_assert(mc.total == 0)
}

/**
 * Called by lua_newstate once it has a state's first block from allocator a: when a is the debug allocator, counts
 * the state on its Memcontrol (nstates), which close_state counts out (debug_closed). Nothing for any other allocator.
 */
debug_opened :: fn(a : runtime.Allocator) {
    if isdebugalloc(a) {
        cast[ptr[mut Memcontrol]](a.data).nstates += 1
    }
}

/**
 * Called by close_state once a state on allocator a is freed, its partly built state's too: when a is the debug
 * allocator, counts the state out (releasememcontrol), which checks and frees the Memcontrol after its last one.
 * Nothing for any other allocator.
 */
debug_closed :: fn(a : runtime.Allocator) {
    if isdebugalloc(a) {
        releasememcontrol(cast[ptr[mut Memcontrol]](a.data))
    }
}

/**
 * Counts a state or hold out of mc; after the last, checks every block came back (checkfinalmem, which upstream runs
 * at exit) and frees mc, invalid afterwards.
 */
releasememcontrol :: fn(mc : ptr[mut Memcontrol]) {
    lua_assert(mc.nstates > 0)
    mc.nstates -= 1
    if mc.nstates == 0 {
        checkfinalmem(mc)
        freememcontrol(mc)
    }
}

/* }====================================================================== */

/*
 ** {=====================================================================
 ** Functions to check memory consistency.
 ** Most of these checks are done through asserts, so this code does
 ** not make sense with asserts off. For this reason, it uses 'assert'
 ** directly, instead of 'lua_assert'.
 ** ======================================================================
 */

/**
 * The heap checker's state: the global_State it checks, and how a failed check ends. Upstream: C's assert, which
 * ends the program; a counting checker lets the port's tests see a check fail.
 */
Checker :: struct {
    g : ptr[mut global_State],
    /** Whether a failed check ends the program, as upstream's assert. */
    fatal : bool,
    /** How many checks failed (when not fatal). */
    failures : int,
}

/** Upstream's assert(c): a failed check ends the program, or is counted. */
checkassert :: fn(ck : ptr[mut Checker], c : bool, location := #caller_location) {
    if !c {
        ck.failures += 1
        if ck.fatal {
            runtime.assert(false, "lua_checkmemory", location)
        }
    }
}

/*
 ** Check GC invariants. For incremental mode, a black object cannot
 ** point to a white one. For generational mode, really old objects
 ** cannot point to young objects. Both old1 and touched2 objects
 ** cannot point to new objects (but can point to survivals).
 ** (Threads and open upvalues, despite being marked "really old",
 ** continue to be visited in all collections, and therefore can point to
 ** new objects. They, and only they, are old but gray.)
 */
/** Whether f may point to t under the collector's invariants (testobjref1); false for a dead t. */
testobjref1 :: fn(g : ptr[mut global_State], f : ptr[mut GCObject], t : ptr[mut GCObject]) -> bool {
    if isdead(g, t) {
        return false
    }
    if issweepphase(g) {
        return true // no invariants
    }
    else if g.gckind != KGC_GENMINOR {
        return !(isblack(f) && iswhite(t)) // basic incremental invariant
    }
    else {
        // generational mode
        if (getage(f) == G_OLD && isblack(f)) && !isold(t) {
            return false
        }
        if (getage(f) == G_OLD1 || getage(f) == G_TOUCHED2) && getage(t) == G_NEW {
            return false
        }
        return true
    }
}

/** Upstream's "ns01oTt": each age's letter. */
AGELETTERS :: "ns01oTt"

/** Writes o as upstream's printobj does: its type, address, colour, age and marks, and a string's text. */
printobj :: fn(g : ptr[mut global_State], o : ptr[mut GCObject]) {
    storage : u8[200]
    text := text_buffer.make(storage[..])
    colour := if isdead(g, o) { "d" } else if isblack(o) { "b" } else if iswhite(o) { "w" } else { "g" }
    age := cast[usize](cast[u32](getage(o))) % AGELETTERS.count
    text_buffer.append_format(&text, "||%(%)-%", ttypename(novariant(cast[i32](o.tt))), cast[rawptr](o), colour)
    text_buffer.append_format(&text, "%(%{02X})||", AGELETTERS[age..<age + 1], o.marked)
    if o.tt == LUA_VSHRSTR || o.tt == LUA_VLNGSTR {
        text_buffer.append_format(&text, " '%'", cstr_string(getstr(gco2ts(o))))
    }
    lua_writestring(mainthread(g), text_buffer.as_string(&text))
}

/** Writes o (lua_printobj). */
lua_printobj :: fn(L : ptr[mut lua_State], o : ptr[mut GCObject]) {
    printobj(G(L), o)
}

/** Writes value v as upstream's lua_printvalue, through L's write function (Upstream: takes no L, printf). */
lua_printvalue :: fn(L : ptr[mut lua_State], v : ptr[TValue]) {
    storage : u8[LUA_N2SBUFFSZ + 64]
    text := text_buffer.make(storage[..])
    tag := cast[lu_byte](ttypetag(v))
    // Upstream: a switch on the tags; constants as cases aren't Hemera's
    if tag == LUA_VNUMINT || tag == LUA_VNUMFLT {
        buff : u8[LUA_N2SBUFFSZ]
        len := cast[usize](luaO_tostringbuff(v, buff[..]))
        if len <= buff.count {
            // Bounds: the length is within the buffer it was written to
            text_buffer.append(&text, bytes_string(buff[..<len]))
        }
    }
    else if tag == LUA_VSHRSTR {
        text_buffer.append_format(&text, "'%'", cstr_string(getstr(tsvalue(v))))
    }
    else if tag == LUA_VLNGSTR {
        text_buffer.append_format(&text, "'%{.30}...'", cstr_string(getstr(tsvalue(v))))
    }
    else if tag == LUA_VFALSE {
        text_buffer.append(&text, "false")
    }
    else if tag == LUA_VTRUE {
        text_buffer.append(&text, "true")
    }
    else if tag == LUA_VLIGHTUSERDATA {
        text_buffer.append_format(&text, "light udata: %", pvalue(v))
    }
    else if tag == LUA_VUSERDATA {
        text_buffer.append_format(&text, "full udata: %", cast[rawptr](uvalue(v)))
    }
    else if tag == LUA_VNIL {
        text_buffer.append(&text, "nil")
    }
    else if tag == LUA_VLCF {
        text_buffer.append(&text, "light C function") // Upstream: and its address, which a function value doesn't give
    }
    else if tag == LUA_VCCL {
        text_buffer.append_format(&text, "C closure: %", cast[rawptr](clCvalue(v)))
    }
    else if tag == LUA_VLCL {
        text_buffer.append_format(&text, "Lua function: %", cast[rawptr](clLvalue(v)))
    }
    else if tag == LUA_VTHREAD {
        text_buffer.append_format(&text, "thread: %", cast[rawptr](thvalue(v)))
    }
    else if tag == LUA_VTABLE {
        text_buffer.append_format(&text, "table: %", cast[rawptr](hvalue(v)))
    }
    else {
        lua_assert(false)
    }
    lua_writestring(L, text_buffer.as_string(&text))
}

/** testobjref1, writing both objects when it fails (testobjref). */
testobjref :: fn(g : ptr[mut global_State], f : ptr[mut GCObject], t : ptr[mut GCObject]) -> bool {
    r1 := testobjref1(g, f, t)
    if !r1 {
        storage : u8[32]
        text := text_buffer.make(storage[..])
        text_buffer.append_format(&text, "%(%{02X}) - ", g.gcstate, g.currentwhite)
        lua_writestring(mainthread(g), text_buffer.as_string(&text))
        printobj(g, f)
        lua_writestring(mainthread(g), "  ->  ")
        printobj(g, t)
        lua_writestring(mainthread(g), "\n")
    }
    return r1
}

/** Checks f may point to t (checkobjref). */
checkobjref :: fn(ck : ptr[mut Checker], f : ptr[mut GCObject], t : ptr[mut GCObject]) {
    checkassert(ck, testobjref(ck.g, f, t))
}

/*
 ** Version where 't' can be NULL. In that case, it should not apply the
 ** macro 'obj2gco' over the object. ('t' may have several types, so this
 ** definition must be a macro.)  Most checks need this version, because
 ** the check may run while an object is still being created.
 */
/** checkobjref for a t that may be null (checkobjrefN): nothing for null. */
checkobjrefN :: fn[T](ck : ptr[mut Checker], f : ptr[mut GCObject], t : Optional[ptr[mut T]]) {
    if t is_some {
        checkobjref(ck, f, obj2gco(bit_cast[ptr[mut T]](t)))
    }
}

/** Checks f may hold value t: a collectable t has the right tag and passes checkobjref's test (checkvalref). */
checkvalref :: fn(ck : ptr[mut Checker], f : ptr[mut GCObject], t : ptr[TValue]) {
    checkassert(ck, !iscollectable(t) || (righttt(t) && testobjref(ck.g, f, gcvalue(t))))
}

/** Checks table h's metatable, array part and every non-empty node (checktable). */
checktable :: fn(ck : ptr[mut Checker], h : ptr[mut Table]) {
    g := ck.g
    asize := h.asize
    hgc := obj2gco(h)
    checkobjrefN(ck, hgc, h.metatable)
    for i in 0..<asize {
        aux : TValue
        arr2obj(h, i, &aux)
        checkvalref(ck, hgc, &aux)
    }
    // Upstream: walks the nodes by pointer, up to gnode(h, sizenode(h))
    for i in 0..<sizenode(h) {
        n := gnode(h, i)
        if !isempty(gval(n)) {
            k : TValue
            getnodekey(mainthread(g), &k, n)
            checkassert(ck, !keyisnil(n))
            checkvalref(ck, hgc, &k)
            checkvalref(ck, hgc, gval(n))
        }
    }
}

/** Checks userdata u's metatable and user values (checkudata). */
checkudata :: fn(ck : ptr[mut Checker], u : ptr[mut Udata]) {
    hgc := obj2gco(u)
    checkobjrefN(ck, hgc, u.metatable)
    uv := udata_uv(u) // Upstream: up to nuvalue, which is the view's count
    for i in 0..<uv.count {
        checkvalref(ck, hgc, &uv[i].uv)
    }
}

/** Checks proto f's source, constants, upvalue names, inner protos and local names (checkproto). */
checkproto :: fn(ck : ptr[mut Checker], f : ptr[mut Proto]) {
    fgc := obj2gco(f)
    checkobjrefN(ck, fgc, f.source)
    // Upstream: up to sizek, sizeupvalues, sizep and sizelocvars, which are the views' counts
    k := f.k
    for i in 0..<k.count {
        if iscollectable(&k[i]) {
            checkobjref(ck, fgc, gcvalue(&k[i]))
        }
    }
    upvalues := f.upvalues
    for i in 0..<upvalues.count {
        checkobjrefN(ck, fgc, upvalues[i].name)
    }
    p := f.p
    for i in 0..<p.count {
        checkobjrefN(ck, fgc, p[i])
    }
    locvars := f.locvars
    for i in 0..<locvars.count {
        checkobjrefN(ck, fgc, locvars[i].varname)
    }
}

/** Checks C closure cl's upvalues (checkCclosure). */
checkCclosure :: fn(ck : ptr[mut Checker], cl : ptr[mut CClosure]) {
    clgc := obj2gco(cl)
    upvalue := cclosure_upvalue(cl)
    for i in 0..<upvalue.count {
        checkvalref(ck, clgc, &upvalue[i])
    }
}

/** Checks Lua closure cl's proto and upvalues, and a closed upvalue's value (checkLclosure). */
checkLclosure :: fn(ck : ptr[mut Checker], cl : ptr[mut LClosure]) {
    clgc := obj2gco(cl)
    checkobjrefN(ck, clgc, cl.p)
    upvals := lclosure_upvals(cl)
    for i in 0..<upvals.count {
        if upvals[i] is_some {
            uv := bit_cast[ptr[mut UpVal]](upvals[i])
            checkobjref(ck, clgc, obj2gco(uv))
            if !upisopen(uv) {
                checkvalref(ck, obj2gco(uv), bit_cast[ptr[mut TValue]](uv.v.p))
            }
        }
    }
}

/** Whether a Lua call's saved pc is within its proto's code, its end included; true for a C call (lua_checkpc). */
lua_checkpc :: fn(L : ptr[mut lua_State], ci : ptr[CallInfo]) -> bool {
    if !isLua(ci) {
        return true
    }
    else {
        f := ci.func.p
        p := bit_cast[ptr[mut Proto]](clLvalue(s2v(L, f)).p)
        // Upstream: p->code <= savedpc <= p->code + sizecode, pointers; savedpc is an index here
        return ci.u.l.savedpc <= cast[u32](p.sizecode)
    }
}

/** Checks thread L1: its open upvalues, top and CallInfos within its stack, and every slot live (check_stack). */
check_stack :: fn(ck : ptr[mut Checker], L1 : ptr[mut lua_State]) {
    g := ck.g
    checkassert(ck, !isdead(g, obj2gco(L1)))
    if L1.stack.count == 0 {
        // incomplete thread?
        checkassert(ck, L1.openupval is_none && L1.ci is_none)
        return void
    }
    uv := L1.openupval
    loop {
        u := bit_cast[ptr[mut UpVal]](uv)
        checkassert(ck, upisopen(u)) // must be open
        uv = u.u.open.next
    }
    while uv is_some
    checkassert(ck, L1.top.p <= L1.stack_last.p)
    checkassert(ck, L1.tbclist.p <= L1.top.p)
    ci := L1.ci
    loop {
        c := bit_cast[ptr[mut CallInfo]](ci)
        checkassert(ck, c.top.p <= L1.stack_last.p)
        checkassert(ck, lua_checkpc(L1, c))
        ci = c.previous
    }
    while ci is_some
    for o in 0..<L1.stack_last.p {
        checkliveness(L1, s2v(L1, o)) // entire stack must have valid values
    }
}

/** Checks what o points to, by its type (checkrefs). */
checkrefs :: fn(ck : ptr[mut Checker], o : ptr[mut GCObject]) {
    tt := o.tt
    // Upstream: a switch on the variants
    if tt == LUA_VUSERDATA {
        checkudata(ck, gco2u(o))
    }
    else if tt == LUA_VUPVAL {
        checkvalref(ck, o, bit_cast[ptr[mut TValue]](gco2upv(o).v.p))
    }
    else if tt == LUA_VTABLE {
        checktable(ck, gco2t(o))
    }
    else if tt == LUA_VTHREAD {
        check_stack(ck, gco2th(o))
    }
    else if tt == LUA_VLCL {
        checkLclosure(ck, gco2lcl(o))
    }
    else if tt == LUA_VCCL {
        checkCclosure(ck, gco2ccl(o))
    }
    else if tt == LUA_VPROTO {
        checkproto(ck, gco2p(o))
    }
    else if tt == LUA_VSHRSTR || tt == LUA_VLNGSTR {
        checkassert(ck, !isgray(o)) // strings are never gray
    }
    else {
        checkassert(ck, false)
    }
}

/*
 ** Check consistency of an object:
 ** - Dead objects can only happen in the 'allgc' list during a sweep
 ** phase (controlled by the caller through 'maybedead').
 ** - During pause, all objects must be white.
 ** - In generational mode:
 **   * objects must be old enough for their lists ('listage').
 **   * old objects cannot be white.
 **   * old objects must be black, except for 'touched1', 'old0',
 **     threads, and open upvalues.
 **   * 'touched1' objects must be gray.
 */
/**
 * Checks object o, from a list of objects at least listage old (checkobject).
 *
 * @param maybedead Whether o may be dead (the allgc list while it's swept).
 */
checkobject :: fn(ck : ptr[mut Checker], o : ptr[mut GCObject], maybedead : bool, listage : i32) {
    g := ck.g
    if isdead(g, o) {
        checkassert(ck, maybedead)
    }
    else {
        checkassert(ck, g.gcstate != GCSpause || iswhite(o))
        if g.gckind == KGC_GENMINOR {
            // generational mode?
            checkassert(ck, getage(o) >= listage)
            if isold(o) {
                checkassert(ck, !iswhite(o))
                openupval := o.tt == LUA_VUPVAL && upisopen(gco2upv(o))
                age := getage(o)
                checkassert(ck, isblack(o) || age == G_TOUCHED1 || age == G_OLD0 || o.tt == LUA_VTHREAD || openupval)
            }
            checkassert(ck, getage(o) != G_TOUCHED1 || isgray(o))
        }
        checkrefs(ck, o)
    }
}

/** The object after o in the gray list it's in (Upstream: checkgraylist's switch); null for a type no list holds. */
graynext :: fn(ck : ptr[mut Checker], o : ptr[mut GCObject]) -> ptr[mut GCObject]? {
    tt := o.tt
    if tt == LUA_VTABLE {
        return gco2t(o).gclist
    }
    else if tt == LUA_VLCL {
        return gco2lcl(o).gclist
    }
    else if tt == LUA_VCCL {
        return gco2ccl(o).gclist
    }
    else if tt == LUA_VTHREAD {
        return gco2th(o).gclist
    }
    else if tt == LUA_VPROTO {
        return gco2p(o).gclist
    }
    else if tt == LUA_VUSERDATA {
        checkassert(ck, gco2u(o).nuvalue > 0)
        return gco2u(o).gclist
    }
    checkassert(ck, false) // other objects cannot be in a gray list
    return null
}

/**
 * Checks the gray list starting at o0: each object gray, or touched2 and not gray, and in no other list; marks each
 * with TESTBIT while the invariant is kept (checkgraylist).
 *
 * @return How many objects the list holds.
 */
checkgraylist :: fn(ck : ptr[mut Checker], o0 : ptr[mut GCObject]?) -> l_mem {
    g := ck.g
    total : l_mem = 0 // count number of elements in the list
    o := o0
    loop {
        x := bit_cast[ptr[mut GCObject]](o)
        checkassert(ck, isgray(x) != (getage(x) == G_TOUCHED2))
        checkassert(ck, !testbit(x.marked, TESTBIT))
        if keepinvariant(g) {
            l_setbit(&x.marked, TESTBIT) // mark that object is in a gray list
        }
        total += 1
        o = graynext(ck, x)
    }
    while o is_some
    return total
}

/*
 ** Check objects in gray lists.
 */
/** Checks every gray list (checkgrays). @return How many objects they hold; 0 when the invariant isn't kept. */
checkgrays :: fn(ck : ptr[mut Checker]) -> l_mem {
    g := ck.g
    total : l_mem = 0 // count number of elements in all lists
    if !keepinvariant(g) {
        return total
    }
    total += checkgraylist(ck, g.gray)
    total += checkgraylist(ck, g.grayagain)
    total += checkgraylist(ck, g.weak)
    total += checkgraylist(ck, g.allweak)
    total += checkgraylist(ck, g.ephemeron)
    return total
}

/*
 ** Check whether 'o' should be in a gray list. If so, increment
 ** 'count' and check its TESTBIT. (It must have been previously set by
 ** 'checkgraylist'.)
 */
/** Counts o in count^ if it should be in a gray list, checking checkgraylist marked it, and clears the mark. */
incifingray :: fn(ck : ptr[mut Checker], o : ptr[mut GCObject], count : ptr[mut l_mem]) {
    if !keepinvariant(ck.g) {
        return void // gray lists not being kept in these phases
    }
    if o.tt == LUA_VUPVAL {
        // only open upvalues can be gray
        checkassert(ck, !isgray(o) || upisopen(gco2upv(o)))
        return void // upvalues are never in gray lists
    }
    // these are the ones that must be in gray lists
    if isgray(o) || getage(o) == G_TOUCHED2 {
        count^ += 1
        checkassert(ck, testbit(o.marked, TESTBIT))
        resetbit(&o.marked, TESTBIT) // prepare for next cycle
    }
}

/**
 * Checks one of the object lists, its generational parts each at least their age (checklist).
 *
 * @param tof Whether its objects are marked for finalization (finobj's) or not (allgc's).
 * @return How many of its objects should be in gray lists.
 */
checklist :: fn(
    ck : ptr[mut Checker],
    maybedead : bool,
    tof : bool,
    newl : ptr[mut GCObject]?,
    survival : ptr[mut GCObject]?,
    old : ptr[mut GCObject]?,
    reallyold : ptr[mut GCObject]?
) -> l_mem {
    total : l_mem = 0 // number of object that should be in  gray lists
    o := newl
    loop {
        x := bit_cast[ptr[mut GCObject]](o)
        checkobject(ck, x, maybedead, G_NEW)
        incifingray(ck, x, &total)
        checkassert(ck, tof == tofinalize(x))
        o = x.next
    }
    while o != survival
    o = survival
    loop {
        x := bit_cast[ptr[mut GCObject]](o)
        checkobject(ck, x, false, G_SURVIVAL)
        incifingray(ck, x, &total)
        checkassert(ck, tof == tofinalize(x))
        o = x.next
    }
    while o != old
    o = old
    loop {
        x := bit_cast[ptr[mut GCObject]](o)
        checkobject(ck, x, false, G_OLD1)
        incifingray(ck, x, &total)
        checkassert(ck, tof == tofinalize(x))
        o = x.next
    }
    while o != reallyold
    o = reallyold
    loop {
        x := bit_cast[ptr[mut GCObject]](o)
        checkobject(ck, x, false, G_OLD)
        incifingray(ck, x, &total)
        checkassert(ck, tof == tofinalize(x))
        o = x.next
    }
    while o is_some
    return total
}

/**
 * Checks the whole heap of L's state with ck: the registry and main thread, the gray lists, and the fixedgc, allgc,
 * finobj and tobefnz lists, each object's references under the collector's invariants (lua_checkmemory's body).
 */
checkmemory :: fn(ck : ptr[mut Checker], L : ptr[mut lua_State]) {
    g := ck.g
    if keepinvariant(g) {
        checkassert(ck, !iswhite(obj2gco(mainthread(g))))
        checkassert(ck, !iswhite(gcvalue(&g.l_registry)))
    }
    checkassert(ck, !isdead(g, gcvalue(&g.l_registry)))
    checkassert(ck, g.sweepgc is_none || issweepphase(g))
    totalin := checkgrays(ck) // total of objects that are in gray lists
    // check 'fixedgc' list
    o := g.fixedgc
    loop {
        x := bit_cast[ptr[mut GCObject]](o)
        checkassert(ck, x.tt == LUA_VSHRSTR && isgray(x) && getage(x) == G_OLD)
        o = x.next
    }
    while o is_some
    // check 'allgc' list
    maybedead := GCSatomic < g.gcstate && g.gcstate <= GCSswpallgc
    // total of objects that should be in gray lists
    totalshould := checklist(ck, maybedead, false, g.allgc, g.survival, g.old1, g.reallyold)
    // check 'finobj' list
    totalshould += checklist(ck, false, true, g.finobj, g.finobjsur, g.finobjold1, g.finobjrold)
    // check 'tobefnz' list
    o = g.tobefnz
    loop {
        x := bit_cast[ptr[mut GCObject]](o)
        checkobject(ck, x, false, G_NEW)
        incifingray(ck, x, &totalshould)
        checkassert(ck, tofinalize(x))
        checkassert(ck, x.tt == LUA_VUSERDATA || x.tt == LUA_VTABLE)
        o = x.next
    }
    while o is_some
    if keepinvariant(g) {
        checkassert(ck, totalin == totalshould)
    }
}

/**
 * Checks all memory L's state uses (lua_checkmemory, T.checkmemory): ends the program at the first check that fails,
 * writing the objects of a failed reference first.
 *
 * @return 0 results.
 */
lua_checkmemory :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    ck := Checker.{g = G(L), fatal = true}
    checkmemory(&ck, L)
    return .Ok(0)
}

/**
 * lua_checkmemory, counting the checks that fail rather than ending the program: for the port's own tests, which
 * break the heap on purpose.
 *
 * @return How many checks failed; 0 for a sound heap.
 */
lua_checkmemory_failures :: fn(L : ptr[mut lua_State]) -> int {
    ck := Checker.{g = G(L), fatal = false}
    checkmemory(&ck, L)
    return ck.failures
}

/* }====================================================== */

/*
 ** {======================================================
 ** Disassembler
 ** =======================================================
 */

/**
 * Writes instruction pc of p as upstream's buildop: its line info and line, pc, name and arguments by its mode, as
 * "(lineinfo - line) pc - NAME  a b c (k)".
 *
 * @param pc An index into p's code.
 */
buildop :: fn(p : ptr[Proto], pc : i32, text : ptr[mut text_buffer.TextBuffer]) {
    at := cast[usize](cast[u32](pc))
    if at >= p.code.count {
        return void // Bounds: pc is below sizecode, the code's count
    }
    i := p.code[at]
    o := GET_OPCODE(i)
    name := opnames[cast[usize](o)]
    line := luaG_getfuncline(p, pc)
    lineinfo : i32 = 0
    if at < p.lineinfo.count {
        // Upstream: p->lineinfo != NULL, which then has sizecode entries
        lineinfo = cast[i32](p.lineinfo[at])
    }
    if lineinfo == ABSLINEINFO {
        text_buffer.append(text, "(__")
    }
    else {
        text_buffer.append_format(text, "(%{>2}", lineinfo)
    }
    text_buffer.append_format(text, " - %{>4}) %{>4} - ", line, pc)
    k := if GETARG_k(i) != 0 { " (k)" } else { "" }
    a := GETARG_A(i)
    match getOpMode(o) {
        case .iABC => text_buffer.append_format(text, "%{<12}%{>4} %{>4} %{>4}%", name, a, GETARG_B(i), GETARG_C(i), k)
        case .ivABC => text_buffer.append_format(
            text,
            "%{<12}%{>4} %{>4} %{>4}%",
            name,
            a,
            GETARG_vB(i),
            GETARG_vC(i),
            k
        )
        case .iABx => text_buffer.append_format(text, "%{<12}%{>4} %{>4}", name, a, GETARG_Bx(i))
        case .iAsBx => text_buffer.append_format(text, "%{<12}%{>4} %{>4}", name, a, GETARG_sBx(i))
        case .iAx => text_buffer.append_format(text, "%{<12}%{>4}", name, GETARG_Ax(i))
        case .isJ => text_buffer.append_format(text, "%{<12}%{>4}", name, GETARG_sJ(i))
    }
}

/** The proto of the Lua function at argument 1; raises "Lua function expected" for anything else. */
checkluafunction :: fn(L : ptr[mut lua_State]) -> Result[ptr[mut Proto], Thrown] {
    luaL_argcheck(L, lua_isfunction(L, 1) && lua_iscfunction(L, 1) == 0, 1, "Lua function expected")?
    return .Ok(getproto(obj_at(L, 1)))
}

/**
 * T.listcode(f): a table of Lua function f's instructions, from 1, each as buildop writes it, with fields maxstack
 * and numparams (listcode).
 */
listcode :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    p := checkluafunction(L)?
    lua_newtable(L)?
    setnameval(L, "maxstack", cast[int](p.maxstacksize))?
    setnameval(L, "numparams", cast[int](p.numparams))?
    for pc in 0..<p.sizecode {
        storage : u8[100]
        text := text_buffer.make(storage[..])
        lua_pushinteger(L, cast[lua_Integer](pc + 1))
        buildop(p, pc, &text)
        lua_pushstring(L, text_buffer.as_string(&text))?
        lua_settable(L, -3)?
    }
    return .Ok(1)
}

/** T.printcode(f): writes Lua function f's maxstack, numparams and instructions (printcode). */
printcode :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    p := checkluafunction(L)?
    storage : u8[100]
    text := text_buffer.make(storage[..])
    text_buffer.append_format(&text, "maxstack: %\nnumparams: %\n", p.maxstacksize, p.numparams)
    lua_writestring(L, text_buffer.as_string(&text))
    for pc in 0..<p.sizecode {
        line := text_buffer.make(storage[..])
        buildop(p, pc, &line)
        lua_writestring(L, text_buffer.as_string(&line))
        lua_writeline(L)
    }
    return .Ok(0)
}

/** T.listk(f): a list of Lua function f's constants (listk). */
listk :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    p := checkluafunction(L)?
    lua_createtable(L, p.sizek, 0)?
    k := p.k
    for i in 0..<k.count {
        pushobject(L, &k[i])
        lua_rawseti(L, -2, cast[lua_Integer](i + 1))?
    }
    return .Ok(1)
}

/** T.listabslineinfo(f): Lua function f's absolute line entries, as pc, line, pc, line... (listabslineinfo). */
listabslineinfo :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    p := checkluafunction(L)?
    luaL_argcheck(L, p.abslineinfo.count > 0, 1, "function has no debug info")?
    lua_createtable(L, 2 * p.sizeabslineinfo, 0)?
    abslineinfo := p.abslineinfo
    for i in 0..<abslineinfo.count {
        lua_pushinteger(L, cast[lua_Integer](abslineinfo[i].pc))
        lua_rawseti(L, -2, cast[lua_Integer](2 * i + 1))?
        lua_pushinteger(L, cast[lua_Integer](abslineinfo[i].line))
        lua_rawseti(L, -2, cast[lua_Integer](2 * i + 2))?
    }
    return .Ok(1)
}

/** T.listlocals(f, pc): the names of Lua function f's locals active at instruction pc, from 1 (listlocals). */
listlocals :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    pc := cast[i32](luaL_checkinteger(L, 2)?) - 1
    i : i32 = 0
    p := checkluafunction(L)?
    loop {
        i += 1
        name := luaF_getlocalname(p, i, pc) or_break
        lua_pushstring(L, name)?
    }
    return .Ok(i - 1)
}

/* }====================================================== */

/** Writes the running function's stack values, one a line (lua_printstack). */
lua_printstack :: fn(L : ptr[mut lua_State]) {
    n := lua_gettop(L)
    lua_writestring(L, "stack: >>\n")
    for i in 1..=n {
        storage : u8[16]
        text := text_buffer.make(storage[..])
        text_buffer.append_format(&text, "%{>3}: ", i)
        lua_writestring(L, text_buffer.as_string(&text))
        lua_printvalue(L, obj_at(L, i))
        lua_writestring(L, "\n")
    }
    lua_writestring(L, "<<\n")
}

/** T.printallstack(): writes the whole stack, each frame's start marked "---" (lua_printallstack). */
lua_printallstack :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    i : i32 = 1
    ci : ptr[mut CallInfo]? = &L.base_ci
    lua_writestring(L, "stack: >>\n")
    for p in 0..<L.top.p {
        if ci is_some && p == bit_cast[ptr[mut CallInfo]](ci).func.p {
            lua_writestring(L, "  ---\n")
            if ci == L.ci {
                ci = null // printed last frame
            }
            else {
                ci = bit_cast[ptr[mut CallInfo]](ci).next
            }
        }
        storage : u8[16]
        text := text_buffer.make(storage[..])
        text_buffer.append_format(&text, "%{>3}: ", i)
        i += 1
        lua_writestring(L, text_buffer.as_string(&text))
        lua_printvalue(L, s2v(L, p))
        lua_writestring(L, "\n")
    }
    lua_writestring(L, "<<\n")
    return .Ok(0)
}

/** T.limits(): IS32INT, MAXARG_Ax, MAXARG_Bx, OFFSET_sBx and NUM_OPCODES (get_limits). */
get_limits :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    lua_createtable(L, 0, 5)?
    setnameval(L, "IS32INT", LUAI_IS32INT)?
    setnameval(L, "MAXARG_Ax", MAXARG_Ax)?
    setnameval(L, "MAXARG_Bx", MAXARG_Bx)?
    setnameval(L, "OFFSET_sBx", OFFSET_sBx)?
    setnameval(L, "NUM_OPCODES", NUM_OPCODES)?
    return .Ok(1)
}

/** T.sizes(): the sizes in bytes of lua_State, global_State, TValue, Node and StackValue (get_sizes). */
get_sizes :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    lua_newtable(L)?
    setnameval(L, "Lua state", cast[int](size_of(lua_State)))?
    setnameval(L, "global state", cast[int](size_of(global_State)))?
    setnameval(L, "TValue", cast[int](size_of(TValue)))?
    setnameval(L, "Node", cast[int](size_of(Node)))?
    setnameval(L, "stack Value", cast[int](size_of(StackValue)))?
    return .Ok(1)
}

/**
 * T.totalmem(): the debug allocator's total, block count and most memory; T.totalmem(n) sets its memory limit, 0
 * for none; T.totalmem(typename) gives how many blocks of that type are live (mem_query).
 */
mem_query :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    mc := getmemcontrol(L)
    if lua_isnone(L, 1) {
        lua_pushinteger(L, cast[lua_Integer](mc.total))
        lua_pushinteger(L, cast[lua_Integer](mc.numblocks))
        lua_pushinteger(L, cast[lua_Integer](mc.maxmem))
        return .Ok(3)
    }
    else if lua_isnumber(L, 1) != 0 {
        limit := cast[u64](luaL_checkinteger(L, 1)?)
        if limit == 0 {
            limit = MEMCONTROL_NOLIMIT
        }
        mc.memlimit = limit
        return .Ok(0)
    }
    else {
        t := luaL_checkstring(L, 1)?
        for i in 0..<LUA_NUMTYPES #reverse {
            // Upstream: strcmp, up to t's first '\0'
            if cstr_string(string_bytes(t)) == ttypename(cast[i32](i)) {
                lua_pushinteger(L, cast[lua_Integer](mc.objcount[i]))
                return .Ok(1)
            }
        }
        return luaL_error(L, "unknown type '%s'", t)
    }
}

/** T.alloccount(n): only n more allocations that change a size succeed; T.alloccount() lifts it (alloc_count). */
alloc_count :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    mc := getmemcontrol(L)
    if lua_isnone(L, 1) {
        mc.countlimit = MEMCONTROL_NOLIMIT
    }
    else {
        mc.countlimit = cast[u64](luaL_checkinteger(L, 1)?)
    }
    return .Ok(0)
}

/** T.allocfailnext(): the next allocation fails (alloc_failnext). */
alloc_failnext :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    getmemcontrol(L).failnext = 1
    return .Ok(0)
}

/**
 * T.allocfailhist(hist): the allocations from the next on fail or not as hist's bytes say (Memcontrol.failhist): "f"
 * fails one, "g" forces a collector step at the next check, any other byte lets one through. A leading "g" forces
 * the step at once (alloc_failhist). Upstream: added after 5.5.1, for the tests of 5.5.1 bugs 8 and 9.
 *
 * @return No results. Raises an argument error when hist isn't a string.
 */
alloc_failhist :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    hist := luaL_checkstring(L, 1)?
    mc := getmemcontrol(L)
    start : usize = 0
    bytes :: string_bytes(hist)
    if bytes.count > 0 && bytes[0] == cast[u8]('g') {
        luaE_setdebt(G(L), -10) // force a GC cycle on next check
        start = 1
    }
    mc.g = G(L)
    mc.failhist = hist
    mc.failhistpos = start
    return .Ok(0)
}

/** T.trick(o): keeps collectable o, or nothing for nil, in l_Trick, for debugging (settrick). */
settrick :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    mc := getmemcontrol(L)
    if ttisnil(obj_at(L, 1)) {
        mc.l_Trick = null
    }
    else {
        mc.l_Trick = gcvalue(obj_at(L, 1))
    }
    return .Ok(0)
}

/** T.gccolor(o): "dead", "white", "black" or "gray", or "no collectable" (gc_color). */
gc_color :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    luaL_checkany(L, 1)?
    o := obj_at(L, 1)
    if !iscollectable(o) {
        lua_pushstring(L, "no collectable")?
    }
    else {
        obj := gcvalue(o)
        colour := if isdead(G(L), obj) {
            "dead"
        }
        else if iswhite(obj) {
            "white"
        }
        else if isblack(obj) {
            "black"
        }
        else {
            "gray"
        }
        lua_pushstring(L, colour)?
    }
    return .Ok(1)
}

/** The ages' names, by age (gc_age's gennames). */
gennames :: string.["new", "survival", "old0", "old1", "old", "touched1", "touched2"]

/** T.gcage(o): o's age by name, or "no collectable" (gc_age). */
gc_age :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    luaL_checkany(L, 1)?
    o := obj_at(L, 1)
    if !iscollectable(o) {
        lua_pushstring(L, "no collectable")?
    }
    else {
        obj := gcvalue(o)
        lua_pushstring(L, gennames[cast[usize](cast[u32](getage(obj))) % gennames.count])? // Bounds: an age is 0-6
    }
    return .Ok(1)
}

/** T.pobj(o): writes o as printobj does, or "no collectable" (gc_printobj). */
gc_printobj :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    luaL_checkany(L, 1)?
    o := obj_at(L, 1)
    if !iscollectable(o) {
        lua_writestring(L, "no collectable\n")
    }
    else {
        obj := gcvalue(o)
        printobj(G(L), obj)
        lua_writestring(L, "\n")
    }
    return .Ok(0)
}

/** The collector's states' names, by state, and "" last (statenames). */
statenames :: string.[
    "propagate",
    "enteratomic",
    "atomic",
    "sweepallgc",
    "sweepfinobj",
    "sweeptobefnz",
    "sweepend",
    "callfin",
    "pause",
    ""
]

/** The states statenames name, in its order, and -1 for "" (gc_state's states). */
gcstates :: i32.[
    GCSpropagate,
    GCSenteratomic,
    GCSatomic,
    GCSswpallgc,
    GCSswpfinobj,
    GCSswptobefnz,
    GCSswpend,
    GCScallfin,
    GCSpause,
    -1
]

/**
 * T.gcstate(): the collector's state by name; T.gcstate(name) runs the incremental collector until it's in that
 * state, through a pause when it's past it (gc_state). Raises in generational mode.
 */
gc_state :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    option := gcstates[cast[usize](cast[u32](luaL_checkoption(L, 1, "", statenames)?)) % gcstates.count]
    g := G(L)
    if option == -1 {
        lua_pushstring(L, statenames[cast[usize](g.gcstate) % statenames.count])?
        return .Ok(1)
    }
    else {
        if g.gckind != KGC_INC {
            luaL_error(L, "cannot change states in generational mode")?
        }
        lua_lock(L)
        if option < cast[i32](g.gcstate) {
            // must cross 'pause'?
            luaC_runtilstate(L, GCSpause, 1)? // run until pause
        }
        luaC_runtilstate(L, option, 0)? // do not skip propagation state
        lua_assert(cast[i32](g.gcstate) == option)
        lua_unlock(L)
        return .Ok(0)
    }
}

/**
 * The test build's luai_tracegc (luai_tracegctest), called by luaC_step as a step begins (first 1) and ends (0):
 * while T.tracegc has set one, calls the registry's "tracegc" with first, the collector stopped meanwhile.
 *
 * @return Raises what the function raises.
 */
luai_tracegctest :: fn(L : ptr[mut lua_State], first : i32) -> Result[void, Thrown] {
    if !isdebugalloc(G(L).allocator) || getmemcontrol(L).tracinggc == 0 {
        // Upstream: one static for the process; a state on another allocator traces nothing here
        return .Ok
    }
    else {
        g := G(L)
        lua_unlock(L)
        g.gcstp = GCSTPGC
        lua_checkstack(L, 10)?
        lua_getfield(L, LUA_REGISTRYINDEX, "tracegc")?
        lua_pushboolean(L, first)
        lua_call(L, 1, 0)?
        g.gcstp = 0
        lua_lock(L)
        return .Ok
    }
}

/** T.tracegc(f): f is called as each collector step begins and ends; T.tracegc(nil) stops it (tracegc). */
tracegc :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    mc := getmemcontrol(L)
    if lua_isnil(L, 1) {
        mc.tracinggc = 0
    }
    else {
        mc.tracinggc = 1
        lua_setfield(L, LUA_REGISTRYINDEX, "tracegc")?
    }
    return .Ok(0)
}

/** T.hash(s): string s's hash; T.hash(k, t): key k's main position in table t's hash part (hash_query). */
hash_query :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    if lua_isnone(L, 2) {
        luaL_argcheck(L, lua_type(L, 1) == LUA_TSTRING, 1, "string expected")?
        ts := tsvalue(obj_at(L, 1))
        if ts.tt == LUA_VLNGSTR {
            luaS_hashlongstr(ts) // make sure long string has a hash
        }
        lua_pushinteger(L, cast[lua_Integer](cast[i32](ts.hash)))
    }
    else {
        o := obj_at(L, 1)
        luaL_checktype(L, 2, LUA_TTABLE)?
        t := hvalue(obj_at(L, 2))
        lua_pushinteger(L, cast[lua_Integer](luaH_mainposition(t, o)))
    }
    return .Ok(1)
}

/**
 * T.stacklevel(): the stack's top, the stack's size, the C calls (nCcalls), the CallInfos (nci), and the address of a
 * local, which shows how deep the C stack is (stacklevel).
 */
stacklevel :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    a : i32 = 0
    lua_pushinteger(L, cast[lua_Integer](L.top.p))
    lua_pushinteger(L, cast[lua_Integer](stacksize(L)))
    lua_pushinteger(L, cast[lua_Integer](L.nCcalls))
    lua_pushinteger(L, cast[lua_Integer](L.nci))
    lua_pushinteger(L, cast[lua_Integer](cast[uint](cast[rawptr](&a))))
    return .Ok(5)
}

/** T.resetCI(): frees the CallInfos past the running one (resetCI). */
resetCI_ :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    ci := bit_cast[ptr[mut CallInfo]](L.ci)
    loop {
        tofree := bit_cast[ptr[mut CallInfo]](ci.next)
        ci.next = tofree.next
        luaM_free(L, tofree)
        L.nci -= 1
    }
    while ci.next is_some
    return .Ok(0)
}

/** T.reallocstack(n): reallocates the stack to n slots past its top (reallocstack). */
reallocstack :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    n := cast[i32](luaL_checkinteger(L, 1)?)
    lua_lock(L)
    luaD_reallocstack(L, cast[i32](L.top.p) + n, 1)?
    lua_unlock(L)
    return .Ok(0)
}

/**
 * T.querytab(t): table t's array size, hash size and length hint; T.querytab(t, i): its array slot i (index and
 * value), or past the array its node i - asize (key, value and next) (table_query).
 */
table_query :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    i := cast[i32](luaL_optinteger(L, 2, -1)?)
    luaL_checktype(L, 1, LUA_TTABLE)?
    t := hvalue(obj_at(L, 1))
    asize := t.asize
    if i == -1 {
        lua_pushinteger(L, cast[lua_Integer](asize))
        lua_pushinteger(L, cast[lua_Integer](allocsizenode(t)))
        lua_pushinteger(L, cast[lua_Integer](if asize > 0 { lenhint(t)^ } else { 0 }))
        return .Ok(3)
    }
    else if cast[u32](i) < asize {
        lua_pushinteger(L, cast[lua_Integer](i))
        if !tagisempty(getArrTag(t, cast[u32](i))^) {
            arr2obj(t, cast[u32](i), s2v(L, L.top.p))
        }
        else {
            setnilvalue2s(L, L.top.p)
        }
        api_incr_top(L)
        lua_pushnil(L)
    }
    else {
        j := i - cast[i32](asize)
        if cast[u32](j) < cast[u32](sizenode(t)) {
            k : TValue
            getnodekey(L, &k, gnode(t, j))
            if !isempty(gval(gnode(t, j))) || ttisnil(&k) || ttisnumber(&k) {
                pushobject(L, &k)
            }
            else {
                lua_pushliteral(L, "<undef>")?
            }
            if !isempty(gval(gnode(t, j))) {
                pushobject(L, gval(gnode(t, j)))
            }
            else {
                lua_pushnil(L)
            }
            lua_pushinteger(L, cast[lua_Integer](gnext(gnode(t, j))))
        }
    }
    return .Ok(3)
}

/** T.gcquery(): the collector's kind, state, total bytes, debt, marked bytes and major-minor count (gc_query). */
gc_query :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    g := G(L)
    kind := if g.gckind == KGC_INC { "inc" } else if g.gckind == KGC_GENMAJOR { "genmajor" } else { "genminor" }
    lua_pushstring(L, kind)?
    lua_pushstring(L, statenames[cast[usize](g.gcstate) % statenames.count])?
    lua_pushinteger(L, cast[lua_Integer](gettotalbytes(g)))
    lua_pushinteger(L, cast[lua_Integer](g.GCdebt))
    lua_pushinteger(L, cast[lua_Integer](g.GCmarked))
    lua_pushinteger(L, cast[lua_Integer](g.GCmajorminor))
    return .Ok(6)
}

/** T.codeparam(p): percentage p coded as the collector keeps its parameters (test_codeparam). */
test_codeparam :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    p := luaL_checkinteger(L, 1)?
    lua_pushinteger(L, cast[lua_Integer](luaO_codeparam(cast[u32](p))))
    return .Ok(1)
}

/** T.applyparam(p, x): coded parameter p applied to x (test_applyparam). */
test_applyparam :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    p := luaL_checkinteger(L, 1)?
    x := luaL_checkinteger(L, 2)?
    lua_pushinteger(L, cast[lua_Integer](luaO_applyparam(cast[lu_byte](p), cast[l_mem](x))))
    return .Ok(1)
}

/** T.querystr(): the string table's size and use; T.querystr(i): the strings in its bucket i, from 1 (string_query). */
string_query :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    tb := &G(L).strt
    s := cast[i32](luaL_optinteger(L, 1, 0)?) - 1
    if s == -1 {
        lua_pushinteger(L, cast[lua_Integer](tb.size))
        lua_pushinteger(L, cast[lua_Integer](tb.nuse))
        return .Ok(2)
    }
    else if s >= 0 && cast[usize](s) < tb.hash.count {
        // Upstream: s < tb->size, the hash's count here, which a negative s below -1 passed too (and read before it)
        n : i32 = 0
        ts := tb.hash[cast[usize](s)]
        loop {
            x := bit_cast[ptr[mut TString]](ts)
            setsvalue2s(L, L.top.p, x)
            api_incr_top(L)
            n += 1
            ts = x.u.hnext
        }
        while ts is_some
        return .Ok(n)
    }
    else {
        return .Ok(0)
    }
}

/** The table T.ref and its kin use: argument 2 when it's a table, else the registry (getreftable). */
getreftable :: fn(L : ptr[mut lua_State]) -> i32 {
    if lua_istable(L, 2) {
        // is there a table as second argument?
        return 2 // use it as the table
    }
    else {
        return LUA_REGISTRYINDEX // default is to use the register
    }
}

/** T.ref(v [, t]): a reference to v in t or the registry (tref). */
tref :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    t := getreftable(L)
    level := lua_gettop(L)
    luaL_checkany(L, 1)?
    lua_pushvalue(L, 1)
    lua_pushinteger(L, cast[lua_Integer](luaL_ref(L, t)?))
    lua_assert(lua_gettop(L) == level + 1) // +1 for result
    return .Ok(1)
}

/** T.getref(r [, t]): the value reference r names (getref). */
getref :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    t := getreftable(L)
    level := lua_gettop(L)
    lua_rawgeti(L, t, luaL_checkinteger(L, 1)?)
    lua_assert(lua_gettop(L) == level + 1)
    return .Ok(1)
}

/** T.unref(r [, t]): frees reference r (unref). */
unref :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    t := getreftable(L)
    level := lua_gettop(L)
    luaL_unref(L, t, cast[i32](luaL_checkinteger(L, 1)?))?
    lua_assert(lua_gettop(L) == level)
    return .Ok(0)
}

/**
 * T.upvalue(f, n): upvalue n's value and name; T.upvalue(f, n, v): sets it to v, giving its name (upvalue; lvm has
 * one).
 */
upvalue_ :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    n := cast[i32](luaL_checkinteger(L, 2)?)
    luaL_checktype(L, 1, LUA_TFUNCTION)?
    if lua_isnone(L, 3) {
        name := lua_getupvalue(L, 1, n) or_return .Ok(0)
        lua_pushstring(L, name)?
        return .Ok(2)
    }
    else {
        name := lua_setupvalue(L, 1, n)
        lua_pushstring(L, name)?
        return .Ok(1)
    }
}

/** T.newuserdata([size [, nuv]]): a full userdata of size zero bytes with nuv user values (newuserdata). */
newuserdata :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    size := cast[usize](luaL_optinteger(L, 1, 0)?)
    nuv := cast[i32](luaL_optinteger(L, 2, 0)?)
    p := lua_newuserdatauv(L, size, nuv)?
    for i in 0..<p.count {
        p[i] = 0
    }
    return .Ok(1)
}

/**
 * T.pushuserdata(u): a light userdata whose address is integer u (pushuserdata). Upstream: casts the integer to a
 * pointer; the port makes the address by offsetting null, and it's never followed.
 */
pushuserdata :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    u := luaL_checkinteger(L, 1)?
    nothing : rawptr = null
    lua_pushlightuserdata(L, nothing + cast[usize](u))
    return .Ok(1)
}

/** T.udataval(u): userdata u's address as an integer, or 0 for none (udataval). */
udataval :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    lua_pushinteger(L, cast[lua_Integer](cast[uint](lua_touserdata(L, 1))))
    return .Ok(1)
}

/** T.doonnewstack(code): runs code in a new thread, giving its status (doonnewstack). */
doonnewstack :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    L1 := lua_newthread(L)?
    l : usize = 0
    s := luaL_checklstring(L, 1, &l)?
    status := luaL_loadbufferx(L1, s, l, s, "t")?
    if status == LUA_OK {
        status = lua_pcall(L1, 0, 0, 0)?
    }
    lua_pushinteger(L, cast[lua_Integer](status))
    return .Ok(1)
}

/**
 * T.s2d(s): the double whose bytes are s's first 8 (s2d). Upstream: reads them through a pointer cast, past a shorter
 * string's end; the bytes past its end read as 0 here.
 */
s2d :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    s := string_bytes(luaL_checkstring(L, 1)?)
    bits : u64 = 0
    for i in 0..<8 {
        at := cast[usize](i)
        b : u64 = if at < s.count { cast[u64](s[at]) } else { 0 }
        bits |= b << cast[u32](8 * i) // little endian, as the targets
    }
    lua_pushnumber(L, bit_cast[f64](bits))
    return .Ok(1)
}

/** T.d2s(d): the 8 bytes of double d, as a string (d2s). */
d2s :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    d := luaL_checknumber(L, 1)?
    bits := bit_cast[u64](d)
    bytes : u8[8]
    for i in 0..<bytes.count {
        bytes[i] = cast[u8]((bits >> cast[u32](8 * i)) & 0xFF) // little endian, as the targets
    }
    lua_pushlstring(L, bytes_string(bytes[..]), bytes.count)?
    return .Ok(1)
}

/** T.num2int(v): lua_tointeger of v (num2int). */
num2int :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    lua_pushinteger(L, lua_tointeger(L, 1))
    return .Ok(1)
}

/** T.makeseed(): a seed from luaL_makeseed (makeseed). */
makeseed :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    lua_pushinteger(L, cast[lua_Integer](luaL_makeseed(L)))
    return .Ok(1)
}

/** T.log2(x): the ceiling of x's base-2 logarithm (log2_aux). */
log2_aux :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    x := cast[u32](luaL_checkinteger(L, 1)?)
    lua_pushinteger(L, cast[lua_Integer](luaO_ceillog2(x)))
    return .Ok(1)
}

/**
 * T.externKstr(s): an external string over s's own bytes, with no function to free them (externKstr); it's valid only
 * while s is alive, as upstream's.
 */
externKstr :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    len : usize = 0
    _ = luaL_checklstring(L, 1, &len)?
    /*
     * Upstream: passes luaL_checklstring's pointer, its '\0' after len; the view ends at len, so the same bytes are
     * taken again with the '\0' every string has after its contents (an external one's too)
     */
    bytes := getstr(tsvalue(obj_at(L, 1)))
    s := string_of(cast[ptr[u8]](bytes.data), len + 1)
    lua_pushexternalstring(L, s, len, null, null)?
    return .Ok(1)
}

/*
 ** Create a buffer with the content of a given string and then
 ** create an external string using that buffer. Use the allocation
 ** function from Lua to create and free the buffer.
 */
/** T.externstr(s): an external string over a copy of s, in a block from the state's lua_Alloc (externstr). */
externstr :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    len : usize = 0
    s := luaL_checklstring(L, 1, &len)?
    ud : rawptr = null
    allocf := lua_getallocf(L, &ud) // get allocation function
    // create the buffer
    buff := allocf(ud, null, 0, len + 1)
    if buff == null {
        // memory error?
        lua_pushliteral(L, "not enough memory")?
        return lua_error(L) // raise a memory error
    }
    /*
     * copy string content to buffer, including ending 0
     * Upstream: memcpy of len + 1 bytes; s has no '\0' after it here, so the 0 is written
     */
    to := view_of(cast[ptr[mut u8]](buff), len + 1)
    from := string_bytes(s)
    for i in 0..<to.count {
        to[i] = if i < from.count { from[i] } else { 0 }
    }
    // create external string
    lua_pushexternalstring(L, bytes_string(to), len, allocf, ud)?
    return .Ok(1)
}

/*
 * nonblock is NULL without LUA_USE_POSIX, as on Windows: T.nonblock is false (luaL_setfuncs's placeholder).
 * Upstream: on POSIX, sets a file's descriptor non-blocking; the package has no files.
 */

/** The error number closeerror's handles fail with: EDOM, 33 on every platform the port runs on. */
CLOSEERROR_ERRNO :: 33

/** strerror(EDOM), as glibc words it (as os_lib words every error). */
CLOSEERROR_MESSAGE :: "Numerical argument out of domain"

/** The close function closeerror gives a handle: fails as fclose would, with "fake file: " and EDOM's message. */
// Upstream: from upstream bd1578bdc5 (after 5.5.1); a lua_CFunction, its type that function type's
aux_closeerror :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    // Upstream: errno = EDOM, an arbitrary error defined in ISO C; the error number is passed here
    return luaL_fileresult(L, 0, "fake file", CLOSEERROR_ERRNO, CLOSEERROR_MESSAGE)
}

/*
 ** Change a file handle so that it raises an error when closed. When called
 ** with no arguments, return the error message that will be given.
 */
/**
 * T.closeerror([file]): makes file's close fail (its close function aux_closeerror), giving file back; with no
 * argument, the message that failure gives.
 *
 * @return file, or the message. Raises an argument error when the argument isn't a file handle.
 */
// Upstream: from upstream bd1578bdc5 (after 5.5.1)
closeerror :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    if lua_isnone(L, 1) {
        lua_pushstring(L, CLOSEERROR_MESSAGE)?
    }
    else {
        stream := cast[ptr[mut luaL_Stream]](luaL_checkudata(L, 1, LUA_FILEHANDLE)?)
        stream.closef = aux_closeerror
        lua_settop(L, 1)?
    }
    return .Ok(1)
}

/* }====================================================== */

/** The T library's functions but testC's (ltests_testc.hsc's testc_funcs), in upstream's order (tests_funcs). */
tests_funcs :: luaL_Reg.[
    .{name = "checkmemory", func = lua_checkmemory},
    .{name = "d2s", func = d2s},
    .{name = "doonnewstack", func = doonnewstack},
    .{name = "gccolor", func = gc_color},
    .{name = "gcage", func = gc_age},
    .{name = "gcstate", func = gc_state},
    .{name = "tracegc", func = tracegc},
    .{name = "pobj", func = gc_printobj},
    .{name = "getref", func = getref},
    .{name = "hash", func = hash_query},
    .{name = "log2", func = log2_aux},
    .{name = "limits", func = get_limits},
    .{name = "listcode", func = listcode},
    .{name = "printcode", func = printcode},
    .{name = "printallstack", func = lua_printallstack},
    .{name = "listk", func = listk},
    .{name = "listabslineinfo", func = listabslineinfo},
    .{name = "listlocals", func = listlocals},
    .{name = "newuserdata", func = newuserdata},
    .{name = "num2int", func = num2int},
    .{name = "makeseed", func = makeseed},
    .{name = "pushuserdata", func = pushuserdata},
    .{name = "gcquery", func = gc_query},
    .{name = "querystr", func = string_query},
    .{name = "querytab", func = table_query},
    .{name = "codeparam", func = test_codeparam},
    .{name = "applyparam", func = test_applyparam},
    .{name = "ref", func = tref},
    .{name = "s2d", func = s2d},
    .{name = "stacklevel", func = stacklevel},
    .{name = "resetCI", func = resetCI_},
    .{name = "reallocstack", func = reallocstack},
    .{name = "sizes", func = get_sizes},
    .{name = "totalmem", func = mem_query},
    .{name = "alloccount", func = alloc_count},
    .{name = "allocfailnext", func = alloc_failnext},
    .{name = "allocfailhist", func = alloc_failhist},
    .{name = "trick", func = settrick},
    .{name = "udataval", func = udataval},
    .{name = "unref", func = unref},
    .{name = "upvalue", func = upvalue_},
    .{name = "externKstr", func = externKstr},
    .{name = "externstr", func = externstr},
    .{name = "nonblock", func = null},
    .{name = "closeerror", func = closeerror} // Upstream: from upstream bd1578bdc5 (after 5.5.1)
]

/**
 * Opens the T library (luaB_opentests), as the test build's luai_openlibs does with luaL_requiref: sets tpanic as
 * the panic function and warnf as the warning function, _WARN to false, the status codes testC reads (regcodes), and
 * gives the table of tests_funcs and testc_funcs. L's state must run on the debug allocator (luaL_newstate's in the
 * test build).
 *
 * Upstream: atexit(checkfinalmem); here close_state runs it when the last state on the debug allocator closes
 * (debug_closed).
 *
 * @return 1 result, the table. Raises a memory error.
 */
luaB_opentests :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    lua_atpanic(L, tpanic)
    lua_setwarnf(L, warnf, cast[rawptr](onheap(L)))
    lua_pushboolean(L, 0)
    lua_setglobal(L, "_WARN")? // _WARN = false
    regcodes(L)?
    // Upstream: f == debug_realloc && ud == &l_memcontrol; the state's runtime.Allocator is the debug allocator here
    lua_assert(isdebugalloc(G(L).allocator))
    // Upstream: lua_setallocf(L, f, ud), to exercise it; it takes a runtime.Allocator here
    lua_setallocf(L, G(L).allocator)
    luaL_newlib(L, tests_funcs)?
    luaL_setfuncs(L, testc_funcs, 0)?
    return .Ok(1)
}
