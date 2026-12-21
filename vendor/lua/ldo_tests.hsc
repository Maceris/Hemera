package lua

import testing from "std:testing"

/*
 * Tests of ldo.hsc with C functions only, so they run without the VM: calls and returns of every arity, __call,
 * protected calls and the error object, C and Lua stack overflows and "error in error handling", shrinking, the
 * hooks' bookkeeping, to-be-closed variables on return and on error, and coroutines (yields, continuations, errors,
 * a coroutine closing itself, a raise moving to the main thread). Upstream's behavior is the expectation; messages
 * are upstream's. Every state is counted (open_counted), so each test also checks that closing freed every block.
 */

/** The number of values above L's running function: a C function's arguments, as lua_gettop gives them. */
test_nargs :: fn(L : ptr[mut lua_State]) -> i32 {
    return cast[i32](L.top.p - (bit_cast[ptr[mut CallInfo]](L.ci).func.p + 1))
}

/** Pushes integer v on L's top. */
push_int :: fn(L : ptr[mut lua_State], v : lua_Integer) {
    setivalue(s2v(L, L.top.p), v)
    L.top.p += 1
}

/** Pushes light C function f on L's top. */
push_cfunction :: fn(L : ptr[mut lua_State], f : lua_CFunction) {
    setfvalue(s2v(L, L.top.p), f)
    L.top.p += 1
}

/** The string in stack slot o, or "" when it isn't one. */
string_at :: fn(L : ptr[mut lua_State], o : StkId) -> string {
    v := s2v(L, o)
    if !ttisstring(v) {
        return ""
    }
    return getstring(tsvalue(v))
}

/*
 * The tests' C functions keep what they saw in the main thread's extra space (LUA_EXTRASPACE bytes), the one place a
 * light C function can reach without the API: the package has no mutable globals.
 */

/** Sets byte i (below LUA_EXTRASPACE) of the main thread's extra space to v. */
note :: fn(L : ptr[mut lua_State], i : i32, v : u8) {
    at := cast[usize](cast[u32](i))
    if at >= fromstate(mainthread(G(L))).extra_.count {
        // Hemera: LUA_EXTRASPACE, which the bounds prover can't see through #run
        abort_state("note: past the extra space")
    }
    fromstate(mainthread(G(L))).extra_[at] = v
}

/** Byte i (below LUA_EXTRASPACE) of the main thread's extra space. */
noted :: fn(L : ptr[mut lua_State], i : i32) -> u8 {
    at := cast[usize](cast[u32](i))
    if at >= fromstate(mainthread(G(L))).extra_.count {
        // Hemera: LUA_EXTRASPACE, which the bounds prover can't see through #run
        abort_state("noted: past the extra space")
    }
    return fromstate(mainthread(G(L))).extra_[at]
}

/** Clears the main thread's extra space. */
clear_notes :: fn(L : ptr[mut lua_State]) {
    for i in 0..<LUA_EXTRASPACE {
        note(L, cast[i32](i), 0)
    }
}

/** Returns all its arguments. */
echo :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    return .Ok(test_nargs(L))
}

/** Returns its last two arguments. */
last_two :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    return .Ok(2)
}

/** A function call for f_testcall: the function's slot and the results wanted. */
TestCall :: struct {
    func : StkId,
    nresults : i32,
}

/** A Pfunc calling what the TestCall ud points to describes (lapi's f_call). */
f_testcall :: fn(L : ptr[mut lua_State], ud : rawptr) -> Result[void, Thrown] {
    c := cast[ptr[mut TestCall]](ud)
    luaD_call(L, c.func, c.nresults)?
    return .Ok
}

/**
 * Calls the function at func, its arguments above it, through luaD_pcall as lua_pcall does: the error object at func
 * on an error.
 *
 * @param ef The message handler's slot, or 0 for none.
 */
pcall_at :: fn(L : ptr[mut lua_State], func : StkId, nresults : i32, ef : int = 0) -> TStatus {
    c := TestCall.{func = func, nresults = nresults}
    return test_ok(luaD_pcall(L, f_testcall, cast[rawptr](&c), cast[int](func), ef))
}

/** A table whose metatable has field event (like "__call") set to value. */
table_with_meta :: fn(L : ptr[mut lua_State], event : string, value : ptr[mut TValue]) -> ptr[mut Table] {
    /*
     * t, mt and the key are anchored nowhere until the caller pushes t: no collection meanwhile, a LUA_HARDMEMTESTS
     * one at luaH_set's new key included
     */
    oldstp := G(L).gcstp
    G(L).gcstp |= GCSTPGC
    defer G(L).gcstp = oldstp
    t := test_ok(luaH_new(L))
    mt := test_ok(luaH_new(L))
    key : TValue
    setsvalue(L, &key, test_ok(luaS_new(L, event)))
    test_done(luaH_set(L, mt, &key, value))
    t.metatable = mt
    return t
}

