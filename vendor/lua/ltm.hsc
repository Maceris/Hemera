package lua

/*
 * ltm.c from Lua 5.5.1, with ltm.h, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Tag methods
 */

/** Whether all of ltm.c is ported. */
LTM_PORTED :: true

/*
 * WARNING: if you change the order of this enumeration,
 * grep "ORDER TM" and "ORDER OP"
 */
TMS :: enum #backed_by(u8) {
    TM_INDEX,
    TM_NEWINDEX,
    TM_GC,
    TM_MODE,
    TM_LEN,
    TM_EQ, // last tag method with fast access
    TM_ADD,
    TM_SUB,
    TM_MUL,
    TM_MOD,
    TM_POW,
    TM_DIV,
    TM_IDIV,
    TM_BAND,
    TM_BOR,
    TM_BXOR,
    TM_SHL,
    TM_SHR,
    TM_UNM,
    TM_BNOT,
    TM_LT,
    TM_LE,
    TM_CONCAT,
    TM_CALL,
    TM_CLOSE,
    TM_N, // number of elements in the enum
}

/*
 * Mask with 1 in all fast-access methods. A 1 in any of these bits
 * in the flag of a (meta)table means the metatable does not have the
 * corresponding metamethod field. (Bit 6 of the flag indicates that
 * the table is using the dummy node.)
 */
maskflags : lu_byte : cast[lu_byte](~(~cast[u32](0) << (cast[u32](TMS.TM_EQ) + 1)))

/*
 * Test whether there is no tagmethod.
 * (Because tagmethods use raw accesses, the result may be an "empty" nil.)
 */

/** Whether tag method tm is absent: nil, of any variant. */
notm :: fn(tm : ptr[TValue]) -> bool {
    return ttisnil(tm)
}

/**
 * Whether metatable mt surely has no tag method e: there's no metatable, or its flags cached e's absence.
 *
 * @param e An event up to TM_EQ (the ones maskflags covers), whose bit caches its absence. A later event reads another
 *     bit: TM_ADD's, bit 6, is BITDUMMY, so this is true for any table using the dummy node, whatever its __add;
 *     TM_SUB's, bit 7, is unused and clear; later events' bits are past the byte, so false. Upstream's callers ask
 *     only about cached events.
 * @return True when mt is null or e's bit is set; false means mt may have e.
 */
checknoTM :: fn(mt : ptr[Table]?, e : TMS) -> bool {
    t := mt or_return true
    return (cast[u32](t.flags) & (cast[u32](1) << cast[u32](e))) != 0
}

/**
 * g's interned name of event e ("__index"...), which luaT_init made: upstream's g->tmname[e].
 *
 * @param e An event, not TM_N, which only counts them.
 */
gtmname :: fn(g : ptr[global_State], e : TMS) -> ptr[mut TString] {
    index := cast[usize](e)
    if index >= g.tmname.count {
        // Bounds: TM_N, the enum's last member, counts the events and is none
        abort_state("TM_N isn't an event")
    }
    return bit_cast[ptr[mut TString]](g.tmname[index])
}

/**
 * Metatable mt's tag method for event e, which must be at most TM_EQ: null when there's none (and then cached in
 * mt's flags), or when mt is null.
 */
gfasttm :: fn(g : ptr[global_State], mt : ptr[mut Table]?, e : TMS) -> ptr[TValue]? {
    if checknoTM(mt, e) {
        return null
    }
    return luaT_gettm_(bit_cast[ptr[mut Table]](mt), e, gtmname(g, e))
}

/** gfasttm with L's global state. */
fasttm :: fn(l : ptr[lua_State], mt : ptr[mut Table]?, e : TMS) -> ptr[TValue]? {
    return gfasttm(G(l), mt, e)
}

/**
 * The name of type x, a LUA_T constant from LUA_TNONE (-1) to LUA_TPROTO: "no value", "nil", "boolean"...
 * luaT_typenames_[x + 1].
 */
ttypename :: fn(x : i32) -> string {
    index := x + 1
    if index < 0 || index >= LUA_TOTALTYPES {
        // Bounds: a tag's type is at most 15, past the names; upstream's tags never are
        abort_state("a type with no name")
    }
    return luaT_typenames_[index]
}

/* Upstream: static const char udatatypename[] = "userdata", shared by both userdata names; a constant here */
udatatypename :: "userdata"

