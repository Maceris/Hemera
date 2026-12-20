package lua

import compiler from "base:compiler"

/*
 * ldo.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Stack and Call structure of Lua
 */

/** Whether all of ldo.c is ported. */
LDO_PORTED :: false

/**
 * A raise in flight, which every function that can raise gives back in a Result (README, Errors and Yields). It
 * carries nothing: the status is in the lua_State and the error object on its stack, as upstream keeps them. Owned, so
 * a raise that nothing passes on or catches doesn't compile.
 */
Thrown :: struct #owned(Thrown_release) {
    unused : u8,
}

/** Ends a raise once luaD_rawrunprotected has caught it: there's nothing to free. */
Thrown_release :: fn(thrown : Thrown) {
    compiler.forget(thrown)
}

CloseP :: struct {
    level : StkId,
    status : TStatus,
}

/** Data to 'f_parser'. Upstream: luaD_protectedparser's local, on the heap here (luaD_protectedparser). */
SParser :: struct {
    // Upstream: ZIO *z, the caller's stream; a copy of it here, read in its place
    z    : ZIO,
    buff : Mbuffer, // dynamic structure used by the scanner
    dyd  : Dyndata, // dynamic structures used by the parser
    mode : string?, // null for "bt"
    name : string,
}

/**
 * A function run in protected mode (luaD_rawrunprotected, luaD_pcall): L the thread it runs on, ud what its caller
 * passes through untouched (null when it needs nothing).
 *
 * @return What it raises, which the protected call catches.
 */
Pfunc :: alias fn(L : ptr[mut lua_State], ud : rawptr) -> Result[void, Thrown]

// ldo.h's constants
LUAI_MAXCCALLS :: 200

/*
 ** {==================================================================
 ** Stack reallocation
 ** ===================================================================
 */

/* some stack space for error handling */
STACKERRSPACE :: 200

/*
 * Upstream: MAXSTACK is the smaller of LUAI_MAXSTACK and what size_t can count (MAXSTACK_BYSIZET), always
 * LUAI_MAXSTACK on 64-bit targets.
 */
MAXSTACK :: LUAI_MAXSTACK

/* stack size with extra space for error handling */
ERRORSTACKSIZE :: MAXSTACK + STACKERRSPACE

/*
 * ldo.h's macros, to port as functions or constants (README, Names):
 *
 * #define condmovestack(L,pre,pos) ((void)0)  (defined more than once, under #if)
 * #define luaD_checkstackaux(L,n,pre,pos) \
 * 	if (l_unlikely(L->stack_last.p - L->top.p <= (n))) \
 * 	  { pre; luaD_growstack(L, n, 1); pos; } \
 * 	else { condmovestack(L,pre,pos); }
 */

/**
 * Makes room for n more slots above L.top, growing the stack when fewer than n + 1 are left (luaD_checkstack).
 *
 * @return Raises a stack overflow or memory error.
 */
luaD_checkstack :: fn(L : ptr[mut lua_State], n : i32) -> Result[void, Thrown] {
    if cast[i64](L.stack_last.p) - cast[i64](L.top.p) <= cast[i64](n) {
        luaD_growstack(L, n, 1)?
    }
    return .Ok
}

/** Stack slot pt as an offset that survives a reallocation of the stack: pt itself, an index already (savestack). */
savestack :: fn(L : ptr[lua_State], pt : StkId) -> StkId {
    return pt
}

/** The stack slot savestack gave n for: n itself (restorestack). */
restorestack :: fn(L : ptr[lua_State], n : StkId) -> StkId {
    return n
}

/**
 * luaD_checkstack, keeping stack slot p valid across the growth (checkstackp). An index needs no saving and
 * restoring, so p is only there to read as upstream.
 *
 * @return Raises a stack overflow or memory error.
 */
checkstackp :: fn(L : ptr[mut lua_State], n : i32, p : StkId) -> Result[void, Thrown] {
    return luaD_checkstack(L, n)
}

/**
 * Puts the error object of a raise with status errcode at oldtop, and the top just past it: the preregistered
 * "not enough memory" for LUA_ERRMEM, else the object the raise left on the top, which mustn't be nil.
 *
 * @param errcode An error status, not LUA_OK or LUA_YIELD.
 * @param oldtop A slot at or below the top, where the protected call began.
 */