/** A table whose __close is C function f. */
closable_by :: fn(L : ptr[mut lua_State], f : lua_CFunction) -> ptr[mut Table] {
    fv : TValue
    setfvalue(&fv, f)
    return table_with_meta(L, "__close", &fv)
}

/*
 * luaD_call of a C function with 0 to 5 arguments, wanting 0 to 3, 7 or all results (LUA_MULTRET): the results land
 * at the function's slot, as many as wanted, missing ones nil, and the top just past them; L.ci and nCcalls are back.
 */
calls_and_returns_every_arity #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted_in_core(0)
    L := testing.require_some(t, counted.L, "a state")?
    wanteds :: i32.[-1, 0, 1, 2, 3, 7]
    ncalls := L.nCcalls
    for nargs in 0..<6 {
        for w in 0..<wanteds.count {
            wanted := cast[i32](wanteds[w])
            func := L.top.p
            push_cfunction(L, echo)
            for i in 0..<nargs {
                push_int(L, 10 + cast[lua_Integer](i))
            }
            test_done(luaD_call(L, func, wanted))
            count := if wanted == LUA_MULTRET { cast[i32](nargs) } else { wanted }
            testing.expect_eq(t, L.top.p, func + cast[StkId](count), "the top")
            for i in 0..<count {
                v := s2v(L, func + cast[StkId](i))
                if i < cast[i32](nargs) {
                    testing.expect_eq(t, ivalue(v), 10 + cast[lua_Integer](i), "a result")
                }
                else {
                    testing.expect(t, ttisnil(v), "a missing result is nil")
                }
            }
            testing.expect(t, L.ci == &onheap(L).base_ci, "back to the base CallInfo")
            L.top.p = func
        }
    }
    testing.expect_eq(t, L.nCcalls, ncalls, "nCcalls back")
    close_counted(t, counted)
    return .Ok
}

/**
 * luaD_precall calls a C function at once and gives null; a Lua function gets a CallInfo to run, missing params nil.
 */
precall_prepares_lua_frames #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted_in_core(0)
    L := testing.require_some(t, counted.L, "a state")?
    func := L.top.p
    push_cfunction(L, last_two)
    push_int(L, 1)
    push_int(L, 2)
    push_int(L, 3)
    testing.expect(t, test_ok(luaD_precall(L, func, 1)) is_none, "a C function: null")
    testing.expect_eq(t, ivalue(s2v(L, func)), cast[lua_Integer](2), "its first result")
    testing.expect_eq(t, L.top.p, func + 1, "one result wanted")
    L.top.p = func
    testing.require(t, parse_chunk(L, "local a, b, c = ... return a", TEST_CHUNK) == LUA_OK, "a chunk")?
    p := parsed_proto(L)
    push_int(L, 5)
    made := test_ok(luaD_precall(L, func, 2))
    ci := testing.require_some(t, made, "a Lua function: its CallInfo")?
    testing.expect(t, L.ci == ci, "the current one")
    testing.expect_eq(t, ci.func.p, func, "its function slot")
    testing.expect_eq(t, ci.top.p, func + 1 + cast[StkId](p.maxstacksize), "its frame")
    testing.expect_eq(t, ci.u.l.savedpc, cast[u32](0), "at the first instruction")
    testing.expect_eq(t, get_nresults(ci.callstatus), 2, "2 results wanted")
    testing.expect(t, isLua(ci), "a Lua call")
    L.ci = ci.previous
    L.top.p = func
    close_counted(t, counted)
    return .Ok
}

/*
 * A table with __call is called through it, itself the first argument; 15 such in a chain still call (the CIST_CCMT
 * counter's 4 bits), the 16th raises "'__call' chain too long", as upstream.
 */
calls_through_call_metamethods #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted_in_core(0)
    L := testing.require_some(t, counted.L, "a state")?
    fv : TValue
    setfvalue(&fv, echo)
    callable := table_with_meta(L, "__call", &fv)
    func := L.top.p
    sethvalue2s(L, func, callable)
    L.top.p += 1
    push_int(L, 1)
    push_int(L, 2)
    test_done(luaD_call(L, func, LUA_MULTRET))
    testing.expect_eq(t, L.top.p, func + 3, "the table and both arguments")
    testing.expect(t, ttistable(s2v(L, func)), "the table first")
    testing.expect_eq(t, ivalue(s2v(L, func + 2)), cast[lua_Integer](2), "then the arguments")
    L.top.p = func
    for links in i32.[15, 16] {
        // a chain: each table's __call is the next table, the last's echo
        next : TValue
        setfvalue(&next, echo)
        for i in 0..<links {
            sethvalue(L, &next, table_with_meta(L, "__call", &next))
        }
        setobj2s(L, func, &next)
        L.top.p = func + 1
        status := pcall_at(L, func, LUA_MULTRET)
        if links == 15 {
            testing.expect_eq(t, status, cast[TStatus](LUA_OK), "15 links call")
            testing.expect_eq(t, L.top.p, func + 15, "every table as an argument")
        }
        else {
            testing.expect_eq(t, status, cast[TStatus](LUA_ERRRUN), "16 links raise")
            testing.expect_eq(t, string_at(L, func), "'__call' chain too long", "the message")
        }
        L.top.p = func
    }
    close_counted(t, counted)
    return .Ok
}

