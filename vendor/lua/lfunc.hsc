package lua

/*
 * lfunc.c from Lua 5.5.1, with lfunc.h, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Auxiliary functions to manipulate prototypes and closures
 */

/** Whether all of lfunc.c is ported. */
LFUNC_PORTED :: true

/** The bytes a C closure with n upvalues takes: its header, then n TValues (cclosure_upvalue's room). */
sizeCclosure :: fn(n : i32) -> usize {
    return header_size(size_of(CClosure), align_of(TValue)) + size_of(TValue) * cast[usize](cast[u32](n))
}

/** The bytes a Lua closure with n upvalues takes: its header, then n upvalue pointers (lclosure_upvals' room). */
sizeLclosure :: fn(n : i32) -> usize {
    return header_size(size_of(LClosure), align_of(Optional[ptr[mut UpVal]]))
        + size_of(Optional[ptr[mut UpVal]]) * cast[usize](cast[u32](n))
}

/* test whether thread is in 'twups' list */

/**
 * Whether thread L is in its global state's list of threads with open upvalues: a thread out of it points to itself.
 */
isintwups :: fn(L : ptr[lua_State]) -> bool {
    return bit_cast[rawptr](L.twups) != cast[rawptr](L)
}

/*
 * maximum number of upvalues in a closure (both C and Lua). (Value
 * must fit in a VM register.)
 */
MAXUPVAL :: 255

/** Whether upvalue up is open: its value is in a thread's stack, not in up itself. */
upisopen :: fn(up : ptr[UpVal]) -> bool {
    return bit_cast[rawptr](up.v.p) != cast[rawptr](&up.u.value)
}

/**
 * The stack slot open upvalue up's value is in.
 *
 * Upstream: v.p cast to a StkId, the slot's address; the slot's index here, kept in u.open.level since newupval, so
 * the open list is ordered by index and v.p is only how the VM reads the value. When the stack moves,
 * luaD_reallocstack must set every open upvalue's v.p again: s2v(L, uplevel(up)).
 */
uplevel :: fn(up : ptr[UpVal]) -> StkId {
    lua_assert(upisopen(up))
    return up.u.open.level
}

/*
 * maximum number of misses before giving up the cache of closures
 * in prototypes
 */
MAXMISS :: 10

/* special status to close upvalues preserving the top of the stack */
CLOSEKTOP :: LUA_ERRERR + 1

/**
 * A new C closure with room for nupvals upvalues, its upvalues and function not set yet.
 *
 * @param nupvals From 0 to MAXUPVAL.
 * @return Raises a memory error.
 */
luaF_newCclosure :: fn(L : ptr[mut lua_State], nupvals : i32) -> Result[ptr[mut CClosure], Thrown] {
    o := luaC_newobj(L, LUA_VCCL, sizeCclosure(nupvals))?
    c := gco2ccl(o)
    c.nupvalues = cast[lu_byte](nupvals)
    return .Ok(c)
}

/**
 * A new Lua closure with no prototype and nupvals upvalues, all null.
 *
 * @param nupvals From 0 to MAXUPVAL.
 * @return Raises a memory error.
 */
luaF_newLclosure :: fn(L : ptr[mut lua_State], nupvals : i32) -> Result[ptr[mut LClosure], Thrown] {
    o := luaC_newobj(L, LUA_VLCL, sizeLclosure(nupvals), zeroed = false)?
    c := gco2lcl(o)
    c.p = null
    c.nupvalues = cast[lu_byte](nupvals)
    upvals := lclosure_upvals(c)
    for i in 0..<upvals.count #reverse {
        upvals[i] = null
    }
    return .Ok(c)
}

/*
 ** fill a closure with new closed upvalues
 */

/**
 * Gives each of cl's upvalues a new closed upvalue holding nil.
 *
 * @return Raises a memory error, leaving the upvalues made so far in cl.
 */