luaD_seterrorobj :: fn(L : ptr[mut lua_State], errcode : TStatus, oldtop : StkId) {
    if errcode == LUA_ERRMEM {
        // memory error?
        setsvalue2s(L, oldtop, bit_cast[ptr[mut TString]](G(L).memerrmsg)) // reuse preregistered msg.
    }
    else {
        lua_assert(errcode > LUA_YIELD) // must be a real error
        lua_assert(!ttisnil(s2v(L, L.top.p - 1))) // with a non-nil object
        setobjs2s(L, oldtop, L.top.p - 1) // move it to 'oldtop'
    }
    L.top.p = oldtop + 1 // top goes back to old top plus error object
}

/**
 * Raises: records errcode where the innermost luaD_rawrunprotected reads it, and gives the Thrown to return. With no
 * protected call on this thread, resets the thread, and moves the error to the main thread to raise there; with none
 * there either, calls the panic function and ends the program, as upstream's abort.
 *
 * @param L The thread raising; its error object is on its stack's top, as upstream leaves it.
 * @param errcode The status: LUA_ERRRUN, LUA_ERRMEM, LUA_ERRERR, LUA_ERRSYNTAX, or LUA_YIELD for a yield.
 * @return The raise, for the caller to return: `return .Error(luaD_throw(L, LUA_ERRRUN))`.
 */
luaD_throw :: fn(L : ptr[mut lua_State], errcode : TStatus) -> Thrown {
    if L.nerrorJmp > 0 {
        // thread has an error handler?
        L.errorstatus = errcode // set status
        return Thrown.{} // Upstream: LUAI_THROW, a longjmp; returned up to luaD_rawrunprotected here
    }
    // thread has no error handler
    g := G(L)
    mainth := mainthread(g)
    status := errcode
    match luaE_resetthread(L, errcode) {
        // close all upvalues
        case Ok(reset) => status = reset
        case Error(thrown) => {
            Thrown_release(thrown)
        }
    }
    L.status = status
    if mainth.nerrorJmp > 0 {
        // main thread has a handler?
        setobj2s(mainth, mainth.top.p, s2v(L, L.top.p - 1)) // copy error obj. (two stacks: each slot names its thread)
        mainth.top.p += 1
        return luaD_throw(mainth, status) // re-throw in main thread
    }
    // no handler at all; abort
    if g.panic is_some {
        // panic function?
        panic := g.panic or_else abort_state("unreachable")
        /*
         * Upstream: the panic function may longjmp out, its last chance; nothing can jump here, so what it raises is
         * dropped and the program ends all the same
         */
        // call panic function (last chance to jump out)
        match panic(L) {
            case Ok(n) => {}
            case Error(thrown) => {
                Thrown_release(thrown)
            }
        }
    }
    abort_state("an error with no protected call to catch it")
}

/**
 * Raises errcode at L's outermost protected call. Not ported yet: a raise returns to the innermost protected call,
 * so reaching the outermost needs each to pass it on (plan.md, L3).
 */
luaD_throwbaselevel :: fn(L : ptr[mut lua_State], errcode : TStatus) -> Thrown {
    not_ported("ldo.c's luaD_throwbaselevel isn't ported")
}

/**
 * Calls f(L, ud), catching what it raises: the one function that ends a raise (README, Errors and Yields).
 *
 * @return LUA_OK, or the status the raise recorded (LUA_YIELD for a yield); L.nCcalls is as it was before the call.
 */
luaD_rawrunprotected :: fn(L : ptr[mut lua_State], f : Pfunc, ud : rawptr) -> TStatus {
    oldnCcalls := L.nCcalls
    // Upstream: a lua_longjmp on the C stack, chained from L->errorJmp; a count and a status in L here
    oldstatus := L.errorstatus
    L.errorstatus = LUA_OK
    L.nerrorJmp += 1 // chain new error handler
    // call 'f' catching errors
    match f(L, ud) {
        case Ok => {}
        case Error(thrown) => {
            /*
             * A Thrown reaching here was made by luaD_throw on this thread while it had a handler, which recorded a
             * status: a raise recorded on another thread (luaD_throw moving it to the main thread) would come back
             * here as LUA_OK and be lost.
             */
            lua_assert(L.errorstatus != LUA_OK)
            Thrown_release(thrown)
        }
    }
    status := L.errorstatus
    L.nerrorJmp -= 1 // restore old error handler
    L.errorstatus = oldstatus
    L.nCcalls = oldnCcalls
    return status
}