/** Calls itself till the C stack overflows. */
recurse :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    lua_lock(L) // into the core, as the API is when it calls it (ltests' lock checks); a raise leaves it locked
    push_cfunction(L, recurse)
    luaD_call(L, L.top.p - 1, 0)?
    lua_unlock(L)
    return .Ok(0)
}

/** Asks for more stack than MAXSTACK. */
overflow :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    lua_lock(L) // into the core, as the API is when it calls it (ltests' lock checks); a raise leaves it locked
    luaD_checkstack(L, MAXSTACK)?
    lua_unlock(L)
    return .Ok(0)
}

/*
 * LUAI_MAXCCALLS nested C calls raise "C stack overflow"; LUAI_MAXSTACK slots raise "stack overflow" (with no
 * position: the running function is C). The protected call puts the message at the function's slot, restores
 * L.ci, nCcalls and errfunc, and shrinks the stack back from ERRORSTACKSIZE.
 */
overflows_raise_and_the_stack_shrinks #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted_in_core(0)
    L := testing.require_some(t, counted.L, "a state")?
    ncalls := L.nCcalls
    func := L.top.p
    push_cfunction(L, recurse)
    testing.expect_eq(t, pcall_at(L, func, 0), cast[TStatus](LUA_ERRRUN), "C calls overflow")
    testing.expect_eq(t, string_at(L, func), "C stack overflow", "the message")
    testing.expect_eq(t, L.nCcalls, ncalls, "nCcalls back")
    testing.expect(t, L.ci == &onheap(L).base_ci, "L.ci back")
    testing.expect_eq(t, L.top.p, func + 1, "the message on top")
    L.top.p = func
    push_cfunction(L, overflow)
    testing.expect_eq(t, pcall_at(L, func, 0), cast[TStatus](LUA_ERRRUN), "the Lua stack overflows")
    testing.expect_eq(t, string_at(L, func), "stack overflow", "the message")
    testing.expect(t, stacksize(L) <= 6 * LUA_MINSTACK, "shrunk back to a small stack")
    testing.expect_eq(t, L.stack.count, stackslots(stacksize(L)), "and its EXTRA_STACK")
    testing.expect_eq(t, L.errfunc, cast[int](0), "errfunc back")
    L.top.p = func
    close_counted(t, counted)
    return .Ok
}

/** A message handler that asks for more stack again, as a handler running out of stack would. */
grows_in_handler :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    lua_lock(L) // into the core, as the API is when it calls it (ltests' lock checks); a raise leaves it locked
    luaD_checkstack(L, ERRORSTACKSIZE)?
    lua_unlock(L)
    return .Ok(1)
}

/** A message handler that adds 100 to an integer message. */
adds_100 :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    v := s2v(L, L.top.p - 1)
    setivalue(v, ivalue(v) + 100)
    return .Ok(1)
}

/** Raises integer 7 as its error object. */
raises_7 :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    lua_lock(L) // into the core, as the API is when it calls it (ltests' lock checks); a raise leaves it locked
    push_int(L, 7)
    return .Error(luaG_errormsg(L))
}

/*
 * The message handler gets the error object and its result is the error; a handler that overflows the stack again
 * while the stack is at ERRORSTACKSIZE raises "error in error handling" (LUA_ERRERR), as errors.lua expects.
 */
message_handlers_and_error_in_error_handling #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted_in_core(0)
    L := testing.require_some(t, counted.L, "a state")?
    handler := L.top.p
    push_cfunction(L, adds_100)
    func := L.top.p
    push_cfunction(L, raises_7)
    testing.expect_eq(t, pcall_at(L, func, 0, cast[int](handler)), cast[TStatus](LUA_ERRRUN), "an error")
    testing.expect_eq(t, ivalue(s2v(L, func)), cast[lua_Integer](107), "the handler's result is the error")
    L.top.p = handler
    push_cfunction(L, grows_in_handler)
    push_cfunction(L, overflow)
    testing.expect_eq(t, pcall_at(L, func, 0, cast[int](handler)), cast[TStatus](LUA_ERRERR), "error in error handling")
    testing.expect_eq(t, string_at(L, func), "error in error handling", "the message")
    testing.expect(t, stacksize(L) < MAXSTACK, "shrunk back")
    L.top.p = handler
    close_counted(t, counted)
    return .Ok
}

/*
 * Records a hook call in the notes: byte 0 counts the calls; the first two calls' event, ftransfer and ntransfer go in
 * bytes 1 to 6; byte 7 stays 1 while every call ran with hooks disallowed, its CallInfo marked CIST_HOOKED and named
 * in ar, and line -1.
 */
