package lua

/*
 * ldebug.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Debug Interface
 */

/** Whether all of ldebug.c is ported. */
LDEBUG_PORTED :: true

// ldebug.h's constants
ABSLINEINFO :: -0x80
// ltests.h makes it 3, to give some bugs a chance
MAXIWTHABS : i32 : #run (if LUA_TESTS { 3 } else { 128 })

/** The index of the instruction before saved pc pc, in p's code: the one running (pcRel). */
// Upstream: pc and p->code are pointers; pc is an index into the code here, so p isn't needed
pcRel :: fn(pc : u32, p : ptr[Proto]) -> i32 {
    return cast[i32](pc) - 1
}

/** The Lua closure ci is running; ci must run a Lua function (ci_func). */
// Upstream: takes ci only; s2v needs L here
ci_func :: fn(L : ptr[mut lua_State], ci : ptr[CallInfo]) -> ptr[mut LClosure] {
    return clLvalue(s2v(L, ci.func.p))
}

/** Restarts L's count hook's countdown from its base count (resethookcount). */
resethookcount :: fn(L : ptr[mut lua_State]) {
    L.hookcount = L.basehookcount
}

/** Whether f is a Lua closure: not null, and not a C closure (LuaClosure). */
LuaClosure :: fn(f : ptr[mut Closure]?) -> bool {
    return f is_some && bit_cast[ptr[mut Closure]](f).c.tt == LUA_VLCL
}

/*
 * What getobjname and its helpers call a local variable and an upvalue. Upstream compares these by address; the port
 * compares them by text, which is the same, since nothing else they return says "local" or "upvalue"
 */
strlocal :: "local"
strupval :: "upvalue"

/**
 * The index of the instruction Lua function ci is running, in its proto's code.
 *
 * @param ci A Lua function's call (lua_assert).
 */
// Upstream: takes ci only; ci_func needs L here
currentpc :: fn(L : ptr[mut lua_State], ci : ptr[mut CallInfo]) -> i32 {
    lua_assert(isLua(ci))
    return pcRel(ci.u.l.savedpc, bit_cast[ptr[mut Proto]](ci_func(L, ci).p))
}

/*
 ** Get a "base line" to find the line corresponding to an instruction.
 ** Base lines are regularly placed at MAXIWTHABS intervals, so usually
 ** an integer division gets the right place. When the source file has
 ** large sequences of empty/comment lines, it may need extra entries,
 ** so the original estimate needs a correction.
 ** If the original estimate is -1, the initial 'if' ensures that the
 ** 'while' will run at least once.
 ** The assertion that the estimate is a lower bound for the correct base
 ** is valid as long as the debug info has been generated with the same
 ** value for MAXIWTHABS or smaller. (Previous releases use a little
 ** smaller value.)
 */
/**
 * A line at or before instruction pc's, to count on from.
 *
 * @param basepc Where the instruction the line is that of goes: -1 for the function's start, whose line is
 *     linedefined.
 * @return The line.
 */
getbaseline :: fn(f : ptr[Proto], pc : i32, basepc : ptr[mut i32]) -> i32 {
    if f.sizeabslineinfo == 0 || f.abslineinfo.count == 0 || pc < f.abslineinfo[0].pc {
        basepc^ = -1 // start from the beginning
        return f.linedefined
    }
    else {
        i := pc / MAXIWTHABS - 1 // get an estimate
        /*
         * Upstream: asserts the estimate is a lower bound of the correct base. Here an estimate that isn't (a chunk
         * made with a larger MAXIWTHABS, as the default build's loaded by the test build, or a hand-made one) starts
         * from the first entry instead, which abslineinfo[0].pc <= pc makes one.
         */
        if i >= f.sizeabslineinfo
            || cast[usize](i) >= f.abslineinfo.count
            || (i >= 0 && f.abslineinfo[cast[usize](i)].pc > pc) {
            i = -1
        }
        loop {
            next := i + 1
            if !(next < f.sizeabslineinfo) {
                break
            }
            if next < 0 || cast[usize](next) >= f.abslineinfo.count {
                break // Bounds: sizeabslineinfo is abslineinfo's count, and i is at least -1
            }
            if !(pc >= f.abslineinfo[cast[usize](next)].pc) {
                break
            }
            i += 1 // low estimate; adjust it
        }
        if i < 0 || cast[usize](i) >= f.abslineinfo.count {
            abort_state("getbaseline: no base line") // Bounds: abslineinfo[0].pc <= pc makes i at least 0
        }
        basepc^ = f.abslineinfo[cast[usize](i)].pc
        return f.abslineinfo[cast[usize](i)].line
    }
}

/*
 ** Get the line corresponding to instruction 'pc' in function 'f';
 ** first gets a base line and from there does the increments until
 ** the desired instruction.
 */
/**
 * The source line of instruction pc of f.
 *
 * @param pc An index into f's code.
 * @return The line; -1 when f has no debug information (it was stripped).
 */
luaG_getfuncline :: fn(f : ptr[Proto], pc : i32) -> i32 {
    if f.lineinfo.count == 0 {
        // no debug information?
        return -1
    }
    else {
        basepc : i32
        baseline := getbaseline(f, pc, &basepc)
        loop {
            // walk until given instruction
            if !(basepc < pc) {
                break
            }
            basepc += 1
            if basepc < 0 || cast[usize](basepc) >= f.lineinfo.count {
                abort_state("luaG_getfuncline: pc past the line information") // Bounds: pc is in the code
            }
            lua_assert(f.lineinfo[cast[usize](basepc)] != ABSLINEINFO)
            baseline += cast[i32](f.lineinfo[cast[usize](basepc)]) // correct line
        }
        return baseline
    }
}

/** The source line Lua function ci is running; -1 without debug information. */
// Upstream: takes ci only; ci_func needs L here
getcurrentline :: fn(L : ptr[mut lua_State], ci : ptr[mut CallInfo]) -> i32 {
    return luaG_getfuncline(bit_cast[ptr[mut Proto]](ci_func(L, ci).p), currentpc(L, ci))
}

/*
 ** Set 'trap' for all active Lua frames.
 ** This function can be called during a signal, under "reasonable"
 ** assumptions. A new 'ci' is completely linked in the list before it
 ** becomes part of the "active" list, and we assume that pointers are
 ** atomic; see comment in next function.
 ** (A compiler doing interprocedural optimizations could, theoretically,
 ** reorder memory writes in such a way that the list could be
 ** temporarily broken while inserting a new element. We simply assume it
 ** has no good reasons to do that.)
 */
/** Sets trap in every Lua call from ci down the list (previous) to the base, so luaV_execute checks for hooks. */
settraps :: fn(ci_ : ptr[mut CallInfo]?) {
    ci := ci_
    loop {
        c := ci or_break
        if isLua(c) {
            c.u.l.trap = 1
        }
        ci = c.previous
    }
}

/*
 ** This function can be called during a signal, under "reasonable"
 ** assumptions.
 ** Fields 'basehookcount' and 'hookcount' (set by 'resethookcount')
 ** are for debug only, and it is no problem if they get arbitrary
 ** values (causes at most one wrong hook call). 'hookmask' is an atomic
 ** value. We assume that pointers are atomic too (e.g., gcc ensures that
 ** for all platforms where it runs). Moreover, 'hook' is always checked
 ** before being called (see 'luaD_hook').
 */
/**
 * Sets L's hook: func, called on the events mask has (LUA_MASKCALL, LUA_MASKRET, LUA_MASKLINE, LUA_MASKCOUNT), the
 * count event every count instructions.
 *
 * @param func_ The hook; null, like a mask of 0, turns hooks off (both are then cleared).
 * @param mask_ The events, as a byte: bits past the eighth are dropped, as upstream's cast_byte.
 * @param count Instructions between count events; meaningful only with LUA_MASKCOUNT.
 */