/* raise a stack error while running the message handler */
luaD_errerr :: fn(L : ptr[mut lua_State]) -> Thrown {
    made := luaS_newliteral(L, "error in error handling")
    msg : ptr[mut TString]
    match compiler.take(&made) {
        case Ok(s) => msg = s
        case Error(thrown) => return thrown
    }
    setsvalue2s(L, L.top.p, msg)
    L.top.p += 1 // assume EXTRA_STACK
    return luaD_throw(L, LUA_ERRERR)
}
/*
 ** Check whether stacks have enough space to run a simple function (such
 ** as a finalizer): At least BASIC_STACK_SIZE in the Lua stack, two
 ** available CallInfos, and two "slots" in the C stack.
 */
luaD_checkminstack :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    if getCcalls(L) >= LUAI_MAXCCALLS - 2 {
        return .Ok(0) // not enough C-stack slots
    }
    ci := bit_cast[ptr[mut CallInfo]](L.ci)
    if ci.next is_none && luaE_extendCI(L, 0)? is_none {
        return .Ok(0) // unable to allocate first ci
    }
    next := bit_cast[ptr[mut CallInfo]](ci.next)
    if next.next is_none && luaE_extendCI(L, 0)? is_none {
        return .Ok(0) // unable to allocate second ci
    }
    if cast[i64](L.stack_last.p) - cast[i64](L.top.p) >= BASIC_STACK_SIZE {
        return .Ok(1) // enough (BASIC_STACK_SIZE) free slots in the Lua stack
    }
    // try to grow stack to a size with enough free slots
    return luaD_growstack(L, BASIC_STACK_SIZE, 0)
}
/*
 ** Change all pointers to the stack into offsets.
 */
relstack :: fn(L : ptr[mut lua_State]) {
    // Upstream: changes pointers into offsets; the port's are indexes already
}
/*
 ** Change back all offsets into pointers.
 */
correctstack :: fn(L : ptr[mut lua_State], oldstack : StkId) {
    // Upstream: L->top, L->tbclist, ci->top and ci->func back to pointers; indexes here, which needn't change
    up := L.openupval
    loop {
        uv := up or_break
        uv.v.p = s2v(L, uplevel(uv)) // the value moved with the stack
        up = uv.u.open.next
    }
    ci := L.ci
    loop {
        c := ci or_break
        if isLua(c) {
            c.u.l.trap = 1 // signal to update 'trap' in 'luaV_execute'
        }
        ci = c.previous
    }
}
/*
 ** Reallocate the stack to a new size, correcting all pointers into it.
 ** In case of allocation error, raise an error or return false according
 ** to 'raiseerror'.
 */
luaD_reallocstack :: fn(L : ptr[mut lua_State], newsize : i32, raiseerror : i32) -> Result[i32, Thrown] {
    oldsize := stacksize(L)
    g := G(L)
    oldgcstop := g.gcstopem
    lua_assert(newsize <= MAXSTACK || newsize == ERRORSTACKSIZE)
    relstack(L) // change pointers to offsets
    g.gcstopem = 1 // stop emergency collection
    oldstack := L.stack
    /*
     * Upstream: luaM_reallocvector, which gives NULL on failure; luaM_realloc_ here, the port's equivalent. Slots are
     * copied whole (a to-be-closed variable's delta lives in its slot), and FRAME_SLACK comes with every size.
     */
    oldbytes := oldstack.count * size_of(StackValue)
    made := luaM_realloc_(L, view_block(oldstack), oldbytes, stackslots(newsize) * size_of(StackValue))
    g.gcstopem = oldgcstop // restore emergency collection
    newblock := made?
    if newblock == null {
        // reallocation failed?
        correctstack(L, 0) // change offsets back to pointers
        if raiseerror != 0 {
            return .Error(luaM_error(L))
        }
        return .Ok(0) // do not raise an error
    }
    onheap(L).stack = lua_view[StackValue](newblock, stackslots(newsize))
    correctstack(L, 0) // change offsets back to pointers
    L.stack_last.p = cast[StkId](newsize)
    // erase new segment; Upstream: the new FRAME_SLACK slots too
    for i in oldstack.count..<L.stack.count {
        setnilvalue2s(L, cast[StkId](i))
    }
    return .Ok(1)
}
/*
 ** Try to grow the stack by at least 'n' elements. When 'raiseerror'
 ** is true, raises any error; otherwise, return 0 in case of errors.
 */