/** Each type's name, by its LUA_T constant plus 1: "no value" is LUA_TNONE's. */
luaT_typenames_ : string[LUA_TOTALTYPES] : string.[
    "no value",
    "nil",
    "boolean",
    udatatypename,
    "number",
    "string",
    "table",
    "function",
    udatatypename,
    "thread",
    "upvalue",
    "proto" // these last cases are used for tests only
]

/* Upstream: a static array inside luaT_init; a constant here */

/** Each event's metamethod name, by TMS. */
luaT_eventname :: string.[
    // ORDER TM
    "__index",
    "__newindex",
    "__gc",
    "__mode",
    "__len",
    "__eq",
    "__add",
    "__sub",
    "__mul",
    "__mod",
    "__pow",
    "__div",
    "__idiv",
    "__band",
    "__bor",
    "__bxor",
    "__shl",
    "__shr",
    "__unm",
    "__bnot",
    "__lt",
    "__le",
    "__concat",
    "__call",
    "__close"
]

#assert luaT_eventname.count == cast[usize](TMS.TM_N)

/**
 * Interns each event's name into G(L).tmname, fixed so the collector never frees them. Run once, by lua_newstate.
 *
 * @return Raises a memory error.
 */
luaT_init :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    g := G(L)
    for name, i in luaT_eventname {
        ts := luaS_new(L, name)?
        g.tmname[i] = ts
        luaC_fix(L, obj2gco(ts)) // never collect these names
    }
    return .Ok
}

/*
 ** function to be used with macro "fasttm": optimized for absence of
 ** tag methods
 */
// Upstream: from upstream 8ce98dd536 (after 5.5.1): renamed from luaT_gettm

/**
 * Metatable events's tag method for event, at most TM_EQ, named ename: null when there's none, and then events.flags
 * caches that, so gfasttm needn't look again until the table changes (luaH_ clears the flags).
 */
luaT_gettm_ :: fn(events : ptr[mut Table], event : TMS, ename : ptr[mut TString]) -> ptr[TValue]? {
    tm := luaH_Hgetshortstr(events, ename)
    lua_assert(cast[u32](event) <= cast[u32](TMS.TM_EQ))
    if notm(tm) {
        // no tag method?
        events.flags |= cast[lu_byte](cast[u32](1) << cast[u32](event)) // cache this fact
        return null
    }
    return tm
}

/**
 * o's tag method for event: from its own metatable for a table or a full userdata, else from its type's in G(L).mt.
 * Never null: G(L).nilvalue when there's no metatable, or the absent key when the metatable has no such field.
 */
luaT_gettmbyobj :: fn(L : ptr[mut lua_State], o : ptr[TValue], event : TMS) -> ptr[TValue] {
    mt : ptr[mut Table]? = null
    t := ttype(o)
    // Upstream: a switch on ttype(o); a switch here takes no plain names (constants) as cases
    if t == LUA_TTABLE {
        mt = hvalue(o).metatable
    }
    else if t == LUA_TUSERDATA {
        mt = uvalue(o).metatable
    }
    else {
        if t < 0 || t >= LUA_NUMTYPES {
            // Bounds: a tag's type is at most 15; a value's is always below LUA_NUMTYPES
            abort_state("a value with no basic type")
        }
        mt = G(L).mt[t]
    }
    m := mt or_return &G(L).nilvalue
    return luaH_Hgetshortstr(m, gtmname(G(L), event))
}

/*
 ** Return the name of the type of an object. For tables and userdata
 ** with metatable, use their '__name' metafield, if present.
 */

/**
 * The name of o's type, for messages: a table's or full userdata's metatable's __name when that's a string, else its
 * type's name ("nil", "table"...). The string lasts as long as the __name string or the program does.
 *
 * @return Raises a memory error (interning "__name").
 */
luaT_objtypename :: fn(L : ptr[mut lua_State], o : ptr[TValue]) -> Result[string, Thrown] {
    mt : ptr[mut Table]? = null
    if ttistable(o) {
        mt = hvalue(o).metatable
    }
    else if ttisfulluserdata(o) {
        mt = uvalue(o).metatable
    }
    if mt is_some {
        name := luaH_Hgetshortstr(bit_cast[ptr[mut Table]](mt), luaS_new(L, "__name")?)
        if ttisstring(name) {
            // is '__name' a string?
            return .Ok(getstring(tsvalue(name))) // use it as type name
        }
    }
    return .Ok(ttypename(ttype(o))) // else use standard type name
}