lua_sethook :: fn(L : ptr[mut lua_State], func_ : lua_Hook?, mask_ : i32, count : i32) {
    func := func_
    mask := mask_
    if func is_none || mask == 0 {
        // turn off hooks?
        mask = 0
        func = null
    }
    L.hook = func
    L.basehookcount = count
    resethookcount(L)
    L.hookmask = cast[i32](cast[u8](mask & 0xFF)) // Upstream: cast_byte
    if mask != 0 {
        settraps(L.ci) // to trace inside 'luaV_execute'
    }
}

/** L's hook; null when none is set. */
lua_gethook :: fn(L : ptr[mut lua_State]) -> lua_Hook? {
    return L.hook
}

/** L's hook's events (LUA_MASKCALL and the rest); 0 when no hook is set. */
lua_gethookmask :: fn(L : ptr[mut lua_State]) -> i32 {
    return L.hookmask
}

/** The count lua_sethook was last given: instructions between count events. */
lua_gethookcount :: fn(L : ptr[mut lua_State]) -> i32 {
    return L.basehookcount
}

/**
 * Finds the call level levels below the running one (0 the running function, 1 its caller) and keeps it in ar.i_ci,
 * and L in ar.i_L, for lua_getinfo, lua_getlocal and lua_setlocal, which may be given another thread.
 *
 * @return 1 if there's such a level; 0 if level is negative or deeper than the stack of calls (ar untouched).
 */
lua_getstack :: fn(L : ptr[mut lua_State], level_ : i32, ar : ptr[mut lua_Debug]) -> i32 {
    status : i32
    level := level_
    if level < 0 {
        return 0 // invalid (negative) level
    }
    lua_lock(L)
    ci := L.ci
    loop {
        if !(level > 0 && ci != &L.base_ci) {
            break
        }
        level -= 1
        ci = bit_cast[ptr[mut CallInfo]](ci).previous
    }
    if level == 0 && ci != &L.base_ci {
        // level found?
        status = 1
        ar.i_ci = ci
        ar.i_L = cast[ptr[mut lua_State]](onheap(L)) // Upstream: none; ci's slots are indexes into L's stack
    }
    else {
        status = 0 // no such level
    }
    lua_unlock(L)
    return status
}

/**
 * Upvalue uv's name in p, for messages.
 *
 * @param uv An index into p's upvalues (lua_assert; ends the program past them).
 * @return The name, lasting as long as p; "?" when p has no debug information.
 */
upvalname :: fn(p : ptr[Proto], uv : i32) -> string {
    lua_assert(uv < p.sizeupvalues) // Upstream: check_exp
    if uv < 0 || cast[usize](uv) >= p.upvalues.count {
        abort_state("upvalname: no such upvalue") // Bounds: sizeupvalues is upvalues' count
    }
    s := p.upvalues[cast[usize](uv)].name or_else {
        return "?"
    }
    return getstring(s)
}

/**
 * Finds vararg n of Lua call ci, when its function keeps its extra arguments below its frame (PF_VAHID).
 *
 * @param n The vararg's number, negative: -1 the first.
 * @param pos Where its slot goes, when found.
 * @return "(vararg)" if there's such a vararg; null otherwise.
 */
// Upstream: takes ci only; s2v needs L here
findvararg :: fn(L : ptr[mut lua_State], ci : ptr[mut CallInfo], n : i32, pos : ptr[mut StkId]?) -> string? {
    if (bit_cast[ptr[mut Proto]](clLvalue(s2v(L, ci.func.p)).p).flag & PF_VAHID) != 0 {
        nextra := ci.u.l.nextraargs
        if n >= -nextra {
            // 'n' is negative
            if pos is_some {
                // Upstream: writes *pos unconditionally; its callers always give a pos with a negative n
                bit_cast[ptr[mut StkId]](pos)^ = cast[StkId](cast[i32](ci.func.p) - nextra - (n + 1))
            }
            return "(vararg)" // generic name for any vararg
        }
    }
    return null // no such vararg
}

/**
 * The name of local n of call ci, and its stack slot: a named local of a Lua function active there, "(temporary)" or
 * "(C temporary)" for another slot in ci's frame, "(vararg)" for an extra argument.
 *
 * @param n The local's number: from 1 the locals and slots, from -1 the varargs.
 * @param pos Where the slot goes, when found; null when the slot isn't wanted.
 * @return The name, lasting as long as ci's function; null when there's no such local.
 */
luaG_findlocal :: fn(L : ptr[mut lua_State], ci : ptr[mut CallInfo], n : i32, pos : ptr[mut StkId]?) -> string? {
    base := ci.func.p + 1
    name : string? = null
    if isLua(ci) {
        if n < 0 {
            // access to vararg values?
            return findvararg(L, ci, n, pos)
        }
        else {
            name = luaF_getlocalname(bit_cast[ptr[mut Proto]](ci_func(L, ci).p), n, currentpc(L, ci))
        }
    }
    if name is_none {
        // no 'standard' name?
        limit := if L.ci == ci { L.top.p } else { bit_cast[ptr[mut CallInfo]](ci.next).func.p }
        if cast[i64](limit) - cast[i64](base) >= cast[i64](n) && n > 0 {
            /*
             * is 'n' inside 'ci' stack?
             * generic name for any valid slot
             */
            name = if isLua(ci) { "(temporary)" } else { "(C temporary)" }
        }
        else {
            return null // no name
        }
    }
    if pos is_some {
        bit_cast[ptr[mut StkId]](pos)^ = cast[StkId](cast[i32](base) + (n - 1))
    }
    return name
}

/**
 * The thread whose stack ar's call (ar.i_ci) indexes: ar.i_L, which lua_getstack and luaD_hook set, or L for an ar
 * neither filled.
 *
 * Upstream: none; i_ci is a pointer there, reaching its slots in whatever thread it's in, so lua_getinfo(L, "f", ar)
 * with ar from lua_getstack(L1, ...) (luaL_traceback's pushglobalfuncname) reads L1's stack. Here a CallInfo holds
 * indexes, so they're read in the thread ar remembers.
 */
arthread :: fn(L : ptr[mut lua_State], ar : ptr[lua_Debug]) -> ptr[mut lua_State] {
    return ar.i_L or_else L
}

/**
 * Whether slot n of C call ci, in L1, is one of the values its running call or return hook transfers (lua_getinfo's
 * 'r': ftransfer up to ftransfer + ntransfer - 1, counted from 1 at its first argument as lua_getlocal counts), which
 * lua_getlocal may read. False for a ci with no hook running, so outside a hook a C function's slots are never read.
 */
ctransfers :: fn(L1 : ptr[mut lua_State], ci : ptr[mut CallInfo], n : i32) -> bool {
    if (ci.callstatus & CIST_HOOKED) == 0 {
        return false
    }
    first := L1.transferinfo.ftransfer
    return n >= first && n < first + L1.transferinfo.ntransfer
}

/**
 * Pushes local n of the call ar describes (lua_getstack, perhaps of another thread), and gives its name; or, with no
 * ar, gives the name of parameter n of the Lua function on the top of the stack, pushing nothing. A Lua function's
 * slots are read: its named locals, its "(temporary)" slots and its "(vararg)" extra arguments. A C function's slots
 * ("(C temporary)") are read only in its own call or return hook, and only those it transfers (lua_getinfo's 'r':
 * its arguments, its results); otherwise this acts for them as for a local that doesn't exist.
 *
 * @param ar The call; null for the function on the top.
 * @param n The local's number, as luaG_findlocal's.
 * @return The name; null (nothing pushed) when there's no such local, it's a C function's slot outside what its hook
 *     transfers, or (with no ar) the top isn't a Lua function.
 */