record_hook :: fn(L : ptr[mut lua_State], ar : ptr[mut lua_Debug]) -> Result[void, Thrown] {
    n := cast[i32](noted(L, 0))
    if n < 2 {
        note(L, 1 + 3 * n, cast[u8](ar.event))
        note(L, 2 + 3 * n, cast[u8](L.transferinfo.ftransfer))
        note(L, 3 + 3 * n, cast[u8](L.transferinfo.ntransfer))
    }
    ci := bit_cast[ptr[mut CallInfo]](L.ci)
    held := L.allowhook == 0 && (ci.callstatus & CIST_HOOKED) != 0 && ar.i_ci == ci && ar.currentline == -1
    if !held {
        note(L, 7, 0)
    }
    note(L, 0, cast[u8](n + 1))
    return .Ok
}

/*
 * With call and return hooks on, a C call of 3 arguments returning 2 gets a call hook (transfer: 3 values from slot 1)
 * and a return hook (transfer: 2 values from slot 2, the results' offset from the function); after them hooks are
 * allowed again, the CallInfo unmarked, and the results where they belong.
 */
hooks_see_the_transfers #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted_in_core(0)
    L := testing.require_some(t, counted.L, "a state")?
    clear_notes(L)
    note(L, 7, 1)
    L.hook = record_hook
    L.hookmask = LUA_MASKCALL | LUA_MASKRET
    func := L.top.p
    push_cfunction(L, last_two)
    push_int(L, 1)
    push_int(L, 2)
    push_int(L, 3)
    test_done(luaD_call(L, func, LUA_MULTRET))
    L.hookmask = 0
    L.hook = null
    testing.expect_eq(t, noted(L, 0), cast[u8](2), "two hook calls")
    testing.expect_eq(t, noted(L, 1), cast[u8](LUA_HOOKCALL), "a call hook")
    testing.expect_eq(t, noted(L, 2), cast[u8](1), "transferring from slot 1")
    testing.expect_eq(t, noted(L, 3), cast[u8](3), "3 arguments")
    testing.expect_eq(t, noted(L, 4), cast[u8](LUA_HOOKRET), "then a return hook")
    testing.expect_eq(t, noted(L, 5), cast[u8](2), "transferring from slot 2")
    testing.expect_eq(t, noted(L, 6), cast[u8](2), "2 results")
    testing.expect_eq(t, noted(L, 7), cast[u8](1), "hooks disallowed and the call marked while each ran")
    testing.expect_eq(t, L.allowhook, cast[lu_byte](1), "hooks allowed again")
    testing.expect_eq(t, L.top.p, func + 2, "the results")
    testing.expect_eq(t, ivalue(s2v(L, func)), cast[lua_Integer](2), "moved to the function's slot")
    L.top.p = func
    close_counted(t, counted)
    return .Ok
}

/** A __close that counts its calls in note 0, and keeps its argument count in note 1 and arg 2's integer in note 2. */
close_recorder :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    note(L, 0, noted(L, 0) + 1)
    n := test_nargs(L)
    note(L, 1, cast[u8](n))
    base := bit_cast[ptr[mut CallInfo]](L.ci).func.p
    if n >= 2 && ttisinteger(s2v(L, base + 2)) {
        note(L, 2, cast[u8](ivalue(s2v(L, base + 2))))
    }
    return .Ok(0)
}

/** Opens a to-be-closed variable below its results (as lua_toclose), then returns 11 and 22. */
returns_with_tbc :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    lua_lock(L) // into the core, as the API is when it calls it (ltests' lock checks); a raise leaves it locked
    sethvalue2s(L, L.top.p, closable_by(L, close_recorder))
    L.top.p += 1
    luaF_newtbcupval(L, L.top.p - 1)?
    bit_cast[ptr[mut CallInfo]](L.ci).callstatus |= CIST_TBC // as lua_toclose marks it
    push_int(L, 11)
    push_int(L, 22)
    lua_unlock(L)
    return .Ok(2)
}

/** Opens a to-be-closed variable, then raises integer 9. */
raises_with_tbc :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    lua_lock(L) // into the core, as the API is when it calls it (ltests' lock checks); a raise leaves it locked
    sethvalue2s(L, L.top.p, closable_by(L, close_recorder))
    L.top.p += 1
    luaF_newtbcupval(L, L.top.p - 1)?
    push_int(L, 9)
    return .Error(luaG_errormsg(L))
}

/*
 * A call returning with a to-be-closed variable (CIST_TBC) closes it before moving its results (moveresults' default
 * case, CLOSEKTOP: __close gets the value alone), for any count wanted; a raise closes it with the error object as its
 * second argument (luaD_pcall's luaD_closeprotected), and the error stays the call's.
 */