luaF_initupvals :: fn(L : ptr[mut lua_State], cl : ptr[mut LClosure]) -> Result[void, Thrown] {
    upvals := lclosure_upvals(cl)
    for i in 0..<upvals.count {
        o := luaC_newobj(L, LUA_VUPVAL, size_of(UpVal), zeroed = false)?
        uv := gco2upv(o)
        uv.v.p = &uv.u.value // make it closed
        setnilvalue(&uv.u.value)
        upvals[i] = uv
        luaC_objbarrier(L, obj2gco(cl), obj2gco(uv))
    }
    return .Ok
}

/*
 ** Create a new upvalue at the given level, and link it to the list of
 ** open upvalues of 'L' after entry 'prev'.
 */

/**
 * A new open upvalue for stack slot level, linked into L's open list where prev points (L.openupval or an upvalue's
 * u.open.next), and L into its global state's twups list if it isn't there yet.
 *
 * @return Raises a memory error, leaving the list as it was.
 */
newupval :: fn(
    L : ptr[mut lua_State],
    level : StkId,
    prev #escaping : ptr[mut Optional[ptr[mut UpVal]]]
) -> Result[ptr[mut UpVal], Thrown] {
    o := luaC_newobj(L, LUA_VUPVAL, size_of(UpVal), zeroed = false)?
    uv := gco2upv(o)
    next := prev^
    uv.v.p = s2v(L, level) // current value lives in the stack
    uv.u.open.level = level
    uv.u.open.next = next // link it to list of open upvalues
    uv.u.open.previous = prev
    if next is_some {
        bit_cast[ptr[mut UpVal]](next).u.open.previous = &uv.u.open.next
    }
    prev^ = uv
    if !isintwups(L) {
        // thread not in list of threads with upvalues?
        g := G(L)
        L.twups = g.twups // link it to the list
        g.twups = cast[ptr[mut lua_State]](onheap(L))
    }
    return .Ok(uv)
}

/*
 ** Find and reuse, or create if it does not exist, an upvalue
 ** at the given level.
 */

/**
 * L's open upvalue for stack slot level: the one there, or a new one. L's open list is ordered by level, highest
 * first.
 *
 * @param level A live slot of L's stack, below L.top (a local of a running Lua function); the upvalue points at it
 *     until luaF_closeupval closes it.
 * @return The upvalue, owned by the collector; raises a memory error when a new one can't be made.
 */
luaF_findupval :: fn(L : ptr[mut lua_State], level : StkId) -> Result[ptr[mut UpVal], Thrown] {
    pp : ptr[mut Optional[ptr[mut UpVal]]] = &onheap(L).openupval
    lua_assert(isintwups(L) || L.openupval is_none)
    loop {
        // search for it
        p := pp^ or_break
        if uplevel(p) < level {
            break
        }
        lua_assert(!isdead(G(L), obj2gco(p)))
        if uplevel(p) == level {
            // corresponding upvalue?
            return .Ok(p) // return it
        }
        pp = &p.u.open.next
    }
    // not found: create a new upvalue after 'pp'
    return newupval(L, level, pp)
}

/*
 ** Call closing method for object 'obj' with error object 'err'. The
 ** boolean 'yy' controls whether the call is yieldable.
 ** (This function assumes EXTRA_STACK.)
 */

/**
 * Calls obj's __close with obj, and err after it when there's one, pushed at L.top. The caller makes sure of the room:
 * the three slots from L.top must be inside the stack, which EXTRA_STACK past stack_last gives (nothing here grows the
 * stack before the pushes).
 *
 * @param err The error being closed for, or null when the block ended normally.
 * @param yy Nonzero when the call may yield.
 * @return Raises what the call raises.
 */
callclosemethod :: fn(
    L : ptr[mut lua_State],
    obj : ptr[mut TValue],
    err : ptr[mut TValue]?,
    yy : i32
) -> Result[void, Thrown] {
    top := L.top.p
    func := top
    tm := luaT_gettmbyobj(L, obj, .TM_CLOSE)
    if notm(tm) {
        /*
         * Upstream: from upstream 8ce98dd536 (after 5.5.1): a metatable that lost its __close gives the absent key,
         * LUA_VEMPTY, which setobj mustn't copy onto the stack
         */
        tm = &G(L).nilvalue // (will raise a call error later)
    }
    setobj2s(L, top, tm) // prepare to call metamethod...
    top += 1
    setobj2s(L, top, obj) // with 'self' as the 1st argument
    top += 1
    if err is_some {
        // if there was an error...
        setobj2s(L, top, bit_cast[ptr[mut TValue]](err)) // then error object will be 2nd argument
        top += 1
    }
    L.top.p = top // add function and arguments
    if yy != 0 {
        luaD_call(L, func, 0)?
    }
    else {
        luaD_callnoyield(L, func, 0)?
    }
    return .Ok
}