lua_getlocal :: fn(L : ptr[mut lua_State], ar : ptr[lua_Debug]?, n : i32) -> string? {
    lua_lock(L)
    name : string? = null
    if ar is_none {
        // information about non-active function?
        if !isLfunction(s2v(L, L.top.p - 1)) {
            // not a Lua function?
            name = null
        }
        else {
            // consider live variables at function start (parameters)
            name = luaF_getlocalname(bit_cast[ptr[mut Proto]](clLvalue(s2v(L, L.top.p - 1)).p), n, 0)
        }
    }
    else {
        // active function; get information through 'ar'
        pos : StkId = 0 // to avoid warnings
        ard := bit_cast[ptr[lua_Debug]](ar)
        L1 := arthread(L, ard) // Upstream: L; ci's slots are in its own thread (arthread)
        ci := bit_cast[ptr[mut CallInfo]](ard.i_ci)
        /*
         * Upstream: an addition (memory safety), as lua_setlocal's. A C function's slots hold what it keeps private:
         * a buffer's box, whose __gc frees the block the function is still writing (a gsub replacement function
         * calling debug.getlocal(2, i) and the box's __gc), the tables and userdata a library keeps its state in.
         * Upstream reads any slot; here a C frame's are read only in its own call or return hook, and only the values
         * it transfers (getinfo's ftransfer and ntransfer): its arguments before it runs, its results after.
         */
        if isLua(ci) || ctransfers(L1, ci, n) {
            name = luaG_findlocal(L1, ci, n, &pos)
        }
        if name is_some {
            setobj2s(L, L.top.p, s2v(L1, pos)) // Upstream: setobjs2s; two stacks
            api_incr_top(L)
        }
    }
    lua_unlock(L)
    return name
}

/**
 * Pops the value on the top of the stack into local n of the call ar describes (lua_getstack, perhaps of another
 * thread, or a hook's ar). Only a Lua function's slots are written: its named locals, its "(temporary)" slots and its
 * "(vararg)" extra arguments. A C function's slots ("(C temporary)", which lua_getlocal reads only in the C function's
 * call or return hook) are never written: for them this acts as for a local that doesn't exist.
 *
 * @param ar The call, as lua_getstack or a hook filled it; not null.
 * @param n The local's number, as luaG_findlocal's.
 * @return The local's name; null when there's no such local or ar's call is a C function's, and then nothing is
 *     popped (the caller pops the value, as upstream's db_setlocal does).
 */
lua_setlocal :: fn(L : ptr[mut lua_State], ar : ptr[lua_Debug], n : i32) -> string? {
    lua_lock(L)
    pos : StkId = 0 // to avoid warnings
    L1 := arthread(L, ar) // Upstream: L; ci's slots are in its own thread (arthread)
    ci := bit_cast[ptr[mut CallInfo]](ar.i_ci)
    name : string? = null
    /*
     * Upstream: an addition (memory safety). A C function holds pointers into the values in its slots
     * (lua_tolstring's string a view of which str_gsub keeps reading) and trusts each slot's type after checking it
     * once; a write there from outside (a gsub replacement function calling debug.setlocal(2, 1, "x"), then
     * collecting) leaves it reading freed memory or a value of another type. Upstream writes the slot; here a C frame
     * has no settable locals.
     */
    if isLua(ci) {
        name = luaG_findlocal(L1, ci, n, &pos)
    }
    if name is_some {
        // Upstream: lapi.h's api_checkpop(L, 1)
        api_check(
            L,
            1 < cast[i64](L.top.p) - cast[i64](bit_cast[ptr[mut CallInfo]](L.ci).func.p) && L.tbclist.p < L.top.p - 1,
            "not enough free elements in the stack"
        )
        setobj2s(L1, pos, s2v(L, L.top.p - 1)) // Upstream: setobjs2s; two stacks
        L.top.p -= 1 // pop value
    }
    lua_unlock(L)
    return name
}

/** Fills ar's 'S' fields (source, srclen, short_src, linedefined, lastlinedefined, what) for closure cl, or a C one. */
funcinfo :: fn(ar : ptr[mut lua_Debug], cl : ptr[mut Closure]?) {
    if !LuaClosure(cl) {
        ar.source = "=[C]"
        ar.srclen = 4 // Upstream: LL("=[C]")
        ar.linedefined = -1
        ar.lastlinedefined = -1
        ar.what = "C"
    }
    else {
        p := bit_cast[ptr[mut Proto]](bit_cast[ptr[mut Closure]](cl).l.p)
        if p.source is_some {
            ar.source = bytes_string(getlstr(bit_cast[ptr[mut TString]](p.source), &ar.srclen))
        }
        else {
            ar.source = "=?"
            ar.srclen = 2 // Upstream: LL("=?")
        }
        ar.linedefined = p.linedefined
        ar.lastlinedefined = p.lastlinedefined
        ar.what = if ar.linedefined == 0 { "main" } else { "Lua" }
    }
    luaO_chunkid(ar.short_src, ar.source, ar.srclen)
}

/**
 * The line of instruction pc of p, from currentline, the line of the instruction before it.
 *
 * @param pc An index into p's code, which has debug information.
 */
nextline :: fn(p : ptr[Proto], currentline : i32, pc : i32) -> i32 {
    if pc < 0 || cast[usize](pc) >= p.lineinfo.count {
        abort_state("nextline: pc past the line information") // Bounds: pc is below sizelineinfo, the count
    }
    if p.lineinfo[cast[usize](pc)] != ABSLINEINFO {
        return currentline + cast[i32](p.lineinfo[cast[usize](pc)])
    }
    else {
        return luaG_getfuncline(p, pc)
    }
}

/**
 * Pushes the lines of f that have code, as a table with true at each (lua_getinfo's 'L'): nil for a C function (or
 * none), an empty table for a Lua function without debug information.
 *
 * @return Raises a memory error.
 */
collectvalidlines :: fn(L : ptr[mut lua_State], f : ptr[mut Closure]?) -> Result[void, Thrown] {
    if !LuaClosure(f) {
        setnilvalue2s(L, L.top.p)
        api_incr_top(L)
    }
    else {
        p := bit_cast[ptr[mut Proto]](bit_cast[ptr[mut Closure]](f).l.p)
        currentline := p.linedefined
        t := luaH_new(L)? // new table to store active lines
        sethvalue2s(L, L.top.p, t) // push it on stack
        api_incr_top(L)
        if p.lineinfo.count != 0 {
            // proto with debug information?
            i : i32
            v : TValue
            setbtvalue(&v) // boolean 'true' to be the value of all indices
            if !isvararg(p) {
                // regular function?
                i = 0 // consider all instructions
            }
            else {
                // vararg function
                lua_assert(p.code.count > 0 && GET_OPCODE(p.code[0]) == .OP_VARARGPREP)
                currentline = nextline(p, currentline, 0)
                i = 1 // skip first instruction (OP_VARARGPREP)
            }
            loop {
                if !(i < p.sizelineinfo) {
                    break
                }
                // for each instruction
                currentline = nextline(p, currentline, i) // get its line
                luaH_setint(L, t, cast[lua_Integer](currentline), &v)? // table[line] = true
                i += 1
            }
        }
    }
    return .Ok
}

/**
 * A name for the function call ci runs, from how its caller called it (funcnamefromcall), with what it is through
 * name.
 *
 * @param ci The call; null (as for lua_getinfo's '>') gives no name.
 * @return What the name is ("global", "method"...); null when there's none, as for a tail call.
 */
getfuncname :: fn(L : ptr[mut lua_State], ci : ptr[mut CallInfo]?, name : ptr[mut string]) -> string? {
    // calling function is a known function?
    if ci is_some && (bit_cast[ptr[mut CallInfo]](ci).callstatus & CIST_TAIL) == 0 {
        return funcnamefromcall(L, bit_cast[ptr[mut CallInfo]](bit_cast[ptr[mut CallInfo]](ci).previous), name)
    }
    else {
        return null // no way to find a name
    }
}