luaD_growstack :: fn(L : ptr[mut lua_State], n : i32, raiseerror : i32) -> Result[i32, Thrown] {
    size := stacksize(L)
    if size > MAXSTACK {
        /*
         * if stack is larger than maximum, thread is already using the
         * extra space reserved for errors, that is, thread is handling
         * a stack error; cannot grow further than that.
         */
        lua_assert(stacksize(L) == ERRORSTACKSIZE)
        if raiseerror != 0 {
            return .Error(luaD_errerr(L)) // stack error inside message handler
        }
        return .Ok(0) // if not 'raiseerror', just signal it
    }
    else if n < MAXSTACK {
        // avoids arithmetic overflows
        newsize := size + (size >> 1) // tentative new size (size * 1.5)
        needed := cast[i32](L.top.p) + n
        if newsize > MAXSTACK {
            // cannot cross the limit
            newsize = MAXSTACK
        }
        if newsize < needed {
            // but must respect what was asked for
            newsize = needed
        }
        if newsize <= MAXSTACK {
            return luaD_reallocstack(L, newsize, raiseerror)
        }
    }
    /*
     * else stack overflow
     * add extra size to be able to handle the error message
     */
    _ = luaD_reallocstack(L, ERRORSTACKSIZE, raiseerror)?
    if raiseerror != 0 {
        return .Error(luaG_runerror(L, "stack overflow"))
    }
    return .Ok(0)
}
/*
 ** Compute how much of the stack is being used, by computing the
 ** maximum top of all call frames in the stack and the current top.
 */
stackinuse :: fn(L : ptr[mut lua_State]) -> i32 {
    lim := L.top.p
    ci := L.ci
    loop {
        c := ci or_break
        if lim < c.top.p {
            lim = c.top.p
        }
        ci = c.previous
    }
    lua_assert(cast[i64](lim) <= cast[i64](L.stack_last.p) + EXTRA_STACK)
    res := cast[i32](lim) + 1 // part of stack in use
    if res < LUA_MINSTACK {
        res = LUA_MINSTACK // ensure a minimum size
    }
    return res
}
/*
 ** If stack size is more than 3 times the current use, reduce that size
 ** to twice the current use. (So, the final stack size is at most 2/3 the
 ** previous size, and half of its entries are empty.)
 ** As a particular case, if stack was handling a stack overflow and now
 ** it is not, 'max' (limited by MAXSTACK) will be smaller than
 ** stacksize (equal to ERRORSTACKSIZE in this case), and so the stack
 ** will be reduced to a "regular" size.
 */
luaD_shrinkstack :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    inuse := stackinuse(L)
    max := if inuse > MAXSTACK / 3 { MAXSTACK } else { inuse * 3 }
    /*
     * if thread is currently not handling a stack overflow and its
     * size is larger than maximum "reasonable" size, shrink it
     */
    if inuse <= MAXSTACK && stacksize(L) > max {
        nsize := if inuse > MAXSTACK / 2 { MAXSTACK } else { inuse * 2 }
        _ = luaD_reallocstack(L, nsize, 0)? // ok if that fails
    }
    // Upstream: else condmovestack, which moves the stack only in a debugging build
    luaE_shrinkCI(L) // shrink CI list
    return .Ok
}
/*
 ** Call a hook for the given event. Make sure there is a hook to be
 ** called. (Both 'L->hook' and 'L->hookmask', which trigger this
 ** function, can be changed asynchronously by signals.)
 */
luaD_hook :: fn(
    L : ptr[mut lua_State],
    event : i32,
    line : i32,
    ftransfer : i32,
    ntransfer : i32
) -> Result[void, Thrown] {
    not_ported("ldo.c's luaD_hook isn't ported")
}

/*
 ** Executes a call hook for Lua functions. This function is called
 ** whenever 'hookmask' is not zero, so it checks whether call hooks are
 ** active.
 */
luaD_hookcall :: fn(L : ptr[mut lua_State], ci : ptr[mut CallInfo]) -> Result[void, Thrown] {
    not_ported("ldo.c's luaD_hookcall isn't ported")
}

/*
 ** Executes a return hook for Lua and C functions and sets/corrects
 ** 'oldpc'. (Note that this correction is needed by the line hook, so it
 ** is done even when return hooks are off.)
 */