closes_variables_on_return_and_error #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted_in_core(0)
    L := testing.require_some(t, counted.L, "a state")?
    for wanted in i32.[1, 2, LUA_MULTRET] {
        clear_notes(L)
        func := L.top.p
        push_cfunction(L, returns_with_tbc)
        test_done(luaD_call(L, func, wanted))
        testing.expect_eq(t, noted(L, 0), cast[u8](1), "closed once")
        testing.expect_eq(t, noted(L, 1), cast[u8](1), "with the value alone")
        count := if wanted == LUA_MULTRET { 2 } else { wanted }
        testing.expect_eq(t, L.top.p, func + cast[StkId](count), "the results")
        testing.expect_eq(t, ivalue(s2v(L, func)), cast[lua_Integer](11), "the first")
        testing.expect_eq(t, L.tbclist.p, cast[StkId](0), "the list empty again")
        L.top.p = func
    }
    clear_notes(L)
    func := L.top.p
    push_cfunction(L, raises_with_tbc)
    testing.expect_eq(t, pcall_at(L, func, 0), cast[TStatus](LUA_ERRRUN), "an error")
    testing.expect_eq(t, noted(L, 0), cast[u8](1), "closed once")
    testing.expect_eq(t, noted(L, 1), cast[u8](2), "with the error")
    testing.expect_eq(t, noted(L, 2), cast[u8](9), "which is 9")
    testing.expect_eq(t, ivalue(s2v(L, func)), cast[lua_Integer](9), "the call's error")
    testing.expect_eq(t, L.tbclist.p, cast[StkId](0), "the list empty again")
    L.top.p = func
    close_counted(t, counted)
    return .Ok
}

/** A __close that notes the error it was closed for, then raises 100 more than its count of calls (note 0). */
close_raiser :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    lua_lock(L) // into the core, as the API is when it calls it (ltests' lock checks); a raise leaves it locked
    n := noted(L, 0) + 1
    note(L, 0, n)
    base := bit_cast[ptr[mut CallInfo]](L.ci).func.p
    note(L, cast[i32](n), cast[u8](ivalue(s2v(L, base + 2)))) // the error it was closed for
    push_int(L, 100 + cast[lua_Integer](n))
    return .Error(luaG_errormsg(L))
}

/** Opens two to-be-closed variables whose __close raises, then raises integer 9. */
raises_with_two_raising_tbcs :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    lua_lock(L) // into the core, as the API is when it calls it (ltests' lock checks); a raise leaves it locked
    for i in 0..<2 {
        sethvalue2s(L, L.top.p, closable_by(L, close_raiser))
        L.top.p += 1
        luaF_newtbcupval(L, L.top.p - 1)?
    }
    push_int(L, 9)
    return .Error(luaG_errormsg(L))
}

/*
 * luaD_closeprotected goes on closing after a __close raises, each next one getting the newest error, and the last
 * error is the call's: the higher variable gets 9 and raises 101, the lower gets 101 and raises 102.
 */
closing_goes_on_after_errors #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted_in_core(0)
    L := testing.require_some(t, counted.L, "a state")?
    clear_notes(L)
    func := L.top.p
    push_cfunction(L, raises_with_two_raising_tbcs)
    testing.expect_eq(t, pcall_at(L, func, 0), cast[TStatus](LUA_ERRRUN), "an error")
    testing.expect_eq(t, noted(L, 0), cast[u8](2), "both closed")
    testing.expect_eq(t, noted(L, 1), cast[u8](9), "the first with the call's error")
    testing.expect_eq(t, noted(L, 2), cast[u8](101), "the second with the first's")
    testing.expect_eq(t, ivalue(s2v(L, func)), cast[lua_Integer](102), "the last error is the call's")
    testing.expect(t, L.ci == &onheap(L).base_ci, "L.ci back")
    testing.expect_eq(t, L.allowhook, cast[lu_byte](1), "hooks allowed")
    L.top.p = func
    close_counted(t, counted)
    return .Ok
}

/** The tag methods' callers go through luaD_call: luaT_callTMres puts one result at res, luaT_callTM none. */
tag_method_calls #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted_in_core(0)
    L := testing.require_some(t, counted.L, "a state")?
    f : TValue
    setfvalue(&f, echo)
    a : TValue
    b : TValue
    setivalue(&a, 5)
    setivalue(&b, 6)
    res := L.top.p
    L.top.p += 1
    tag := test_ok(luaT_callTMres(L, &f, &a, &b, res))
    testing.expect_eq(t, tag, LUA_VNUMINT, "an integer")
    testing.expect_eq(t, ivalue(s2v(L, res)), cast[lua_Integer](5), "the first argument back")
    testing.expect_eq(t, L.top.p, res + 1, "the top where it was")
    test_done(luaT_callTM(L, &f, &a, &b, &a))
    testing.expect_eq(t, L.top.p, res + 1, "no result left")
    L.top.p = res
    close_counted(t, counted)
    return .Ok
}

/** Continues yielder: checks it's a yield's and ctx 42, then returns its arguments and 42. */
yielder_k :: fn(L : ptr[mut lua_State], status : i32, ctx : lua_KContext) -> Result[i32, Thrown] {
    if status != LUA_YIELD || ctx != 42 {
        return .Ok(0)
    }
    push_int(L, cast[lua_Integer](ctx))
    return .Ok(test_nargs(L))
}

/** A coroutine body: yields twice its argument, continuing in yielder_k with ctx 42. */
yielder :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    v := ivalue(s2v(L, L.top.p - 1))
    push_int(L, v * 2)
    return lua_yieldk(L, 1, 42, yielder_k)
}

