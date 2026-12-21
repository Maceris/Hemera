package lua

import compiler from "base:compiler"
import runtime from "base:runtime"

/*
 * lstate.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Global State
 *
 * lua_newstate takes a runtime.Allocator in place of a lua_Alloc and its ud, kept in global_State.allocator, which
 * every block of the state goes through (lmem.hsc); the global_State block itself, with the main thread inside it, is
 * allocated and freed with it directly, as upstream calls frealloc directly. Upstream's LG is global_State here, which
 * holds the main thread's LX as its mainth.
 */

/** Whether all of lstate.c is ported. */
LSTATE_PORTED :: true

/*
 * ** these macros allow user-specific actions when a thread is
 * ** created/deleted
 *
 * Upstream's luai_userstateopen, luai_userstateclose, luai_userstatethread and luai_userstatefree do nothing unless
 * a build defines them: the test build's (ltests.hsc) keep the lua_lock checks' lock.
 */

/*
 * A lua_State is never on the stack: it's a thread's LX, made by luaC_newobjdt, or the main thread inside the
 * global_State block. But a function's pointer parameter is local to it unless marked #escaping (docs/memory.md), and
 * the thread passed to a Pfunc or to luaD_throw can't be, so where upstream stores a thread's own address in the heap
 * (its base CallInfo as L->ci, the thread in the registry), the port says L is a handle (docs/memory.md, Unrestricted
 * Handles).
 */

/** A thread, known to be on the heap: what onheap gives. */
lua_StateHandle :: distinct alias ptr[mut lua_State] #unrestricted

/** Thread L as a handle, which the heap may hold: L must be a thread of a state (never a copy on the stack). */
onheap :: fn(L : ptr[mut lua_State]) -> lua_StateHandle {
    return cast[lua_StateHandle](L)
}

/** The LX a thread's lua_State is part of: the extra space before it, then the state (fromstate). */
fromstate :: fn(L : ptr[mut lua_State]) -> ptr[mut LX] {
    return cast[ptr[mut LX]](cast[rawptr](L) - offset_of(LX, l))
}

/*
 ** set GCdebt to a new value keeping the real number of allocated
 ** objects (GCtotalobjs - GCdebt) invariant and avoiding overflows in
 ** 'GCtotalobjs'.
 */

/**
 * Sets g's debt to debt bytes, keeping gettotalbytes(g) as it is; caps it so GCtotalbytes stays at most MAX_LMEM.
 * gettotalbytes(g) must be positive.
 */
luaE_setdebt :: fn(g : ptr[mut global_State], debt : l_mem) {
    tb := gettotalbytes(g)
    lua_assert(tb > 0)
    d := debt
    if d > MAX_LMEM - tb {
        d = MAX_LMEM - tb // will make GCtotalbytes == MAX_LMEM
    }
    g.GCtotalbytes = tb + d
    g.GCdebt = d
}

/**
 * A new CallInfo, linked after L's current one and before the one that followed it (L.nci counts it).
 *
 * @param err Whether a failed allocation raises a memory error (nonzero), or gives null (0).
 * @return The CallInfo, or null when there was no memory and err is 0. Raises a memory error when err is nonzero.
 */
luaE_extendCI :: fn(L : ptr[mut lua_State], err : i32) -> Result[ptr[mut CallInfo]?, Thrown] {
    // Upstream: luaM_reallocvector(L, NULL, 0, 1, CallInfo), which gives NULL here; the port's raises
    block := luaM_realloc_(L, null, 0, size_of(CallInfo))?
    if block == null {
        // allocation failed?
        if err != 0 {
            return .Error(luaM_error(L)) // raise the error
        }
        return .Ok(null) // else only report it
    }
    ci := cast[ptr[mut CallInfo]](block)
    current := bit_cast[ptr[mut CallInfo]](L.ci)
    ci.next = current.next
    ci.previous = current
    current.next = ci
    following := ci.next
    if following is_some {
        bit_cast[ptr[mut CallInfo]](following).previous = ci
    }
    ci.u.l.trap = 0
    L.nci += 1
    return .Ok(ci)
}

/*
 ** free all CallInfo structures not in use by a thread
 */

/** Frees every CallInfo after L's current one. */
freeCI :: fn(L : ptr[mut lua_State]) {
    ci := bit_cast[ptr[mut CallInfo]](L.ci)
    next := ci.next
    ci.next = null
    loop {
        current := next or_break
        next = current.next
        luaM_free(L, current)
        L.nci -= 1
    }
}

