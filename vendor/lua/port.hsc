package lua

import compiler from "base:compiler"
import intrinsics from "base:intrinsics"
import runtime from "base:runtime"

/*
 * The port's own helpers, which upstream has no file for (README, Writing the Code).
 */

/**
 * Ends the program, saying which upstream function isn't ported yet: the body of every stub, so each function upstream
 * has can exist, and be called, before it's ported.
 *
 * @param upstream What isn't ported, as upstream names it, like "lvm.c's luaV_concat isn't ported".
 * @param location Where it was called from, the stub; the caller's location by default.
 */
not_ported :: fn(upstream : string, location := #caller_location) #never_returns {
    runtime.assert(false, upstream, location)
    intrinsics.trap()
}

/**
 * Whether this is the test build, upstream's ltests.h, which the suite's files that use T run under: on with
 * `--setting=lua_tests=on`, off by default. It turns on LUAI_ASSERT, luai_tracegc, the lua_lock checks, the debug
 * allocator (luaL_newstate's, ltests.hsc), the user-state hooks, and ltests.h's smaller limits (LUAL_BUFFERSIZE,
 * MINSTRTABSIZE, MAXIWTHABS, STRCACHE_N and STRCACHE_M, MAXINDEXRK, LUAI_MAXSTACK, LUAI_MAXCCALLS), room for the lock
 * beside the extra space (LUAI_LOCKSPACE) and
 * LUA_COMPAT_GLOBAL off, each where upstream defines it. MAXINDEXRK changes the code generated, so the unit tests run
 * only without it (README, Tests).
 */
LUA_TESTS :: #run compiler.target_setting("lua_tests", default = "off") == "on"

/**
 * Whether upstream's internal checks run: lua_assert and api_check, which upstream turns on with LUAI_ASSERT and
 * LUA_USE_APICHECK. On unless the build says `--setting=lua_assert=off`, as benchmarks and release builds do: with it
 * on, every instruction luaV_execute runs pays for out-of-line checks. Always on in the test build (LUA_TESTS), as
 * ltests.h defines LUAI_ASSERT.
 */
LUAI_ASSERT :: LUA_TESTS || #run compiler.target_setting("lua_assert", default = "on") != "off"

/**
 * Whether every chance to collect runs a full collection (upstream's HARDMEMTESTS, its condchangemem): each
 * luaC_checkGC, the VM's checkGC, lua_gc's LUA_GCSTEP and each new table key (an emergency collection there) run
 * luaC_fullgc while the collector runs, so an object left unanchored across one is freed at once. On with
 * `--setting=lua_hardmemtests=on`, off by default; a stress build, far slower, for running the tests and the suite
 * under (README, The Test Build).
 */
LUA_HARDMEMTESTS :: #run compiler.target_setting("lua_hardmemtests", default = "off") == "on"

/**
 * Whether every stack check moves the stack (upstream's HARDSTACKTESTS, its condmovestack): luaD_checkstack, when it
 * has the room already, and luaD_shrinkstack, when it doesn't shrink, reallocate the stack at its size, so a view or
 * pointer into it kept across one reads freed memory. On with `--setting=lua_hardstacktests=on`, off by default; a
 * stress build, as LUA_HARDMEMTESTS is.
 */
LUA_HARDSTACKTESTS :: #run compiler.target_setting("lua_hardstacktests", default = "off") == "on"

/** Ends the program for a stack index past the stack's end, which upstream's checks before each push rule out. */
stack_overrun :: fn(location := #caller_location) #never_returns {
    runtime.assert(false, "a stack slot past the stack's end", location)
    intrinsics.trap()
}

/** Ends the program where upstream calls abort(). */
abort_state :: fn(why : string, location := #caller_location) #never_returns {
    runtime.assert(false, why, location)
    intrinsics.trap()
}

/*
 * C strings, for code that walks a const char * by index (README, Types): a string here is a view with no '\0' after
 * it, so reading at its end gives the '\0' C would find there.
 */

/**
 * The byte at index i of s, as C reads s[i] of a '\0'-terminated string: 0 at or past s's end, and for i negative.
 *
 * @param s The text; a '\0' inside it reads as 0 too, as in C.
 * @param i The index, in bytes.
 * @return The byte, 0 to 255.
 */
cstr_at :: fn(s : string, i : int) -> i32 {
    bytes :: string_bytes(s)
    if i < 0 || cast[usize](i) >= bytes.count {
        return 0
    }
    return cast[i32](bytes[cast[usize](i)])
}

/** How many bytes of s come before its first '\0', or all of them (C's strlen). */
cstr_len :: fn(s : string) -> usize {
    bytes :: string_bytes(s)
    for i in 0..<bytes.count {
        if bytes[i] == 0 {
            return i
        }
    }
    return bytes.count
}

/**
 * The index of the first byte of s, before any '\0', that's one of set's bytes (C's strpbrk), or -1 for none.
 *
 * @param s The text searched; its first '\0' ends it.
 * @param set The bytes looked for.
 */
cstr_pbrk :: fn(s : string, set : string) -> int {
    bytes :: string_bytes(s)
    wanted :: string_bytes(set)
    for i in 0..<bytes.count {
        if bytes[i] == 0 {
            return -1
        }
        for j in 0..<wanted.count {
            if bytes[i] == wanted[j] {
                return cast[int](i)
            }
        }
    }
    return -1
}

/** The index of the first c in s, before any '\0', or -1 for none (C's strchr, for c not 0). */
cstr_chr :: fn(s : string, c : u8) -> int {
    bytes :: string_bytes(s)
    for i in 0..<bytes.count {
        if bytes[i] == 0 {
            return -1
        }
        if bytes[i] == c {
            return cast[int](i)
        }
    }
    return -1
}

/** bytes as text: the same memory, all of it, '\0's included; "" for none. */
bytes_string :: fn(bytes : u8[]) -> string {
    if bytes.count == 0 {
        return ""
    }
    return string_of(&bytes[0], bytes.count)
}

/** A '\0'-terminated text in bytes, up to its '\0' (or all of bytes, without one), as a string over the same memory. */
cstr_string :: fn(bytes : u8[]) -> string {
    for i in 0..<bytes.count {
        if bytes[i] == 0 {
            return bytes_string(bytes[..<i])
        }
    }
    return bytes_string(bytes)
}