/*
 ** Check whether object at given level has a close metamethod and raise
 ** an error if not.
 */

/**
 * Raises an error naming the variable at stack slot level (or "?") unless its value has a __close.
 *
 * @return Raises that error, or a memory error.
 */
checkclosemth :: fn(L : ptr[mut lua_State], level : StkId) -> Result[void, Thrown] {
    tm := luaT_gettmbyobj(L, s2v(L, level), .TM_CLOSE)
    // Upstream: from upstream 8ce98dd536 (after 5.5.1): notm rather than ttisnil (the same test)
    if notm(tm) {
        // no metamethod?
        ci := bit_cast[ptr[mut CallInfo]](L.ci)
        idx := cast[i32](level - ci.func.p) // variable index
        vname := luaG_findlocal(L, ci, idx, null) or_else "?"
        return .Error(luaG_runerror(L, "variable '%s' got a non-closable value", vname))
    }
    return .Ok
}

/*
 ** Prepare and call a closing method.
 ** If status is CLOSEKTOP, the call to the closing method will be pushed
 ** at the top of the stack. Otherwise, values can be pushed right after
 ** the 'level' of the upvalue being closed, as everything after that
 ** won't be used again.
 */

/**
 * Calls the __close of the variable at stack slot level. With LUA_OK, the call goes at level + 1, top moved there;
 * with CLOSEKTOP, at top as it is; with an error status, the error object goes at level + 1 as the second argument.
 *
 * @return Raises what the call raises.
 */
prepcallclosemth :: fn(L : ptr[mut lua_State], level : StkId, status : TStatus, yy : i32) -> Result[void, Thrown] {
    uv := s2v(L, level) // value being closed
    errobj : ptr[mut TValue]? = null
    // Upstream: a switch, LUA_OK falling through to CLOSEKTOP; a switch here takes no plain names (constants) as cases
    if status == LUA_OK {
        L.top.p = level + 1 // call will be at this level
        errobj = null // no error object
    }
    else if status == CLOSEKTOP {
        // don't need to change top
        errobj = null // no error object
    }
    else {
        // 'luaD_seterrorobj' will set top to level + 2
        errobj = s2v(L, level + 1) // error object goes after 'uv'
        luaD_seterrorobj(L, status, level + 1) // set error object
    }
    callclosemethod(L, uv, errobj, yy)?
    return .Ok
}

/* Maximum value for deltas in 'tbclist' */
MAXDELTA : StkId : 0xFFFF // USHRT_MAX

/**
 * Stack slot o's tbclist view, which holds its distance to the to-be-closed variable below it (upstream reads
 * o->tbclist straight). Ends the program for a slot past the stack's end, as s2v.
 */
s2tbc :: fn(L : ptr[mut lua_State], o : StkId) -> ptr[mut StackValue_tbclist] {
    if cast[usize](o) >= L.stack.count {
        // Bounds: upstream's checks before each push keep every level inside the stack
        stack_overrun()
    }
    return &L.stack[o].tbclist
}

/*
 ** Insert a variable in the list of to-be-closed variables.
 */

/**
 * Adds the variable at stack slot level, above every one in the list, to L's to-be-closed list; false and nil need
 * no closing and aren't added. Gaps over MAXDELTA get dummy nodes (delta 0) every MAXDELTA slots.
 *
 * @return Raises an error when the value has no __close, or when level isn't above the list's head (a binary chunk's
 *     TBC out of order).
 */