/**
 * Fills ar's fields for each option in what (lua_getinfo's, but 'f' and 'L', which lua_getinfo does).
 *
 * @param what The options; its first '\0' ends it, as upstream's C string.
 * @param f The function; null for one that isn't a closure (a light C function).
 * @param ci Its call; null when it isn't running ('>').
 * @return 1, or 0 if an option is unknown (the others are still filled).
 */
auxgetinfo :: fn(
    L : ptr[mut lua_State],
    what : string,
    ar : ptr[mut lua_Debug],
    f : ptr[mut Closure]?,
    ci : ptr[mut CallInfo]?
) -> i32 {
    status : i32 = 1
    at := 0
    loop {
        option := cast[char](cast[u8](cstr_at(what, at)))
        if option == '\0' {
            break
        }
        switch option {
            case 'S': {
                funcinfo(ar, f)
            }
            case 'l': {
                ar.currentline = if ci is_some && isLua(bit_cast[ptr[mut CallInfo]](ci)) {
                    getcurrentline(L, bit_cast[ptr[mut CallInfo]](ci))
                }
                else {
                    -1
                }
            }
            case 'u': {
                ar.nups = if f is_none { 0 } else { bit_cast[ptr[mut Closure]](f).c.nupvalues }
                if !LuaClosure(f) {
                    ar.isvararg = 1
                    ar.nparams = 0
                }
                else {
                    p := bit_cast[ptr[mut Proto]](bit_cast[ptr[mut Closure]](f).l.p)
                    ar.isvararg = if isvararg(p) { 1 } else { 0 }
                    ar.nparams = p.numparams
                }
            }
            case 't': {
                if ci is_some {
                    callstatus := bit_cast[ptr[mut CallInfo]](ci).callstatus
                    ar.istailcall = if (callstatus & CIST_TAIL) != 0 { 1 } else { 0 }
                    ar.extraargs = cast[u8]((callstatus & MAX_CCMT) >> CIST_CCMT)
                }
                else {
                    ar.istailcall = 0
                    ar.extraargs = 0
                }
            }
            case 'n': {
                name := ""
                namewhat := getfuncname(L, ci, &name)
                if namewhat is_none {
                    ar.namewhat = "" // not found
                    ar.name = null
                }
                else {
                    ar.namewhat = namewhat or_else ""
                    ar.name = name
                }
            }
            case 'r': {
                if ci is_none || (bit_cast[ptr[mut CallInfo]](ci).callstatus & CIST_HOOKED) == 0 {
                    ar.ntransfer = 0
                    ar.ftransfer = 0
                }
                else {
                    ar.ftransfer = L.transferinfo.ftransfer
                    ar.ntransfer = L.transferinfo.ntransfer
                }
            }
            case 'L', 'f': {} // handled by lua_getinfo
            case _: status = 0 // invalid option
        }
        at += 1
    }
    return status
}

/**
 * Fills ar for each option in what: 'S' source, 'l' current line, 'u' upvalues and parameters, 't' tail call, 'n'
 * name, 'r' transferred values; 'f' pushes the function, 'L' its lines (collectvalidlines), both onto L's stack. The
 * function is the call ar.i_ci (lua_getstack), read in the thread ar.i_L, which may be another than L; or, when what
 * starts with '>', the function on the top of L's stack, popped.
 *
 * @param what_ The options; its first '\0' ends it, as upstream's C string.
 * @return 1, or 0 if an option is unknown. Raises a memory error ('L').
 */
lua_getinfo :: fn(L : ptr[mut lua_State], what_ : string, ar : ptr[mut lua_Debug]) -> Result[i32, Thrown] {
    lua_lock(L)
    what := what_
    ci : ptr[mut CallInfo]? = null
    func : ptr[mut TValue]
    L1 := L // the thread ci is in: Upstream: L, which i_ci's pointer needs not (arthread)
    if cstr_at(what, 0) == cast[i32]('>') {
        ci = null
        func = s2v(L, L.top.p - 1)
        api_check(L, ttisfunction(func), "function expected")
        whatbytes := string_bytes(what)
        if whatbytes.count > 0 {
            what = bytes_string(whatbytes[1..]) // skip the '>'
        }
        L.top.p -= 1 // pop function
    }
    else {
        ci = ar.i_ci
        L1 = arthread(L, ar)
        func = s2v(L1, bit_cast[ptr[mut CallInfo]](ci).func.p)
        lua_assert(ttisfunction(func))
    }
    cl : ptr[mut Closure]? = if ttisclosure(func) { clvalue(func) } else { null }
    status := auxgetinfo(L1, what, ar, cl, ci) // reads ci's frame (and its caller's) in L1; pushes nothing
    if cstr_chr(what, cast[u8]('f')) >= 0 {
        setobj2s(L, L.top.p, func)
        api_incr_top(L)
    }
    if cstr_chr(what, cast[u8]('L')) >= 0 {
        collectvalidlines(L, cl)?
    }
    lua_unlock(L)
    return .Ok(status)
}

/*
 ** {======================================================
 ** Symbolic Execution
 ** =======================================================
 */

/** pc, or -1 when it's before jmptarget, inside code a jump may skip, so it may not have run. */
filterpc :: fn(pc : i32, jmptarget : i32) -> i32 {
    if pc < jmptarget {
        // is code conditional (inside a jump)?
        return -1 // cannot know who sets that register
    }
    else {
        return pc // current position sets that register
    }
}

/*
 ** Try to find last instruction before 'lastpc' that modified register 'reg'.
 */
/**
 * @param lastpc_ An index into p's code.
 * @return The instruction's index; -1 when none is found, or the last one is conditional (filterpc).
 */
findsetreg :: fn(p : ptr[Proto], lastpc_ : i32, reg : i32) -> i32 {
    lastpc := lastpc_
    setreg : i32 = -1 // keep last instruction that changed 'reg'
    jmptarget : i32 = 0 // any code before this address is conditional
    if lastpc < 0 || cast[usize](lastpc) >= p.code.count {
        abort_state("findsetreg: lastpc past the code") // Bounds: lastpc is an instruction of p
    }
    if testMMMode(GET_OPCODE(p.code[cast[usize](lastpc)])) {
        lastpc -= 1 // previous instruction was not actually executed
    }
    pc : i32 = 0
    loop {
        if !(pc < lastpc) {
            break
        }
        i := p.code[cast[usize](pc)] // Bounds: pc is below lastpc, an index into the code
        op := GET_OPCODE(i)
        a := GETARG_A(i)
        change : bool // true if current instruction changed 'reg'
        switch op {
            case .OP_LOADNIL: {
                // set registers from 'a' to 'a+b'
                b := GETARG_B(i)
                change = a <= reg && reg <= a + b
            }
            case .OP_TFORCALL: {
                // affect all regs above its base
                change = reg >= a + 2
            }
            case .OP_CALL, .OP_TAILCALL: {
                // affect all registers above base
                change = reg >= a
            }
            case .OP_JMP: {
                // doesn't change registers, but changes 'jmptarget'
                b := GETARG_sJ(i)
                dest := pc + 1 + b
                // jump does not skip 'lastpc' and is larger than current one?
                if dest <= lastpc && dest > jmptarget {
                    jmptarget = dest // update 'jmptarget'
                }
                change = false
            }
            case _: {
                // any instruction that sets A
                change = testAMode(op) && reg == a
            }
        }
        if change {
            setreg = filterpc(pc, jmptarget)
        }
        pc += 1
    }
    return setreg
}

/*
 ** Find a "name" for the constant 'c'.
 */
/**
 * @param index An index into p's constants.
 * @param name Set to the constant's text, or "?" when it isn't a string.
 * @return "constant" when it's a string; null otherwise.
 */