rethook :: fn(L : ptr[mut lua_State], ci : ptr[mut CallInfo], nres : i32) -> Result[void, Thrown] {
    not_ported("ldo.c's rethook isn't ported")
}

/*
 ** Check whether 'func' has a '__call' metafield. If so, put it in the
 ** stack, below original 'func', so that 'luaD_precall' can call it.
 ** Raise an error if there is no '__call' metafield.
 ** Bits CIST_CCMT in status count how many _call metamethods were
 ** invoked and how many corresponding extra arguments were pushed.
 ** (This count will be saved in the 'callstatus' of the call).
 **  Raise an error if this counter overflows.
 */
tryfuncTM :: fn(L : ptr[mut lua_State], func : StkId, status : u32) -> Result[u32, Thrown] {
    not_ported("ldo.c's tryfuncTM isn't ported")
}

/* Generic case for 'moveresult' */
genmoveresults :: fn(L : ptr[mut lua_State], res : StkId, nres : i32, wanted : i32) {
    not_ported("ldo.c's genmoveresults isn't ported")
}

/*
 ** Given 'nres' results at 'firstResult', move 'fwanted-1' of them
 ** to 'res'.  Handle most typical cases (zero results for commands,
 ** one result for expressions, multiple results for tail calls/single
 ** parameters) separated. The flag CIST_TBC in 'fwanted', if set,
 ** forces the switch to go to the default case.
 */
moveresults :: fn(L : ptr[mut lua_State], res : StkId, nres : i32, fwanted : l_uint32) -> Result[void, Thrown] {
    not_ported("ldo.c's moveresults isn't ported")
}

/*
 ** Finishes a function call: calls hook if necessary, moves current
 ** number of results to proper place, and returns to previous call
 ** info. If function has to close variables, hook must be called after
 ** that.
 */
luaD_poscall :: fn(L : ptr[mut lua_State], ci : ptr[mut CallInfo], nres : i32) -> Result[void, Thrown] {
    not_ported("ldo.c's luaD_poscall isn't ported")
}

/*
 ** Allocate and initialize CallInfo structure. At this point, the
 ** only valid fields in the call status are number of results,
 ** CIST_C (if it's a C function), and number of extra arguments.
 ** (All these bit-fields fit in 16-bit values.)
 */
prepCallInfo :: fn(
    L : ptr[mut lua_State],
    func : StkId,
    status : u32,
    top : StkId
) -> Result[ptr[mut CallInfo], Thrown] {
    not_ported("ldo.c's prepCallInfo isn't ported")
}

/*
 ** precall for C functions
 */
precallC :: fn(L : ptr[mut lua_State], func : StkId, status : u32, f : lua_CFunction) -> Result[i32, Thrown] {
    not_ported("ldo.c's precallC isn't ported")
}

/*
 ** Prepare a function for a tail call, building its call info on top
 ** of the current call info. 'narg1' is the number of arguments plus 1
 ** (so that it includes the function itself). Return the number of
 ** results, if it was a C function, or -1 for a Lua function.
 */
luaD_pretailcall :: fn(
    L : ptr[mut lua_State],
    ci : ptr[mut CallInfo],
    func : StkId,
    narg1 : i32,
    delta : i32
) -> Result[i32, Thrown] {
    not_ported("ldo.c's luaD_pretailcall isn't ported")
}

/*
 ** Prepares the call to a function (C or Lua). For C functions, also do
 ** the call. The function to be called is at '*func'.  The arguments
 ** are on the stack, right after the function.  Returns the CallInfo
 ** to be executed, if it was a Lua function. Otherwise (a C function)
 ** returns NULL, with all the results on the stack, starting at the
 ** original function position.
 */
luaD_precall :: fn(L : ptr[mut lua_State], func : StkId, nresults : i32) -> Result[ptr[mut CallInfo], Thrown] {
    not_ported("ldo.c's luaD_precall isn't ported")
}

/*
 ** Call a function (C or Lua) through C. 'inc' can be 1 (increment
 ** number of recursive invocations in the C stack) or nyci (the same
 ** plus increment number of non-yieldable calls).
 ** This function can be called with some use of EXTRA_STACK, so it should
 ** check the stack before doing anything else. 'luaD_precall' already
 ** does that.
 */