/**
 * Calls tag method f(p1, p2, p3) with no results, pushing them at L.top (upstream assumes EXTRA_STACK's room). The
 * call may yield only when L's running function is Lua code.
 *
 * @return Raises what the call raises.
 */
luaT_callTM :: fn(
    L : ptr[mut lua_State],
    f : ptr[TValue],
    p1 : ptr[TValue],
    p2 : ptr[TValue],
    p3 : ptr[TValue]
) -> Result[void, Thrown] {
    func := L.top.p
    setobj2s(L, func, f) // push function (assume EXTRA_STACK)
    setobj2s(L, func + 1, p1) // 1st argument
    setobj2s(L, func + 2, p2) // 2nd argument
    setobj2s(L, func + 3, p3) // 3rd argument
    L.top.p = func + 4
    // metamethod may yield only when called from Lua code
    if isLuacode(bit_cast[ptr[mut CallInfo]](L.ci)) {
        luaD_call(L, func, 0)?
    }
    else {
        luaD_callnoyield(L, func, 0)?
    }
    return .Ok
}

/**
 * Calls tag method f(p1, p2) for one result, which goes to stack slot res. The call may yield only when L's running
 * function is Lua code.
 *
 * @return The result's tag (type and variant); raises what the call raises.
 */
luaT_callTMres :: fn(
    L : ptr[mut lua_State],
    f : ptr[TValue],
    p1 : ptr[TValue],
    p2 : ptr[TValue],
    res : StkId
) -> Result[lu_byte, Thrown] {
    result := savestack(L, res)
    func := L.top.p
    setobj2s(L, func, f) // push function (assume EXTRA_STACK)
    setobj2s(L, func + 1, p1) // 1st argument
    setobj2s(L, func + 2, p2) // 2nd argument
    L.top.p += 3
    // metamethod may yield only when called from Lua code
    if isLuacode(bit_cast[ptr[mut CallInfo]](L.ci)) {
        luaD_call(L, func, 1)?
    }
    else {
        luaD_callnoyield(L, func, 1)?
    }
    restored := restorestack(L, result)
    L.top.p -= 1
    setobjs2s(L, restored, L.top.p) // move result to its place
    return .Ok(cast[lu_byte](ttypetag(s2v(L, restored)))) // return tag of the result
}

/**
 * Calls p1's tag method for event, or else p2's, on (p1, p2), its result going to res.
 *
 * @return The result's tag, or -1 when neither has one (and then nothing changed); raises what the call raises.
 */
callbinTM :: fn(
    L : ptr[mut lua_State],
    p1 : ptr[TValue],
    p2 : ptr[TValue],
    res : StkId,
    event : TMS
) -> Result[i32, Thrown] {
    tm := luaT_gettmbyobj(L, p1, event) // try first operand
    if notm(tm) {
        tm = luaT_gettmbyobj(L, p2, event) // try second operand
    }
    if notm(tm) {
        return .Ok(-1) // tag method not found
    }
    // call tag method and return the tag of the result
    return .Ok(cast[i32](luaT_callTMres(L, tm, p1, p2, res)?))
}

/**
 * Calls the tag method for arithmetic or bitwise event on (p1, p2), its result going to res.
 *
 * @return Raises what the call raises, or, with no tag method, the error for the operation: for a bitwise one on two
 * numbers, that one has no integer representation; else that the operands can't take it.
 */
luaT_trybinTM :: fn(
    L : ptr[mut lua_State],
    p1 : ptr[TValue],
    p2 : ptr[TValue],
    res : StkId,
    event : TMS
) -> Result[void, Thrown] {
    if callbinTM(L, p1, p2, res, event)? < 0 {
        switch event {
            case .TM_BAND, .TM_BOR, .TM_BXOR, .TM_SHL, .TM_SHR, .TM_BNOT:
                if ttisnumber(p1) && ttisnumber(p2) {
                    return .Error(luaG_tointerror(L, p1, p2))
                }
                return .Error(luaG_opinterror(L, p1, p2, "perform bitwise operation on"))
            // Upstream: falls through to the default for the compiler's sake; the calls above never return
            case _: return .Error(luaG_opinterror(L, p1, p2, "perform arithmetic on"))
        }
    }
    return .Ok
}