kname :: fn(p : ptr[Proto], index : i32, name : ptr[mut string]) -> string? {
    if index < 0 || cast[usize](index) >= p.k.count {
        abort_state("kname: no such constant") // Bounds: the code generator gives indexes into k
    }
    kvalue := &p.k[cast[usize](index)]
    if ttisstring(kvalue) {
        name^ = getstring(tsvalue(kvalue))
        return "constant"
    }
    else {
        name^ = "?"
        return null
    }
}

/**
 * Names register reg at instruction ppc^ of p: a local active there, or, by symbolic execution, the upvalue or
 * constant last loaded into it, following moves.
 *
 * @param ppc The instruction; set to the one that set the register (findsetreg: -1 for none) unless it's a local.
 * @param name Set to the name when one is found.
 * @return strlocal, strupval or "constant"; null when nothing names it.
 */
basicgetobjname :: fn(p : ptr[Proto], ppc : ptr[mut i32], reg : i32, name : ptr[mut string]) -> string? {
    pc := ppc^
    localname := luaF_getlocalname(p, reg + 1, pc)
    if localname is_some {
        // is a local?
        name^ = localname or_else ""
        return strlocal
    }
    /*
     * Upstream: sets *name to NULL here; every caller sets it again before reading it after a null result
     * else try symbolic execution
     */
    pc = findsetreg(p, pc, reg)
    ppc^ = pc
    if pc != -1 {
        // could find instruction?
        if pc < 0 || cast[usize](pc) >= p.code.count {
            abort_state("basicgetobjname: pc past the code") // Bounds: findsetreg gives an index into the code
        }
        i := p.code[cast[usize](pc)]
        op := GET_OPCODE(i)
        switch op {
            case .OP_MOVE: {
                b := GETARG_B(i) // move from 'b' to 'a'
                if b < GETARG_A(i) {
                    return basicgetobjname(p, ppc, b, name) // get name for 'b'
                }
            }
            case .OP_GETUPVAL: {
                name^ = upvalname(p, GETARG_B(i))
                return strupval
            }
            case .OP_LOADK: return kname(p, GETARG_Bx(i), name)
            case .OP_LOADKX: {
                next := cast[usize](pc) + 1
                if next >= p.code.count {
                    abort_state("basicgetobjname: LOADKX without EXTRAARG") // Bounds: an EXTRAARG follows a LOADKX
                }
                return kname(p, GETARG_Ax(p.code[next]), name)
            }
            case _: {}
        }
    }
    return null // could not find reasonable name
}

/*
 ** Find a "name" for the register 'c'.
 */
/** Sets name to the constant's text register c holds at instruction pc of p, or "?" when it isn't a constant string. */
rname :: fn(p : ptr[Proto], pc_ : i32, c : i32, name : ptr[mut string]) {
    pc := pc_
    what := basicgetobjname(p, &pc, c, name) // search for 'c'
    if !(what is_some && cstr_at(what or_else "", 0) == cast[i32]('c')) {
        // did not find a constant name?
        name^ = "?"
    }
}

/*
 ** Check whether table being indexed by instruction 'i' is the
 ** environment '_ENV'
 */
/**
 * @param pc_ Instruction i's index in p's code.
 * @param isup Whether i's B is an upvalue (OP_GETTABUP) rather than a register.
 * @return "global" when the table is a local or upvalue named _ENV; "field" otherwise.
 */
isEnv :: fn(p : ptr[Proto], pc_ : i32, i : Instruction, isup : i32) -> string {
    pc := pc_
    t := GETARG_B(i) // table index
    name : string? = null // name of indexed variable
    if isup != 0 {
        // is 't' an upvalue?
        name = upvalname(p, t)
    }
    else {
        // 't' is a register
        found := ""
        what := basicgetobjname(p, &pc, t, &found)
        name = found
        /*
         * 'name' must be the name of a local variable (at the current
         * level or an upvalue)
         */
        kind := what or_else ""
        if kind != strlocal && kind != strupval {
            name = null // cannot be the variable _ENV
        }
    }
    return if name is_some && (name or_else "") == LUA_ENV { "global" } else { "field" }
}

/*
 ** Extend 'basicgetobjname' to handle table accesses
 */
/**
 * Names register reg at instruction lastpc of p, as basicgetobjname, and also by the table access that loaded it.
 *
 * @param name Set to the name when one is found.
 * @return What the name is: "local", "upvalue", "constant", "global", "field", "method"; null when nothing names it.
 */
getobjname :: fn(p : ptr[Proto], lastpc_ : i32, reg : i32, name : ptr[mut string]) -> string? {
    lastpc := lastpc_
    kind := basicgetobjname(p, &lastpc, reg, name)
    if kind is_some {
        return kind
    }
    else if lastpc != -1 {
        // could find instruction?
        if lastpc < 0 || cast[usize](lastpc) >= p.code.count {
            abort_state("getobjname: pc past the code") // Bounds: findsetreg gives an index into the code
        }
        i := p.code[cast[usize](lastpc)]
        op := GET_OPCODE(i)
        switch op {
            case .OP_GETTABUP: {
                k := GETARG_C(i) // key index
                _ = kname(p, k, name)
                return isEnv(p, lastpc, i, 1)
            }
            case .OP_GETTABLE, .OP_GETVARG: {
                k := GETARG_C(i) // key index
                rname(p, lastpc, k, name)
                return isEnv(p, lastpc, i, 0)
            }
            case .OP_GETI: {
                name^ = "integer index"
                return "field"
            }
            case .OP_GETFIELD: {
                k := GETARG_C(i) // key index
                _ = kname(p, k, name)
                return isEnv(p, lastpc, i, 0)
            }
            case .OP_SELF: {
                k := GETARG_C(i) // key index
                _ = kname(p, k, name)
                return "method"
            }
            case _: {} // go through to return NULL
        }
    }
    return null // could not find reasonable name
}

/*
 ** Try to find a name for a function based on the code that called it.
 ** (Only works when function was called by a Lua function.)
 ** Returns what the name is (e.g., "for iterator", "method",
 ** "metamethod") and sets '*name' to point to the name.
 */
/**
 * @param pc The calling instruction's index in p's code.
 * @return Null when the instruction calls nothing that can be named.
 */
funcnamefromcode :: fn(L : ptr[mut lua_State], p : ptr[Proto], pc : i32, name : ptr[mut string]) -> string? {
    tm := TMS.TM_INDEX // (initial value avoids warnings)
    if pc < 0 || cast[usize](pc) >= p.code.count {
        abort_state("funcnamefromcode: pc past the code") // Bounds: pc is the running instruction
    }
    i := p.code[cast[usize](pc)] // calling instruction
    op := GET_OPCODE(i)
    switch op {
        case .OP_CALL, .OP_TAILCALL: return getobjname(p, pc, GETARG_A(i), name) // get function name
        case .OP_TFORCALL: {
            // for iterator
            name^ = "for iterator"
            return "for iterator"
        }
        // other instructions can do calls through metamethods
        case .OP_SELF, .OP_GETTABUP, .OP_GETTABLE, .OP_GETI, .OP_GETFIELD: tm = .TM_INDEX
        case .OP_SETTABUP, .OP_SETTABLE, .OP_SETI, .OP_SETFIELD: tm = .TM_NEWINDEX
        case .OP_MMBIN, .OP_MMBINI, .OP_MMBINK: {
            c := GETARG_C(i)
            if c >= cast[i32](TMS.TM_N) {
                abort_state("funcnamefromcode: MMBIN's event isn't one") // Bounds: the code generator writes events
            }
            tm = cast[TMS](cast[u8](c))
        }
        case .OP_UNM: tm = .TM_UNM
        case .OP_BNOT: tm = .TM_BNOT
        case .OP_LEN: tm = .TM_LEN
        case .OP_CONCAT: tm = .TM_CONCAT
        case .OP_EQ: tm = .TM_EQ
        // no cases for OP_EQI and OP_EQK, as they don't call metamethods
        case .OP_LT, .OP_LTI, .OP_GTI: tm = .TM_LT
        case .OP_LE, .OP_LEI, .OP_GEI: tm = .TM_LE
        case .OP_CLOSE, .OP_RETURN: tm = .TM_CLOSE
        case _: return null // cannot find a reasonable name
    }
    event := getstr(gtmname(G(L), tm))
    if event.count < 2 {
        abort_state("funcnamefromcode: an event's name without its '__'") // Bounds: luaT_init's names start "__"
    }
    name^ = bytes_string(event[2..]) // Upstream: getshrstr(...) + 2
    return "metamethod"
}

