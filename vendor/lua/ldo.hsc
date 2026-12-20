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

SParser :: struct {
    z    : ptr[mut ZIO]?,
    buff : Mbuffer,
    dyd  : Dyndata,
    mode : string,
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

luaD_seterrorobj :: fn(L : ptr[mut lua_State], errcode : TStatus, oldtop : StkId) {
    not_ported("ldo.c's luaD_seterrorobj isn't ported")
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
        result := panic(L) // call panic function (last chance to jump out)
        // Hemera: a match straight on a call through a function value takes its raise as borrowed (E4035)
        match compiler.take(&result) {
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
    result := f(L, ud) // call 'f' catching errors
    // Hemera: a match straight on a call through a function value takes its raise as borrowed (E4035)
    match compiler.take(&result) {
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
    not_ported("ldo.c's luaD_errerr isn't ported")
}

/*
 ** Check whether stacks have enough space to run a simple function (such
 ** as a finalizer): At least BASIC_STACK_SIZE in the Lua stack, two
 ** available CallInfos, and two "slots" in the C stack.
 */
luaD_checkminstack :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    not_ported("ldo.c's luaD_checkminstack isn't ported")
}

/*
 ** Change all pointers to the stack into offsets.
 */
relstack :: fn(L : ptr[mut lua_State]) {
    not_ported("ldo.c's relstack isn't ported")
}

/*
 ** Change back all offsets into pointers.
 */
correctstack :: fn(L : ptr[mut lua_State], oldstack : StkId) {
    not_ported("ldo.c's correctstack isn't ported")
}

/*
 ** Reallocate the stack to a new size, correcting all pointers into it.
 ** In case of allocation error, raise an error or return false according
 ** to 'raiseerror'.
 */
luaD_reallocstack :: fn(L : ptr[mut lua_State], newsize : i32, raiseerror : i32) -> Result[i32, Thrown] {
    not_ported("ldo.c's luaD_reallocstack isn't ported")
}

/*
 ** Try to grow the stack by at least 'n' elements. When 'raiseerror'
 ** is true, raises any error; otherwise, return 0 in case of errors.
 */
luaD_growstack :: fn(L : ptr[mut lua_State], n : i32, raiseerror : i32) -> Result[i32, Thrown] {
    not_ported("ldo.c's luaD_growstack isn't ported")
}

/*
 ** Compute how much of the stack is being used, by computing the
 ** maximum top of all call frames in the stack and the current top.
 */
stackinuse :: fn(L : ptr[mut lua_State]) -> i32 {
    not_ported("ldo.c's stackinuse isn't ported")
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
    not_ported("ldo.c's luaD_shrinkstack isn't ported")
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

lua_yieldk :: fn(L : ptr[mut lua_State], nresults : i32, ctx : lua_KContext, k : lua_KFunction) -> Result[i32, Thrown] {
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

checkmode :: fn(L : ptr[mut lua_State], mode : string, x : string) -> Result[void, Thrown] {
    not_ported("ldo.c's checkmode isn't ported")
}

/*
 ** Before the first call to the reader function, Lua reserves a slot
 ** with a table for anchoring stuff.
 */
// Upstream: a Pfunc; its type is that function type's
f_parser :: fn(L : ptr[mut lua_State], ud : rawptr) -> Result[void, Thrown] {
    not_ported("ldo.c's f_parser isn't ported")
}

/*
 ** Anchor an object in a table in the stack.  First, anchor the object
 ** temporarily in the stack, as luaH_set may call an emergency GC.
 ** Then, add it in the table with itself as its key.
 */
luaD_anchorobj :: fn(L : ptr[mut lua_State], anchor : ptr[mut Table], obj : ptr[mut GCObject]) -> Result[void, Thrown] {
    not_ported("ldo.c's luaD_anchorobj isn't ported")
}

luaD_protectedparser :: fn(
    L : ptr[mut lua_State],
    z : ptr[mut ZIO],
    name : string,
    mode : string
) -> Result[TStatus, Thrown] {
    not_ported("ldo.c's luaD_protectedparser isn't ported")
}