luaF_newtbcupval :: fn(L : ptr[mut lua_State], level : StkId) -> Result[void, Thrown] {
    if level <= L.tbclist.p {
        /*
         * Upstream: lua_assert(level > L->tbclist.p); the parser's code marks each variable above the ones still
         * open, and lua_toclose's api_check keeps the API's in order, but a binary chunk's TBC may name any register
         * (lverify.hsc doesn't follow the flow), and a level at or below the list's head would link a negative delta
         * (or a dummy node at the head)
         */
        return .Error(luaG_runerror(L, "to-be-closed variable out of order"))
    }
    if l_isfalse(s2v(L, level)) {
        return .Ok // false doesn't need to be closed
    }
    checkclosemth(L, level)? // value must have a close method
    loop {
        L.tbclist.p += MAXDELTA // create a dummy node at maximum delta
        s2tbc(L, L.tbclist.p).delta = 0
    }
    while level - L.tbclist.p > MAXDELTA
    s2tbc(L, level).delta = cast[u16](level - L.tbclist.p)
    L.tbclist.p = level
    return .Ok
}

/** Takes open upvalue uv out of its thread's open list. */
luaF_unlinkupval :: fn(uv : ptr[mut UpVal]) {
    lua_assert(upisopen(uv))
    bit_cast[ptr[mut Optional[ptr[mut UpVal]]]](uv.u.open.previous)^ = uv.u.open.next
    if uv.u.open.next is_some {
        bit_cast[ptr[mut UpVal]](uv.u.open.next).u.open.previous = uv.u.open.previous
    }
}

/*
 ** Close all upvalues up to the given stack level.
 */

/**
 * Closes L's open upvalues at stack slots level and above: each takes its value into itself, leaving the list.
 *
 * @param level A stack slot; any value, those of no open upvalue at or above it closing nothing. Every open upvalue
 *     closed is below L.top in the parser's code, so the caller closes before it lowers top past them.
 */
luaF_closeupval :: fn(L : ptr[mut lua_State], level : StkId) {
    loop {
        uv := L.openupval or_break
        if uplevel(uv) < level {
            break
        }
        slot := &uv.u.value // new position for value
        /*
         * Upstream: lua_assert(uplevel(uv) < L->top.p); a binary chunk's TAILCALL may close a captured register
         * above the top its call set, a slot of the stack whose value the collector keeps valid (it clears the
         * slots above top), so the value moved is a value as any other
         */
        luaF_unlinkupval(uv) // remove upvalue from 'openupval' list
        setobj(L, slot, bit_cast[ptr[mut TValue]](uv.v.p)) // move value to upvalue slot
        uv.v.p = slot // now current value lives here
        if !iswhite(obj2gco(uv)) {
            // neither white nor dead?
            nw2black(obj2gco(uv)) // closed upvalues cannot be gray
            luaC_barrier(L, obj2gco(uv), slot)
        }
    }
}

/*
 ** Remove first element from the tbclist plus its dummy nodes.
 */

/** Takes the top variable off L's to-be-closed list, with the dummy nodes under it. */
poptbclist :: fn(L : ptr[mut lua_State]) {
    tbc := L.tbclist.p
    lua_assert(s2tbc(L, tbc).delta > 0) // first element cannot be dummy
    tbc -= cast[StkId](s2tbc(L, tbc).delta)
    loop {
        tbc -= MAXDELTA // remove dummy nodes
    }
    while tbc > 0 && s2tbc(L, tbc).delta == 0
    L.tbclist.p = tbc
}

/*
 ** Close all upvalues and to-be-closed variables up to the given stack
 ** level. Return restored 'level'.
 */

/**
 * Closes L's open upvalues and calls the __close of its to-be-closed variables, at stack slots level and above,
 * the highest first.
 *
 * @param status LUA_OK for a normal exit, CLOSEKTOP to keep top, or the error status being unwound (the error object
 * on the stack's top).
 * @param yy Nonzero when the __close calls may yield.
 * @return level, as restorestack gives it after the calls; raises what a call raises.
 */