/*
 ** Try to find a name for a function based on how it was called.
 */
/**
 * @param ci The caller's call.
 * @return What the name is ("hook", "metamethod", or funcnamefromcode's); null when there's none, as for a C caller.
 */
funcnamefromcall :: fn(L : ptr[mut lua_State], ci : ptr[mut CallInfo], name : ptr[mut string]) -> string? {
    if (ci.callstatus & CIST_HOOKED) != 0 {
        // was it called inside a hook?
        name^ = "?"
        return "hook"
    }
    else if (ci.callstatus & CIST_FIN) != 0 {
        // was it called as a finalizer?
        name^ = "__gc"
        return "metamethod" // report it as such
    }
    else if isLua(ci) {
        return funcnamefromcode(L, bit_cast[ptr[mut Proto]](ci_func(L, ci).p), currentpc(L, ci), name)
    }
    else {
        return null
    }
}

/* }====================================================== */

/*
 ** Check whether pointer 'o' points to some value in the stack frame of
 ** the current function and, if so, returns its index.  Because 'o' may
 ** not point to a value in this stack, we cannot compare it with the
 ** region boundaries (undefined behavior in ISO C).
 */
/** @return o's register in ci's frame, from 0; -1 when o isn't a slot of it. */
// Upstream: takes ci only; s2v needs L here
instack :: fn(L : ptr[mut lua_State], ci : ptr[mut CallInfo], o : ptr[TValue]) -> i32 {
    base := ci.func.p + 1
    pos : i32 = 0
    loop {
        if !(cast[i64](base) + cast[i64](pos) < cast[i64](ci.top.p)) {
            break
        }
        if cast[rawptr](o) == cast[rawptr](s2v(L, base + cast[StkId](pos))) {
            return pos
        }
        pos += 1
    }
    return -1 // not found
}

/*
 ** Checks whether value 'o' came from an upvalue. (That can only happen
 ** with instructions OP_GETTABUP/OP_SETTABUP, which operate directly on
 ** upvalues.)
 */
/**
 * @param ci A Lua function's call.
 * @param name Set to the upvalue's name when o is one.
 * @return strupval when o is the value of one of ci's function's upvalues; null otherwise.
 */
// Upstream: takes ci only; ci_func needs L here
getupvalname :: fn(L : ptr[mut lua_State], ci : ptr[mut CallInfo], o : ptr[TValue], name : ptr[mut string]) -> string? {
    c := ci_func(L, ci)
    upvals := lclosure_upvals(c)
    for i in 0..<upvals.count {
        up := bit_cast[ptr[mut UpVal]](upvals[i])
        if bit_cast[rawptr](up.v.p) == cast[rawptr](o) {
            name^ = upvalname(bit_cast[ptr[mut Proto]](c.p), cast[i32](i))
            return strupval
        }
    }
    return null
}

/**
 * Pushes " (kind 'name')" for messages, and gives its text; gives "" for no kind, pushing nothing.
 *
 * @return Raises a memory error.
 */
formatvarinfo :: fn(L : ptr[mut lua_State], kind : string?, name : string) -> Result[string, Thrown] {
    if kind is_none {
        return .Ok("") // no information
    }
    else {
        return luaO_pushfstring(L, " (%s '%s')", kind or_else "", name)
    }
}

/*
 ** Build a string with a "description" for the value 'o', such as
 ** "variable 'x'" or "upvalue 'y'".
 */
/**
 * @param o A value the running function reads: when it's a Lua function's register or upvalue, the text names it.
 * @return " (kind 'name')", pushed, or "" when nothing names o. Raises a memory error.
 */
varinfo :: fn(L : ptr[mut lua_State], o : ptr[TValue]) -> Result[string, Thrown] {
    ci := bit_cast[ptr[mut CallInfo]](L.ci)
    name := "" // to avoid warnings
    kind : string? = null
    if isLua(ci) {
        kind = getupvalname(L, ci, o, &name) // check whether 'o' is an upvalue
        if kind is_none {
            // not an upvalue?
            reg := instack(L, ci, o) // try a register
            if reg >= 0 {
                // is 'o' a register?
                kind = getobjname(bit_cast[ptr[mut Proto]](ci_func(L, ci).p), currentpc(L, ci), reg, &name)
            }
        }
    }
    return formatvarinfo(L, kind, name)
}

/*
 ** Raise a type error
 */
/**
 * Raises "attempt to <op> a <type> value<extra>".
 *
 * @return The raise: LUA_ERRRUN, or a memory error.
 */
typeerror :: fn(L : ptr[mut lua_State], o : ptr[TValue], op : string, extra : string) -> Thrown {
    t := ""
    match luaT_objtypename(L, o) {
        case Ok(name) => t = name
        case Error(thrown) => return thrown
    }
    return luaG_runerror(L, "attempt to %s a %s value%s", op, t, extra)
}

/*
 ** Raise a type error with "standard" information about the faulty
 ** object 'o' (using 'varinfo').
 */
/**
 * Raises "attempt to <op> a <type> value", with what names o (varinfo) after it.
 *
 * @param op The operation, as "index" or "perform arithmetic on".
 * @return The raise: LUA_ERRRUN, or a memory error.
 */
luaG_typeerror :: fn(L : ptr[mut lua_State], o : ptr[TValue], op : string) -> Thrown {
    match varinfo(L, o) {
        case Ok(extra) => return typeerror(L, o, op, extra)
        case Error(thrown) => return thrown
    }
}

/*
 ** Raise an error for calling a non-callable object. Try to find a name
 ** for the object based on how it was called ('funcnamefromcall'); if it
 ** cannot get a name there, try 'varinfo'.
 */
/** @return The raise: LUA_ERRRUN, or a memory error. */
luaG_callerror :: fn(L : ptr[mut lua_State], o : ptr[TValue]) -> Thrown {
    ci := bit_cast[ptr[mut CallInfo]](L.ci)
    name := "" // to avoid warnings
    kind := funcnamefromcall(L, ci, &name)
    extra := ""
    if kind is_some {
        match formatvarinfo(L, kind, name) {
            case Ok(text) => extra = text
            case Error(thrown) => return thrown
        }
    }
    else {
        match varinfo(L, o) {
            case Ok(text) => extra = text
            case Error(thrown) => return thrown
        }
    }
    return typeerror(L, o, "call", extra)
}

/**
 * Raises "bad 'for' <what> (number expected, got <type>)".
 *
 * @param what The loop's part: "initial value", "limit" or "step".
 * @return The raise: LUA_ERRRUN, or a memory error.
 */
luaG_forerror :: fn(L : ptr[mut lua_State], o : ptr[TValue], what : string) -> Thrown {
    match luaT_objtypename(L, o) {
        case Ok(t) => return luaG_runerror(L, "bad 'for' %s (number expected, got %s)", what, t)
        case Error(thrown) => return thrown
    }
}

/**
 * Raises a type error for concatenating p1 and p2, naming the first that's neither a string nor a number.
 *
 * @return The raise: LUA_ERRRUN, or a memory error.
 */