/*
 ** free half of the CallInfo structures not in use by a thread,
 ** keeping the first one.
 */

/** Frees every other CallInfo after L's current one, starting with the second: about half the unused ones. */
luaE_shrinkCI :: fn(L : ptr[mut lua_State]) {
    first := bit_cast[ptr[mut CallInfo]](L.ci).next // first free CallInfo
    ci := first or_return void // no extra elements
    loop {
        next := ci.next or_break // two extra elements?
        next2 := next.next // next's next
        ci.next = next2 // remove next from the list
        L.nci -= 1
        luaM_free(L, next) // free next
        after := next2 or_break // no more elements
        after.previous = ci
        ci = after // continue
    }
}

/*
 ** Called when 'getCcalls(L)' larger or equal to LUAI_MAXCCALLS.
 ** If equal, raises an overflow error. If value is larger than
 ** LUAI_MAXCCALLS (which means it is handling an overflow) but
 ** not much larger, does not report an error (to allow overflow
 ** handling to work).
 */

/**
 * Raises "C stack overflow" when L's C calls are exactly LUAI_MAXCCALLS, and an error in error handling (luaD_errerr)
 * when they're 10% past it; does nothing between, while an overflow is being handled.
 */
luaE_checkcstack :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    if getCcalls(L) == LUAI_MAXCCALLS {
        return .Error(luaG_runerror(L, "C stack overflow"))
    }
    else if getCcalls(L) >= (LUAI_MAXCCALLS / 10 * 11) {
        return .Error(luaD_errerr(L)) // error while handling stack error
    }
    return .Ok
}

/** Counts one more C call on L, raising as luaE_checkcstack does once there are LUAI_MAXCCALLS. */
luaE_incCstack :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    L.nCcalls += 1
    if getCcalls(L) >= LUAI_MAXCCALLS {
        luaE_checkcstack(L)?
    }
    return .Ok
}

/** Makes L's base CallInfo current: a C call whose function slot, 0, is nil, with LUA_MINSTACK slots; status OK. */
resetCI :: fn(L : ptr[mut lua_State]) {
    ci := &onheap(L).base_ci
    L.ci = ci
    ci.func.p = 0 // Upstream: L->stack.p
    setnilvalue2s(L, ci.func.p) // 'function' entry for basic 'ci'
    ci.top.p = ci.func.p + 1 + LUA_MINSTACK // +1 for 'function' entry
    ci.u.c.k = null
    ci.callstatus = CIST_C
    L.status = LUA_OK
    L.errfunc = 0 // stack unwind can "throw away" the error function
}

/**
 * Gives L1 its first stack, BASIC_STACK_SIZE slots and EXTRA_STACK more, all nil, allocated through L, and its base
 * CallInfo; its top is past the function slot.
 *
 * @return Raises a memory error.
 */
stack_init :: fn(L1 : ptr[mut lua_State], L : ptr[mut lua_State]) -> Result[void, Thrown] {
    // initialize stack array
    L1.stack = luaM_newvector(L, stackslots(BASIC_STACK_SIZE), StackValue)?
    L1.tbclist.p = 0 // Upstream: L1->stack.p
    for i in 0..<L1.stack.count {
        setnilvalue2s(L1, cast[StkId](i)) // erase new stack
    }
    L1.stack_last.p = BASIC_STACK_SIZE
    // initialize first ci
    resetCI(L1)
    L1.top.p = 1 // +1 for 'function' entry
    return .Ok
}

/** Frees L's stack and every CallInfo but its base one; does nothing when the stack wasn't made yet. */
freestack :: fn(L : ptr[mut lua_State]) {
    if L.stack.count == 0 {
        return void // stack not completely built yet
    }
    L.ci = &onheap(L).base_ci // free the entire 'ci' list
    freeCI(L)
    lua_assert(L.nci == 0)
    // free stack
    lua_assert(L.stack.count == stackslots(stacksize(L)))
    luaM_freearray(L, L.stack)
}

/*
 ** Create registry table and its predefined values
 */

/**
 * Makes g's registry: a table whose [1] is false, [LUA_RIDX_MAINTHREAD] the main thread L, and [LUA_RIDX_GLOBALS] a
 * new table, the globals.
 *
 * @return Raises a memory error.
 */