/*
 ** The use of 'p1' after 'callbinTM' is safe because, when a tag
 ** method is not found, 'callbinTM' cannot change the stack.
 */

/**
 * Concatenates the top two stack values through their __concat, the result going to the first's slot.
 *
 * @return Raises what the call raises, or a concatenation error when neither has a __concat.
 */
luaT_tryconcatTM :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    p1 := L.top.p - 2 // first argument
    if callbinTM(L, s2v(L, p1), s2v(L, p1 + 1), p1, .TM_CONCAT)? < 0 {
        return .Error(luaG_concaterror(L, s2v(L, p1), s2v(L, p1 + 1)))
    }
    return .Ok
}

/** luaT_trybinTM on (p2, p1) when flip is nonzero (the operands were swapped by the code generator), else (p1, p2). */
luaT_trybinassocTM :: fn(
    L : ptr[mut lua_State],
    p1 : ptr[TValue],
    p2 : ptr[TValue],
    flip : i32,
    res : StkId,
    event : TMS
) -> Result[void, Thrown] {
    if flip != 0 {
        luaT_trybinTM(L, p2, p1, res, event)?
    }
    else {
        luaT_trybinTM(L, p1, p2, res, event)?
    }
    return .Ok
}

/** luaT_trybinassocTM with an integer constant i2 as the second operand. */
luaT_trybiniTM :: fn(
    L : ptr[mut lua_State],
    p1 : ptr[TValue],
    i2 : lua_Integer,
    flip : i32,
    res : StkId,
    event : TMS
) -> Result[void, Thrown] {
    aux : TValue
    setivalue(&aux, i2)
    luaT_trybinassocTM(L, p1, &aux, flip, res, event)?
    return .Ok
}

/*
 ** Calls an order tag method.
 */

/**
 * Compares p1 and p2 through their tag method for event (TM_LT or TM_LE), the call's result at L.top.
 *
 * @return 1 when the result is true, 0 when false; raises what the call raises, or an order error when neither has
 * the tag method.
 */
luaT_callorderTM :: fn(L : ptr[mut lua_State], p1 : ptr[TValue], p2 : ptr[TValue], event : TMS) -> Result[i32, Thrown] {
    tag := callbinTM(L, p1, p2, L.top.p, event)? // try original event
    if tag >= 0 {
        // found tag method?
        return .Ok(if !tagisfalse(cast[lu_byte](tag)) { 1 } else { 0 })
    }
    return .Error(luaG_ordererror(L, p1, p2)) // no metamethod found
}

/**
 * luaT_callorderTM with an immediate v2 as one operand: a float when isfloat is nonzero, else an integer; the first
 * operand when flip is nonzero (the code generator swapped them), else the second.
 */
luaT_callorderiTM :: fn(
    L : ptr[mut lua_State],
    p1 : ptr[TValue],
    v2 : i32,
    flip : i32,
    isfloat : i32,
    event : TMS
) -> Result[i32, Thrown] {
    aux : TValue
    if isfloat != 0 {
        setfltvalue(&aux, cast[lua_Number](v2))
    }
    else {
        setivalue(&aux, cast[lua_Integer](v2))
    }
    if flip != 0 {
        // arguments were exchanged?
        return luaT_callorderTM(L, &aux, p1, event) // correct them
    }
    return luaT_callorderTM(L, p1, &aux, event)
}

/*
 ** Create a vararg table at the top of the stack, with 'n' elements
 ** starting at 'f'.
 */

/** Pushes a new table holding the n (at least 0) values from stack slot f on, at keys 1 to n, and n at "n". */
createvarargtab :: fn(L : ptr[mut lua_State], f : StkId, n : i32) -> Result[void, Thrown] {
    key : TValue
    value : TValue
    t := luaH_new(L)?
    sethvalue2s(L, L.top.p, t)
    L.top.p += 1
    luaH_resize(L, t, cast[u32](n), 1)?
    setsvalue(L, &key, luaS_new(L, "n")?) // key is "n"
    setivalue(&value, cast[lua_Integer](n)) // value is n
    /*
     * No need to anchor the key: Due to the resize, the next operation
     * cannot trigger a garbage collection
     */
    luaH_set(L, t, &key, &value)? // t.n = n
    for i in 0..<n {
        luaH_setint(L, t, cast[lua_Integer](i + 1), s2v(L, f + cast[StkId](i)))?
    }
    luaC_checkGC(L)?
    return .Ok
}

