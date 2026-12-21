package lua

import compiler from "base:compiler"
import intrinsics from "base:intrinsics"

/*
 * ldo.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Stack and Call structure of Lua
 */

/** Whether all of ldo.c is ported. */
LDO_PORTED :: true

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

/*
 * ldo.h's constants
 * ltests.h makes it 180, as test mode uses more stack
 */
LUAI_MAXCCALLS : u32 : #run (if LUA_TESTS { 180 } else { 200 })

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
 * #define luaD_checkstackaux(L,n,pre,pos) \
 * 	if (l_unlikely(L->stack_last.p - L->top.p <= (n))) \
 * 	  { pre; luaD_growstack(L, n, 1); pos; } \
 * 	else { condmovestack(L,pre,pos); }
 */

/*
 * 'condmovestack' is used in heavy tests to force a stack reallocation
 * at every check.
 */

/**
 * Reallocates L's stack at its size, in a LUA_HARDSTACKTESTS build only (condmovestack, with no pre and pos code: a
 * stack index needs no saving); nothing otherwise. A failed reallocation is ignored, the stack left where it was.
 *
 * @return Raises nothing a failed reallocation would (raiseerror 0); the Result is luaD_reallocstack's.
 */
condmovestack :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    if LUA_HARDSTACKTESTS {
        sz := stacksize(L)
        _ = luaD_reallocstack(L, sz, 0)?
    }
    return .Ok
}

/**
 * Makes room for n more slots above L.top, growing the stack when fewer than n + 1 are left (luaD_checkstack); in a
 * LUA_HARDSTACKTESTS build, moves it otherwise (condmovestack).
 *
 * @return Raises a stack overflow or memory error.
 */
luaD_checkstack :: fn(L : ptr[mut lua_State], n : i32) -> Result[void, Thrown] {
    if intrinsics.unlikely(cast[i64](L.stack_last.p) - cast[i64](L.top.p) <= cast[i64](n)) {
        luaD_growstack(L, n, 1)?
    }
    else {
        condmovestack(L)?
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

/** Whether status s is an error: past LUA_YIELD (errorstatus). */
errorstatus :: fn(s : TStatus) -> bool {
    return s > LUA_YIELD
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
 * there either, calls the panic function: a raise it returns is given back (its jump out), else the program ends, as
 * upstream's abort.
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
            /*
             * Unreachable: luaE_resetthread raises only a raise for L's outermost protected call (luaD_throwbaselevel
             * from a __close closing L itself), and L has none here: its luaD_closeprotected's own
             * luaD_rawrunprotected is then the outermost, and catches it. Its luaD_reallocstack (raiseerror 0, the
             * emergency collection stopped) raises nothing.
             */
            lua_assert(false)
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
         * Upstream: the panic function may longjmp out, its last chance; here it jumps out by raising, and that raise
         * is passed on, up through every caller as a longjmp would skip them, to whoever made the call that raised
         * (ltests' checkpanic catches it). A panic function that returns ends the program, as upstream's.
         */
        // call panic function (last chance to jump out)
        lua_unlock(L) // release the lock... (a raise it returns comes back locked, through lua_error)
        match panic(L) {
            case Ok(n) => {}
            case Error(thrown) => return thrown
        }
    }
    abort_state("an error with no protected call to catch it")
}

/**
 * Raises errcode at L's outermost protected call, skipping the inner ones; with none on L, as luaD_throw (to the main
 * thread). errcode may be LUA_OK: lua_closethread closing its own thread ends the coroutine's resume that way.
 *
 * Upstream: unrolls L->errorJmp to the first entry and longjmps there; here L.throwbase is set, every inner
 * luaD_rawrunprotected leaves the status for the outermost, and its caller (luaD_pcall, luaD_closeprotected) passes
 * the raise on (passbaselevel).
 *
 * @return The raise, for the caller to return.
 */
luaD_throwbaselevel :: fn(L : ptr[mut lua_State], errcode : TStatus) -> Thrown {
    if L.nerrorJmp > 0 {
        // unroll error entries up to the first level
        L.throwbase = true
    }
    return luaD_throw(L, errcode)
}

/**
 * Calls f(L, ud), catching what it raises: the one function that ends a raise (README, Errors and Yields).
 *
 * A raise for the outermost protected call (luaD_throwbaselevel) is caught only there: an inner call gives its status
 * with L.throwbase still set, and its caller must pass the raise on (passbaselevel) without touching the state, as
 * upstream's longjmp would skip it.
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
             * here as LUA_OK and be lost. Only luaD_throwbaselevel may raise LUA_OK.
             */
            lua_assert(L.errorstatus != LUA_OK || L.throwbase)
            Thrown_release(thrown)
        }
    }
    status := L.errorstatus
    L.nerrorJmp -= 1 // restore old error handler
    L.nCcalls = oldnCcalls
    if L.throwbase {
        if L.nerrorJmp > 0 {
            // Upstream: the longjmp skips this level; the status stays recorded for the outermost one
            return status
        }
        L.throwbase = false // the outermost level catches it
    }
    L.errorstatus = oldstatus
    return status
}

/**
 * Whether the luaD_rawrunprotected just run let a raise for L's outermost protected call through
 * (luaD_throwbaselevel). Its caller then returns `.Error(Thrown.{})` at once, touching nothing, as upstream's longjmp
 * skips it.
 */