luaF_close :: fn(L : ptr[mut lua_State], level : StkId, status : TStatus, yy : i32) -> Result[StkId, Thrown] {
    levelrel := savestack(L, level)
    luaF_closeupval(L, level) // first, close the upvalues
    restored := level
    loop {
        // traverse tbc's down to that level
        tbc := L.tbclist.p // get variable index
        poptbclist(L) // remove it from list
        prepcallclosemth(L, tbc, status, yy)? // close variable
        restored = restorestack(L, levelrel)
    }
    while L.tbclist.p >= restored
    return .Ok(restored)
}

/**
 * A new, empty prototype: no code, constants, nested prototypes, upvalues, locals or line information.
 *
 * @return Raises a memory error.
 */
luaF_newproto :: fn(L : ptr[mut lua_State]) -> Result[ptr[mut Proto], Thrown] {
    o := luaC_newobj(L, LUA_VPROTO, size_of(Proto))?
    f := gco2p(o)
    f.k = lua_view[TValue](null, 0)
    f.sizek = 0
    f.p = lua_view[Optional[ptr[mut Proto]]](null, 0)
    f.sizep = 0
    f.code = lua_view[Instruction](null, 0)
    f.sizecode = 0
    f.lineinfo = lua_view[ls_byte](null, 0)
    f.sizelineinfo = 0
    f.abslineinfo = lua_view[AbsLineInfo](null, 0)
    f.sizeabslineinfo = 0
    f.upvalues = lua_view[Upvaldesc](null, 0)
    f.sizeupvalues = 0
    f.numparams = 0
    f.flag = 0
    f.maxstacksize = 0
    f.locvars = lua_view[LocVar](null, 0)
    f.sizelocvars = 0
    f.linedefined = 0
    f.lastlinedefined = 0
    f.source = null
    return .Ok(f)
}

/**
 * The bytes prototype p holds: itself and its arrays, but not its code and line information when it's fixed
 * (PF_FIXED: those aren't the collector's).
 */
luaF_protosize :: fn(p : ptr[mut Proto]) -> lu_mem {
    sz : lu_mem = size_of(Proto)
        + cast[usize](cast[u32](p.sizep)) * size_of(Optional[ptr[mut Proto]])
        + cast[usize](cast[u32](p.sizek)) * size_of(TValue)
        + cast[usize](cast[u32](p.sizelocvars)) * size_of(LocVar)
        + cast[usize](cast[u32](p.sizeupvalues)) * size_of(Upvaldesc)
    if (p.flag & PF_FIXED) == 0 {
        sz += cast[usize](cast[u32](p.sizecode)) * size_of(Instruction)
        sz += cast[usize](cast[u32](p.sizelineinfo)) * size_of(lu_byte)
        sz += cast[usize](cast[u32](p.sizeabslineinfo)) * size_of(AbsLineInfo)
    }
    return sz
}

/** Frees prototype f and its arrays; not its code and line information when it's fixed (PF_FIXED). */
luaF_freeproto :: fn(L : ptr[mut lua_State], f : ptr[mut Proto]) {
    if (f.flag & PF_FIXED) == 0 {
        luaM_freearray(L, f.code)
        luaM_freearray(L, f.lineinfo)
        luaM_freearray(L, f.abslineinfo)
    }
    luaM_freearray(L, f.p)
    luaM_freearray(L, f.k)
    luaM_freearray(L, f.locvars)
    luaM_freearray(L, f.upvalues)
    luaM_free(L, f)
}

/*
 ** Look for n-th local variable at line 'line' in function 'func'.
 ** Returns NULL if not found.
 */

/**
 * The name of f's local_number-th local variable (from 1) active at instruction pc, counting those active there in
 * declaration order.
 *
 * @return The name, lasting as long as f; null when there aren't that many.
 */
luaF_getlocalname :: fn(f : ptr[Proto], local_number : i32, pc : i32) -> string? {
    n := local_number
    // Upstream: i < f->sizelocvars, which is the view's count
    for locvar in f.locvars {
        if locvar.startpc > pc {
            break
        }
        if pc < locvar.endpc {
            // is variable active?
            n -= 1
            if n == 0 {
                return getstring(bit_cast[ptr[mut TString]](locvar.varname))
            }
        }
    }
    return null // not found
}