/*
 ** initial stack:  func arg1 ... argn extra1 ...
 **                 ^ ci->func                    ^ L->top
 ** final stack: func nil ... nil extra1 ... func arg1 ... argn
 **                                          ^ ci->func
 **
 ** If 'luaD_checkstack' raises a stack-overflow error, the message
 ** handler should not have access to the varargs, as they are not
 ** properly initialized yet.
 */

/**
 * Moves a vararg call's function and fixed parameters above its extra arguments, which stay below as hidden ones,
 * and records their count, nextra, in ci: 0 until the stack has grown, so a message handler run for its stack
 * overflow sees no varargs.
 *
 * @return Raises a stack overflow or memory error.
 */
buildhiddenargs :: fn(
    L : ptr[mut lua_State],
    ci : ptr[mut CallInfo],
    p : ptr[Proto],
    totalargs : i32,
    nfixparams : i32,
    nextra : i32
) -> Result[void, Thrown] {
    // Upstream: 5.5.1 bug 10 (commit 0accc32969)
    ci.u.l.nextraargs = 0 // in case of errors
    luaD_checkstack(L, cast[i32](p.maxstacksize) + 1)?
    ci.u.l.nextraargs = nextra
    // copy function to the top of the stack, after extra arguments
    setobjs2s(L, L.top.p, ci.func.p)
    L.top.p += 1
    // move fixed parameters to after the copied function
    for i in 1..=nfixparams {
        setobjs2s(L, L.top.p, ci.func.p + cast[StkId](i))
        L.top.p += 1
        setnilvalue2s(L, ci.func.p + cast[StkId](i)) // erase original parameter (for GC)
    }
    ci.func.p += cast[StkId](totalargs + 1) // 'func' now lives after hidden arguments
    ci.top.p += cast[StkId](totalargs + 1)
    return .Ok
}

/**
 * Sets up a vararg function's call ci, its arguments from ci.func + 1 to L.top: with PF_VATAB, a vararg table of the
 * extra ones as the last parameter; else (PF_VAHID) the extra ones hidden below the moved frame, the vararg parameter
 * nil.
 *
 * @return Raises a stack overflow or memory error.
 */
luaT_adjustvarargs :: fn(L : ptr[mut lua_State], ci : ptr[mut CallInfo], p : ptr[Proto]) -> Result[void, Thrown] {
    totalargs := cast[i32](L.top.p - ci.func.p) - 1
    nfixparams := cast[i32](p.numparams)
    nextra := totalargs - nfixparams // number of extra arguments
    if (p.flag & PF_VATAB) != 0 {
        // does it need a vararg table?
        lua_assert((p.flag & PF_VAHID) == 0)
        createvarargtab(L, ci.func.p + cast[StkId](nfixparams) + 1, nextra)?
        // move table to proper place (last parameter)
        setobjs2s(L, ci.func.p + cast[StkId](nfixparams) + 1, L.top.p - 1)
    }
    else {
        // no table
        lua_assert((p.flag & PF_VAHID) != 0)
        buildhiddenargs(L, ci, p, totalargs, nfixparams, nextra)?
        // set vararg parameter to nil
        setnilvalue2s(L, ci.func.p + cast[StkId](nfixparams) + 1)
        lua_assert(L.top.p <= ci.top.p && ci.top.p <= L.stack_last.p)
    }
    return .Ok
}

/**
 * OP_GETVARG's lookup with no vararg table: stack slot ra gets hidden extra argument rc when rc is an integer (or a
 * float with an integer value) from 1 to their count, their count when rc is "n", else nil.
 *
 * Upstream: takes no L, passing NULL to setobjs2s; L here, since a stack slot is an index into L.stack.
 */