init_registry :: fn(L : ptr[mut lua_State], g : ptr[mut global_State]) -> Result[void, Thrown] {
    // create registry
    aux : TValue
    registry := luaH_new(L)?
    sethvalue(L, &g.l_registry, registry)
    luaH_resize(L, registry, LUA_RIDX_LAST, 0)?
    // registry[1] = false
    setbfvalue(&aux)
    luaH_setint(L, registry, 1, &aux)?
    // registry[LUA_RIDX_MAINTHREAD] = L
    setthvalue(L, &aux, cast[ptr[mut lua_State]](onheap(L)))
    luaH_setint(L, registry, LUA_RIDX_MAINTHREAD, &aux)?
    // registry[LUA_RIDX_GLOBALS] = new table (table of globals)
    globals := luaH_new(L)?
    sethvalue(L, &aux, globals)
    luaH_setint(L, registry, LUA_RIDX_GLOBALS, &aux)?
    return .Ok
}

/*
 ** open parts of the state that may cause memory-allocation errors.
 */

/**
 * Builds the parts of main thread L's state that allocate: its stack, the registry, the string table, the
 * metamethods' and reserved words' names. Then lets the collector run and marks the state complete. Run by
 * lua_newstate under luaD_rawrunprotected; ud is unused.
 *
 * @return Raises a memory error.
 */
// Upstream: a Pfunc; its type is that function type's
f_luaopen :: fn(L : ptr[mut lua_State], ud : rawptr) -> Result[void, Thrown] {
    g := G(L)
    stack_init(L, L)? // init stack
    luaS_init(L)?
    luaT_init(L)?
    luaX_init(L)?
    init_registry(L, g)? // Upstream: after the string table, as upstream moved it with 5.5.1 bug 5's follow-up 9c85631ecd
    g.gcstp = 0 // allow gc
    setnilvalue(&g.nilvalue) // now state is complete
    luai_userstateopen(L)
    return .Ok
}

/*
 ** preinitialize a thread with consistent values without allocating
 ** any memory (to avoid errors)
 */

/** Gives thread L of state g consistent values, allocating nothing: no stack, no CallInfo, no hook, no upvalues. */
preinit_thread :: fn(L #escaping : ptr[mut lua_State], g #escaping : ptr[mut global_State]) {
    L.l_G = g
    L.stack = lua_view[StackValue](null, 0) // Upstream: L->stack.p = NULL
    L.ci = null
    L.nci = 0
    L.twups = L // thread has no upvalues
    L.nCcalls = 0
    // Upstream: L->errorJmp = NULL; no protected call is running
    L.nerrorJmp = 0
    L.errorstatus = LUA_OK
    L.hook = null
    L.hookmask = 0
    L.basehookcount = 0
    L.allowhook = 1
    resethookcount(L)
    L.openupval = null
    L.status = LUA_OK
    L.errfunc = 0
    L.oldpc = 0
    L.base_ci.previous = null
    L.base_ci.next = null
}

/*
 * Upstream: plan 9.5, an addition: the state's budget (lua_setbudget says what charges it). Library functions that can
 * run long without running Lua code (lstrlib's matcher, table.sort, table.move and the like) charge their work against
 * it, as the VM charges a hooked thread's instructions (luaG_traceexec) and the allocator the bytes it hands out
 * (luai_budgetbytes). Once it's 0 the budget is exhausted, and no protected call of Lua code catches an error.
 */

/**
 * `global_State.budget`'s value for "no limit": every state starts with it, and luai_budgetcheck then charges nothing.
 */
LUA_NOBUDGET : i64 : -1

/**
 * How many steps one luai_budgetcheck charges: a library function counts its own steps (a matcher's step, a sort's
 * comparison) and calls luai_budgetcheck once every LUAI_BUDGETSTEP of them.
 */
LUAI_BUDGETSTEP : i32 : 1024

/**
 * Charges LUAI_BUDGETSTEP library steps to the budget of L's state (`G(L).budget`, which all its threads share). With
 * no budget (negative, LUA_NOBUDGET) it does nothing. Otherwise, when fewer than LUAI_BUDGETSTEP steps are left, it
 * sets the budget to 0 (spent: every later check raises too, until the host sets a new budget, and no pcall catches
 * the error meanwhile) and raises "budget exceeded" as a runtime error (LUA_ERRRUN, no position: it's raised from
 * inside a C function); otherwise it takes the steps off.
 */
