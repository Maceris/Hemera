package lua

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
 * Whether upstream's internal checks run: lua_assert and api_check, which upstream turns on with LUAI_ASSERT and
 * LUA_USE_APICHECK. On while the port is written (plan.md, L1-L3); off for the benchmarks.
 */
LUAI_ASSERT :: true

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