ccall :: fn(L : ptr[mut lua_State], func : StkId, nResults : i32, inc : l_uint32) -> Result[void, Thrown] {
    not_ported("ldo.c's ccall isn't ported")
}

/*
 ** External interface for 'ccall'
 */
luaD_call :: fn(L : ptr[mut lua_State], func : StkId, nResults : i32) -> Result[void, Thrown] {
    not_ported("ldo.c's luaD_call isn't ported")
}

/*
 ** Similar to 'luaD_call', but does not allow yields during the call.
 */
luaD_callnoyield :: fn(L : ptr[mut lua_State], func : StkId, nResults : i32) -> Result[void, Thrown] {
    not_ported("ldo.c's luaD_callnoyield isn't ported")
}

/*
 ** Finish the job of 'lua_pcallk' after it was interrupted by an yield.
 ** (The caller, 'finishCcall', does the final call to 'adjustresults'.)
 ** The main job is to complete the 'luaD_pcall' called by 'lua_pcallk'.
 ** If a '__close' method yields here, eventually control will be back
 ** to 'finishCcall' (when that '__close' method finally returns) and
 ** 'finishpcallk' will run again and close any still pending '__close'
 ** methods. Similarly, if a '__close' method errs, 'precover' calls
 ** 'unroll' which calls ''finishCcall' and we are back here again, to
 ** close any pending '__close' methods.
 ** Note that, up to the call to 'luaF_close', the corresponding
 ** 'CallInfo' is not modified, so that this repeated run works like the
 ** first one (except that it has at least one less '__close' to do). In
 ** particular, field CIST_RECST preserves the error status across these
 ** multiple runs, changing only if there is a new error.
 */
finishpcallk :: fn(L : ptr[mut lua_State], ci : ptr[mut CallInfo]) -> Result[TStatus, Thrown] {
    not_ported("ldo.c's finishpcallk isn't ported")
}

/*
 ** Completes the execution of a C function interrupted by an yield.
 ** The interruption must have happened while the function was either
 ** closing its tbc variables in 'moveresults' or executing
 ** 'lua_callk'/'lua_pcallk'. In the first case, it just redoes
 ** 'luaD_poscall'. In the second case, the call to 'finishpcallk'
 ** finishes the interrupted execution of 'lua_pcallk'.  After that, it
 ** calls the continuation of the interrupted function and finally it
 ** completes the job of the 'luaD_call' that called the function.  In
 ** the call to 'adjustresults', we do not know the number of results
 ** of the function called by 'lua_callk'/'lua_pcallk', so we are
 ** conservative and use LUA_MULTRET (always adjust).
 */
finishCcall :: fn(L : ptr[mut lua_State], ci : ptr[mut CallInfo]) -> Result[void, Thrown] {
    not_ported("ldo.c's finishCcall isn't ported")
}

/*
 ** Executes "full continuation" (everything in the stack) of a
 ** previously interrupted coroutine until the stack is empty (or another
 ** interruption long-jumps out of the loop).
 */
// Upstream: a Pfunc; its type is that function type's
unroll :: fn(L : ptr[mut lua_State], ud : rawptr) -> Result[void, Thrown] {
    not_ported("ldo.c's unroll isn't ported")
}

/*
 ** Try to find a suspended protected call (a "recover point") for the
 ** given thread.
 */
findpcall :: fn(L : ptr[mut lua_State]) -> ptr[mut CallInfo] {
    not_ported("ldo.c's findpcall isn't ported")
}

/*
 ** Signal an error in the call to 'lua_resume', not in the execution
 ** of the coroutine itself. (Such errors should not be handled by any
 ** coroutine error handler and should not kill the coroutine.)
 */
resume_error :: fn(L : ptr[mut lua_State], msg : string, narg : i32) -> Result[i32, Thrown] {
    not_ported("ldo.c's resume_error isn't ported")
}

/*
 ** Do the work for 'lua_resume' in protected mode. Most of the work
 ** depends on the status of the coroutine: initial state, suspended
 ** inside a hook, or regularly suspended (optionally with a continuation
 ** function), plus erroneous cases: non-suspended coroutine or dead
 ** coroutine.
 */
// Upstream: a Pfunc; its type is that function type's
resume :: fn(L : ptr[mut lua_State], ud : rawptr) -> Result[void, Thrown] {
    not_ported("ldo.c's resume isn't ported")
}