// Upstream: plan 9.5
luai_budgetcheck :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    g := G(L)
    if g.budget < 0 {
        return .Ok
    }
    if g.budget < cast[i64](LUAI_BUDGETSTEP) {
        g.budget = 0
        lua_lock(L) // raised from a library function, outside the core: a raise leaves it locked, as lua_error does
        return .Error(luaG_runerror(L, "budget exceeded"))
    }
    g.budget -= cast[i64](LUAI_BUDGETSTEP)
    return .Ok
}

/**
 * Charges n library steps to the budget of L's state at once, before the work they stand for: a library function
 * that knows its loop's length (table.move's elements) charges it whole. With no budget it does nothing; when fewer
 * than n steps are left, it sets the budget to 0 (spent) and raises "budget exceeded" as luai_budgetcheck does, before
 * any of the work.
 *
 * @param n The steps, any count (a range of 2^63 elements raises at once).
 */
// Upstream: plan 9.5, an addition
luai_budgetcharge :: fn(L : ptr[mut lua_State], n : u64) -> Result[void, Thrown] {
    g := G(L)
    if g.budget < 0 {
        return .Ok
    }
    if cast[u64](g.budget) < n {
        lua_lock(L) // raised from a library function, outside the core: a raise leaves it locked, as lua_error does
        return luaE_budgetcharge(L, n)
    }
    g.budget -= cast[i64](n)
    return .Ok
}

/**
 * luai_budgetcharge for the core, where the state's lock is held (the VM, and the API between lua_lock and
 * lua_unlock): the same charge, raising without taking the lock.
 *
 * @param n The steps, any count.
 */
// Upstream: plan 9.5, an addition
luaE_budgetcharge :: fn(L : ptr[mut lua_State], n : u64) -> Result[void, Thrown] {
    g := G(L)
    if g.budget < 0 {
        return .Ok
    }
    if cast[u64](g.budget) < n {
        g.budget = 0
        return .Error(luaG_runerror(L, "budget exceeded"))
    }
    g.budget -= cast[i64](n)
    return .Ok
}

/**
 * How many bytes allocated cost one step of the budget (luai_budgetbytes): about as many as the time of one
 * instruction allocates and fills, so a budget bounds a script's time whether it runs instructions or makes big values.
 * Measured on the port (-O2, lua_assert off, x86-64): an instruction of a tight ADD/FORLOOP loop takes about 2 ns;
 * concatenating fresh strings takes 0.24 ns a byte (1 KB results) to 0.45 ns a byte (8 MB results), allocation,
 * copying and the collection that frees them included: 4.5 to 8 bytes an instruction. 8 charges a big value's bytes
 * at about an instruction's time each step, and small values a little under.
 */
LUAI_BUDGETBYTES : usize : 8

/**
 * Charges n bytes just allocated to g's budget, a step per LUAI_BUDGETBYTES bytes (the rest kept in g.budgetbytes for
 * the next allocation), down to 0 at most; never raises (an allocation can't): once the budget is 0, the next
 * instruction or library check raises "budget exceeded". Called only while the budget is above 0.
 */
// Upstream: plan 9.5, an addition
luai_budgetbytes :: fn(g : ptr[mut global_State], n : usize) {
    total := g.budgetbytes + n
    steps := total / LUAI_BUDGETBYTES
    g.budgetbytes = total % LUAI_BUDGETBYTES
    if steps >= cast[usize](g.budget) {
        g.budget = 0
    }
    else {
        g.budget -= cast[i64](steps)
    }
}

/**
 * How many bytes compared or scanned cost one step of the budget, where a loop runs over a string at memcmp's or
 * memchr's speed: two long strings compared for equality (luaS_eqstr), a table's long string key found (lvm.hsc's
 * luaV_lngkeycharge), the bytes string.unpack's "z" scans. Measured on the port (-O2, lua_assert off, x86-64): 0.2 to
 * 0.26 ns a byte, so 16 bytes are about an instruction's time (2 to 4 ns).
 */
// Upstream: plan 9.5, an addition
LUAI_SCANBYTES : u64 : 16

/** The bytes thread L holds: its LX, its CallInfos past the base one, and its stack once it has one. */
luaE_threadsize :: fn(L : ptr[mut lua_State]) -> lu_mem {
    sz : lu_mem = size_of(LX) + cast[usize](cast[u32](L.nci)) * size_of(CallInfo)
    if L.stack.count != 0 {
        sz += stackslots(stacksize(L)) * size_of(StackValue)
    }
    return sz
}