luaG_concaterror :: fn(L : ptr[mut lua_State], p1_ : ptr[TValue], p2 : ptr[TValue]) -> Thrown {
    p1 := p1_
    if ttisstring(p1) || cvt2str(p1) {
        p1 = p2
    }
    return luaG_typeerror(L, p1, "concatenate")
}

/**
 * Raises a type error for operation msg on p1 and p2, naming p1 if it isn't a number, else p2.
 *
 * @param msg The operation, as "perform arithmetic on".
 * @return The raise: LUA_ERRRUN, or a memory error.
 */
luaG_opinterror :: fn(L : ptr[mut lua_State], p1 : ptr[TValue], p2_ : ptr[TValue], msg : string) -> Thrown {
    p2 := p2_
    if !ttisnumber(p1) {
        // first operand is wrong?
        p2 = p1 // now second is wrong
    }
    return luaG_typeerror(L, p2, msg)
}

/*
 ** Error when both values are convertible to numbers, but not to integers
 */
/**
 * Raises "number has no integer representation", naming p1 if it doesn't convert, else p2.
 *
 * @return The raise: LUA_ERRRUN, or a memory error.
 */
luaG_tointerror :: fn(L : ptr[mut lua_State], p1 : ptr[TValue], p2_ : ptr[TValue]) -> Thrown {
    p2 := p2_
    temp : lua_Integer
    if luaV_tointegerns(p1, &temp, LUA_FLOORN2I) == 0 {
        p2 = p1
    }
    match varinfo(L, p2) {
        case Ok(extra) => return luaG_runerror(L, "number%s has no integer representation", extra)
        case Error(thrown) => return thrown
    }
}

/**
 * Raises "attempt to compare two <type> values", or "attempt to compare <type1> with <type2>".
 *
 * @return The raise: LUA_ERRRUN, or a memory error.
 */
luaG_ordererror :: fn(L : ptr[mut lua_State], p1 : ptr[TValue], p2 : ptr[TValue]) -> Thrown {
    t1 := ""
    t2 := ""
    match luaT_objtypename(L, p1) {
        case Ok(name) => t1 = name
        case Error(thrown) => return thrown
    }
    match luaT_objtypename(L, p2) {
        case Ok(name) => t2 = name
        case Error(thrown) => return thrown
    }
    if t1 == t2 {
        return luaG_runerror(L, "attempt to compare two %s values", t1)
    }
    else {
        return luaG_runerror(L, "attempt to compare %s with %s", t1, t2)
    }
}

/**
 * Raises "global '<name>' already defined", for a global declaration of a name already set.
 *
 * @param k The name's constant in cl's proto, plus 1; 0 for none, which names it "?".
 * @return The raise: LUA_ERRRUN, or a memory error.
 */
luaG_errnnil :: fn(L : ptr[mut lua_State], cl : ptr[mut LClosure], k : i32) -> Thrown {
    globalname := "?" // default name if k == 0
    if k > 0 {
        _ = kname(bit_cast[ptr[mut Proto]](cl.p), k - 1, &globalname)
    }
    return luaG_runerror(L, "global '%s' already defined", globalname)
}

/* add src:line information to 'msg' */
/**
 * Pushes msg with "source:line: " before it, the source as luaO_chunkid writes it, or "?:?: " without one.
 *
 * @param src The chunk's source; null when there's no debug information.
 * @return The pushed string's text. Raises a memory error.
 */
// Upstream: src may be NULL; an optional here
luaG_addinfo :: fn(
    L : ptr[mut lua_State],
    msg : string,
    src : ptr[mut TString]?,
    line : i32
) -> Result[string, Thrown] {
    source := src or_else {
        // no debug information?
        return luaO_pushfstring(L, "?:?: %s", msg)
    }
    buff : u8[LUA_IDSIZE]
    idlen : usize
    id := getlstr(source, &idlen)
    luaO_chunkid(buff, bytes_string(id), idlen)
    return luaO_pushfstring(L, "%s:%d: %s", cstr_string(buff), line, msg)
}

/**
 * Raises the error object on L's stack's top as a runtime error, through L's message handler first, if it has one;
 * a nil error object becomes "<no error object>".
 *
 * @return The raise: LUA_ERRRUN, or what the message handler or making the string raises.
 */
luaG_errormsg :: fn(L : ptr[mut lua_State]) -> Thrown {
    if L.errfunc != 0 {
        // is there an error handling function?
        errfunc := cast[StkId](L.errfunc) // Upstream: restorestack, an identity here
        lua_assert(ttisfunction(s2v(L, errfunc)))
        setobjs2s(L, L.top.p, L.top.p - 1) // move argument
        setobjs2s(L, L.top.p - 1, errfunc) // push function
        L.top.p += 1 // assume EXTRA_STACK
        match luaD_callnoyield(L, L.top.p - 2, 1) {
            // call it
            case Ok => {}
            case Error(thrown) => return thrown
        }
    }
    if ttisnil(s2v(L, L.top.p - 1)) {
        /*
         * error object is nil?
         * change it to a proper message
         */
        match luaS_newlstr(L, "<no error object>", 17) {
            // Upstream: luaS_newliteral
            case Ok(ts) => setsvalue2s(L, L.top.p - 1, ts)
            case Error(thrown) => return thrown
        }
    }
    return luaD_throw(L, LUA_ERRRUN)
}

/**
 * Raises a runtime error whose message is fmt with args (luaO_pushvfstring's conversions), with "source:line: "
 * before it when L is running a Lua function.
 *
 * @return The raise: LUA_ERRRUN (luaG_errormsg), or a memory error.
 */
luaG_runerror :: fn(L : ptr[mut lua_State], fmt : string, args : any...) -> Thrown {
    ci := bit_cast[ptr[mut CallInfo]](L.ci)
    // Upstream: lobject.h's pushvfstring macro
    msg := ""
    match luaO_pushvfstring(L, fmt, args) {
        case Ok(pushed) => {
            msg = pushed or_else {
                return luaD_throw(L, LUA_ERRMEM) // error?
            }
        }
        case Error(thrown) => return thrown
    }
    if isLua(ci) {
        /*
         * Lua function?
         * add source:line information
         */
        match luaG_addinfo(L, msg, bit_cast[ptr[mut Proto]](ci_func(L, ci).p).source, getcurrentline(L, ci)) {
            case Ok => {}
            case Error(thrown) => return thrown
        }
        setobjs2s(L, L.top.p - 2, L.top.p - 1) // remove 'msg'
        L.top.p -= 1
    }
    /*
     * check GC only after creating whole message; Upstream: 5.5.1 bug 8 (commit 7e5df65b1e), a collection before it
     * could free a type name (a __name) the message was still to be built from
     */
    match luaC_checkGC(L) {
        case Ok => {}
        case Error(thrown) => return thrown
    }
    return luaG_errormsg(L)
}

/*
 ** Check whether new instruction 'newpc' is in a different line from
 ** previous instruction 'oldpc'. More often than not, 'newpc' is only
 ** one or a few instructions after 'oldpc' (it must be after, see
 ** caller), so try to avoid calling 'luaG_getfuncline'. If they are
 ** too far apart, there is a good chance of a ABSLINEINFO in the way,
 ** so it goes directly to 'luaG_getfuncline'.
 */
/**
 * @param oldpc An index into p's code, before newpc.
 * @param newpc An index into p's code.
 * @return 1 if the two instructions are on different lines; 0 if not, or p has no debug information.
 */