/*
 ** Unrolls a coroutine in protected mode while there are recoverable
 ** errors, that is, errors inside a protected call. (Any error
 ** interrupts 'unroll', and this loop protects it again so it can
 ** continue.) Stops with a normal end (status == LUA_OK), an yield
 ** (status == LUA_YIELD), or an unprotected error ('findpcall' doesn't
 ** find a recover point).
 */
precover :: fn(L : ptr[mut lua_State], status : TStatus) -> TStatus {
    not_ported("ldo.c's precover isn't ported")
}

lua_resume :: fn(
    L : ptr[mut lua_State],
    from : ptr[mut lua_State],
    nargs : i32,
    nresults : ptr[mut i32]
) -> Result[i32, Thrown] {
    not_ported("ldo.c's lua_resume isn't ported")
}

lua_isyieldable :: fn(L : ptr[mut lua_State]) -> i32 {
    not_ported("ldo.c's lua_isyieldable isn't ported")
}

lua_yieldk :: fn(
    L : ptr[mut lua_State],
    nresults : i32,
    ctx : lua_KContext,
    k : lua_KFunction?
) -> Result[i32, Thrown] {
    not_ported("ldo.c's lua_yieldk isn't ported")
}

/*
 ** Auxiliary function to call 'luaF_close' in protected mode.
 */
// Upstream: a Pfunc; its type is that function type's
closepaux :: fn(L : ptr[mut lua_State], ud : rawptr) -> Result[void, Thrown] {
    not_ported("ldo.c's closepaux isn't ported")
}

/*
 ** Calls 'luaF_close' in protected mode. Return the original status
 ** or, in case of errors, the new status.
 */
luaD_closeprotected :: fn(L : ptr[mut lua_State], level : int, status : TStatus) -> TStatus {
    not_ported("ldo.c's luaD_closeprotected isn't ported")
}

/*
 ** Call the C function 'func' in protected mode, restoring basic
 ** thread information ('allowhook', etc.) and in particular
 ** its stack level in case of errors.
 */
luaD_pcall :: fn(L : ptr[mut lua_State], func : Pfunc, u : rawptr, old_top : int, ef : int) -> Result[TStatus, Thrown] {
    not_ported("ldo.c's luaD_pcall isn't ported")
}

/**
 * Raises LUA_ERRSYNTAX with a message when mode doesn't allow a chunk of kind x.
 *
 * @param mode The kinds allowed: "b" binary, "t" text, or both, as lua_load's mode.
 * @param x "binary" or "text": its first letter is looked for in mode.
 */
checkmode :: fn(L : ptr[mut lua_State], mode : string, x : string) -> Result[void, Thrown] {
    kind :: string_bytes(x)
    // Bounds: x is "binary" or "text"
    if kind.count == 0 {
        abort_state("checkmode: an empty kind")
    }
    if cstr_chr(mode, kind[0]) < 0 {
        _ = luaO_pushfstring(L, "attempt to load a %s chunk (mode is '%s')", x, mode)?
        return .Error(luaD_throw(L, LUA_ERRSYNTAX))
    }
    return .Ok
}

/** An SParser, which luaD_protectedparser keeps on the heap: what f_parser makes of its ud. */
SParserHandle :: distinct alias ptr[mut SParser] #unrestricted

/*
 ** Before the first call to the reader function, Lua reserves a slot
 ** with a table for anchoring stuff.
 */
/**
 * luaD_protectedparser's Pfunc: reads the chunk p's stream holds, text (luaY_parser) or binary (luaU_undump), and
 * pushes its closure, with fresh upvalues.
 *
 * @param ud The SParser, on the heap.
 */
f_parser :: fn(L : ptr[mut lua_State], ud : rawptr) -> Result[void, Thrown] {
    p := cast[SParserHandle](ud)
    mode := p.mode or_else "bt"
    otop := savestack(L, L.top.p) // original top
    luaD_checkstack(L, 2)?
    anchor := luaH_new(L)? // create the anchor table
    sethvalue2s(L, L.top.p, anchor) // anchor the anchor table
    L.top.p += 1
    c := zgetc(&p.z)? // read first character
    cl : ptr[mut LClosure]
    if c == cast[i32](LUA_SIGNATURE[0]) {
        fixed : i32 = 0
        if cstr_chr(mode, cast[u8]('B')) >= 0 {
            fixed = 1
        }
        else {
            checkmode(L, mode, "binary")?
        }
        cl = luaU_undump(L, &p.z, anchor, p.name, fixed)?
    }
    else {
        checkmode(L, mode, "text")?
        cl = luaY_parser(L, &p.z, anchor, &p.buff, &p.dyd, p.name, c)?
    }
    L.top.p = restorestack(L, otop) // restore stack
    setclLvalue2s(L, L.top.p, cl) // push closure
    L.top.p += 1
    lua_assert(cast[i32](cl.nupvalues) == bit_cast[ptr[mut Proto]](cl.p).sizeupvalues)
    luaF_initupvals(L, cl)?
    return .Ok
}