/**
 * Frees everything state L holds, its main thread's, and its global_State block, through its allocator: all objects
 * (their finalizers run first), the string table and the main thread's stack. L must be the main thread; a partly
 * built state (lua_newstate's failure) is freed too.
 *
 * @return Raises only a raise a finalizer passes to the outermost protected call, of which there is none here.
 */
close_state :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    g := G(L)
    if !completestate(g) {
        // closing a partially built state?
        luaC_freeallobjects(L)? // just collect its objects
    }
    else {
        // closing a fully built state
        resetCI(L)
        _ = luaD_closeprotected(L, 1, LUA_OK) // close all upvalues
        L.top.p = 1 // empty the stack to run finalizers
        luaC_freeallobjects(L)? // collect all objects
        luai_userstateclose(L)
    }
    luaM_freearray(L, G(L).strt.hash)
    freestack(L)
    lua_assert(gettotalbytes(g) == cast[l_mem](size_of(global_State)))
    // Upstream: (*g->frealloc)(g->ud, g, sizeof(global_State), 0); g's own allocator here, read before g is freed
    allocator := g.allocator
    allocator.function(allocator.data, 0, LUAI_ALIGN, cast[rawptr](g), size_of(global_State)) // free main block
    debug_closed(allocator) // Upstream: ltests' atexit(checkfinalmem), once the last state on it is closed
    return .Ok
}

/**
 * Upstream's close_state as lua_close and lua_newstate call it, where nothing can raise: a raise outside a protected
 * call ends the program in luaD_throw, so a Thrown reaching here is a bug.
 */
close_state_unprotected :: fn(L : ptr[mut lua_State]) {
    result := close_state(L)
    match compiler.take(&result) {
        case Ok => {}
        case Error(thrown) => {
            Thrown_release(thrown)
            abort_state("a raise while closing a state, outside any protected call")
        }
    }
}

/**
 * A new thread of L's state, pushed on L's stack (which anchors it), with L's hook and the main thread's extra space,
 * and a stack of its own.
 *
 * @return The thread; raises a memory error.
 */
lua_newthread :: fn(L : ptr[mut lua_State]) -> Result[ptr[mut lua_State], Thrown] {
    g := G(L)
    lua_lock(L)
    luaC_checkGC(L)?
    // create new thread
    o := luaC_newobjdt(L, LUA_TTHREAD, size_of(LX), offset_of(LX, l))?
    L1 := gco2th(o)
    // anchor it on L stack
    setthvalue2s(L, L.top.p, L1)
    api_incr_top(L)
    preinit_thread(L1, g)
    L1.hookmask = L.hookmask
    L1.basehookcount = L.basehookcount
    L1.hook = L.hook
    resethookcount(L1)
    /*
     * initialize L1 extra space
     * Upstream: memcpy(lua_getextraspace(L1), lua_getextraspace(mainthread(g)), LUA_EXTRASPACE); LX's extra_ here
     */
    fromstate(L1).extra_ = fromstate(mainthread(g)).extra_
    fromstate(L1).lock_ = fromstate(mainthread(g)).lock_ // Upstream: the lock is in the extra space there
    luai_userstatethread(L, L1)
    stack_init(L1, L)? // init stack
    lua_unlock(L)
    return .Ok(L1)
}

/** Frees thread L1, closing its upvalues first, through L: its stack, CallInfos and LX. */
luaE_freethread :: fn(L : ptr[mut lua_State], L1 : ptr[mut lua_State]) {
    l := fromstate(L1)
    luaF_closeupval(L1, 0) // close all upvalues
    lua_assert(L1.openupval is_none)
    luai_userstatefree(L, L1)
    freestack(L1)
    luaM_free(L, l)
}

/**
 * Resets thread L after it ended (status): closes its upvalues and to-be-closed variables, leaves the error object at
 * stack slot 1 if there was an error, and shrinks its stack to its base CallInfo's.
 *
 * @param status How the thread ended; LUA_YIELD counts as LUA_OK.
 * @return The status after closing: status, or the error closing raised. Raises nothing: luaD_closeprotected catches
 *     what a __close raises, and the stack's shrinking can't fail (luaD_reallocstack's raiseerror 0).
 */