/** A coroutine body: yields its argument with no continuation. */
plain_yielder :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    return lua_yieldk(L, 1, 0, null)
}

/*
 * A coroutine yields to lua_resume with its values, and the next resume goes on in the continuation with LUA_YIELD and
 * the context, its arguments the body's own still on its frame and the resume's; the body's end is LUA_OK with its
 * results. Without a continuation, the resume's arguments are the call's results. A finished coroutine can't be
 * resumed.
 */
yields_and_continues #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    co := test_ok(lua_newthread(L))
    push_cfunction(co, yielder)
    push_int(co, 5)
    n : i32 = 0
    testing.expect_eq(t, test_ok(lua_resume(co, L, 1, &n)), LUA_YIELD, "yields")
    testing.expect_eq(t, n, 1, "one value")
    testing.expect_eq(t, ivalue(s2v(co, co.top.p - 1)), cast[lua_Integer](10), "twice the argument")
    testing.expect_eq(t, co.status, cast[TStatus](LUA_YIELD), "suspended")
    testing.expect_eq(t, co.nerrorJmp, 0, "no Hemera frames held")
    co.top.p -= cast[StkId](n) // as coroutine.resume's lua_xmove
    push_int(co, 7)
    push_int(co, 8)
    testing.expect_eq(t, test_ok(lua_resume(co, L, 2, &n)), LUA_OK, "ends")
    testing.expect_eq(t, n, 4, "the first argument, the resume's and the context")
    testing.expect_eq(t, ivalue(s2v(co, co.top.p - 3)), cast[lua_Integer](7), "the arguments")
    testing.expect_eq(t, ivalue(s2v(co, co.top.p - 1)), cast[lua_Integer](42), "and the context")
    co.top.p -= cast[StkId](n)
    testing.expect_eq(t, test_ok(lua_resume(co, L, 0, &n)), LUA_ERRRUN, "dead")
    testing.expect_eq(t, string_at(co, co.top.p - 1), "cannot resume dead coroutine", "the message")
    co.top.p -= 1
    // without a continuation
    co2 := test_ok(lua_newthread(L))
    push_cfunction(co2, plain_yielder)
    push_int(co2, 1)
    testing.expect_eq(t, test_ok(lua_resume(co2, L, 1, &n)), LUA_YIELD, "yields")
    co2.top.p -= cast[StkId](n)
    push_int(co2, 3)
    push_int(co2, 4)
    testing.expect_eq(t, test_ok(lua_resume(co2, L, 2, &n)), LUA_OK, "ends")
    testing.expect_eq(t, n, 2, "the resume's arguments are the results")
    testing.expect_eq(t, ivalue(s2v(co2, co2.top.p - 1)), cast[lua_Integer](4), "the last")
    close_counted(t, counted)
    return .Ok
}

/** A coroutine body raising "boom 7". */
boom :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    lua_lock(L) // into the core, as the API is when it calls it (ltests' lock checks); a raise leaves it locked
    return .Error(luaG_runerror(L, "boom %d", 7))
}

/** A coroutine body resuming itself, returning what that resume pushed, its status and lua_isyieldable's answer. */
resumes_itself :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    n : i32 = 0
    status := lua_resume(L, L, 0, &n)?
    push_int(L, cast[lua_Integer](status))
    push_int(L, cast[lua_Integer](lua_isyieldable(L)))
    return .Ok(3)
}

/** Calls plain_yielder with no yields allowed. */
yields_through_noyield :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    push_cfunction(L, plain_yielder)
    push_int(L, 1)
    lua_lock(L) // into the core, as the API would be (ltests' lock checks)
    luaD_callnoyield(L, L.top.p - 2, 0)?
    lua_unlock(L)
    return .Ok(0)
}

/*
 * A raise in a coroutine kills it: lua_resume gives the status with the message, and later resumes "cannot resume
 * dead coroutine". A running coroutine can't be resumed ("cannot resume non-suspended coroutine", which doesn't kill
 * it), nor resumed from LUAI_MAXCCALLS C calls deep ("C stack overflow"); a yield where it can't is an error.
 */