passbaselevel :: fn(L : ptr[lua_State]) -> bool {
    return L.throwbase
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
     * copied whole (a to-be-closed variable's delta lives in its slot).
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
    /*
     * erase new segment: from oldsize + EXTRA_STACK, as upstream; nothing to erase when the new stack ends before
     * that
     */
    erase_from := cast[usize](cast[u32](oldsize)) + EXTRA_STACK
    if erase_from < L.stack.count {
        for i in erase_from..<L.stack.count {
            setnilvalue2s(L, cast[StkId](i))
        }
    }
    return .Ok(1)
}
/*
 ** Try to grow the stack by at least 'n' elements. When 'raiseerror'
 ** is true, raises any error; otherwise, return 0 in case of errors.
 */
luaD_growstack :: fn(L : ptr[mut lua_State], n : i32, raiseerror : i32) -> Result[i32, Thrown] {
    size := stacksize(L)
    if intrinsics.unlikely(size > MAXSTACK) {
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
        if intrinsics.likely(newsize <= MAXSTACK) {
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
    else {
        // (change only for debugging)
        condmovestack(L)?
    }
    luaE_shrinkCI(L) // shrink CI list
    return .Ok
}
/*
 ** Call a hook for the given event. Make sure there is a hook to be
 ** called. (Both 'L->hook' and 'L->hookmask', which trigger this
 ** function, can be changed asynchronously by signals.)
 */
/**
 * Calls L's hook for event in the running call (L.ci), if L has a hook and hooks are allowed. The hook runs with hooks
 * disallowed and the call marked CIST_HOOKED, with LUA_MINSTACK free slots above the top (above the whole frame of a
 * Lua call); afterwards L.top and ci.top are as they were.
 *
 * @param event LUA_HOOKCALL, LUA_HOOKRET, LUA_HOOKLINE, LUA_HOOKCOUNT or LUA_HOOKTAILCALL.
 * @param line The new line, for LUA_HOOKLINE; -1 otherwise.
 * @param ftransfer The first value transferred, as an offset from the call's function slot, for call and return
 *     hooks (lua_getinfo's 'r'); 0 otherwise.
 * @param ntransfer How many values are transferred from ftransfer on; 0 for other hooks.
 * @return Raises what the hook raises, or a stack overflow making room for it.
 */
luaD_hook :: fn(
    L : ptr[mut lua_State],
    event : i32,
    line : i32,
    ftransfer : i32,
    ntransfer : i32
) -> Result[void, Thrown] {
    hookf := L.hook
    if hookf is_some && L.allowhook != 0 {
        // make sure there is a hook
        hook := hookf or_else abort_state("unreachable")
        ci := bit_cast[ptr[mut CallInfo]](L.ci)
        top := savestack(L, L.top.p) // preserve original 'top'
        ci_top := savestack(L, ci.top.p) // idem for 'ci->top'
        ar := lua_Debug.{}
        ar.event = event
        ar.currentline = line
        ar.i_ci = ci
        ar.i_L = cast[ptr[mut lua_State]](onheap(L)) // Upstream: none; ci's slots are indexes into L's stack
        L.transferinfo.ftransfer = ftransfer
        L.transferinfo.ntransfer = ntransfer
        if isLua(ci) && L.top.p < ci.top.p {
            L.top.p = ci.top.p // protect entire activation register
        }
        luaD_checkstack(L, LUA_MINSTACK)? // ensure minimum stack size
        if ci.top.p < L.top.p + LUA_MINSTACK {
            ci.top.p = L.top.p + LUA_MINSTACK
        }
        L.allowhook = 0 // cannot call hooks inside a hook
        ci.callstatus |= CIST_HOOKED
        lua_unlock(L)
        hook(L, &ar)?
        lua_lock(L)
        lua_assert(L.allowhook == 0)
        L.allowhook = 1
        ci.top.p = restorestack(L, ci_top)
        L.top.p = restorestack(L, top)
        ci.callstatus &= ~CIST_HOOKED
    }
    return .Ok
}

/*
 ** Executes a call hook for Lua functions. This function is called
 ** whenever 'hookmask' is not zero, so it checks whether call hooks are
 ** active.
 */
/**
 * Resets L.oldpc for Lua call ci's first instruction, and calls the call hook (LUA_HOOKTAILCALL for a tail call) if
 * it's on, its transfer the fixed parameters.
 *
 * @param ci A Lua function's call, about to run its first instruction.
 * @return Raises what the hook raises.
 */
luaD_hookcall :: fn(L : ptr[mut lua_State], ci : ptr[mut CallInfo]) -> Result[void, Thrown] {
    L.oldpc = 0 // set 'oldpc' for new function
    if (L.hookmask & LUA_MASKCALL) != 0 {
        // is call hook on?
        event : i32 = if (ci.callstatus & CIST_TAIL) != 0 { LUA_HOOKTAILCALL } else { LUA_HOOKCALL }
        p := bit_cast[ptr[mut Proto]](ci_func(L, ci).p)
        ci.u.l.savedpc += 1 // hooks assume 'pc' is already incremented
        luaD_hook(L, event, -1, 1, cast[i32](p.numparams))?
        ci.u.l.savedpc -= 1 // correct 'pc'
    }
    return .Ok
}

/*
 ** Executes a return hook for Lua and C functions and sets/corrects
 ** 'oldpc'. (Note that this correction is needed by the line hook, so it
 ** is done even when return hooks are off.)
 */
/**
 * Calls the return hook for call ci if it's on, its transfer the nres results on L's top, then sets L.oldpc to the
 * caller's current instruction when the caller is a Lua function.
 *
 * @param ci The call returning; not the base CallInfo, so it has a caller.
 * @return Raises what the hook raises.
 */
rethook :: fn(L : ptr[mut lua_State], ci : ptr[mut CallInfo], nres : i32) -> Result[void, Thrown] {
    if (L.hookmask & LUA_MASKRET) != 0 {
        // is return hook on?
        firstres := L.top.p - cast[StkId](nres) // index of first result
        delta : i32 = 0 // correction for vararg functions
        if isLua(ci) {
            p := bit_cast[ptr[mut Proto]](ci_func(L, ci).p)
            if (p.flag & PF_VAHID) != 0 {
                delta = ci.u.l.nextraargs + cast[i32](p.numparams) + 1
            }
        }
        ci.func.p += cast[StkId](delta) // if vararg, back to virtual 'func'
        ftransfer := cast[i32](firstres) - cast[i32](ci.func.p)
        luaD_hook(L, LUA_HOOKRET, -1, ftransfer, nres)? // call it
        ci.func.p -= cast[StkId](delta)
    }
    prev := bit_cast[ptr[mut CallInfo]](ci.previous)
    if isLua(prev) {
        L.oldpc = pcRel(prev.u.l.savedpc, bit_cast[ptr[mut Proto]](ci_func(L, prev).p)) // set 'oldpc'
    }
    return .Ok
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
/**
 * Puts the __call of the value at stack slot func in its place, the value and the arguments moved up one slot (L.top
 * too), so it's called with the value as its first argument. The caller has made room for one more slot.
 *
 * @param status The call's status bits; its CIST_CCMT counter counts this __call.
 * @return status with the counter one more. Raises when the value has no __call (luaG_callerror), or when the counter
 *     is full ("'__call' chain too long").
 */
tryfuncTM :: fn(L : ptr[mut lua_State], func : StkId, status : u32) -> Result[u32, Thrown] {
    tm := luaT_gettmbyobj(L, s2v(L, func), .TM_CALL)
    if intrinsics.unlikely(ttisnil(tm)) {
        // no metamethod?
        return .Error(luaG_callerror(L, s2v(L, func)))
    }
    p := L.top.p
    loop {
        // open space for metamethod
        if p <= func {
            break
        }
        setobjs2s(L, p, p - 1)
        p -= 1
    }
    L.top.p += 1 // stack space pre-allocated by the caller
    setobj2s(L, func, tm) // metamethod is the new function to be called
    if (status & MAX_CCMT) == MAX_CCMT {
        // is counter full?
        return .Error(luaG_runerror(L, "'__call' chain too long"))
    }
    return .Ok(status + (cast[u32](1) << CIST_CCMT)) // increment counter
}

/* Generic case for 'moveresult' */
/**
 * Moves the nres values on L's top to stack slot res on, keeping at most wanted and filling with nil up to wanted;
 * L.top ends just past them.
 *
 * @param wanted How many results the caller wants; not LUA_MULTRET (the caller passes nres for all).
 */
genmoveresults :: fn(L : ptr[mut lua_State], res : StkId, nres : i32, wanted : i32) {
    firstresult := L.top.p - cast[StkId](nres) // index of first result
    n := nres
    if n > wanted {
        // extra results?
        n = wanted // don't need them
    }
    for i in 0..<n {
        // move all results to correct place
        setobjs2s(L, res + cast[StkId](i), firstresult + cast[StkId](i))
    }
    for i in n..<wanted {
        // complete wanted number of results
        setnilvalue2s(L, res + cast[StkId](i))
    }
    L.top.p = res + cast[StkId](wanted) // top points after the last result
}

/*
 ** Given 'nres' results at 'firstResult', move 'fwanted-1' of them
 ** to 'res'.  Handle most typical cases (zero results for commands,
 ** one result for expressions, multiple results for tail calls/single
 ** parameters) separated. The flag CIST_TBC in 'fwanted', if set,
 ** forces the switch to go to the default case.
 */
/**
 * Moves the nres results on L's top to stack slot res (the called function's), as many as the call wants: fwanted is
 * the call's CIST_NRESULTS bits (results wanted + 1, 0 for all) and its CIST_TBC flag. With CIST_TBC, first closes the
 * call's to-be-closed variables (which may yield: CIST_CLSRET and u2.nres let finishCcall redo this), then calls the
 * return hook. L.top ends past the results.
 *
 * @return Raises what a __close or the hook raises.
 */
moveresults :: fn(L : ptr[mut lua_State], res : StkId, nres : i32, fwanted : l_uint32) -> Result[void, Thrown] {
    // handle typical cases separately
    switch fwanted {
        case 1:
            // 0 + 1: no values needed
            L.top.p = res
            return .Ok
        case 2:
            // 1 + 1: one value needed
            if nres == 0 {
                // no results?
                setnilvalue2s(L, res) // adjust with nil
            }
            else {
                // at least one result
                setobjs2s(L, res, L.top.p - cast[StkId](nres)) // move it to proper place
            }
            L.top.p = res + 1
            return .Ok
        case 0:
            // LUA_MULTRET + 1
            genmoveresults(L, res, nres, nres) // we want all results
        case _:
            // two/more results and/or to-be-closed variables
            wanted := get_nresults(fwanted)
            r := res
            if (fwanted & CIST_TBC) != 0 {
                // to-be-closed variables?
                bit_cast[ptr[mut CallInfo]](L.ci).u2.nres = nres
                bit_cast[ptr[mut CallInfo]](L.ci).callstatus |= CIST_CLSRET // in case of yields
                r = luaF_close(L, r, CLOSEKTOP, 1)?
                bit_cast[ptr[mut CallInfo]](L.ci).callstatus &= ~CIST_CLSRET
                if L.hookmask != 0 {
                    // if needed, call hook after '__close's
                    savedres := savestack(L, r)
                    rethook(L, bit_cast[ptr[mut CallInfo]](L.ci), nres)?
                    r = restorestack(L, savedres) // hook can move stack
                }
                if wanted == LUA_MULTRET {
                    wanted = nres // we want all results
                }
            }
            genmoveresults(L, r, nres, wanted)
    }
    return .Ok
}

/*
 ** Finishes a function call: calls hook if necessary, moves current
 ** number of results to proper place, and returns to previous call
 ** info. If function has to close variables, hook must be called after
 ** that.
 */
/**
 * Ends call ci, the current one, whose nres results are on L's top: the return hook, the results moved to ci's
 * function slot as many as the call wants (moveresults), and L.ci back to the caller.
 *
 * @return Raises what a __close or the hook raises.
 */
luaD_poscall :: fn(L : ptr[mut lua_State], ci : ptr[mut CallInfo], nres : i32) -> Result[void, Thrown] {
    fwanted := ci.callstatus & (CIST_TBC | CIST_NRESULTS)
    if intrinsics.unlikely(L.hookmask != 0) && (fwanted & CIST_TBC) == 0 {
        rethook(L, ci, nres)?
    }
    // move results to proper place
    moveresults(L, ci.func.p, nres, fwanted)?
    // function cannot be in any of these cases when returning
    lua_assert((ci.callstatus & (CIST_HOOKED | CIST_YPCALL | CIST_FIN | CIST_CLSRET)) == 0)
    L.ci = ci.previous // back to caller (after closing variables)
    return .Ok
}

/**
 * The CallInfo after L's current one: the one already there, or a new one (next_ci).
 *
 * @return Raises a memory error.
 */
next_ci :: fn(L : ptr[mut lua_State]) -> Result[ptr[mut CallInfo], Thrown] {
    ci := bit_cast[ptr[mut CallInfo]](L.ci)
    if ci.next is_some {
        return .Ok(bit_cast[ptr[mut CallInfo]](ci.next))
    }
    made := luaE_extendCI(L, 1)? // raises rather than give null
    return .Ok(bit_cast[ptr[mut CallInfo]](made))
}

/*
 ** Allocate and initialize CallInfo structure. At this point, the
 ** only valid fields in the call status are number of results,
 ** CIST_C (if it's a C function), and number of extra arguments.
 ** (All these bit-fields fit in 16-bit values.)
 */
/**
 * Makes the CallInfo after L's current one current, for a call of the function at stack slot func with frame top top.
 *
 * @param status Only the results wanted + 1 (CIST_NRESULTS), CIST_C, and the __call count (MAX_CCMT).
 * @return The new current CallInfo; raises a memory error.
 */
prepCallInfo :: fn(
    L : ptr[mut lua_State],
    func : StkId,
    status : u32,
    top : StkId
) -> Result[ptr[mut CallInfo], Thrown] {
    ci := next_ci(L)? // new frame
    L.ci = ci
    ci.func.p = func
    lua_assert((status & ~(CIST_NRESULTS | CIST_C | MAX_CCMT)) == 0)
    ci.callstatus = status
    ci.top.p = top
    return .Ok(ci)
}

/*
 ** precall for C functions
 */
/**
 * Calls C function f, at stack slot func with its arguments above it, in a new CallInfo with LUA_MINSTACK slots, and
 * ends the call (luaD_poscall): its results end at func on.
 *
 * @param status The call's status bits (results wanted + 1, the __call count).
 * @return How many results f gave; raises what f, the hooks or a __close raise, or a stack overflow.
 */
precallC :: fn(L : ptr[mut lua_State], func : StkId, status : u32, f : lua_CFunction) -> Result[i32, Thrown] {
    if intrinsics.unlikely(L.tbclist.p >= func) {
        // Upstream: no check; a binary chunk's misplaced to-be-closed variable (lvm.hsc's calloverclose)
        return .Error(calloverclose(L, bit_cast[ptr[mut CallInfo]](L.ci), false))
    }
    checkstackp(L, LUA_MINSTACK, func)? // ensure minimum stack size
    ci := prepCallInfo(L, func, status | CIST_C, L.top.p + LUA_MINSTACK)?
    L.ci = ci
    lua_assert(ci.top.p <= L.stack_last.p)
    if intrinsics.unlikely((L.hookmask & LUA_MASKCALL) != 0) {
        narg := cast[i32](L.top.p - func) - 1
        luaD_hook(L, LUA_HOOKCALL, -1, 1, narg)?
    }
    lua_unlock(L)
    n := f(L)? // do the actual call
    lua_lock(L)
    api_checknelems(L, n)
    luaD_poscall(L, ci, n)?
    return .Ok(n)
}

/*
 ** Prepare a function for a tail call, building its call info on top
 ** of the current call info. 'narg1' is the number of arguments plus 1
 ** (so that it includes the function itself). Return the number of
 ** results, if it was a C function, or -1 for a Lua function.
 */
/**
 * Prepares a tail call from Lua call ci of the function at stack slot func, narg1 - 1 arguments above it. A Lua
 * function reuses ci: it and its arguments move down to ci's function slot (less delta, the caller's vararg shift),
 * missing parameters become nil, and ci is marked CIST_TAIL. A C function is called at once in a new CallInfo; a value
 * with __call is called through it.
 *
 * @return -1 for a Lua function, to run in ci; a C function's result count. Raises as luaD_precall.
 */
luaD_pretailcall :: fn(
    L : ptr[mut lua_State],
    ci : ptr[mut CallInfo],
    func0 : StkId,
    narg10 : i32,
    delta : i32
) -> Result[i32, Thrown] {
    func := func0
    narg1 := narg10
    status := cast[u32](LUA_MULTRET + 1)
    loop {
        // Upstream: retry, the label 'goto retry' goes back to
        tag := ttypetag(s2v(L, func))
        // Upstream: a switch on the variant tags; a switch here takes no named constants as cases
        if tag == cast[i32](LUA_VCCL) {
            // C closure
            return precallC(L, func, status, clCvalue(s2v(L, func)).f)
        }
        else if tag == cast[i32](LUA_VLCF) {
            // light C function
            return precallC(L, func, status, fvalue(s2v(L, func)))
        }
        else if tag == cast[i32](LUA_VLCL) {
            // Lua function
            p := bit_cast[ptr[mut Proto]](clLvalue(s2v(L, func)).p)
            fsize := cast[i32](p.maxstacksize) // frame size
            nfixparams := cast[i32](p.numparams)
            checkstackp(L, fsize - delta, func)?
            ci.func.p -= cast[StkId](delta) // restore 'func' (if vararg)
            for i in 0..<narg1 {
                // move down function and arguments
                setobjs2s(L, ci.func.p + cast[StkId](i), func + cast[StkId](i))
            }
            func = ci.func.p // moved-down function
            loop {
                if narg1 > nfixparams {
                    break
                }
                setnilvalue2s(L, func + cast[StkId](narg1)) // complete missing arguments
                narg1 += 1
            }
            ci.top.p = func + 1 + cast[StkId](fsize) // top for new function
            lua_assert(ci.top.p <= L.stack_last.p)
            ci.u.l.savedpc = 0 // starting point; Upstream: p->code
            ci.callstatus |= CIST_TAIL
            L.top.p = func + cast[StkId](narg1) // set top
            return .Ok(-1)
        }
        else {
            // not a function
            checkstackp(L, 1, func)? // space for metamethod
            status = tryfuncTM(L, func, status)? // try '__call' metamethod
            narg1 += 1
            continue // Upstream: goto retry; try again
        }
    }
}

/*
 ** Prepares the call to a function (C or Lua). For C functions, also do
 ** the call. The function to be called is at '*func'.  The arguments
 ** are on the stack, right after the function.  Returns the CallInfo
 ** to be executed, if it was a Lua function. Otherwise (a C function)
 ** returns NULL, with all the results on the stack, starting at the
 ** original function position.
 */
/**
 * Prepares the call of the value at stack slot func, its arguments above it up to L.top, for nresults results
 * (LUA_MULTRET for all). A Lua function gets a new current CallInfo, its frame's missing parameters nil; a C function
 * is called at once; a value with __call is called through it.
 *
 * @return The Lua function's CallInfo, to run (luaV_execute); null after a C function, its results at func on. Raises
 *     what the C function raises, a stack overflow, a memory error, or a call error (no __call).
 */
luaD_precall :: fn(L : ptr[mut lua_State], func0 : StkId, nresults : i32) -> Result[ptr[mut CallInfo]?, Thrown] {
    func := func0
    status := cast[u32](nresults + 1)
    lua_assert(status <= MAXRESULTS + 1)
    loop {
        // Upstream: retry, the label 'goto retry' goes back to
        tag := ttypetag(s2v(L, func))
        // Upstream: a switch on the variant tags; a switch here takes no named constants as cases
        if tag == cast[i32](LUA_VCCL) {
            // C closure
            _ = precallC(L, func, status, clCvalue(s2v(L, func)).f)?
            return .Ok(null)
        }
        else if tag == cast[i32](LUA_VLCF) {
            // light C function
            _ = precallC(L, func, status, fvalue(s2v(L, func)))?
            return .Ok(null)
        }
        else if tag == cast[i32](LUA_VLCL) {
            // Lua function
            p := bit_cast[ptr[mut Proto]](clLvalue(s2v(L, func)).p)
            narg := cast[i32](L.top.p - func) - 1 // number of real arguments
            nfixparams := cast[i32](p.numparams)
            fsize := cast[i32](p.maxstacksize) // frame size
            checkstackp(L, fsize, func)?
            ci := prepCallInfo(L, func, status, func + 1 + cast[StkId](fsize))?
            L.ci = ci
            ci.u.l.savedpc = 0 // starting point; Upstream: p->code
            loop {
                if narg >= nfixparams {
                    break
                }
                setnilvalue2s(L, L.top.p) // complete missing arguments
                L.top.p += 1
                narg += 1
            }
            lua_assert(ci.top.p <= L.stack_last.p)
            return .Ok(ci)
        }
        else {
            // not a function
            checkstackp(L, 1, func)? // space for metamethod
            status = tryfuncTM(L, func, status)? // try '__call' metamethod
            continue // Upstream: goto retry; try again with metamethod
        }
    }
}

/*
 ** Call a function (C or Lua) through C. 'inc' can be 1 (increment
 ** number of recursive invocations in the C stack) or nyci (the same
 ** plus increment number of non-yieldable calls).
 ** This function can be called with some use of EXTRA_STACK, so it should
 ** check the stack before doing anything else. 'luaD_precall' already
 ** does that.
 */
/**
 * Calls the value at stack slot func with the arguments above it, for nResults results (LUA_MULTRET for all), which
 * end at func on; a Lua function runs to its return here.
 *
 * @param inc What the call adds to L.nCcalls while it runs: 1, or nyci for a call that can't yield.
 * @return Raises what the call raises, or "C stack overflow" at LUAI_MAXCCALLS nested calls.
 */
ccall :: fn(L : ptr[mut lua_State], func : StkId, nResults : i32, inc : l_uint32) -> Result[void, Thrown] {
    L.nCcalls += inc
    if intrinsics.unlikely(getCcalls(L) >= LUAI_MAXCCALLS) {
        checkstackp(L, 0, func)? // free any use of EXTRA_STACK
        luaE_checkcstack(L)?
    }
    made := luaD_precall(L, func, nResults)?
    if made is_some {
        // Lua function?
        ci := bit_cast[ptr[mut CallInfo]](made)
        ci.callstatus |= CIST_FRESH // mark that it is a "fresh" execute
        luaV_execute(L, ci)? // call it
    }
    L.nCcalls -= inc
    return .Ok
}

/*
 ** External interface for 'ccall'
 */
/**
 * Calls the value at stack slot func with the arguments above it, for nResults results (LUA_MULTRET for all), which
 * end at func on (ccall).
 *
 * @return Raises what the call raises.
 */
luaD_call :: fn(L : ptr[mut lua_State], func : StkId, nResults : i32) -> Result[void, Thrown] {
    return ccall(L, func, nResults, 1)
}

/*
 ** Similar to 'luaD_call', but does not allow yields during the call.
 */
/**
 * luaD_call, the call unable to yield: a yield inside raises "attempt to yield across a C-call boundary".
 *
 * @return Raises what the call raises.
 */
luaD_callnoyield :: fn(L : ptr[mut lua_State], func : StkId, nResults : i32) -> Result[void, Thrown] {
    return ccall(L, func, nResults, nyci)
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
/**
 * Ends the lua_pcallk of C call ci, interrupted by a yield or an error (its CIST_RECST status): after an error, closes
 * its to-be-closed variables from the protected function's slot (u2.funcidx) and puts the error object there.
 *
 * @return LUA_YIELD after a yield, or the error's status. Raises what a __close raises, or a yield.
 */
finishpcallk :: fn(L : ptr[mut lua_State], ci : ptr[mut CallInfo]) -> Result[TStatus, Thrown] {
    status := cast[TStatus](getcistrecst(ci)) // get original status
    if status == LUA_OK {
        // no error?
        status = LUA_YIELD // was interrupted by an yield
    }
    else {
        // error
        func := restorestack(L, cast[StkId](ci.u2.funcidx))
        L.allowhook = getoah(ci) // restore 'allowhook'
        func = luaF_close(L, func, status, 1)? // can yield or raise an error
        luaD_seterrorobj(L, status, func)
        luaD_shrinkstack(L)? // restore stack size in case of overflow
        setcistrecst(ci, LUA_OK) // clear original status
    }
    ci.callstatus &= ~CIST_YPCALL
    L.errfunc = ci.u.c.old_errfunc
    /*
     * if it is here, there were errors or yields; unlike 'lua_pcallk',
     * do not change status
     */
    return .Ok(status)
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
/**
 * Finishes C call ci after a yield (or an error a lua_pcallk caught): redoes its return if it was closing variables
 * (CIST_CLSRET), else calls its continuation, which must exist, and ends the call with what it returns.
 *
 * @return Raises what the continuation or a __close raises, or a yield.
 */
finishCcall :: fn(L : ptr[mut lua_State], ci : ptr[mut CallInfo]) -> Result[void, Thrown] {
    n : i32 = 0 // actual number of results from C function
    if (ci.callstatus & CIST_CLSRET) != 0 {
        // was closing TBC variable?
        lua_assert((ci.callstatus & CIST_TBC) != 0)
        n = ci.u2.nres // just redo 'luaD_poscall'
        // don't need to reset CIST_CLSRET, as it will be set again anyway
    }
    else {
        status : TStatus = LUA_YIELD // default if there were no errors
        // must have a continuation and must be able to call it
        lua_assert(ci.u.c.k is_some && yieldable(L))
        kf := ci.u.c.k or_else abort_state("finishCcall: a C call with no continuation") // continuation function
        if (ci.callstatus & CIST_YPCALL) != 0 {
            // was inside a 'lua_pcallk'?
            status = finishpcallk(L, ci)? // finish it
        }
        adjustresults(L, LUA_MULTRET) // finish 'lua_callk'
        lua_unlock(L)
        n = kf(L, APIstatus(status), ci.u.c.ctx)? // call continuation
        lua_lock(L)
        api_checknelems(L, n)
    }
    luaD_poscall(L, ci, n)? // finish 'luaD_call'
    return .Ok
}

/*
 ** Executes "full continuation" (everything in the stack) of a
 ** previously interrupted coroutine until the stack is empty (or another
 ** interruption long-jumps out of the loop).
 */
/**
 * Runs what's left of an interrupted coroutine, every call down to the base one: C calls through finishCcall, Lua
 * calls by finishing their interrupted instruction and running on. ud is unused.
 *
 * @return Raises what the calls raise, or a yield.
 */
// Upstream: a Pfunc; its type is that function type's
unroll :: fn(L : ptr[mut lua_State], ud : rawptr) -> Result[void, Thrown] {
    loop {
        ci := bit_cast[ptr[mut CallInfo]](L.ci)
        if ci == &onheap(L).base_ci {
            break // nothing in the stack
        }
        if !isLua(ci) {
            // C function?
            finishCcall(L, ci)? // complete its execution
        }
        else {
            // Lua function
            luaV_finishOp(L)? // finish interrupted instruction
            luaV_execute(L, ci)? // execute down to higher C 'boundary'
        }
    }
    return .Ok
}

/*
 ** Try to find a suspended protected call (a "recover point") for the
 ** given thread.
 */
/** L's innermost call inside a lua_pcallk interrupted by a yield (CIST_YPCALL), or null when there's none. */
findpcall :: fn(L : ptr[mut lua_State]) -> ptr[mut CallInfo]? {
    ci := L.ci
    loop {
        // search for a pcall
        c := ci or_break
        if (c.callstatus & CIST_YPCALL) != 0 {
            return c
        }
        ci = c.previous
    }
    return null // no pending pcall
}

/*
 ** Signal an error in the call to 'lua_resume', not in the execution
 ** of the coroutine itself. (Such errors should not be handled by any
 ** coroutine error handler and should not kill the coroutine.)
 */
/**
 * Fails lua_resume without touching the coroutine: pops its narg arguments and pushes msg.
 *
 * @return LUA_ERRRUN; raises a memory error making msg.
 */
resume_error :: fn(L : ptr[mut lua_State], msg : string, narg : i32) -> Result[i32, Thrown] {
    api_checkpop(L, narg)
    L.top.p -= cast[StkId](narg) // remove args from the stack
    s := luaS_new(L, msg)?
    setsvalue2s(L, L.top.p, s) // push error message
    api_incr_top(L)
    lua_unlock(L)
    return .Ok(LUA_ERRRUN)
}

/*
 ** Do the work for 'lua_resume' in protected mode. Most of the work
 ** depends on the status of the coroutine: initial state, suspended
 ** inside a hook, or regularly suspended (optionally with a continuation
 ** function), plus erroneous cases: non-suspended coroutine or dead
 ** coroutine.
 */
/**
 * lua_resume's work, under luaD_rawrunprotected: starts the coroutine's body, or goes on from its yield (in a hook, or
 * in a C function, whose continuation gets the arguments as results).
 *
 * @param ud Points to the i32 count of arguments on L's top.
 * @return Raises what the coroutine raises, or its next yield.
 */
// Upstream: a Pfunc; its type is that function type's
resume :: fn(L : ptr[mut lua_State], ud : rawptr) -> Result[void, Thrown] {
    n := cast[ptr[mut i32]](ud)^ // number of arguments
    firstArg := L.top.p - cast[StkId](n) // first argument
    ci := bit_cast[ptr[mut CallInfo]](L.ci)
    if L.status == LUA_OK {
        // starting a coroutine?
        ccall(L, firstArg - 1, LUA_MULTRET, 0)? // just call its body
    }
    else {
        // resuming from previous yield
        lua_assert(L.status == LUA_YIELD)
        L.status = LUA_OK // mark that it is running (again)
        if isLua(ci) {
            // yielded inside a hook?
            /*
             * undo increment made by 'luaG_traceexec': instruction was not
             * executed yet
             */
            lua_assert((ci.callstatus & CIST_HOOKYIELD) != 0)
            ci.u.l.savedpc -= 1
            L.top.p = firstArg // discard arguments
            luaV_execute(L, ci)? // just continue running Lua code
        }
        else {
            // 'common' yield
            if ci.u.c.k is_some {
                // does it have a continuation function?
                k := ci.u.c.k or_else abort_state("unreachable")
                lua_unlock(L)
                n = k(L, LUA_YIELD, ci.u.c.ctx)? // call continuation
                lua_lock(L)
                api_checknelems(L, n)
            }
            luaD_poscall(L, ci, n)? // finish 'luaD_call'
        }
        unroll(L, null)? // run continuation
    }
    return .Ok
}

/*
 ** Unrolls a coroutine in protected mode while there are recoverable
 ** errors, that is, errors inside a protected call. (Any error
 ** interrupts 'unroll', and this loop protects it again so it can
 ** continue.) Stops with a normal end (status == LUA_OK), an yield
 ** (status == LUA_YIELD), or an unprotected error ('findpcall' doesn't
 ** find a recover point).
 */
/**
 * After status, an error in a coroutine, goes on in the innermost interrupted lua_pcallk that catches it, as long as
 * there is one and more errors come.
 *
 * @return LUA_OK at the coroutine's end, LUA_YIELD at a yield, or an error status no lua_pcallk caught.
 */
precover :: fn(L : ptr[mut lua_State], status0 : TStatus) -> TStatus {
    status := status0
    loop {
        if !errorstatus(status) {
            break
        }
        if G(L).budget == 0 {
            // Upstream: an addition for lua_host, no pcall recovers while the budget is exhausted (lua_setbudget)
            break
        }
        ci := findpcall(L) or_break
        L.ci = ci // go down to recovery functions
        setcistrecst(ci, cast[i32](status)) // status to finish 'pcall'
        status = luaD_rawrunprotected(L, unroll, null)
    }
    return status
}

/**
 * Starts or resumes coroutine L with the nargs values on its top (and, starting, its body below them), running till
 * it yields, returns or fails.
 *
 * @param from The thread resuming it, whose C calls L's count on from; null for none.
 * @param nresults Set to how many values are on L's top: the yielded ones, the body's results, or the error object.
 * @return LUA_YIELD, LUA_OK, or an error status (L is then dead, its error object on top). Not resumable (running,
 *     dead, or C calls at LUAI_MAXCCALLS) gives LUA_ERRRUN with a message and leaves L as it was. Raises a memory
 *     error making that message (Upstream: errors return to the host instead of panicking).
 */
lua_resume :: fn(
    L : ptr[mut lua_State],
    from : ptr[mut lua_State]?,
    nargs : i32,
    nresults : ptr[mut i32]
) -> Result[i32, Thrown] {
    lua_lock(L)
    if L.status == LUA_OK {
        // may be starting a coroutine
        ci := bit_cast[ptr[mut CallInfo]](L.ci)
        if ci != &onheap(L).base_ci {
            // not in base level?
            return resume_error(L, "cannot resume non-suspended coroutine", nargs)
        }
        else if cast[i64](L.top.p) - cast[i64](ci.func.p + 1) == cast[i64](nargs) {
            // no function?
            return resume_error(L, "cannot resume dead coroutine", nargs)
        }
    }
    else if L.status != LUA_YIELD {
        // ended with errors?
        return resume_error(L, "cannot resume dead coroutine", nargs)
    }
    L.nCcalls = if from is_some { getCcalls(bit_cast[ptr[mut lua_State]](from)) } else { 0 }
    if getCcalls(L) >= LUAI_MAXCCALLS {
        return resume_error(L, "C stack overflow", nargs)
    }
    L.nCcalls += 1
    // Upstream: luai_userstateresume(L, nargs), which does nothing
    api_checkpop(L, if L.status == LUA_OK { nargs + 1 } else { nargs })
    n := nargs
    status := luaD_rawrunprotected(L, resume, cast[rawptr](&n))
    // continue running after recoverable errors
    status = precover(L, status)
    if !errorstatus(status) {
        lua_assert(status == L.status) // normal end or yield
    }
    else {
        // unrecoverable error
        L.status = status // mark thread as 'dead'
        luaD_seterrorobj(L, status, L.top.p) // push error message
        bit_cast[ptr[mut CallInfo]](L.ci).top.p = L.top.p
    }
    ci := bit_cast[ptr[mut CallInfo]](L.ci)
    nresults^ = if status == LUA_YIELD { ci.u2.nyield } else { cast[i32](L.top.p - (ci.func.p + 1)) }
    lua_unlock(L)
    return .Ok(APIstatus(status))
}

/** 1 if L can yield (no non-yieldable call under it, and not the main thread), else 0. */
lua_isyieldable :: fn(L : ptr[mut lua_State]) -> i32 {
    return if yieldable(L) { 1 } else { 0 }
}

/**
 * Yields the running coroutine with the nresults values on its top. From a C function: raises the yield (LUA_YIELD),
 * which lua_resume catches; on the next resume, k is called with ctx (or, with no k, the C function returns the
 * values resume was given). From a hook: returns 0 to the hook, which must yield no values and give no k.
 *
 * @return From a hook, 0; else always an error: the yield, or "attempt to yield across a C-call boundary" / "attempt
 *     to yield from outside a coroutine" when L can't yield.
 */
lua_yieldk :: fn(
    L : ptr[mut lua_State],
    nresults : i32,
    ctx : lua_KContext,
    k : lua_KFunction?
) -> Result[i32, Thrown] {
    // Upstream: luai_userstateyield(L, nresults), which does nothing
    lua_lock(L)
    ci := bit_cast[ptr[mut CallInfo]](L.ci)
    api_checkpop(L, nresults)
    if !yieldable(L) {
        if L != mainthread(G(L)) {
            return .Error(luaG_runerror(L, "attempt to yield across a C-call boundary"))
        }
        else {
            return .Error(luaG_runerror(L, "attempt to yield from outside a coroutine"))
        }
    }
    L.status = LUA_YIELD
    ci.u2.nyield = nresults // save number of results
    if isLua(ci) {
        // inside a hook?
        lua_assert(!isLuacode(ci))
        api_check(L, nresults == 0, "hooks cannot yield values")
        api_check(L, k is_none, "hooks cannot continue after yielding")
    }
    else {
        ci.u.c.k = k
        if k is_some {
            // is there a continuation?
            ci.u.c.ctx = ctx // save context
        }
        return .Error(luaD_throw(L, LUA_YIELD))
    }
    lua_assert((ci.callstatus & CIST_HOOKED) != 0) // must be inside a hook
    lua_unlock(L)
    return .Ok(0) // return to 'luaD_hook'
}

/*
 ** Auxiliary function to call 'luaF_close' in protected mode.
 */
/** luaD_closeprotected's Pfunc: luaF_close from the CloseP ud points to, not yieldable. */
// Upstream: a Pfunc; its type is that function type's
closepaux :: fn(L : ptr[mut lua_State], ud : rawptr) -> Result[void, Thrown] {
    pcl := cast[ptr[mut CloseP]](ud)
    _ = luaF_close(L, pcl.level, pcl.status, 0)?
    return .Ok
}

/*
 ** Calls 'luaF_close' in protected mode. Return the original status
 ** or, in case of errors, the new status.
 */
/**
 * Closes L's upvalues and to-be-closed variables from stack slot level on (luaF_close), protected: after an error in
 * a __close, restores L.ci and L.allowhook and goes on closing the rest with the new error.
 *
 * @param level A stack index (savestack).
 * @param status The status being closed for: LUA_OK, or the error whose object is on L's top.
 * @return status, or the last error a __close raised. Raises only a raise for L's outermost protected call
 *     (luaD_throwbaselevel), passed on (Upstream: returns a TStatus; a longjmp would skip it).
 */
luaD_closeprotected :: fn(L : ptr[mut lua_State], level : int, status : TStatus) -> Result[TStatus, Thrown] {
    old_ci := L.ci
    old_allowhooks := L.allowhook
    st := status
    loop {
        // keep closing upvalues until no more errors
        pcl := CloseP.{}
        pcl.level = restorestack(L, cast[StkId](level))
        pcl.status = st
        st = luaD_rawrunprotected(L, closepaux, cast[rawptr](&pcl))
        if passbaselevel(L) {
            return .Error(Thrown.{})
        }
        if st == LUA_OK {
            // no more errors?
            return .Ok(pcl.status)
        }
        else {
            // an error occurred; restore saved state and repeat
            L.ci = old_ci
            L.allowhook = old_allowhooks
        }
    }
}

/*
 ** Call the C function 'func' in protected mode, restoring basic
 ** thread information ('allowhook', etc.) and in particular
 ** its stack level in case of errors.
 */
/**
 * Runs func(L, u) protected, with ef as the message handler: after an error, restores L.ci and L.allowhook, closes
 * what's open from old_top on (luaD_closeprotected), puts the error object at old_top, and shrinks the stack back.
 * L.errfunc is as it was afterwards.
 *
 * @param old_top A stack index (savestack): where the error object goes.
 * @param ef The message handler's stack index, or 0 for none.
 * @return LUA_OK or the error's status. Raises only a raise for L's outermost protected call (luaD_throwbaselevel),
 *     passed on.
 */
luaD_pcall :: fn(L : ptr[mut lua_State], func : Pfunc, u : rawptr, old_top : int, ef : int) -> Result[TStatus, Thrown] {
    old_ci := L.ci
    old_allowhooks := L.allowhook
    old_errfunc := L.errfunc
    L.errfunc = ef
    status := luaD_rawrunprotected(L, func, u)
    if passbaselevel(L) {
        return .Error(Thrown.{})
    }
    if status != LUA_OK {
        // an error occurred?
        L.ci = old_ci
        L.allowhook = old_allowhooks
        status = luaD_closeprotected(L, old_top, status)?
        luaD_seterrorobj(L, status, restorestack(L, cast[StkId](old_top)))
        luaD_shrinkstack(L)? // restore stack size in case of overflow
    }
    L.errfunc = old_errfunc
    return .Ok(status)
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