luaE_resetthread :: fn(L : ptr[mut lua_State], status : TStatus) -> Result[TStatus, Thrown] {
    resetCI(L)
    st := status
    if st == LUA_YIELD {
        st = LUA_OK
    }
    st = luaD_closeprotected(L, 1, st)
    if st != LUA_OK {
        // errors?
        luaD_seterrorobj(L, st, 1)
    }
    else {
        L.top.p = 1
    }
    ci := bit_cast[ptr[mut CallInfo]](L.ci)
    _ = luaD_reallocstack(L, cast[i32](ci.top.p), 0)?
    return .Ok(st)
}

/**
 * Closes thread L's upvalues and to-be-closed variables and resets it (luaE_resetthread), its C calls counted as
 * from's. A thread closing itself (from is L) must be yieldable, inside a resume: it never returns, but raises its
 * status (LUA_OK, or the error closing raised, its object on L's stack) to that resume, which returns it.
 *
 * @param from The thread calling, or null.
 * @return The status, as the API gives it: LUA_OK, or the error closing raised. Raises "cannot close self when
 *     non-yieldable" for a thread closing itself where it can't yield.
 */
lua_closethread :: fn(L : ptr[mut lua_State], from : ptr[mut lua_State]?) -> Result[i32, Thrown] {
    status : TStatus
    lua_lock(L)
    // Upstream: 5.5.1 bugs 4 and 6 (commits 15b2a78106, 4f620271f6)
    if from is_none || bit_cast[ptr[mut lua_State]](from) != L {
        // closing another coroutine?
        L.nCcalls = if from is_some { getCcalls(bit_cast[ptr[mut lua_State]](from)) } else { 0 }
        status = luaE_resetthread(L, L.status)?
    }
    else {
        // closing itself
        if !yieldable(L) {
            return .Error(luaG_runerror(L, "cannot close self when non-yieldable"))
        }
        status = luaE_resetthread(L, L.status)?
        return .Error(luaD_throw(L, status)) // jump back to 'resume'
    }
    lua_unlock(L)
    return .Ok(APIstatus(status))
}

/**
 * A new state, every block of which comes from allocator, its strings hashed with seed: its main thread, registry,
 * string table, and the metamethods' and reserved words' names. The memory limit (global_State.memlimit) starts at 0,
 * no limit.
 *
 * Takes a runtime.Allocator where upstream takes a lua_Alloc and its ud (README, Types).
 *
 * @param seed The strings' hash seed. Upstream's luaL_newstate makes one from addresses and the time
 *     (luai_makeseed); it's taken as given here.
 * @return The main thread, owned by the caller, who frees the state with lua_close; or null if there wasn't the
 *     memory, everything allocated so far freed.
 */