luaT_getvararg :: fn(L : ptr[mut lua_State], ci : ptr[mut CallInfo], ra : StkId, rc : ptr[mut TValue]) {
    nextra := ci.u.l.nextraargs
    n : lua_Integer = 0
    if tointegerns(rc, &n) {
        // integral value?
        if l_castS2U(n) - 1 < cast[lua_Unsigned](cast[u32](nextra)) {
            slot := ci.func.p - cast[StkId](nextra) + cast[StkId](n) - 1
            setobjs2s(L, ra, slot)
            return void
        }
    }
    else if ttisstring(rc) {
        // string value?
        len : usize = 0
        s := getlstr(tsvalue(rc), &len)
        // Bounds: s.count is len, which the prover can't see
        if len == 1 && s.count == 1 && s[0] == 'n' {
            // key is "n"?
            setivalue(s2v(L, ra), cast[lua_Integer](nextra))
            return void
        }
    }
    setnilvalue2s(L, ra) // else produce nil
}

/*
 ** Get the number of extra arguments in a vararg function. If vararg
 ** table has been optimized away, that number is in the call info.
 ** Otherwise, get the field 'n' from the vararg table and check that it
 ** has a proper value (non-negative integer not larger than the stack
 ** limit).
 */

/**
 * How many extra arguments ci's vararg function has: ci's count without a vararg table h, else h.n.
 *
 * @return From 0 to INT_MAX / 2; raises an error when h.n isn't an integer in that range.
 */
getnumargs :: fn(L : ptr[mut lua_State], ci : ptr[mut CallInfo], h : ptr[mut Table]?) -> Result[i32, Thrown] {
    t := h or_return .Ok(ci.u.l.nextraargs) // no vararg table?
    res : TValue
    // Upstream: INT_MAX/2
    if luaH_getshortstr(t, luaS_new(L, "n")?, &res) != LUA_VNUMINT
        || l_castS2U(ivalue(&res)) > cast[lua_Unsigned](0x7FFF_FFFF / 2) {
        return .Error(luaG_runerror(L, "vararg table has no proper 'n'"))
    }
    return .Ok(cast[i32](ivalue(&res)))
}

/*
 ** Get 'wanted' vararg arguments and put them in 'where'. 'vatab' is
 ** the register of the vararg table or -1 if there is no vararg table.
 */

/**
 * Copies wanted extra arguments of ci's vararg function to the stack from where on, padding with nil; all of them
 * when wanted is negative, setting L.top after them.
 *
 * @param vatab The vararg table's register, or -1 when the arguments are hidden in the stack.
 * @return Raises a stack overflow or memory error, or an error for a vararg table with no proper "n".
 */
luaT_getvarargs :: fn(
    L : ptr[mut lua_State],
    ci : ptr[mut CallInfo],
    where : StkId,
    wanted : i32,
    vatab : i32
) -> Result[void, Thrown] {
    h : ptr[mut Table]? = null
    if vatab >= 0 {
        vt := s2v(L, ci.func.p + cast[StkId](vatab) + 1)
        if !ttistable(vt) {
            /*
             * Upstream: no check (hvalue's lua_assert only); the vararg table's register is a local, which
             * debug.setlocal may set to anything, so a value that isn't a table raises the error indexing it would
             */
            return .Error(luaG_typeerror(L, vt, "index"))
        }
        h = hvalue(vt)
    }
    nargs := getnumargs(L, ci, h)? // number of available vararg args.
    touse : i32 = 0 // 'touse' is minimum between 'wanted' and 'nargs'
    wanting := wanted
    if wanting < 0 {
        touse = nargs
        wanting = nargs // get all extra arguments available
        checkstackp(L, nargs, where)? // ensure stack space
        L.top.p = where + cast[StkId](nargs) // next instruction will need top
    }
    else {
        touse = if nargs > wanting { wanting } else { nargs }
    }
    i : i32 = 0
    if h is_none {
        // no vararg table?
        loop {
            // get vararg values from the stack
            setobjs2s(L, where + cast[StkId](i), ci.func.p - cast[StkId](nargs) + cast[StkId](i))
            i += 1
        }
        while i < touse
    }
    else {
        // get vararg values from vararg table
        t := bit_cast[ptr[mut Table]](h)
        loop {
            tag := luaH_getint(t, cast[lua_Integer](i + 1), s2v(L, where + cast[StkId](i)))
            if tagisempty(tag) {
                setnilvalue2s(L, where + cast[StkId](i))
            }
            i += 1
        }
        while i < touse
    }
    loop {
        // complete required results with nil
        setnilvalue2s(L, where + cast[StkId](i))
        i += 1
    }
    while i < wanting
    return .Ok
}