changedline :: fn(p : ptr[Proto], oldpc : i32, newpc : i32) -> i32 {
    if p.lineinfo.count == 0 {
        // no debug information?
        return 0
    }
    if newpc - oldpc < MAXIWTHABS / 2 {
        // not too far apart?
        delta : i32 = 0 // line difference
        pc := oldpc
        loop {
            pc += 1
            if pc < 0 || cast[usize](pc) >= p.lineinfo.count {
                abort_state("changedline: pc past the line information") // Bounds: pc goes no further than newpc
            }
            lineinfo := cast[i32](p.lineinfo[cast[usize](pc)])
            if lineinfo == ABSLINEINFO {
                break // cannot compute delta; fall through
            }
            delta += lineinfo
            if pc == newpc {
                return if delta != 0 { 1 } else { 0 } // delta computed successfully
            }
        }
    }
    /*
     * either instructions are too far apart or there is an absolute line
     * info in the way; compute line difference explicitly
     */
    return if luaG_getfuncline(p, oldpc) != luaG_getfuncline(p, newpc) { 1 } else { 0 }
}

/*
 ** Traces Lua calls. If code is running the first instruction of a function,
 ** and function is not vararg, and it is not coming from an yield,
 ** calls 'luaD_hookcall'. (Vararg functions will call 'luaD_hookcall'
 ** after adjusting its variable arguments; otherwise, they could call
 ** a line/count hook before the call hook. Functions coming from
 ** an yield already called 'luaD_hookcall' before yielding.)
 */
/**
 * Called by luaV_execute on entering a Lua function while hooks are on (L.hookmask).
 *
 * @return 1, to keep the call's trap on; 0 for a vararg function at its start, whose OP_VARARGPREP calls the hook.
 *     Raises what the call hook raises.
 */
luaG_tracecall :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    ci := bit_cast[ptr[mut CallInfo]](L.ci)
    p := bit_cast[ptr[mut Proto]](ci_func(L, ci).p)
    ci.u.l.trap = 1 // ensure hooks will be checked
    if ci.u.l.savedpc == 0 {
        // first instruction (not resuming)?
        if isvararg(p) {
            return .Ok(0) // hooks will start at VARARGPREP instruction
        }
        else if (ci.callstatus & CIST_HOOKYIELD) == 0 {
            // not yielded?
            luaD_hookcall(L, ci)? // check 'call' hook
        }
    }
    return .Ok(1) // keep 'trap' on
}

/*
 ** Traces the execution of a Lua function. Called before the execution
 ** of each opcode, when debug is on. 'L->oldpc' stores the last
 ** instruction traced, to detect line changes. When entering a new
 ** function, 'npci' will be zero and will test as a new line whatever
 ** the value of 'oldpc'.  Some exceptional conditions may return to
 ** a function without setting 'oldpc'. In that case, 'oldpc' may be
 ** invalid; if so, use zero as a valid value. (A wrong but valid 'oldpc'
 ** at most causes an extra call to a line hook.)
 ** This function is not "Protected" when called, so it should correct
 ** 'L->top.p' before calling anything that can run the GC.
 */
/**
 * Runs the count and line hooks before an instruction of the running Lua function, and saves its pc.
 *
 * @param pc_ The index in the function's code of the instruction about to run, as luaV_execute's pc before its fetch
 *     (Upstream: the pointer to it); savedpc becomes pc + 1.
 * With a count hook and a budget (global_State.budget 0 or more; Upstream: an addition for lua_host), charges the
 * instruction to the budget, and raises "budget exceeded" instead of running it once the budget is spent (0); while
 * the budget is at or under its mark (lua_setbudgetmark), every instruction is a count event too.
 *
 * @return 0 to turn the call's trap off (no line or count hook); 1 to keep it. Raises what a hook raises, "budget
 *     exceeded", and LUA_YIELD when a hook yielded.
 */
// Upstream: pc is a const Instruction *; an index into the code here
luaG_traceexec :: fn(L : ptr[mut lua_State], pc_ : u32) -> Result[i32, Thrown] {
    ci := bit_cast[ptr[mut CallInfo]](L.ci)
    mask := cast[u8](L.hookmask & 0xFF) // Upstream: cast_byte
    p := bit_cast[ptr[mut Proto]](ci_func(L, ci).p)
    if (cast[i32](mask) & (LUA_MASKLINE | LUA_MASKCOUNT)) == 0 {
        // no hooks?
        ci.u.l.trap = 0 // don't need to stop again
        return .Ok(0) // turn off 'trap'
    }
    pc := pc_ + 1 // reference is always next instruction
    ci.u.l.savedpc = pc // save 'pc'
    counthook := false
    if (cast[i32](mask) & LUA_MASKCOUNT) != 0 {
        L.hookcount -= 1
        counthook = L.hookcount == 0
    }
    if counthook {
        resethookcount(L) // reset count
    }
    /*
     * Upstream: the mark is checked before the return for "no line hook and count != 0", where upstream checks it
     * after. Upstream relies on the count being 1 when the thread resumes (set as the hook yields, below), so the
     * resumed instruction is a count event and clears the mark. A lua_sethook between the yield and the resume
     * resets the count, and upstream's order then kept the mark to the next count event, which it skipped: a host
     * setting a count hook of N before each resume (lua_host's budgets) saw a yield only every 2N instructions.
     * Checked first, the mark is cleared on the resumed instruction either way.
     */
    if (ci.callstatus & CIST_HOOKYIELD) != 0 {
        // hook yielded last time?
        ci.callstatus &= ~CIST_HOOKYIELD // erase mark
        return .Ok(1) // do not call hook again (VM yielded, so it did not move)
    }
    /*
     * Upstream: an addition for lua_host (plan 9.5), the budget. A thread with a count hook charges each instruction it
     * runs to its state's budget (global_State.budget, when it's 0 or more), so every thread's work counts exactly,
     * however its own count stands (a new coroutine's starts afresh). Once the budget is spent (0), the instruction
     * isn't run: "budget exceeded" is raised before it, and so before every instruction after it, in every such
     * thread, until the host sets a new budget. The instruction a hook yielded at was charged before the yield (the
     * mark's return above).
     */
    spent := false
    if (cast[i32](mask) & LUA_MASKCOUNT) != 0 {
        g := G(L)
        if g.budget > 0 {
            g.budget -= 1
            if g.budget <= g.budgetmark {
                counthook = true // the budget's mark (lua_setbudgetmark): a count event now, not resetting the count
            }
        }
        else if g.budget == 0 {
            spent = true
        }
    }
    if !counthook && !spent && (cast[i32](mask) & LUA_MASKLINE) == 0 {
        return .Ok(1) // no line hook and count != 0; nothing to be done now
    }
    previous := ci.u.l.savedpc - 1
    if cast[usize](previous) >= p.code.count {
        abort_state("luaG_traceexec: pc past the code") // Bounds: pc is an instruction of p
    }
    if !luaP_isIT(p.code[cast[usize](previous)]) {
        // top not being used?
        L.top.p = ci.top.p // correct top
    }
    if spent {
        // Upstream: an addition for lua_host, the budget (above)
        return .Error(luaG_runerror(L, "budget exceeded"))
    }
    if counthook {
        luaD_hook(L, LUA_HOOKCOUNT, -1, 0, 0)? // call count hook
    }
    if (cast[i32](mask) & LUA_MASKLINE) != 0 {
        // 'L->oldpc' may be invalid; use zero in this case
        oldpc := if L.oldpc < p.sizecode { L.oldpc } else { 0 }
        npci := pcRel(pc, p)
        if npci <= oldpc || changedline(p, oldpc, npci) != 0 {
            /*
             * call hook when jump back (loop),
             * or when enter new line
             */
            newline := luaG_getfuncline(p, npci)
            luaD_hook(L, LUA_HOOKLINE, newline, 0, 0)? // call line hook
        }
        L.oldpc = npci // 'pc' of last call to line hook
    }
    if L.status == LUA_YIELD {
        // did hook yield?
        if counthook {
            L.hookcount = 1 // undo decrement to zero
        }
        ci.callstatus |= CIST_HOOKYIELD // mark that it yielded
        return .Error(luaD_throw(L, LUA_YIELD))
    }
    return .Ok(1) // keep 'trap' on
}