// Upstream: takes a lua_Alloc and its ud; a runtime.Allocator here
lua_newstate :: fn(allocator : runtime.Allocator, seed : u32) -> ptr[mut lua_State]? {
    /*
     * Upstream: (*f)(ud, NULL, LUA_TTHREAD, sizeof(global_State)); a runtime.Allocator's old size is 0 for a new block,
     * but the debug allocator takes upstream's type there (ltests.hsc, debug_allocfn)
     */
    tag : usize = if isdebugalloc(allocator) { LUA_TTHREAD } else { 0 }
    memory, error :: allocator.function(allocator.data, size_of(global_State), LUAI_ALIGN, null, tag)
    if error is_some {
        return null
    }
    if memory.count < size_of(global_State) {
        // Upstream: an addition; a block shorter than asked for is given back, as no memory
        if memory.count > 0 {
            allocator.function(allocator.data, 0, LUAI_ALIGN, cast[rawptr](memory.data), memory.count)
        }
        return null
    }
    // Upstream: an addition; a state on the debug allocator is counted on it, and counted out by close_state
    debug_opened(allocator)
    g := cast[ptr[mut global_State]](cast[rawptr](memory.data))
    L := &g.mainth.l
    L.tt = LUA_VTHREAD
    g.currentwhite = cast[lu_byte](bitmask(WHITE0BIT))
    L.marked = luaC_white(g)
    preinit_thread(L, g)
    g.allgc = obj2gco(L) // by now, only object is the main thread
    L.next = null
    incnny(L) // main thread is always non yieldable
    g.allocator = allocator // Upstream: g->frealloc = f; g->ud = ud
    g.memlimit = 0 // Upstream: an addition, no limit
    g.budget = LUA_NOBUDGET // Upstream: plan 9.5, no budget
    g.budgetbytes = 0 // Upstream: plan 9.5
    g.budgetmark = -1 // Upstream: plan 9.5, no mark
    g.hostdata = null // Upstream: an addition for lua_host
    g.allocfbytes = 0 // Upstream: an addition, nothing held through l_stateallocf yet
    g.warnf = null
    g.ud_warn = null
    g.writef = null // Upstream: none (lua_writestring)
    g.ud_write = null
    g.readf = null // Upstream: none (db_debug's stdin)
    g.ud_read = null
    g.packagef = lua_PackageFunctions.{} // Upstream: none (loadlib's fopen, luaL_loadfilex and getenv)
    g.ud_package = null
    g.openio = null // Upstream: none (linit's luaopen_io and luaopen_os)
    g.openos = null
    g.seed = seed
    g.gcstp = GCSTPGC // no GC while building state
    g.strt.size = 0
    g.strt.nuse = 0
    g.strt.hash = lua_view[Optional[ptr[mut TString]]](null, 0)
    setnilvalue(&g.l_registry)
    g.panic = null
    g.gcstate = GCSpause
    g.gckind = KGC_INC
    g.gcstopem = 0
    g.gcemergency = 0
    g.finobj = null
    g.tobefnz = null
    g.fixedgc = null
    g.firstold1 = null
    g.survival = null
    g.old1 = null
    g.reallyold = null
    g.finobjsur = null
    g.finobjold1 = null
    g.finobjrold = null
    g.sweepgc = null
    g.gray = null
    g.grayagain = null
    g.weak = null
    g.ephemeron = null
    g.allweak = null
    g.twups = null
    g.GCtotalbytes = cast[l_mem](size_of(global_State))
    g.GCmarked = 0
    g.GCdebt = 0
    setivalue(&g.nilvalue, 0) // to signal that state is not yet built
    setgcparam(g, LUA_GCPPAUSE, LUAI_GCPAUSE)
    setgcparam(g, LUA_GCPSTEPMUL, LUAI_GCMUL)
    setgcparam(g, LUA_GCPSTEPSIZE, cast[u32](LUAI_GCSTEPSIZE))
    setgcparam(g, LUA_GCPMINORMUL, LUAI_GENMINORMUL)
    setgcparam(g, LUA_GCPMINORMAJOR, LUAI_MINORMAJOR)
    setgcparam(g, LUA_GCPMAJORMINOR, LUAI_MAJORMINOR)
    for i in 0..<LUA_NUMTYPES {
        g.mt[i] = null
    }
    if luaD_rawrunprotected(L, f_luaopen, null) != LUA_OK {
        // memory allocation error: free partial state
        close_state_unprotected(L)
        return null
    }
    return L
}

/**
 * Frees state L, of any of its threads, and everything in it (close_state). L and every thread of the state are
 * invalid afterwards.
 *
 * Upstream: returns nothing, as upstream, since nothing can raise outside a protected call (luaD_throw ends the
 * program there).
 */
lua_close :: fn(L : ptr[mut lua_State]) {
    lua_lock(L)
    main := mainthread(G(L)) // only the main thread can be closed
    close_state_unprotected(main)
}

/** Passes warning msg to the state's warning function, if it has one; tocont says whether more of it follows. */
luaE_warning :: fn(L : ptr[mut lua_State], msg : string, tocont : i32) {
    wf := G(L).warnf or_return void
    wf(G(L).ud_warn, msg, tocont)
}

/*
 ** Generate a warning from an error message
 */

/**
 * Warns "error in <where> (<msg>)", msg being the error object on L's top up to its first '\0', or a note when it
 * isn't a string.
 */
luaE_warnerror :: fn(L : ptr[mut lua_State], where : string) {
    errobj := s2v(L, L.top.p - 1) // error object
    // Upstream: svalue(errobj), a C string, so the message ends at its first '\0'
    msg := if ttisstring(errobj) {
        cstr_string(string_bytes(getstring(tsvalue(errobj))))
    }
    else {
        "error object is not a string"
    }
    // produce warning "error in %s (%s)" (where, msg)
    luaE_warning(L, "error in ", 1)
    luaE_warning(L, where, 1)
    luaE_warning(L, " (", 1)
    luaE_warning(L, msg, 1)
    luaE_warning(L, ")", 0)
}