/*
 ** Anchor an object in a table in the stack.  First, anchor the object
 ** temporarily in the stack, as luaH_set may call an emergency GC.
 ** Then, add it in the table with itself as its key.
 */
/** Keeps obj alive while the parse runs, as a key and value of anchor (f_parser's anchor table); raises ERRMEM. */
luaD_anchorobj :: fn(
    L : ptr[mut lua_State],
    anchor : ptr[mut Table],
    obj #escaping : ptr[mut GCObject]
) -> Result[void, Thrown] {
    setgcovalue(L, s2v(L, L.top.p), obj) // temporary anchor in the stack
    L.top.p += 1
    luaH_set(L, anchor, s2v(L, L.top.p - 1), s2v(L, L.top.p - 1))?
    /*
     * Because this is a new key, luaH_set will call the GC barrier, so
     * we don't need to call the barrier again here
     */
    L.top.p -= 1
    return .Ok
}

/**
 * The SParser luaD_protectedparser runs f_parser with, filled in as upstream's, on the heap (luaD_protectedparser);
 * free it with freesparser. It's made before the protected call, so it doesn't raise a memory error, which nothing
 * would catch.
 *
 * @param z The caller's stream, copied: the copy is read, and the caller's is left as it was.
 * @param name The chunk's name, kept till the parse ends.
 * @param mode "b", "t" or both; null for both.
 * @return The SParser, or null when there's no memory for it even after an emergency collection.
 */
newsparser :: fn(
    L : ptr[mut lua_State],
    z : ptr[ZIO],
    name #escaping : string,
    mode #escaping : string?
) -> Result[ptr[mut SParser]?, Thrown] {
    block := luaM_realloc_(L, null, 0, size_of(SParser))? // a new block, zeroed: every array empty
    if block == null {
        return .Ok(null)
    }
    p := cast[ptr[mut SParser]](block)
    p.z = z^
    p.name = name
    p.mode = mode
    luaZ_initbuffer(L, &p.buff)
    return .Ok(p)
}

/** Frees p and what the parse left in it: the token buffer, Dyndata's arrays and parser frames. */
freesparser :: fn(L : ptr[mut lua_State], p : ptr[mut SParser]) {
    luaM_freearray(L, p.buff.buffer) // Upstream: luaZ_freebuffer, which can't fail when it frees
    luaM_freearray(L, p.dyd.actvar.arr)
    luaM_freearray(L, p.dyd.gt.arr)
    luaM_freearray(L, p.dyd.label.arr)
    luaY_freeframes(L, &p.dyd)
    luaM_free(L, p)
}

/**
 * Compiles the chunk z holds, text or binary as mode allows, pushing its closure, or the error's message and
 * returning its status (LUA_ERRSYNTAX, LUA_ERRMEM). The thread can't yield while it parses.
 *
 * Upstream: the SParser is on the heap, since the parser's LexState (on the heap too, README, Parser Frames) keeps
 * pointers into it, and z is copied into it. With no memory for it, returns LUA_ERRMEM as a parse would, its message
 * pushed: upstream's never fails.
 */
luaD_protectedparser :: fn(
    L : ptr[mut lua_State],
    z : ptr[mut ZIO],
    name #escaping : string,
    mode #escaping : string?
) -> Result[TStatus, Thrown] {
    made := newsparser(L, z, name, mode)?
    if made is_none {
        luaD_seterrorobj(L, LUA_ERRMEM, L.top.p)
        return .Ok(LUA_ERRMEM)
    }
    p := bit_cast[ptr[mut SParser]](made)
    incnny(L) // cannot yield during parsing
    result := luaD_pcall(L, f_parser, cast[rawptr](p), cast[int](savestack(L, L.top.p)), L.errfunc)
    freesparser(L, p)
    decnny(L)
    return result
}