coroutine_errors #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    n : i32 = 0
    co := test_ok(lua_newthread(L))
    push_cfunction(co, boom)
    testing.expect_eq(t, test_ok(lua_resume(co, L, 0, &n)), LUA_ERRRUN, "the error")
    // as upstream: the raise left the message above the dead frame, and luaD_seterrorobj pushed it again
    testing.expect_eq(t, n, 2, "counted from the dead frame")
    testing.expect_eq(t, string_at(co, co.top.p - 1), "boom 7", "the message")
    testing.expect_eq(t, co.status, cast[TStatus](LUA_ERRRUN), "dead")
    co.top.p -= 1 // as coroutine.resume's lua_xmove of the message
    testing.expect_eq(t, test_ok(lua_resume(co, L, 0, &n)), LUA_ERRRUN, "can't resume")
    testing.expect_eq(t, string_at(co, co.top.p - 1), "cannot resume dead coroutine", "the message")
    // resuming itself
    co2 := test_ok(lua_newthread(L))
    push_cfunction(co2, resumes_itself)
    testing.expect_eq(t, test_ok(lua_resume(co2, L, 0, &n)), LUA_OK, "the body ends normally")
    testing.expect_eq(t, n, 3, "its results")
    testing.expect_eq(t, string_at(co2, co2.top.p - 3), "cannot resume non-suspended coroutine", "the message")
    testing.expect_eq(t, ivalue(s2v(co2, co2.top.p - 2)), cast[lua_Integer](LUA_ERRRUN), "LUA_ERRRUN")
    testing.expect_eq(t, ivalue(s2v(co2, co2.top.p - 1)), cast[lua_Integer](1), "a coroutine is yieldable")
    testing.expect_eq(t, lua_isyieldable(L), 0, "the main thread isn't")
    // too deep
    co3 := test_ok(lua_newthread(L))
    push_cfunction(co3, echo)
    L.nCcalls += LUAI_MAXCCALLS
    testing.expect_eq(t, test_ok(lua_resume(co3, L, 0, &n)), LUA_ERRRUN, "too deep")
    L.nCcalls -= LUAI_MAXCCALLS
    testing.expect_eq(t, string_at(co3, co3.top.p - 1), "C stack overflow", "the message")
    testing.expect_eq(t, co3.status, cast[TStatus](LUA_OK), "still alive")
    // yields where it can't
    co4 := test_ok(lua_newthread(L))
    push_cfunction(co4, yields_through_noyield)
    testing.expect_eq(t, test_ok(lua_resume(co4, L, 0, &n)), LUA_ERRRUN, "an error")
    testing.expect_eq(t, string_at(co4, co4.top.p - 1), "attempt to yield across a C-call boundary", "the message")
    func := L.top.p
    push_cfunction(L, plain_yielder)
    push_int(L, 1)
    lua_lock(L) // into the core, as the API would be (ltests' lock checks)
    testing.expect_eq(t, pcall_at(L, func, 0), cast[TStatus](LUA_ERRRUN), "the main thread can't yield")
    lua_unlock(L)
    testing.expect_eq(t, string_at(L, func), "attempt to yield from outside a coroutine", "the message")
    L.top.p = func
    close_counted(t, counted)
    return .Ok
}

/** Closes its own thread (coroutine.close of the running coroutine): never returns. */
closes_itself :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    _ = lua_closethread(L, L)?
    note(L, 0, 1) // never reached
    return .Ok(0)
}

/** A coroutine body calling closes_itself in a call that can't yield (luaD_callnoyield); notes 1 if it returns. */
closes_itself_noyield :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    func := L.top.p
    push_cfunction(L, closes_itself)
    lua_lock(L) // into the core, as the API would be (ltests' lock checks); the raise leaves it locked
    luaD_callnoyield(L, func, 0)?
    lua_unlock(L)
    note(L, 1, 1) // never reached
    return .Ok(0)
}

/*
 * A coroutine closing itself (lua_closethread(L, L): luaD_throw with LUA_OK) goes straight to its resume and ends the
 * coroutine: LUA_OK, no results, dead. Where it can't yield, it can't close itself: "cannot close self when
 * non-yieldable", which kills it (5.5.1 bugs 4 and 6; C Lua 5.5.1 closes it there too, past the protected calls).
 */
a_coroutine_closing_itself_ends_its_resume #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    clear_notes(L)
    n : i32 = -1
    co := test_ok(lua_newthread(L))
    push_cfunction(co, closes_itself)
    testing.expect_eq(t, test_ok(lua_resume(co, L, 0, &n)), LUA_OK, "ends")
    testing.expect_eq(t, n, 0, "no results")
    testing.expect_eq(t, noted(L, 0), cast[u8](0), "lua_closethread didn't return")
    testing.expect_eq(t, co.nerrorJmp, 0, "no protected call left")
    testing.expect_eq(t, test_ok(lua_resume(co, L, 0, &n)), LUA_ERRRUN, "dead")
    testing.expect_eq(t, string_at(co, co.top.p - 1), "cannot resume dead coroutine", "the message")
    co2 := test_ok(lua_newthread(L))
    push_cfunction(co2, closes_itself_noyield)
    testing.expect_eq(t, test_ok(lua_resume(co2, L, 0, &n)), LUA_ERRRUN, "an error where it can't yield")
    testing.expect_eq(t, string_at(co2, co2.top.p - 1), "cannot close self when non-yieldable", "the message")
    testing.expect_eq(t, noted(L, 0), cast[u8](0), "lua_closethread didn't return")
    testing.expect_eq(t, noted(L, 1), cast[u8](0), "nor the call")
    testing.expect_eq(t, lua_status(co2), LUA_ERRRUN, "dead")
    close_counted(t, counted)
    return .Ok
}

/** A Pfunc closing its own thread, for lua_cpcall; notes 2 if lua_closethread returns. */
closes_itself_step :: fn(L : ptr[mut lua_State], ud : rawptr) -> Result[void, Thrown] {
    _ = lua_closethread(L, L)?
    note(L, 2, 1) // never reached
    return .Ok
}

/** A coroutine body closing itself inside lua_cpcall: gives lua_cpcall's status and notes 3 when it returns. */
closes_itself_cpcall :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    status := lua_cpcall(L, closes_itself_step, null, 0)?
    note(L, 3, 1)
    lua_pushinteger(L, cast[lua_Integer](status))
    return .Ok(2)
}

/*
 * lua_cpcall runs its function non-yieldable, as a C function's lua_pcall does: a coroutine closing itself there gets
 * "cannot close self when non-yieldable" as lua_cpcall's status, and goes on. Before, the close's LUA_OK raise ended
 * at lua_cpcall's protected call, which took it for its function's success, the coroutine's frames left as they were.
 */
a_coroutine_cannot_close_itself_inside_lua_cpcall #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    clear_notes(L)
    n : i32 = -1
    co := test_ok(lua_newthread(L))
    push_cfunction(co, closes_itself_cpcall)
    testing.expect_eq(t, test_ok(lua_resume(co, L, 0, &n)), LUA_OK, "the body returns")
    testing.expect_eq(t, n, 2, "the error and the status")
    testing.expect_eq(t, noted(L, 2), cast[u8](0), "lua_closethread didn't return")
    testing.expect_eq(t, noted(L, 3), cast[u8](1), "lua_cpcall did")
    testing.expect_eq(t, string_at(co, co.top.p - 2), "cannot close self when non-yieldable", "the message")
    testing.expect_eq(t, lua_tointeger(co, -1), cast[lua_Integer](LUA_ERRRUN), "the status")
    testing.expect_eq(t, lua_status(co), LUA_OK, "the coroutine ended well")
    close_counted(t, counted)
    return .Ok
}

/** A thread and its function's slot, for calls_on_other_thread. */
OtherCall :: struct {
    L1 : ptr[mut lua_State],
    func : StkId,
}

/** A Pfunc calling, on the thread ud's OtherCall names, its function. */
calls_on_other_thread :: fn(L : ptr[mut lua_State], ud : rawptr) -> Result[void, Thrown] {
    c := cast[ptr[mut OtherCall]](ud)
    luaD_call(c.L1, c.func, 0)?
    return .Ok
}

/*
 * A raise on a thread with no protected call of its own (called straight, not resumed) resets that thread, marks it
 * dead with the status, and moves the error object to the main thread, raising there (luaD_throw's hand-off).
 */
a_raise_with_no_handler_moves_to_the_main_thread #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    L1 := test_ok(lua_newthread(L))
    c := OtherCall.{L1 = L1, func = L1.top.p}
    push_cfunction(L1, boom)
    top := L.top.p
    lua_lock(L) // into the core, as the API would be (ltests' lock checks)
    status := test_ok(luaD_pcall(L, calls_on_other_thread, cast[rawptr](&c), cast[int](top), 0))
    lua_unlock(L)
    testing.expect_eq(t, status, cast[TStatus](LUA_ERRRUN), "the main thread's protected call catches it")
    testing.expect_eq(t, string_at(L, top), "boom 7", "the message, moved")
    testing.expect_eq(t, L1.status, cast[TStatus](LUA_ERRRUN), "the thread marked dead")
    testing.expect(t, L1.ci == &onheap(L1).base_ci, "and reset")
    testing.expect_eq(t, string_at(L1, 1), "boom 7", "its error object at its base")
    L.top.p = top
    close_counted(t, counted)
    return .Ok
}

/*
 * Growing a stack erases the new segment from oldsize + EXTRA_STACK on (upstream's luaD_reallocstack): a growth after
 * a shrink must not bring stale values into the stack's usable part.
 */
growth_erases_the_old_slack #test :: fn(t : ptr[mut testing.T]) -> testing.Outcome {
    counted := open_counted(0)
    L := testing.require_some(t, counted.L, "a state")?
    test_done(luaD_checkstack(L, 300))
    big := stacksize(L)
    for i in 1..<(big + EXTRA_STACK) {
        setivalue(s2v(L, cast[StkId](i)), 77)
    }
    test_done(luaD_shrinkstack(L))
    small := stacksize(L)
    testing.expect(t, small < big / 3, "shrunk")
    _ = test_ok(luaD_growstack(L, 100, 1))
    testing.expect(t, stacksize(L) > small, "grown")
    stale := 0
    for i in (small + EXTRA_STACK)..<(stacksize(L) + EXTRA_STACK) {
        if !ttisnil(s2v(L, cast[StkId](i))) {
            stale += 1
        }
    }
    testing.expect_eq(t, stale, 0, "upstream: every slot past the old size + EXTRA_STACK is nil")
    for i in 1..<cast[i32](L.stack.count) {
        setnilvalue(s2v(L, cast[StkId](i)))
    }
    close_counted(t, counted)
    return .Ok
}
