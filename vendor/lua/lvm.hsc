package lua

import intrinsics from "base:intrinsics"

/*
 * lvm.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Lua virtual machine
 */

/** Whether all of lvm.c is ported. */
LVM_PORTED :: true

F2Imod :: enum #backed_by(u8) {
    F2Ieq,
    F2Ifloor,
    F2Iceil,
}

/*
 * lvm.h's macros. intop(op, v1, v2), l_castU2S(l_castS2U(v1) op l_castS2U(v2)), is written out where it's used.
 */

/** Whether o converts to a string, for concatenation and string functions: a number (cvt2str, LUA_NOCVTN2S off). */
cvt2str :: fn(o : ptr[TValue]) -> bool {
    return ttisnumber(o)
}

/** Whether o may convert to a number, for arithmetic: a string, which must still be a numeral (cvt2num). */
cvt2num :: fn(o : ptr[TValue]) -> bool {
    return ttisstring(o)
}

/** How floats with a fraction are rounded to integers by default (LUA_FLOORN2I): they aren't, they fail. */
LUA_FLOORN2I :: F2Imod.F2Ieq

/**
 * o as a float, with string coercion (tonumber): a float, an integer converted, or a string holding a numeral.
 *
 * @param o Any value.
 * @param n Where the float goes; untouched on failure.
 * @return Whether o converted.
 */
tonumber :: fn(o : ptr[TValue], n : ptr[mut lua_Number]) -> bool {
    if ttisfloat(o) {
        n^ = fltvalue(o)
        return true
    }
    return luaV_tonumber_(o, n) != 0
}

/**
 * o as an integer, with string coercion (tointeger): an integer, a float with an integral value in range, or a string
 * holding such a numeral (LUA_FLOORN2I).
 *
 * @param o Any value.
 * @param i Where the integer goes; untouched on failure.
 * @return Whether o converted.
 */
tointeger :: fn(o : ptr[TValue], i : ptr[mut lua_Integer]) -> bool {
    if intrinsics.likely(ttisinteger(o)) {
        i^ = ivalue(o)
        return true
    }
    return luaV_tointeger(o, i, LUA_FLOORN2I) != 0
}

/**
 * The fast part of t[k] (luaV_fastget): a raw get by f when t is a table, without metamethods.
 *
 * Upstream: a macro assigning its tag argument; the tag is the result here.
 *
 * @param t Any value.
 * @param k The key, of the type f takes: luaH_get's ptr[TValue], luaH_getshortstr's ptr[mut TString].
 * @param res Where the value goes when t is a table holding k; untouched otherwise.
 * @param f The table's getter.
 * @return LUA_VNOTABLE when t isn't a table; else f's tag, empty (tagisempty) when k is absent, which
 *     luaV_finishget then finishes.
 */
luaV_fastget :: fn[K, F](t : ptr[TValue], k : K, res : ptr[mut TValue], f : F) -> lu_byte {
    return if !ttistable(t) { LUA_VNOTABLE } else { f(hvalue(t), k, res) }
}

/**
 * luaV_fastget for an integer key, through luaH_fastgeti (luaV_fastgeti).
 *
 * Upstream: a macro assigning its tag argument; the tag is the result here.
 *
 * @return LUA_VNOTABLE when t isn't a table; else the value's tag, empty when k is absent.
 */
luaV_fastgeti :: fn(t : ptr[TValue], k : lua_Integer, res : ptr[mut TValue]) -> lu_byte {
    if !ttistable(t) {
        return LUA_VNOTABLE
    }
    return luaH_fastgeti(hvalue(t), k, res)
}

/**
 * The fast part of t[k] = val (luaV_fastset): a raw set by f when t is a table and no __newindex can apply. On HOK
 * the caller still runs luaV_finishfastset (the barrier); on anything else, luaV_finishset with the code.
 *
 * Upstream: a macro assigning its hres argument; the code is the result here.
 *
 * @param k The key, of the type f takes: luaH_pset's ptr[TValue], luaH_psetshortstr's ptr[mut TString].
 * @param val The value, of the type f takes.
 * @param f The table's setter. k is #escaping, as luaH_psetshortstr's key is (stored in the table).
 * @return HNOTATABLE when t isn't a table; else f's code: HOK when set.
 */
luaV_fastset :: fn[K, V, F](t : ptr[TValue], k #escaping : K, val : V, f : F) -> i32 {
    return if !ttistable(t) { HNOTATABLE } else { f(hvalue(t), k, val) }
}

/**
 * luaV_fastset for an integer key, through luaH_fastseti (luaV_fastseti).
 *
 * Upstream: a macro assigning its hres argument; the code is the result here.
 *
 * @return HNOTATABLE when t isn't a table; else luaH_fastseti's code: HOK when set.
 */
luaV_fastseti :: fn(t : ptr[TValue], k : lua_Integer, val : ptr[mut TValue]) -> i32 {
    if !ttistable(t) {
        return HNOTATABLE
    }
    return luaH_fastseti(hvalue(t), k, val)
}

/** What a fast set that gave HOK still does (luaV_finishfastset): the barrier for table t, now holding v. */
luaV_finishfastset :: fn(L : ptr[mut lua_State], t : ptr[TValue], v : ptr[TValue]) {
    luaC_barrierback(L, gcvalue(t), v)
}

/**
 * Float n of number o, without string coercion (tonumberns).
 *
 * @param o Any value.
 * @param n Where the float goes: o's float, or its integer converted; untouched for anything else.
 * @return Whether o was a number.
 */
tonumberns :: fn(o : ptr[TValue], n : ptr[mut lua_Number]) -> bool {
    if ttisfloat(o) {
        n^ = fltvalue(o)
        return true
    }
    if ttisinteger(o) {
        n^ = cast[lua_Number](ivalue(o))
        return true
    }
    return false
}

/**
 * Integer i of number o, without string coercion (tointegerns): an integer, or a float with an integral value in
 * lua_Integer's range (LUA_FLOORN2I).
 *
 * @param o Any value.
 * @param i Where the integer goes; untouched on failure.
 * @return Whether o converted.
 */
tointegerns :: fn(o : ptr[TValue], i : ptr[mut lua_Integer]) -> bool {
    if intrinsics.likely(ttisinteger(o)) {
        i^ = ivalue(o)
        return true
    }
    return luaV_tointegerns(o, i, LUA_FLOORN2I) != 0
}

/** x shifted right by y bits, logically; a negative y shifts left (luaV_shiftr). See luaV_shiftl. */
luaV_shiftr :: fn(x : lua_Integer, y : lua_Integer) -> lua_Integer {
    return luaV_shiftl(x, l_castU2S(0 - l_castS2U(y)))
}

// limit for table tag-method chains (to avoid infinite loops)
MAXTAGLOOP :: 2000

/*
 * Upstream: plan 9.5, an addition. What the VM's loops over a string's bytes charge the budget, before the work: the
 * comparisons of long strings (==, <, <=, a table's long string key found), a string read as a numeral, and the steps
 * of an __index or __newindex chain past its first table. A step is about an instruction's time (2 to 4 ns); measured
 * on the port (-O2, lua_assert off, x86-64): luaS_eqstr's memcmp 0.26 ns a byte (lstate.hsc's LUAI_SCANBYTES), l_strcmp
 * 0.47 ns a byte and 1.5 ns a byte of '\0's (each a segment of its own), luaO_str2num 0.2 to 0.8 ns a byte, a chain's
 * step about 10 ns. A comparison is charged its shorter string's whole length, however soon the bytes differ. Each is
 * charged in the core, the state's lock held (luaE_budgetcharge); lapi.hsc's luai_strtoncharge and luai_lngkeycharge
 * charge for the library.
 */

/** Bytes l_strcmp compares for each budget step. */
STRCMP_BYTES : u64 : 4

/** Bytes of a string luaO_str2num reads as a numeral for each budget step (l_strton, lua_stringtonumber). */
STRTON_BYTES : u64 : 4

/** Steps for each table an __index or __newindex chain goes on to (luaV_finishget, luaV_finishset). */
TAGLOOP_STEPS : u64 : 4

/**
 * Charges the budget of L's state for reading string obj as a numeral (l_strton): a step for each STRTON_BYTES bytes;
 * nothing when obj isn't a string or there's no budget.
 *
 * Upstream: plan 9.5, an addition.
 *
 * @return Raises "budget exceeded" (luaE_budgetcharge) when the budget hasn't the steps left, before the reading.
 */
luaV_strtoncharge :: fn(L : ptr[mut lua_State], obj : ptr[TValue]) -> Result[void, Thrown] {
    if ttisstring(obj) && G(L).budget >= 0 {
        luaE_budgetcharge(L, cast[u64](tsslen(tsvalue(obj))) / STRTON_BYTES)?
    }
    return .Ok
}

/**
 * Charges the budget of L's state for finding key in a table, when it's a long string, which a key found is compared
 * with byte by byte (luaS_eqstr): a step for each LUAI_SCANBYTES bytes; nothing for any other key or with no budget.
 *
 * Upstream: plan 9.5, an addition.
 *
 * @return Raises "budget exceeded" (luaE_budgetcharge) when the budget hasn't the steps left, before the lookup.
 */
luaV_lngkeycharge :: fn(L : ptr[mut lua_State], key : ptr[TValue]) -> Result[void, Thrown] {
    if ttislngstring(key) && G(L).budget >= 0 {
        luaE_budgetcharge(L, cast[u64](tsslen(tsvalue(key))) / LUAI_SCANBYTES)?
    }
    return .Ok
}

/**
 * Charges the budget of L's state for ordering strings l and r (l_strcmp) when either is long: a step for each
 * STRCMP_BYTES bytes of the shorter; nothing for two short strings (at most LUAI_MAXSHORTLEN bytes) or with no budget.
 *
 * Upstream: plan 9.5, an addition.
 *
 * @return Raises "budget exceeded" (luaE_budgetcharge) when the budget hasn't the steps left, before the comparison.
 */
strcmpcharge :: fn(L : ptr[mut lua_State], l : ptr[TString], r : ptr[TString]) -> Result[void, Thrown] {
    if (l.tt == LUA_VLNGSTR || r.tt == LUA_VLNGSTR) && G(L).budget >= 0 {
        luaE_budgetcharge(L, cast[u64](min(tsslen(l), tsslen(r))) / STRCMP_BYTES)?
    }
    return .Ok
}

/*
 ** 'l_intfitsf' checks whether a given integer is in the range that
 ** can be converted to a float without rounding. Used in comparisons.
 */

// number of bits in the mantissa of a float
NBM :: 53

/*
 * Upstream checks under #if whether some integers may not fit in a float; with 64-bit integers and doubles they
 * don't, so the first branch is the one kept.
 */

// limit for integers that fit in a float
MAXINTFITSF : lua_Unsigned : cast[lua_Unsigned](1) << NBM

/** Whether integer i converts to a float without rounding: it's in [-MAXINTFITSF, MAXINTFITSF] (l_intfitsf). */
l_intfitsf :: fn(i : lua_Integer) -> bool {
    // check whether 'i' is in the interval [-MAXINTFITSF, MAXINTFITSF]
    return (MAXINTFITSF + l_castS2U(i)) <= (2 * MAXINTFITSF)
}

/*
 ** Try to convert a value from string to a number value.
 ** If the value is not a string or is a string not representing
 ** a valid numeral (or if coercions from strings to numbers
 ** are disabled via macro 'cvt2num'), do not modify 'result'
 ** and return 0.
 */
/**
 * String obj's numeral as a number, an integer or a float as it reads (luaO_str2num).
 *
 * @param obj Any value; a string converts only when all of it, '\0's included, is one numeral (spaces around it
 *     allowed).
 * @param result Where the number goes, never obj; untouched on failure.
 * @return 1 if it converted, 0 if obj isn't a string or isn't a numeral.
 */
l_strton :: fn(obj : ptr[TValue], result : ptr[mut TValue]) -> i32 {
    lua_assert(obj != cast[ptr[TValue]](result))
    if !cvt2num(obj) {
        // is object not a string?
        return 0
    }
    else {
        st := tsvalue(obj)
        stlen : usize
        getlstr(st, &stlen)
        return if luaO_str2num(getstring(st), result) == stlen + 1 { 1 } else { 0 }
    }
}

/*
 ** Try to convert a value to a float. The float case is already handled
 ** by the macro 'tonumber'.
 */
/**
 * obj as a float when it isn't one already (luaV_tonumber_, the slow part of tonumber): an integer converted, or a
 * string's numeral (l_strton) converted.
 *
 * @param n Where the float goes; untouched on failure.
 * @return 1 if it converted, 0 if not (a float obj included: tonumber handles those).
 */
luaV_tonumber_ :: fn(obj : ptr[TValue], n : ptr[mut lua_Number]) -> i32 {
    v : TValue
    if ttisinteger(obj) {
        n^ = cast[lua_Number](ivalue(obj))
        return 1
    }
    else if l_strton(obj, &v) != 0 {
        // string coercible to number?
        n^ = nvalue(&v) // convert result of 'luaO_str2num' to a float
        return 1
    }
    else {
        return 0 // conversion failed
    }
}

/*
 ** try to convert a float to an integer, rounding according to 'mode'.
 */
/**
 * n as an integer, rounded as mode says: F2Ieq only when n has no fraction, F2Ifloor down, F2Iceil up.
 *
 * @param p Where the integer goes when there's one; untouched otherwise.
 * @return 1 when n converts (it's within lua_Integer's range after rounding), 0 when it doesn't: NaN, infinities, too
 *     large, or a fraction with F2Ieq.
 */
luaV_flttointeger :: fn(n : lua_Number, p : ptr[mut lua_Integer], mode : F2Imod) -> i32 {
    f := l_floor(n)
    if n != f {
        // not an integral value?
        if mode == .F2Ieq {
            return 0 // fails if mode demands integral value
        }
        else if mode == .F2Iceil {
            // needs ceiling?
            f += 1 // convert floor to ceiling (remember: n != f)
        }
    }
    return if lua_numbertointeger(f, p) { 1 } else { 0 }
}

/*
 ** try to convert a value to an integer, rounding according to 'mode',
 ** without string coercion.
 ** ("Fast track" handled by macro 'tointegerns'.)
 */
/**
 * obj as an integer, a float rounded as mode says (luaV_flttointeger); strings aren't converted.
 *
 * @param obj Any value.
 * @param p Where the integer goes; untouched on failure.
 * @return 1 if it converted, 0 if obj isn't a number or its float doesn't convert.
 */
luaV_tointegerns :: fn(obj : ptr[TValue], p : ptr[mut lua_Integer], mode : F2Imod) -> i32 {
    if ttisfloat(obj) {
        return luaV_flttointeger(fltvalue(obj), p, mode)
    }
    else if ttisinteger(obj) {
        p^ = ivalue(obj)
        return 1
    }
    else {
        return 0
    }
}

/*
 ** try to convert a value to an integer.
 */
/**
 * obj as an integer, with string coercion: a string's numeral is read first (l_strton), then converted as
 * luaV_tointegerns converts numbers, a float rounded as mode says.
 *
 * @param p Where the integer goes; untouched on failure.
 * @return 1 if it converted, 0 if not.
 */
luaV_tointeger :: fn(obj : ptr[TValue], p : ptr[mut lua_Integer], mode : F2Imod) -> i32 {
    v : TValue
    o := obj
    if l_strton(obj, &v) != 0 {
        // does 'obj' point to a numerical string?
        o = &v // change it to point to its corresponding number
    }
    return luaV_tointegerns(o, p, mode)
}

/*
 ** Try to convert a 'for' limit to an integer, preserving the semantics
 ** of the loop. Return true if the loop must not run; otherwise, '*p'
 ** gets the integer limit.
 ** (The following explanation assumes a positive step; it is valid for
 ** negative steps mutatis mutandis.)
 ** If the limit is an integer or can be converted to an integer,
 ** rounding down, that is the limit.
 ** Otherwise, check whether the limit can be converted to a float. If
 ** the float is too large, clip it to LUA_MAXINTEGER.  If the float
 ** is too negative, the loop should not run, because any initial
 ** integer value is greater than such limit; so, the function returns
 ** true to signal that. (For this latter case, no integer limit would be
 ** correct; even a limit of LUA_MININTEGER would run the loop once for
 ** an initial value equal to LUA_MININTEGER.)
 */
forlimit :: fn(
    L : ptr[mut lua_State],
    init : lua_Integer,
    lim : ptr[TValue],
    p : ptr[mut lua_Integer],
    step : lua_Integer
) -> Result[i32, Thrown] {
    luaV_strtoncharge(L, lim)? // Upstream: plan 9.5, an addition
    if luaV_tointeger(lim, p, if step < 0 { F2Imod.F2Iceil } else { F2Imod.F2Ifloor }) == 0 {
        // not coercible to in integer
        flim : lua_Number // try to convert to float
        if !tonumber(lim, &flim) {
            // cannot convert to float?
            return .Error(luaG_forerror(L, lim, "limit"))
        }
        // else 'flim' is a float out of integer bounds
        if 0 < flim {
            // if it is positive, it is too large
            if step < 0 {
                return .Ok(1) // initial value must be less than it
            }
            p^ = LUA_MAXINTEGER // truncate
        }
        else if 0 > flim {
            /*
             * if it is negative, it is too small
             * Upstream: 5.5.1 bug 2 (commit e8533201cd), a NaN limit no longer lands here
             */
            if step > 0 {
                return .Ok(1) // initial value must be greater than it
            }
            p^ = LUA_MININTEGER // truncate
        }
        else {
            return .Ok(1) // limit is NaN (neither 0 nor positive nor negative); Upstream: 5.5.1 bug 2
        }
    }
    // not to run?
    return .Ok(if (if step > 0 { init > p^ } else { init < p^ }) { 1 } else { 0 })
}

/*
 ** Prepare a numerical for loop (opcode OP_FORPREP).
 ** Before execution, stack is as follows:
 **   ra     : initial value
 **   ra + 1 : limit
 **   ra + 2 : step
 ** Return true to skip the loop. Otherwise,
 ** after preparation, stack will be as follows:
 **   ra     : loop counter (integer loops) or limit (float loops)
 **   ra + 1 : step
 **   ra + 2 : control variable
 */
/**
 * Prepares a numerical for loop at register A of OP_FORPREP i: initial value, limit and step become the integer
 * loop's count, step and control variable, or the float loop's limit, step and control variable, all floats.
 *
 * Upstream: takes ra; the frame view and the instruction here, so A to A + 2 are reached through R (reg).
 *
 * @param R The running frame's view (frameregs).
 * @param i The OP_FORPREP instruction.
 * @return 1 to skip the loop, 0 to run it. Raises "'for' step is zero", or "'for' initial value must be a number"
 *     and its kin (luaG_forerror) for a value that isn't a number.
 */
forprep :: fn(L : ptr[mut lua_State], R : mut StackValue[], i : Instruction) -> Result[i32, Thrown] {
    a := GETARG_A(i)
    pinit := reg(R, a)
    plimit := reg(R, a + 1)
    pstep := reg(R, a + 2)
    if ttisinteger(pinit) && ttisinteger(pstep) {
        // integer loop?
        init := ivalue(pinit)
        step := ivalue(pstep)
        limit : lua_Integer
        if step == 0 {
            return .Error(luaG_runerror(L, "'for' step is zero"))
        }
        if forlimit(L, init, plimit, &limit, step)? != 0 {
            return .Ok(1) // skip the loop
        }
        else {
            // prepare loop counter
            count : lua_Unsigned
            if step > 0 {
                // ascending loop?
                count = l_castS2U(limit) - l_castS2U(init)
                if step != 1 {
                    // avoid division in the too common case
                    count /= l_castS2U(step)
                }
            }
            else {
                // step < 0; descending loop
                count = l_castS2U(init) - l_castS2U(limit)
                // 'step+1' avoids negating 'mininteger'
                count /= l_castS2U(-(step + 1)) + 1
            }
            // use 'chgivalue' for places that for sure had integers
            chgivalue(pinit, l_castU2S(count)) // change init to count
            setivalue(plimit, step) // change limit to step
            chgivalue(pstep, init) // change step to init
        }
    }
    else {
        // try making all values floats
        init : lua_Number
        limit : lua_Number
        step : lua_Number
        // Upstream: plan 9.5, an addition: strings read as numerals charged first
        luaV_strtoncharge(L, plimit)?
        luaV_strtoncharge(L, pstep)?
        luaV_strtoncharge(L, pinit)?
        if !tonumber(plimit, &limit) {
            return .Error(luaG_forerror(L, plimit, "limit"))
        }
        if !tonumber(pstep, &step) {
            return .Error(luaG_forerror(L, pstep, "step"))
        }
        if !tonumber(pinit, &init) {
            return .Error(luaG_forerror(L, pinit, "initial value"))
        }
        if step == 0 {
            return .Error(luaG_runerror(L, "'for' step is zero"))
        }
        // Upstream: 5.5.1 bug 2 (commit e8533201cd), the test negated so a NaN skips the loop
        if !(if 0 >= step { init >= limit } else { limit >= init }) {
            return .Ok(1) // skip the loop
        }
        else {
            // make sure all values are floats
            setfltvalue(pinit, limit)
            setfltvalue(plimit, step)
            setfltvalue(pstep, init) // control variable
        }
    }
    return .Ok(0)
}

/*
 ** Execute a step of a float numerical for loop, returning
 ** true iff the loop must continue. (The integer case is
 ** written inline with opcode OP_FORLOOP, for performance.)
 */
/**
 * Steps the float loop forprep prepared at register A of OP_FORLOOP i: adds the step (A + 1) to the control variable
 * (A + 2) while it stays within the limit (A).
 *
 * Upstream: takes ra; the frame view and the instruction here, so A to A + 2 are reached through R (reg).
 *
 * @param R The running frame's view (frameregs).
 * @param i The OP_FORLOOP instruction.
 * @return 1 to run the body again (the control variable updated), 0 to leave the loop (left as it was).
 */
floatforloop :: fn(L : ptr[mut lua_State], R : mut StackValue[], i : Instruction) -> i32 {
    a := GETARG_A(i)
    /*
     * Upstream: fltvalue on A to A + 2 and chgfltvalue on A + 2, which forprep left floats; but the loop's body may
     * have changed them (debug.setlocal), so they're read as floats whatever they hold, and A + 2 set with its tag
     */
    step := reg(R, a + 1).value_.n
    limit := reg(R, a).value_.n
    idx := reg(R, a + 2).value_.n // control variable
    idx = luai_numadd(L, idx, step) // increment index
    if (if 0 < step { idx <= limit } else { limit <= idx }) {
        setfltvalue(reg(R, a + 2), idx) // update control variable
        return 1 // jump back
    }
    else {
        return 0 // finish the loop
    }
}

/*
 ** Finish the table access 'val = t[key]' and return the tag of the result.
 */
luaV_finishget :: fn(
    L : ptr[mut lua_State],
    t : ptr[TValue],
    key : ptr[mut TValue],
    val : StkId,
    tag : lu_byte
) -> Result[lu_byte, Thrown] {
    tm : ptr[TValue] // metamethod
    tag_ := tag
    t_ := t
    for loop_ in 0..<MAXTAGLOOP {
        // counter to avoid infinite loops
        if tag_ == LUA_VNOTABLE {
            // 't' is not a table?
            lua_assert(!ttistable(t_))
            tm = luaT_gettmbyobj(L, t_, .TM_INDEX)
            if intrinsics.unlikely(notm(tm)) {
                return .Error(luaG_typeerror(L, t_, "index")) // no metamethod
            }
            // else will try the metamethod
        }
        else {
            // 't' is a table
            mm := fasttm(L, hvalue(t_).metatable, .TM_INDEX) // table's metamethod
            if mm is_none {
                // no metamethod?
                setnilvalue2s(L, val) // result is nil
                return .Ok(LUA_VNIL)
            }
            tm = bit_cast[ptr[TValue]](mm)
            // else will try the metamethod
        }
        if ttisfunction(tm) {
            // is metamethod a function?
            return .Ok(luaT_callTMres(L, tm, t_, key, val)?) // call it; return tag of the result
        }
        t_ = tm // else try to access 'tm[key]'
        // Upstream: plan 9.5, an addition: each table of the chain charged, a long string key's bytes too
        luaE_budgetcharge(L, TAGLOOP_STEPS)?
        luaV_lngkeycharge(L, key)?
        tag_ = luaV_fastget(t_, key, s2v(L, val), luaH_get)
        if !tagisempty(tag_) {
            return .Ok(tag_) // done
        }
        // else repeat (tail call 'luaV_finishget')
    }
    return .Error(luaG_runerror(L, "'__index' chain too long; possible loop"))
}

/*
 ** Finish a table assignment 't[key] = val'.
 ** About anchoring the table before the call to 'luaH_finishset':
 ** This call may trigger an emergency collection. When loop>0,
 ** the table being accessed is a field in some metatable. If this
 ** metatable is weak and the table is not anchored, this collection
 ** could collect that table while it is being updated.
 */
luaV_finishset :: fn(
    L : ptr[mut lua_State],
    t : ptr[TValue],
    key : ptr[mut TValue],
    val : ptr[mut TValue],
    hres : i32
) -> Result[void, Thrown] {
    t_ := t
    hres_ := hres
    for loop_ in 0..<MAXTAGLOOP {
        // counter to avoid infinite loops
        tm : ptr[TValue] // '__newindex' metamethod
        if hres_ != HNOTATABLE {
            // is 't' a table?
            h := hvalue(t_) // save 't' table
            mm := fasttm(L, h.metatable, .TM_NEWINDEX) // get metamethod
            if mm is_none {
                // no metamethod?
                sethvalue2s(L, L.top.p, h) // anchor 't'
                L.top.p += 1 // assume EXTRA_STACK
                luaH_finishset(L, h, key, val, hres_)? // set new value
                L.top.p -= 1
                invalidateTMcache(h)
                luaC_barrierback(L, obj2gco(h), val)
                return .Ok
            }
            tm = bit_cast[ptr[TValue]](mm)
            // else will try the metamethod
        }
        else {
            // not a table; check metamethod
            tm = luaT_gettmbyobj(L, t_, .TM_NEWINDEX)
            if intrinsics.unlikely(notm(tm)) {
                return .Error(luaG_typeerror(L, t_, "index"))
            }
        }
        // try the metamethod
        if ttisfunction(tm) {
            luaT_callTM(L, tm, t_, key, val)?
            return .Ok
        }
        t_ = tm // else must repeat assignment over 'tm'
        // do the equivalent to 'luaV_fastset', but saving 'h'
        if !ttistable(t_) {
            hres_ = HNOTATABLE
        }
        else {
            h := hvalue(t_) // next call can change the value at 't'
            // Upstream: plan 9.5, an addition: each table of the chain charged, a long string key's bytes too
            luaE_budgetcharge(L, TAGLOOP_STEPS)?
            luaV_lngkeycharge(L, key)?
            hres_ = luaH_pset(h, key, val)
            if hres_ == HOK {
                luaC_barrierback(L, obj2gco(h), val) // luaV_finishfastset
                return .Ok // done
            }
        }
        // else 'return luaV_finishset(L, t, key, val, hres)' (loop)
    }
    return .Error(luaG_runerror(L, "'__newindex' chain too long; possible loop"))
}

/*
 ** Compare two strings 'ts1' x 'ts2', returning an integer less-equal-
 ** -greater than zero if 'ts1' is less-equal-greater than 'ts2'.
 ** The code is a little tricky because it allows '\0' in the strings
 ** and it uses 'strcoll' (to respect locales) for each segment
 ** of the strings. Note that segments can compare equal but still
 ** have different lengths.
 */
/**
 * ts1 compared with ts2 byte by byte, '\0's included: negative, zero or positive as ts1 is less than, equal to or
 * greater than ts2. A string that's a prefix of the other is the lesser.
 */
l_strcmp :: fn(ts1 : ptr[TString], ts2 : ptr[TString]) -> i32 {
    rl1 : usize // real length
    s1 := getlstr(ts1, &rl1)
    rl2 : usize
    s2 := getlstr(ts2, &rl2)
    /*
     * Upstream: s1 and s2 are pointers moved past each segment; views here, cut after each segment, rl1 and rl2 their
     * counts
     */
    loop {
        // for each segment
        temp := l_strcoll(s1, s2)
        if temp != 0 {
            // not equal?
            return temp // done
        }
        else {
            // strings are equal up to a '\0'
            zl1 := cstr_len(bytes_string(s1)) // index of first '\0' in 's1'
            zl2 := cstr_len(bytes_string(s2)) // index of first '\0' in 's2'
            if zl2 == rl2 {
                // 's2' is finished?
                return if zl1 == rl1 { 0 } else { 1 } // check 's1'
            }
            else if zl1 == rl1 {
                // 's1' is finished?
                return -1 // 's1' is less than 's2' ('s2' is not finished)
            }
            // both strings longer than 'zl'; go on comparing after the '\0'
            zl1 += 1
            zl2 += 1
            if zl1 > s1.count || zl2 > s2.count {
                // Bounds: each '\0' found is inside its view, so the byte after it is at most its count
                abort_state("l_strcmp: a segment past its string")
            }
            s1 = s1[zl1..]
            rl1 -= zl1
            s2 = s2[zl2..]
            rl2 -= zl2
        }
    }
}

/**
 * The '\0'-terminated texts at the start of s1 and s2 compared (l_strcoll): negative, zero or positive as s1's is
 * less than, equal to or greater than s2's. Each text ends at its first '\0' or its view's end.
 *
 * Upstream: strcoll, which follows the C library's locale; the port has none, so this is the "C" locale's order,
 * strcmp's: bytes compared as unsigned.
 */
l_strcoll :: fn(s1 : u8[], s2 : u8[]) -> i32 {
    i : usize = 0
    loop {
        c1 : i32 = if i < s1.count { cast[i32](s1[i]) } else { 0 }
        c2 : i32 = if i < s2.count { cast[i32](s2[i]) } else { 0 }
        if c1 != c2 {
            return c1 - c2
        }
        if c1 == 0 {
            return 0
        }
        i += 1
    }
}

/*
 ** Check whether integer 'i' is less than float 'f'. If 'i' has an
 ** exact representation as a float ('l_intfitsf'), compare numbers as
 ** floats. Otherwise, use the equivalence 'i < f <=> i < ceil(f)'.
 ** If 'ceil(f)' is out of integer range, either 'f' is greater than
 ** all integers or less than all integers.
 ** (The test with 'l_intfitsf' is only for performance; the else
 ** case is correct for all values, but it is slow due to the conversion
 ** from float to int.)
 ** When 'f' is NaN, comparisons must result in false.
 */
/** Whether i < f, exactly: 1 or 0; 0 for f NaN. */
LTintfloat :: fn(i : lua_Integer, f : lua_Number) -> i32 {
    if l_intfitsf(i) {
        return if cast[lua_Number](i) < f { 1 } else { 0 } // compare them as floats
    }
    else {
        // i < f <=> i < ceil(f)
        fi : lua_Integer
        if luaV_flttointeger(f, &fi, .F2Iceil) != 0 {
            // fi = ceil(f)
            return if i < fi { 1 } else { 0 } // compare them as integers
        }
        else {
            // 'f' is either greater or less than all integers
            return if f > 0 { 1 } else { 0 } // greater?
        }
    }
}

/*
 ** Check whether integer 'i' is less than or equal to float 'f'.
 ** See comments on previous function.
 */
/** Whether i <= f, exactly: 1 or 0; 0 for f NaN. */
LEintfloat :: fn(i : lua_Integer, f : lua_Number) -> i32 {
    if l_intfitsf(i) {
        return if cast[lua_Number](i) <= f { 1 } else { 0 } // compare them as floats
    }
    else {
        // i <= f <=> i <= floor(f)
        fi : lua_Integer
        if luaV_flttointeger(f, &fi, .F2Ifloor) != 0 {
            // fi = floor(f)
            return if i <= fi { 1 } else { 0 } // compare them as integers
        }
        else {
            // 'f' is either greater or less than all integers
            return if f > 0 { 1 } else { 0 } // greater?
        }
    }
}

/*
 ** Check whether float 'f' is less than integer 'i'.
 ** See comments on previous function.
 */
/** Whether f < i, exactly: 1 or 0; 0 for f NaN. */
LTfloatint :: fn(f : lua_Number, i : lua_Integer) -> i32 {
    if l_intfitsf(i) {
        return if f < cast[lua_Number](i) { 1 } else { 0 } // compare them as floats
    }
    else {
        // f < i <=> floor(f) < i
        fi : lua_Integer
        if luaV_flttointeger(f, &fi, .F2Ifloor) != 0 {
            // fi = floor(f)
            return if fi < i { 1 } else { 0 } // compare them as integers
        }
        else {
            // 'f' is either greater or less than all integers
            return if f < 0 { 1 } else { 0 } // less?
        }
    }
}

/*
 ** Check whether float 'f' is less than or equal to integer 'i'.
 ** See comments on previous function.
 */
/** Whether f <= i, exactly: 1 or 0; 0 for f NaN. */
LEfloatint :: fn(f : lua_Number, i : lua_Integer) -> i32 {
    if l_intfitsf(i) {
        return if f <= cast[lua_Number](i) { 1 } else { 0 } // compare them as floats
    }
    else {
        // f <= i <=> ceil(f) <= i
        fi : lua_Integer
        if luaV_flttointeger(f, &fi, .F2Iceil) != 0 {
            // fi = ceil(f)
            return if fi <= i { 1 } else { 0 } // compare them as integers
        }
        else {
            // 'f' is either greater or less than all integers
            return if f < 0 { 1 } else { 0 } // less?
        }
    }
}

/*
 ** Return 'l < r', for numbers.
 */
/** Whether number l < number r, integers and floats compared exactly: 1 or 0. */
LTnum :: fn(l : ptr[TValue], r : ptr[TValue]) -> i32 {
    lua_assert(ttisnumber(l) && ttisnumber(r))
    if ttisinteger(l) {
        li := ivalue(l)
        if ttisinteger(r) {
            return if li < ivalue(r) { 1 } else { 0 } // both are integers
        }
        else {
            // 'l' is int and 'r' is float
            return LTintfloat(li, fltvalue(r)) // l < r ?
        }
    }
    else {
        lf := fltvalue(l) // 'l' must be float
        if ttisfloat(r) {
            return if lf < fltvalue(r) { 1 } else { 0 } // both are float
        }
        else {
            // 'l' is float and 'r' is int
            return LTfloatint(lf, ivalue(r))
        }
    }
}

/*
 ** Return 'l <= r', for numbers.
 */
/** Whether number l <= number r, integers and floats compared exactly: 1 or 0. */
LEnum :: fn(l : ptr[TValue], r : ptr[TValue]) -> i32 {
    lua_assert(ttisnumber(l) && ttisnumber(r))
    if ttisinteger(l) {
        li := ivalue(l)
        if ttisinteger(r) {
            return if li <= ivalue(r) { 1 } else { 0 } // both are integers
        }
        else {
            // 'l' is int and 'r' is float
            return LEintfloat(li, fltvalue(r)) // l <= r ?
        }
    }
    else {
        lf := fltvalue(l) // 'l' must be float
        if ttisfloat(r) {
            return if lf <= fltvalue(r) { 1 } else { 0 } // both are float
        }
        else {
            // 'l' is float and 'r' is int
            return LEfloatint(lf, ivalue(r))
        }
    }
}

/*
 ** return 'l < r' for non-numbers.
 */
/**
 * Whether l < r when they aren't both numbers: strings by l_strcmp, anything else by __lt.
 *
 * @return 1 or 0; raises an order error when there's no __lt, what __lt raises, or for a long string "budget
 *     exceeded" (strcmpcharge) before comparing.
 */
lessthanothers :: fn(L : ptr[mut lua_State], l : ptr[TValue], r : ptr[TValue]) -> Result[i32, Thrown] {
    lua_assert(!ttisnumber(l) || !ttisnumber(r))
    if ttisstring(l) && ttisstring(r) {
        // both are strings?
        strcmpcharge(L, tsvalue(l), tsvalue(r))? // Upstream: plan 9.5, an addition
        return .Ok(if l_strcmp(tsvalue(l), tsvalue(r)) < 0 { 1 } else { 0 })
    }
    else {
        return luaT_callorderTM(L, l, r, .TM_LT)
    }
}

/*
 ** Main operation less than; return 'l < r'.
 */
/**
 * Lua's l < r: numbers exactly (LTnum), strings by their bytes, anything else by __lt.
 *
 * @return 1 or 0; raises an order error when there's no __lt, or what __lt raises.
 */
luaV_lessthan :: fn(L : ptr[mut lua_State], l : ptr[TValue], r : ptr[TValue]) -> Result[i32, Thrown] {
    if ttisnumber(l) && ttisnumber(r) {
        // both operands are numbers?
        return .Ok(LTnum(l, r))
    }
    else {
        return lessthanothers(L, l, r)
    }
}

/*
 ** return 'l <= r' for non-numbers.
 */
/**
 * Whether l <= r when they aren't both numbers: strings by l_strcmp, anything else by __le.
 *
 * @return 1 or 0; raises an order error when there's no __le, what __le raises, or for a long string "budget
 *     exceeded" (strcmpcharge) before comparing.
 */
lessequalothers :: fn(L : ptr[mut lua_State], l : ptr[TValue], r : ptr[TValue]) -> Result[i32, Thrown] {
    lua_assert(!ttisnumber(l) || !ttisnumber(r))
    if ttisstring(l) && ttisstring(r) {
        // both are strings?
        strcmpcharge(L, tsvalue(l), tsvalue(r))? // Upstream: plan 9.5, an addition
        return .Ok(if l_strcmp(tsvalue(l), tsvalue(r)) <= 0 { 1 } else { 0 })
    }
    else {
        return luaT_callorderTM(L, l, r, .TM_LE)
    }
}

/*
 ** Main operation less than or equal to; return 'l <= r'.
 */
/**
 * Lua's l <= r: numbers exactly (LEnum), strings by their bytes, anything else by __le.
 *
 * @return 1 or 0; raises an order error when there's no __le, or what __le raises.
 */
luaV_lessequal :: fn(L : ptr[mut lua_State], l : ptr[TValue], r : ptr[TValue]) -> Result[i32, Thrown] {
    if ttisnumber(l) && ttisnumber(r) {
        // both operands are numbers?
        return .Ok(LEnum(l, r))
    }
    else {
        return lessequalothers(L, l, r)
    }
}

/*
 ** Main operation for equality of Lua values; return 't1 == t2'.
 ** L == NULL means raw equality (no metamethods)
 */
/**
 * Whether t1 == t2: an integer and a float equal when the float has the integer's value, strings by their bytes,
 * tables and full userdata by identity or else, when L is given, by their __eq metamethod.
 *
 * @param L The thread to call __eq on, and whose state's budget two long strings of one length are charged
 *     (luaV_lngkeycharge); null for raw equality, which never raises and charges nothing.
 * @return 1 if equal, 0 if not; raises what __eq raises, or "budget exceeded" before comparing two long strings.
 */
luaV_equalobj :: fn(L : ptr[mut lua_State]?, t1 : ptr[TValue], t2 : ptr[TValue]) -> Result[i32, Thrown] {
    tm : ptr[TValue]? = null
    if ttype(t1) != ttype(t2) {
        // not the same type?
        return .Ok(0)
    }
    else if ttypetag(t1) != ttypetag(t2) {
        // Upstream: a switch on LUA_V constants
        tag := ttypetag(t1)
        if tag == cast[i32](LUA_VNUMINT) {
            // integer == float?
            /*
             * integer and float can only be equal if float has an integer
             * value equal to the integer
             */
            i2 : lua_Integer
            return .Ok(if luaV_flttointeger(fltvalue(t2), &i2, .F2Ieq) != 0 && ivalue(t1) == i2 { 1 } else { 0 })
        }
        else if tag == cast[i32](LUA_VNUMFLT) {
            // float == integer?
            i1 : lua_Integer // see comment in previous case
            return .Ok(if luaV_flttointeger(fltvalue(t1), &i1, .F2Ieq) != 0 && i1 == ivalue(t2) { 1 } else { 0 })
        }
        else if tag == cast[i32](LUA_VSHRSTR) || tag == cast[i32](LUA_VLNGSTR) {
            /*
             * compare two strings with different variants: they can be
             * equal when one string is a short string and the other is
             * an external string
             */
            return .Ok(luaS_eqstr(tsvalue(t1), tsvalue(t2)))
        }
        else {
            /*
             * only numbers (integer/float) and strings (long/short) can have
             * equal values with different variants
             */
            return .Ok(0)
        }
    }
    else {
        /*
         * equal variants
         * Upstream: a switch on LUA_V constants
         */
        tag := ttypetag(t1)
        if tag == cast[i32](LUA_VNIL) || tag == cast[i32](LUA_VFALSE) || tag == cast[i32](LUA_VTRUE) {
            return .Ok(1)
        }
        else if tag == cast[i32](LUA_VNUMINT) {
            return .Ok(if ivalue(t1) == ivalue(t2) { 1 } else { 0 })
        }
        else if tag == cast[i32](LUA_VNUMFLT) {
            return .Ok(if fltvalue(t1) == fltvalue(t2) { 1 } else { 0 })
        }
        else if tag == cast[i32](LUA_VLIGHTUSERDATA) {
            return .Ok(if pvalue(t1) == pvalue(t2) { 1 } else { 0 })
        }
        else if tag == cast[i32](LUA_VSHRSTR) {
            return .Ok(if eqshrstr(tsvalue(t1), tsvalue(t2)) { 1 } else { 0 })
        }
        else if tag == cast[i32](LUA_VLNGSTR) {
            // Upstream: plan 9.5, an addition: with L (not a raw comparison), the bytes compared charged first
            if L is_some && tsvalue(t1) != tsvalue(t2) && tsslen(tsvalue(t1)) == tsslen(tsvalue(t2)) {
                luaV_lngkeycharge(bit_cast[ptr[mut lua_State]](L), t1)?
            }
            return .Ok(luaS_eqstr(tsvalue(t1), tsvalue(t2)))
        }
        else if tag == cast[i32](LUA_VUSERDATA) {
            if uvalue(t1) == uvalue(t2) {
                return .Ok(1)
            }
            else if L is_none {
                return .Ok(0)
            }
            tm = fasttm(bit_cast[ptr[mut lua_State]](L), uvalue(t1).metatable, .TM_EQ)
            if tm is_none {
                tm = fasttm(bit_cast[ptr[mut lua_State]](L), uvalue(t2).metatable, .TM_EQ)
            } // will try TM
        }
        else if tag == cast[i32](LUA_VTABLE) {
            if hvalue(t1) == hvalue(t2) {
                return .Ok(1)
            }
            else if L is_none {
                return .Ok(0)
            }
            tm = fasttm(bit_cast[ptr[mut lua_State]](L), hvalue(t1).metatable, .TM_EQ)
            if tm is_none {
                tm = fasttm(bit_cast[ptr[mut lua_State]](L), hvalue(t2).metatable, .TM_EQ)
            } // will try TM
        }
        else if tag == cast[i32](LUA_VLCF) {
            return .Ok(if fvalue(t1) == fvalue(t2) { 1 } else { 0 })
        }
        else {
            // functions and threads
            return .Ok(if gcvalue(t1) == gcvalue(t2) { 1 } else { 0 })
        }
        if tm is_none {
            // no TM?
            return .Ok(0) // objects are different
        }
        else {
            l := bit_cast[ptr[mut lua_State]](L)
            tag := luaT_callTMres(l, bit_cast[ptr[TValue]](tm), t1, t2, l.top.p)? // call TM
            return .Ok(if tagisfalse(tag) { 0 } else { 1 })
        }
    }
}

/**
 * Whether t1 and t2 are raw equal: luaV_equalobj without metamethods.
 *
 * @return 1 if equal, 0 if not.
 */
// Upstream: lvm.h's macro, luaV_equalobj(NULL,t1,t2), which can't raise
luaV_rawequalobj :: fn(t1 : ptr[TValue], t2 : ptr[TValue]) -> i32 {
    match luaV_equalobj(null, t1, t2) {
        case Ok(eq) => return eq
        case Error(thrown) => {
            Thrown_release(thrown)
            abort_state("a raw comparison raised")
        }
    }
}

/**
 * Makes the value at o a string if it's a number (tostring): luaO_tostring converts it in place.
 *
 * Upstream: a macro.
 *
 * @return Whether o is a string now; raises a memory error.
 */
tostring :: fn(L : ptr[mut lua_State], o : ptr[mut TValue]) -> Result[bool, Thrown] {
    if ttisstring(o) {
        return .Ok(true)
    }
    if cvt2str(o) {
        luaO_tostring(L, o)?
        return .Ok(true)
    }
    return .Ok(false)
}

/*
 ** Check whether object is a short empty string to optimize concatenation.
 ** (External strings can be empty too; they will be concatenated like
 ** non-empty ones.)
 */

/** Whether o is a short string of no bytes (isemptystr). */
isemptystr :: fn(o : ptr[TValue]) -> bool {
    return ttisshrstring(o) && tsvalue(o).shrlen == 0
}

/* copy strings in stack from top - n up to top - 1 to buffer */
/**
 * Copies the strings in L's slots top - n up to top - 1, in order, to the start of buff.
 *
 * Upstream: takes no L; s2v needs it here.
 *
 * @param n At least 1.
 * @param buff Room for the strings' bytes together (ends the program otherwise).
 */
copy2buff :: fn(L : ptr[mut lua_State], top : StkId, n : i32, buff : mut u8[]) {
    tl : usize = 0 // size already copied
    left := n
    loop #at_least_once {
        st := tsvalue(s2v(L, top - cast[StkId](left)))
        l : usize // length of string being copied
        s := getlstr(st, &l)
        copybytes(buff, tl, s, l)
        tl += l
        left -= 1
    }
    while left > 0
}

/*
 ** Main operation for concatenation: concat 'total' values in the stack,
 ** from 'L->top.p - total' up to 'L->top.p - 1'.
 */
/**
 * Concatenates L's top total values into one, left at top - total, and pops the rest; numbers become strings, and a
 * pair that isn't two strings goes to __concat, right to left as upstream pairs them.
 *
 * @param total At least 1; 1 does nothing.
 * @return Raises "string length overflow", a concatenation error when there's no __concat, or what it raises; a
 *     yield in __concat leaves the work for luaV_finishOp.
 */
luaV_concat :: fn(L : ptr[mut lua_State], total : i32) -> Result[void, Thrown] {
    if total == 1 {
        return .Ok // "all" values already concatenated
    }
    left := total
    loop #at_least_once {
        top := L.top.p
        n : i32 = 2 // number of elements handled in this pass (at least 2)
        if !(ttisstring(s2v(L, top - 2)) || cvt2str(s2v(L, top - 2))) || !tostring(L, s2v(L, top - 1))? {
            luaT_tryconcatTM(L)? // may invalidate 'top'
        }
        else if isemptystr(s2v(L, top - 1)) {
            // second operand is empty?
            tostring(L, s2v(L, top - 2))? // result is first operand
        }
        else if isemptystr(s2v(L, top - 2)) {
            // first operand is empty string?
            setobjs2s(L, top - 2, top - 1) // result is second op.
        }
        else {
            // at least two string values; get as many as possible
            tl := tsslen(tsvalue(s2v(L, top - 1))) // total length
            ts : ptr[mut TString]
            // collect total length and number of strings
            n = 1
            loop {
                if !(n < left && tostring(L, s2v(L, top - cast[StkId](n) - 1))?) {
                    break
                }
                l := tsslen(tsvalue(s2v(L, top - cast[StkId](n) - 1)))
                if l >= MAX_SIZE - size_of(TString) - tl {
                    L.top.p = top - cast[StkId](left) // pop strings to avoid wasting stack
                    return .Error(luaG_runerror(L, "string length overflow"))
                }
                tl += l
                n += 1
            }
            if tl <= LUAI_MAXSHORTLEN {
                // is result a short string?
                buff : u8[LUAI_MAXSHORTLEN]
                copy2buff(L, top, n, buff[..]) // copy strings to buffer
                ts = luaS_newlstr(L, bytes_string(buff[..<tl]), tl)?
            }
            else {
                // long string; copy strings directly to final result
                ts = luaS_createlngstrobj(L, tl)?
                copy2buff(L, top, n, getstr(ts))
            }
            setsvalue2s(L, top - cast[StkId](n), ts) // create result
        }
        left -= n - 1 // got 'n' strings to create one new
        L.top.p -= cast[StkId](n - 1) // popped 'n' strings and pushed one
    }
    while left > 1 // repeat until only 1 result left
    return .Ok
}

/*
 ** Main operation 'ra = #rb'.
 */
/**
 * Sets slot ra to #rb: a string's length, a table's border (luaH_getn) unless its metatable has __len, else what
 * __len gives.
 *
 * @return Raises "attempt to get length of" for a value with no length and no __len, or what __len raises.
 */
luaV_objlen :: fn(L : ptr[mut lua_State], ra : StkId, rb : ptr[TValue]) -> Result[void, Thrown] {
    tm : ptr[TValue]
    // Upstream: a switch on ttypetag(rb), whose cases are constants
    tag := ttypetag(rb)
    if tag == cast[i32](LUA_VTABLE) {
        h := hvalue(rb)
        mm := fasttm(L, h.metatable, .TM_LEN)
        if mm is_none {
            setivalue(s2v(L, ra), l_castU2S(luaH_getn(L, h))) // else primitive len
            return .Ok
        }
        tm = bit_cast[ptr[TValue]](mm) // metamethod? break switch to call it
    }
    else if tag == cast[i32](LUA_VSHRSTR) {
        setivalue(s2v(L, ra), cast[lua_Integer](tsvalue(rb).shrlen))
        return .Ok
    }
    else if tag == cast[i32](LUA_VLNGSTR) {
        setivalue(s2v(L, ra), cast[lua_Integer](tsvalue(rb).u.lnglen))
        return .Ok
    }
    else {
        // try metamethod
        tm = luaT_gettmbyobj(L, rb, .TM_LEN)
        if intrinsics.unlikely(notm(tm)) {
            // no metamethod?
            return .Error(luaG_typeerror(L, rb, "get length of"))
        }
    }
    luaT_callTMres(L, tm, rb, rb, ra)?
    return .Ok
}

/*
 ** Integer division; return 'm // n', that is, floor(m/n).
 ** C division truncates its result (rounds towards zero).
 ** 'floor(q) == trunc(q)' when 'q >= 0' or when 'q' is integer,
 ** otherwise 'floor(q) == trunc(q) - 1'.
 */
/**
 * m // n on integers: the quotient rounded down.
 *
 * @return The quotient; LUA_MININTEGER // -1 wraps to LUA_MININTEGER. Raises "attempt to divide by zero" for n 0.
 */
luaV_idiv :: fn(L : ptr[mut lua_State], m : lua_Integer, n : lua_Integer) -> Result[lua_Integer, Thrown] {
    if intrinsics.unlikely(l_castS2U(n) + 1 <= 1) {
        // special cases: -1 or 0
        if n == 0 {
            return .Error(luaG_runerror(L, "attempt to divide by zero"))
        }
        return .Ok(l_castU2S(0 - l_castS2U(m))) // n==-1; avoid overflow with 0x80000...//-1
    }
    else {
        q := m / n // perform C division
        if (m ~ n) < 0 && m % n != 0 {
            // 'm/n' would be negative non-integer?
            q -= 1 // correct result for different rounding
        }
        return .Ok(q)
    }
}

/*
 ** Integer modulus; return 'm % n'. (Assume that C '%' with
 ** negative operands follows C99 behavior. See previous comment
 ** about luaV_idiv.)
 */
/**
 * m % n on integers: the remainder with n's sign.
 *
 * @return The remainder; m % -1 is 0. Raises "attempt to perform 'n%%0'" for n 0.
 */
luaV_mod :: fn(L : ptr[mut lua_State], m : lua_Integer, n : lua_Integer) -> Result[lua_Integer, Thrown] {
    if intrinsics.unlikely(l_castS2U(n) + 1 <= 1) {
        // special cases: -1 or 0
        if n == 0 {
            return .Error(luaG_runerror(L, "attempt to perform 'n%%0'"))
        }
        return .Ok(0) // m % -1 == 0; avoid overflow with 0x80000...%-1
    }
    else {
        r := m % n
        if r != 0 && (r ~ n) < 0 {
            // 'm/n' would be non-integer negative?
            r += n // correct result for different rounding
        }
        return .Ok(r)
    }
}

/*
 ** Float modulus
 */
/**
 * m % n on floats: the remainder with n's sign (luai_nummod); NaN for n 0 or an infinite m, m for an infinite n of
 * m's sign. The NaN's sign is l_fmod's: negative here, positive in MSVC's lua.exe (l_fmod's `// Upstream` note).
 */
luaV_modf :: fn(L : ptr[mut lua_State], m : lua_Number, n : lua_Number) -> lua_Number {
    r := luai_nummod(L, m, n)
    return r
}

/** The bits in a lua_Integer (NBITS). */
NBITS :: 64

/*
 ** Shift left operation. (Shift right just negates 'y'.)
 */
/**
 * x shifted left by y bits; a negative y shifts right, logically (zeros come in).
 *
 * @return The shifted bits; 0 when |y| is 64 (NBITS) or more.
 */
luaV_shiftl :: fn(x : lua_Integer, y : lua_Integer) -> lua_Integer {
    if y < 0 {
        // shift right?
        if y <= -NBITS {
            return 0
        }
        else {
            return l_castU2S(l_castS2U(x) >> cast[u64](-y))
        }
    }
    else {
        // shift left
        if y >= NBITS {
            return 0
        }
        else {
            return l_castU2S(l_castS2U(x) << cast[u64](y))
        }
    }
}

/*
 ** create a new Lua closure, push it in the stack, and initialize
 ** its upvalues.
 */
/**
 * Makes a closure of p in slot ra, its upvalues the enclosing function's locals (found or made by luaF_findupval) or
 * its own upvalues, as p's upvalue descriptions say.
 *
 * Upstream: encup is the enclosing closure's UpVal ** array; its view here.
 *
 * @param encup The enclosing closure's upvalues.
 * @param base The enclosing function's first register.
 * @return Raises a memory error.
 */
pushclosure :: fn(
    L : ptr[mut lua_State],
    p #escaping : ptr[mut Proto],
    encup : mut Optional[ptr[mut UpVal]][],
    base : StkId,
    ra : StkId
) -> Result[void, Thrown] {
    nup := p.sizeupvalues
    uv := p.upvalues
    ncl := luaF_newLclosure(L, nup)?
    ncl.p = p
    setclLvalue2s(L, ra, ncl) // anchor new closure in stack
    upvals := lclosure_upvals(ncl)
    for i in 0..<upvals.count {
        // fill in its upvalues
        if i >= uv.count {
            // Bounds: sizeupvalues is the descriptions' count
            abort_state("pushclosure: an upvalue with no description")
        }
        if uv[i].instack != 0 {
            // upvalue refers to local variable?
            upvals[i] = luaF_findupval(L, base + cast[StkId](uv[i].idx))?
        }
        else {
            // get upvalue from enclosing function
            idx := cast[usize](uv[i].idx)
            if idx >= encup.count {
                // Bounds: the parser numbers upvalues within the enclosing function's
                abort_state("pushclosure: an upvalue past the enclosing function's")
            }
            upvals[i] = encup[idx]
        }
        luaC_objbarrier(L, obj2gco(ncl), obj2gco(bit_cast[ptr[mut UpVal]](upvals[i])))
    }
    return .Ok
}

/*
 ** finish execution of an opcode interrupted by a yield
 */
/**
 * Finishes the opcode L's running Lua function was in when it yielded (in a metamethod or a __close), as its results
 * say: moves a metamethod's result where the opcode puts it, takes a comparison's jump, goes on concatenating, or sets
 * savedpc so the opcode runs again.
 *
 * @return Raises what the rest of a concatenation raises; it may yield again.
 */
luaV_finishOp :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    ci := bit_cast[ptr[mut CallInfo]](L.ci)
    base := ci.func.p + 1
    code := protoof(L, ci).code
    inst := instat(code, ci.u.l.savedpc - 1) // interrupted instruction
    op := GET_OPCODE(inst)
    switch op {
        // finish its execution
        case .OP_MMBIN, .OP_MMBINI, .OP_MMBINK:
            L.top.p -= 1
            setobjs2s(L, base + cast[StkId](GETARG_A(instat(code, ci.u.l.savedpc - 2))), L.top.p)
        case .OP_UNM, .OP_BNOT, .OP_LEN, .OP_GETTABUP, .OP_GETTABLE, .OP_GETI, .OP_GETFIELD, .OP_SELF:
            L.top.p -= 1
            setobjs2s(L, base + cast[StkId](GETARG_A(inst)), L.top.p)
        case .OP_LT, .OP_LE, .OP_LTI, .OP_LEI, .OP_GTI, .OP_GEI, .OP_EQ:
            // note that 'OP_EQI'/'OP_EQK' cannot yield
            res : i32 = if !l_isfalse(s2v(L, L.top.p - 1)) { 1 } else { 0 }
            L.top.p -= 1
            lua_assert(GET_OPCODE(instat(code, ci.u.l.savedpc)) == .OP_JMP)
            if res != GETARG_k(inst) {
                // condition failed?
                ci.u.l.savedpc += 1 // skip jump instruction
            }
        case .OP_CONCAT:
            top := L.top.p - 1 // top when 'luaT_tryconcatTM' was called
            a := GETARG_A(inst) // first element to concatenate
            total := cast[i32](top - 1 - (base + cast[StkId](a))) // yet to concatenate
            setobjs2s(L, top - 2, top) // put TM result in proper position
            L.top.p = top - 1 // top is one after last element (at top-2)
            luaV_concat(L, total)? // concat them (may yield again)
        case .OP_CLOSE:
            // yielded closing variables
            ci.u.l.savedpc -= 1 // repeat instruction to close other vars.
        case .OP_RETURN:
            // yielded closing variables
            ra := base + cast[StkId](GETARG_A(inst))
            /*
             * adjust top to signal correct number of returns, in case the
             * return is "up to top" ('isIT')
             */
            L.top.p = ra + cast[StkId](ci.u2.nres)
            // repeat instruction to close other vars. and complete the return
            ci.u.l.savedpc -= 1
        case _:
            // only these other opcodes can yield
            lua_assert(
                op == .OP_TFORCALL
                    || op == .OP_CALL
                    || op == .OP_TAILCALL
                    || op == .OP_SETTABUP
                    || op == .OP_SETTABLE
                    || op == .OP_SETI
                    || op == .OP_SETFIELD
            )
    }
    return .Ok
}

/*
 ** {==================================================================
 ** Function 'luaV_execute': main interpreter loop
 ** ===================================================================
 */

/*
 * Upstream's macros for luaV_execute (RA, vRA, RB, KB, RC, KC, RKC, updatetrap, updatebase, updatestack, dojump,
 * donextjump, docondjump, savepc, savestate, Protect, ProtectNT, halfProtect, checkGC, vmfetch, and the op_ macros
 * above them) read and set its locals, so they're written out where they're used, each marked with its name. A
 * register is read through the frame view R (frameregs, reg); a constant, an instruction, an upvalue and a nested
 * proto through the helpers below; each with its bounds check.
 */

/**
 * The stack from base to its end, which luaV_execute reads a frame's registers through (reg): upstream's updatebase,
 * and where the frame view is made (plan.md 2.3).
 *
 * The view lives as long as the stack does: anything that may reallocate it sets the frames' trap
 * (luaD_reallocstack), and luaV_execute makes the view again where it refreshes base.
 *
 * @param base A Lua frame's first register, below stack_last (ends the program otherwise).
 */
frameregs :: fn(L : ptr[mut lua_State], base : StkId) -> mut StackValue[] {
    b := cast[usize](base)
    if b > L.stack.count {
        // Bounds: a frame's base is inside the stack
        stack_overrun()
    }
    return L.stack[b..<L.stack.count]
}

/**
 * Register idx of frame view R, a register field or one an instruction reaches past it (OP_FORLOOP's A + 2,
 * OP_TFORCALL's A + 5): upstream's s2v(base + idx).
 *
 * @param idx At least 0; the code generator and the loader keep it below the function's maxstacksize, which the stack
 *     has above base (ends the program otherwise).
 */
reg :: fn(R : mut StackValue[], idx : i32) -> ptr[mut TValue] {
    u := cast[usize](cast[u32](idx))
    if u >= R.count {
        // Bounds: the code generator keeps a register below maxstacksize, which luaD_precall makes room for
        stack_overrun()
    }
    return &R[u].val
}

/**
 * Constant idx of k: upstream's k + idx (KB, KC, LOADK's Bx).
 *
 * @param idx Below k's count, which the code generator and the loader keep to (ends the program otherwise).
 */
kvalue :: fn(k : mut TValue[], idx : i32) -> ptr[mut TValue] {
    if idx < 0 || cast[usize](idx) >= k.count {
        // Bounds: the code generator keeps a constant's index below sizek (plan.md 2.3, option a)
        abort_state("a constant past the function's constants")
    }
    return &k[idx]
}

/**
 * Instruction pc of code: upstream's *pc.
 *
 * @param pc Below code's count: every function ends in a return, and jumps stay within it (ends the program
 *     otherwise).
 */
instat :: fn(code : Instruction[], pc : u32) -> Instruction {
    if cast[usize](pc) >= code.count {
        // Bounds: the code generator ends every function in a return and keeps jumps inside it (plan.md 2.3)
        abort_state("an instruction past the function's code")
    }
    return code[pc]
}

/**
 * Upvalue idx of Lua closure cl: upstream's cl->upvals[idx].
 *
 * @param idx Below cl's nupvalues, which the code generator keeps to (ends the program otherwise).
 */
upvalat :: fn(cl : ptr[mut LClosure], idx : i32) -> ptr[mut UpVal] {
    upvals := lclosure_upvals(cl)
    if idx < 0 || cast[usize](idx) >= upvals.count {
        // Bounds: the code generator keeps an upvalue's index below the closure's count
        abort_state("an upvalue past the closure's upvalues")
    }
    return bit_cast[ptr[mut UpVal]](upvals[idx])
}

/** The value of upvalue idx of Lua closure cl: upstream's cl->upvals[idx]->v.p. */
upvalue :: fn(cl : ptr[mut LClosure], idx : i32) -> ptr[mut TValue] {
    return bit_cast[ptr[mut TValue]](upvalat(cl, idx).v.p)
}

/**
 * Nested proto idx of p: upstream's p->p[idx].
 *
 * @param idx Below p's sizep, which the code generator keeps to (ends the program otherwise).
 */
protoat :: fn(p : ptr[mut Proto], idx : i32) -> ptr[mut Proto] {
    if idx < 0 || cast[usize](idx) >= p.p.count {
        // Bounds: OP_CLOSURE's Bx is below sizep
        abort_state("a proto past the function's protos")
    }
    return bit_cast[ptr[mut Proto]](p.p[idx])
}

/**
 * Raises "call over a pending to-be-closed variable" (tail false) or "tail call with a pending to-be-closed
 * variable" (tail true), for a call whose function slot is at or below the to-be-closed list's head (ldo.hsc's
 * precallC, for a C function) or a TAILCALL with a variable of its frame still open: the callee's frame would hold
 * the variable's slot.
 *
 * Upstream: no check; the parser marks a variable only below the registers its calls use, and makes no tail call in
 * its scope, but a binary chunk's TBC may mark any register (lverify.hsc doesn't follow the flow). A Lua callee
 * writing over the variable is memory safe (the close then finds another value), so only a C function's call, whose
 * frame holding the variable fails lua_settop's and api_checkpop's checks, and a tail call, which would move the
 * frame over it, are refused. The caller sets savedpc; the top is set to ci's, the variable's slot below it, for the
 * error's unwinding to close it.
 */
calloverclose :: fn(L : ptr[mut lua_State], ci : ptr[mut CallInfo], tail : bool) -> Thrown {
    L.top.p = ci.top.p
    if tail {
        return luaG_runerror(L, "tail call with a pending to-be-closed variable")
    }
    return luaG_runerror(L, "call over a pending to-be-closed variable")
}

/**
 * Moves a vararg call's func back down by delta slots, to where it was before luaT_adjustvarargs hid the extra
 * arguments (upstream's `ci->func.p -= delta`), copying the function there first.
 *
 * Upstream: no copy; the slot still holds the function buildhiddenargs copied up. But it's in the caller's frame,
 * below the moved func, where debug.setlocal reaches it (as the caller's "(temporary)"), and luaD_poscall's return
 * hook reads the function back from it (ci_func): so it's made to hold the function again whatever was written there.
 *
 * @param delta 0 (nothing to do) or the extra arguments' count plus numparams + 1, as the RETURN's or TAILCALL's C
 *     says (lverify.hsc checks C against the function's flags).
 */
restorevafunc :: fn(L : ptr[mut lua_State], ci : ptr[mut CallInfo], delta : i32) {
    if delta != 0 {
        setobjs2s(L, ci.func.p - cast[StkId](delta), ci.func.p)
        ci.func.p -= cast[StkId](delta)
    }
}

/** The proto of the Lua function ci runs: upstream's ci_func(ci)->p. */
protoof :: fn(L : ptr[mut lua_State], ci : ptr[CallInfo]) -> ptr[mut Proto] {
    return bit_cast[ptr[mut Proto]](ci_func(L, ci).p)
}

/**
 * OP_TFORPREP's work: swaps the generic for's control variable (ra + 2) and closing variable (ra + 3), and marks the
 * closing one as to-be-closed.
 *
 * Upstream: the body of luaV_execute's case, a function here so OP_TFORPREP's case can run on into OP_TFORCALL's code.
 * It reads the registers through the frame view R (reg), A from instruction i.
 *
 * @param R The running frame's view (frameregs).
 * @param i The OP_TFORPREP instruction.
 * @param ra Its register A's stack index: base + A.
 * @return Raises "variable '?' got a non-closable value" and its kin (luaF_newtbcupval).
 */
tforprep :: fn(L : ptr[mut lua_State], R : mut StackValue[], i : Instruction, ra : StkId) -> Result[void, Thrown] {
    a := GETARG_A(i)
    /*
     * before: 'ra' has the iterator function, 'ra + 1' has the state,
     * 'ra + 2' has the initial value for the control variable, and
     * 'ra + 3' has the closing variable. This opcode then swaps the
     * control and the closing variables and marks the closing variable
     * as to-be-closed.
     */
    temp : TValue // to swap control and closing variables
    setobj(L, &temp, reg(R, a + 3))
    setobj(L, reg(R, a + 3), reg(R, a + 2)) // Upstream: setobjs2s(L, ra + 3, ra + 2), through the frame view
    setobj(L, reg(R, a + 2), &temp) // Upstream: setobj2s(L, ra + 2, &temp)
    // create to-be-closed upvalue (if closing var. is not nil)
    luaF_newtbcupval(L, ra + 2)?
    return .Ok
}

/**
 * OP_TFORCALL's call: the iterator at ra with the state and control variable, its nresults results from ra + 3.
 *
 * Upstream: the body of luaV_execute's case, at the label l_tforcall. It copies the registers through the frame view
 * R (reg), A from instruction i.
 *
 * @param R The running frame's view (frameregs); not valid after the call, which may move the stack.
 * @param i The OP_TFORCALL instruction.
 * @param ra Its register A's stack index: base + A.
 * @param nresults The iterator's results wanted: i's C.
 * @return Raises what the iterator raises; it may yield (luaV_finishOp has nothing to finish for it).
 */
tforcall :: fn(
    L : ptr[mut lua_State],
    R : mut StackValue[],
    i : Instruction,
    ra : StkId,
    nresults : i32
) -> Result[void, Thrown] {
    a := GETARG_A(i)
    /*
     * 'ra' has the iterator function, 'ra + 1' has the state,
     * 'ra + 2' has the closing variable, and 'ra + 3' has the control
     * variable. The call will use the stack starting at 'ra + 3',
     * so that it preserves the first three values, and the first
     * return will be the new value for the control variable.
     */
    // Upstream: setobjs2s(L, ra + n, ...); through the frame view here
    setobj(L, reg(R, a + 5), reg(R, a + 3)) // copy the control variable
    setobj(L, reg(R, a + 4), reg(R, a + 1)) // copy state
    setobj(L, reg(R, a + 3), reg(R, a)) // copy function
    L.top.p = ra + 3 + 3
    luaD_call(L, ra + 3, nresults)?
    return .Ok
}

/**
 * Runs the Lua function ci calls, and every Lua function it calls in turn, in this one Hemera frame, till it returns
 * from ci (marked CIST_FRESH by its caller): upstream's main interpreter loop.
 *
 * Upstream's gotos are nested loops (README, goto): the outer loop is startfunc, entered with a new frame's ci; the
 * one inside it returning, entered with the caller's ci after a return; the dispatch loop inside that runs
 * instructions. `break 3` (the switch, the dispatch loop, returning) is goto startfunc, and `break 2` goto ret, the
 * code after the dispatch loop.
 *
 * @param ci_ A Lua function's call, its savedpc where to start (0 for a new call; a yielded one's after luaV_finishOp).
 * @return When ci's function returns, its results moved by luaD_poscall. Raises what the code raises; a yield is a
 *     raise of LUA_YIELD, which leaves no Hemera frame to resume (plan.md 2.1).
 */
luaV_execute #threaded_dispatch :: fn(L : ptr[mut lua_State], ci_ : ptr[mut CallInfo]) -> Result[void, Thrown] {
    ci := ci_
    trap : i32
    pc : u32
    loop {
        // Upstream: the label startfunc
        trap = L.hookmask
        loop {
            // Upstream: the label returning; trap already set
            cl := ci_func(L, ci)
            p := bit_cast[ptr[mut Proto]](cl.p)
            k := p.k
            code := p.code // Upstream: pc points into it
            pc = ci.u.l.savedpc
            if intrinsics.unlikely(trap != 0) {
                trap = luaG_tracecall(L)?
            }
            base := ci.func.p + 1
            R := frameregs(L, base) // the frame view (plan.md 2.3)
            // main loop of interpreter
            loop {
                i : Instruction // instruction being executed
                // vmfetch
                if intrinsics.unlikely(trap != 0) {
                    // stack reallocation or hooks?
                    trap = luaG_traceexec(L, pc)? // handle hooks
                    base = ci.func.p + 1 // updatebase: correct stack
                    R = frameregs(L, base)
                }
                i = instat(code, pc)
                pc += 1
                lua_assert(base == ci.func.p + 1)
                lua_assert(base <= L.top.p && L.top.p <= L.stack_last.p)
                // for tests, invalidate top for instructions not expecting it
                if LUAI_ASSERT && !luaP_isIT(i) {
                    L.top.p = base
                }
                switch GET_OPCODE(i) {
                    case .OP_MOVE:
                        // Upstream: setobjs2s(L, ra, RB(i)), through the frame view
                        setobj(L, reg(R, GETARG_A(i)), reg(R, GETARG_B(i)))
                    case .OP_LOADI:
                        b := cast[lua_Integer](GETARG_sBx(i))
                        setivalue(reg(R, GETARG_A(i)), b)
                    case .OP_LOADF:
                        b := GETARG_sBx(i)
                        setfltvalue(reg(R, GETARG_A(i)), cast[lua_Number](b))
                    case .OP_LOADK:
                        rb := kvalue(k, GETARG_Bx(i))
                        setobj(L, reg(R, GETARG_A(i)), rb)
                    case .OP_LOADKX:
                        rb := kvalue(k, GETARG_Ax(instat(code, pc)))
                        pc += 1
                        setobj(L, reg(R, GETARG_A(i)), rb)
                    case .OP_LOADFALSE: setbfvalue(reg(R, GETARG_A(i)))
                    case .OP_LFALSESKIP:
                        setbfvalue(reg(R, GETARG_A(i)))
                        pc += 1 // skip next instruction
                    case .OP_LOADTRUE: setbtvalue(reg(R, GETARG_A(i)))
                    case .OP_LOADNIL:
                        a := GETARG_A(i)
                        last := a + GETARG_B(i) // Upstream: ra and b, counted down by do ... while (b--)
                        for r in a..=last {
                            setnilvalue(reg(R, r))
                        }
                    case .OP_GETUPVAL:
                        b := GETARG_B(i)
                        setobj(L, reg(R, GETARG_A(i)), upvalue(cl, b))
                    case .OP_SETUPVAL:
                        vra := reg(R, GETARG_A(i))
                        uv := upvalat(cl, GETARG_B(i))
                        setobj(L, bit_cast[ptr[mut TValue]](uv.v.p), vra)
                        luaC_barrier(L, obj2gco(uv), vra)
                    case .OP_GETTABUP:
                        ra := base + cast[StkId](GETARG_A(i))
                        upval := upvalue(cl, GETARG_B(i))
                        rc := kvalue(k, GETARG_C(i))
                        key := tsvalue(rc) // key must be a short string
                        tag := luaV_fastget(upval, key, reg(R, GETARG_A(i)), luaH_getshortstr)
                        if tagisempty(tag) {
                            // Protect
                            ci.u.l.savedpc = pc // savestate
                            L.top.p = ci.top.p
                            luaV_finishget(L, upval, rc, ra, tag)?
                            trap = ci.u.l.trap // updatetrap
                        }
                    case .OP_GETTABLE:
                        ra := base + cast[StkId](GETARG_A(i))
                        rb := reg(R, GETARG_B(i))
                        rc := reg(R, GETARG_C(i))
                        tag : lu_byte
                        if ttisinteger(rc) {
                            // fast track for integers?
                            tag = luaV_fastgeti(rb, ivalue(rc), reg(R, GETARG_A(i)))
                        }
                        else {
                            if intrinsics.unlikely(ttislngstring(rc)) {
                                // Upstream: plan 9.5, an addition: a long string key's bytes charged (Protect)
                                ci.u.l.savedpc = pc // savestate
                                L.top.p = ci.top.p
                                luaV_lngkeycharge(L, rc)?
                                trap = ci.u.l.trap // updatetrap
                            }
                            tag = luaV_fastget(rb, rc, reg(R, GETARG_A(i)), luaH_get)
                        }
                        if tagisempty(tag) {
                            // Protect
                            ci.u.l.savedpc = pc // savestate
                            L.top.p = ci.top.p
                            luaV_finishget(L, rb, rc, ra, tag)?
                            trap = ci.u.l.trap // updatetrap
                        }
                    case .OP_GETI:
                        ra := base + cast[StkId](GETARG_A(i))
                        rb := reg(R, GETARG_B(i))
                        c := GETARG_C(i)
                        tag := luaV_fastgeti(rb, cast[lua_Integer](c), reg(R, GETARG_A(i)))
                        if tagisempty(tag) {
                            key : TValue
                            setivalue(&key, cast[lua_Integer](c))
                            // Protect
                            ci.u.l.savedpc = pc // savestate
                            L.top.p = ci.top.p
                            luaV_finishget(L, rb, &key, ra, tag)?
                            trap = ci.u.l.trap // updatetrap
                        }
                    case .OP_GETFIELD:
                        ra := base + cast[StkId](GETARG_A(i))
                        rb := reg(R, GETARG_B(i))
                        rc := kvalue(k, GETARG_C(i))
                        key := tsvalue(rc) // key must be a short string
                        tag := luaV_fastget(rb, key, reg(R, GETARG_A(i)), luaH_getshortstr)
                        if tagisempty(tag) {
                            // Protect
                            ci.u.l.savedpc = pc // savestate
                            L.top.p = ci.top.p
                            luaV_finishget(L, rb, rc, ra, tag)?
                            trap = ci.u.l.trap // updatetrap
                        }
                    case .OP_SETTABUP:
                        upval := upvalue(cl, GETARG_A(i))
                        rb := kvalue(k, GETARG_B(i))
                        rc := if TESTARG_k(i) != 0 { kvalue(k, GETARG_C(i)) } else { reg(R, GETARG_C(i)) } // RKC(i)
                        key := tsvalue(rb) // key must be a short string
                        hres := luaV_fastset(upval, key, rc, luaH_psetshortstr)
                        if hres == HOK {
                            luaV_finishfastset(L, upval, rc)
                        }
                        else {
                            // Protect
                            ci.u.l.savedpc = pc // savestate
                            L.top.p = ci.top.p
                            luaV_finishset(L, upval, rb, rc, hres)?
                            trap = ci.u.l.trap // updatetrap
                        }
                    case .OP_SETTABLE:
                        vra := reg(R, GETARG_A(i))
                        hres : i32
                        rb := reg(R, GETARG_B(i)) // key (table is in 'ra')
                        rc := if TESTARG_k(i) != 0 { kvalue(k, GETARG_C(i)) } else { reg(R, GETARG_C(i)) } // value
                        if ttisinteger(rb) {
                            // fast track for integers?
                            hres = luaV_fastseti(vra, ivalue(rb), rc)
                        }
                        else {
                            if intrinsics.unlikely(ttislngstring(rb)) {
                                // Upstream: plan 9.5, an addition: a long string key's bytes charged (Protect)
                                ci.u.l.savedpc = pc // savestate
                                L.top.p = ci.top.p
                                luaV_lngkeycharge(L, rb)?
                                trap = ci.u.l.trap // updatetrap
                            }
                            hres = luaV_fastset(vra, rb, rc, luaH_pset)
                        }
                        if hres == HOK {
                            luaV_finishfastset(L, vra, rc)
                        }
                        else {
                            // Protect
                            ci.u.l.savedpc = pc // savestate
                            L.top.p = ci.top.p
                            luaV_finishset(L, vra, rb, rc, hres)?
                            trap = ci.u.l.trap // updatetrap
                        }
                    case .OP_SETI:
                        vra := reg(R, GETARG_A(i))
                        b := GETARG_B(i)
                        rc := if TESTARG_k(i) != 0 { kvalue(k, GETARG_C(i)) } else { reg(R, GETARG_C(i)) } // RKC(i)
                        hres := luaV_fastseti(vra, cast[lua_Integer](b), rc)
                        if hres == HOK {
                            luaV_finishfastset(L, vra, rc)
                        }
                        else {
                            key : TValue
                            setivalue(&key, cast[lua_Integer](b))
                            // Protect
                            ci.u.l.savedpc = pc // savestate
                            L.top.p = ci.top.p
                            luaV_finishset(L, vra, &key, rc, hres)?
                            trap = ci.u.l.trap // updatetrap
                        }
                    case .OP_SETFIELD:
                        vra := reg(R, GETARG_A(i))
                        rb := kvalue(k, GETARG_B(i))
                        rc := if TESTARG_k(i) != 0 { kvalue(k, GETARG_C(i)) } else { reg(R, GETARG_C(i)) } // RKC(i)
                        key := tsvalue(rb) // key must be a short string
                        hres := luaV_fastset(vra, key, rc, luaH_psetshortstr)
                        if hres == HOK {
                            luaV_finishfastset(L, vra, rc)
                        }
                        else {
                            // Protect
                            ci.u.l.savedpc = pc // savestate
                            L.top.p = ci.top.p
                            luaV_finishset(L, vra, rb, rc, hres)?
                            trap = ci.u.l.trap // updatetrap
                        }
                    case .OP_NEWTABLE:
                        ra := base + cast[StkId](GETARG_A(i))
                        b := cast[u32](GETARG_vB(i)) // log2(hash size) + 1
                        c := cast[u32](GETARG_vC(i)) // array size
                        if b > 0 {
                            b = cast[u32](1) << (b - 1) // hash size is 2^(b - 1)
                        }
                        if TESTARG_k(i) != 0 {
                            // non-zero extra argument?
                            lua_assert(GETARG_Ax(instat(code, pc)) != 0)
                            // add it to array size
                            c += cast[u32](GETARG_Ax(instat(code, pc))) * (MAXARG_vC + 1)
                        }
                        pc += 1 // skip extra argument
                        L.top.p = ra + 1 // correct top in case of emergency GC
                        t := luaH_new(L)? // memory allocation
                        sethvalue2s(L, ra, t)
                        if b != 0 || c != 0 {
                            luaH_resize(L, t, c, b)? // idem
                        }
                        if G(L).GCdebt <= 0 {
                            // checkGC(L, ra + 1): luaC_condGC
                            ci.u.l.savedpc = pc
                            L.top.p = ra + 1
                            luaC_step(L)?
                            trap = ci.u.l.trap // updatetrap
                        }
                        if LUA_HARDMEMTESTS && gcrunning(G(L)) {
                            // condchangemem
                            ci.u.l.savedpc = pc
                            L.top.p = ra + 1
                            luaC_fullgc(L, 0)?
                            trap = ci.u.l.trap // updatetrap
                        }
                        luai_threadyield(L)
                    case .OP_SELF:
                        ra := base + cast[StkId](GETARG_A(i))
                        rb := reg(R, GETARG_B(i))
                        rc := kvalue(k, GETARG_C(i))
                        key := tsvalue(rc) // key must be a short string
                        setobj2s(L, ra + 1, rb)
                        tag := luaV_fastget(rb, key, reg(R, GETARG_A(i)), luaH_getshortstr)
                        if tagisempty(tag) {
                            // Protect
                            ci.u.l.savedpc = pc // savestate
                            L.top.p = ci.top.p
                            luaV_finishget(L, rb, rc, ra, tag)?
                            trap = ci.u.l.trap // updatetrap
                        }
                    case .OP_ADDI:
                        // op_arithI(L, l_addi, luai_numadd)
                        v1 := reg(R, GETARG_B(i))
                        imm := GETARG_sC(i)
                        if ttisinteger(v1) {
                            iv1 := ivalue(v1)
                            pc += 1
                            setivalue(
                                reg(R, GETARG_A(i)),
                                l_castU2S(l_castS2U(iv1) + l_castS2U(cast[lua_Integer](imm)))
                            )
                        }
                        else if ttisfloat(v1) {
                            nb := fltvalue(v1)
                            fimm := cast[lua_Number](imm)
                            pc += 1
                            setfltvalue(reg(R, GETARG_A(i)), luai_numadd(L, nb, fimm))
                        }
                    case .OP_ADDK:
                        // op_arithK(L, l_addi, luai_numadd)
                        v1 := reg(R, GETARG_B(i))
                        v2 := kvalue(k, GETARG_C(i))
                        lua_assert(ttisnumber(v2))
                        if ttisinteger(v1) && ttisinteger(v2) {
                            pc += 1
                            setivalue(reg(R, GETARG_A(i)), l_castU2S(l_castS2U(ivalue(v1)) + l_castS2U(ivalue(v2))))
                        }
                        else {
                            n1 : lua_Number
                            n2 : lua_Number
                            if tonumberns(v1, &n1) && tonumberns(v2, &n2) {
                                pc += 1
                                setfltvalue(reg(R, GETARG_A(i)), luai_numadd(L, n1, n2))
                            }
                        }
                    case .OP_SUBK:
                        // op_arithK(L, l_subi, luai_numsub)
                        v1 := reg(R, GETARG_B(i))
                        v2 := kvalue(k, GETARG_C(i))
                        lua_assert(ttisnumber(v2))
                        if ttisinteger(v1) && ttisinteger(v2) {
                            pc += 1
                            setivalue(reg(R, GETARG_A(i)), l_castU2S(l_castS2U(ivalue(v1)) - l_castS2U(ivalue(v2))))
                        }
                        else {
                            n1 : lua_Number
                            n2 : lua_Number
                            if tonumberns(v1, &n1) && tonumberns(v2, &n2) {
                                pc += 1
                                setfltvalue(reg(R, GETARG_A(i)), luai_numsub(L, n1, n2))
                            }
                        }
                    case .OP_MULK:
                        // op_arithK(L, l_muli, luai_nummul)
                        v1 := reg(R, GETARG_B(i))
                        v2 := kvalue(k, GETARG_C(i))
                        lua_assert(ttisnumber(v2))
                        if ttisinteger(v1) && ttisinteger(v2) {
                            pc += 1
                            setivalue(reg(R, GETARG_A(i)), l_castU2S(l_castS2U(ivalue(v1)) * l_castS2U(ivalue(v2))))
                        }
                        else {
                            n1 : lua_Number
                            n2 : lua_Number
                            if tonumberns(v1, &n1) && tonumberns(v2, &n2) {
                                pc += 1
                                setfltvalue(reg(R, GETARG_A(i)), luai_nummul(L, n1, n2))
                            }
                        }
                    case .OP_MODK:
                        // op_arithK(L, luaV_mod, luaV_modf)
                        ci.u.l.savedpc = pc // savestate
                        L.top.p = ci.top.p // in case of division by 0
                        v1 := reg(R, GETARG_B(i))
                        v2 := kvalue(k, GETARG_C(i))
                        lua_assert(ttisnumber(v2))
                        if ttisinteger(v1) && ttisinteger(v2) {
                            pc += 1
                            setivalue(reg(R, GETARG_A(i)), luaV_mod(L, ivalue(v1), ivalue(v2))?)
                        }
                        else {
                            n1 : lua_Number
                            n2 : lua_Number
                            if tonumberns(v1, &n1) && tonumberns(v2, &n2) {
                                pc += 1
                                setfltvalue(reg(R, GETARG_A(i)), luaV_modf(L, n1, n2))
                            }
                        }
                    case .OP_POWK:
                        // op_arithfK(L, luai_numpow)
                        v1 := reg(R, GETARG_B(i))
                        v2 := kvalue(k, GETARG_C(i))
                        lua_assert(ttisnumber(v2))
                        n1 : lua_Number
                        n2 : lua_Number
                        if tonumberns(v1, &n1) && tonumberns(v2, &n2) {
                            pc += 1
                            setfltvalue(reg(R, GETARG_A(i)), luai_numpow(L, n1, n2))
                        }
                    case .OP_DIVK:
                        // op_arithfK(L, luai_numdiv)
                        v1 := reg(R, GETARG_B(i))
                        v2 := kvalue(k, GETARG_C(i))
                        lua_assert(ttisnumber(v2))
                        n1 : lua_Number
                        n2 : lua_Number
                        if tonumberns(v1, &n1) && tonumberns(v2, &n2) {
                            pc += 1
                            setfltvalue(reg(R, GETARG_A(i)), luai_numdiv(L, n1, n2))
                        }
                    case .OP_IDIVK:
                        // op_arithK(L, luaV_idiv, luai_numidiv)
                        ci.u.l.savedpc = pc // savestate
                        L.top.p = ci.top.p // in case of division by 0
                        v1 := reg(R, GETARG_B(i))
                        v2 := kvalue(k, GETARG_C(i))
                        lua_assert(ttisnumber(v2))
                        if ttisinteger(v1) && ttisinteger(v2) {
                            pc += 1
                            setivalue(reg(R, GETARG_A(i)), luaV_idiv(L, ivalue(v1), ivalue(v2))?)
                        }
                        else {
                            n1 : lua_Number
                            n2 : lua_Number
                            if tonumberns(v1, &n1) && tonumberns(v2, &n2) {
                                pc += 1
                                setfltvalue(reg(R, GETARG_A(i)), luai_numidiv(L, n1, n2))
                            }
                        }
                    case .OP_BANDK:
                        // op_bitwiseK(L, l_band)
                        v1 := reg(R, GETARG_B(i))
                        v2 := kvalue(k, GETARG_C(i))
                        i1 : lua_Integer
                        i2 := ivalue(v2)
                        if tointegerns(v1, &i1) {
                            pc += 1
                            setivalue(reg(R, GETARG_A(i)), l_castU2S(l_castS2U(i1) & l_castS2U(i2)))
                        }
                    case .OP_BORK:
                        // op_bitwiseK(L, l_bor)
                        v1 := reg(R, GETARG_B(i))
                        v2 := kvalue(k, GETARG_C(i))
                        i1 : lua_Integer
                        i2 := ivalue(v2)
                        if tointegerns(v1, &i1) {
                            pc += 1
                            setivalue(reg(R, GETARG_A(i)), l_castU2S(l_castS2U(i1) | l_castS2U(i2)))
                        }
                    case .OP_BXORK:
                        // op_bitwiseK(L, l_bxor)
                        v1 := reg(R, GETARG_B(i))
                        v2 := kvalue(k, GETARG_C(i))
                        i1 : lua_Integer
                        i2 := ivalue(v2)
                        if tointegerns(v1, &i1) {
                            pc += 1
                            setivalue(reg(R, GETARG_A(i)), l_castU2S(l_castS2U(i1) ~ l_castS2U(i2)))
                        }
                    case .OP_SHLI:
                        rb := reg(R, GETARG_B(i))
                        ic := GETARG_sC(i)
                        ib : lua_Integer
                        if tointegerns(rb, &ib) {
                            pc += 1
                            setivalue(reg(R, GETARG_A(i)), luaV_shiftl(cast[lua_Integer](ic), ib))
                        }
                    case .OP_SHRI:
                        rb := reg(R, GETARG_B(i))
                        ic := GETARG_sC(i)
                        ib : lua_Integer
                        if tointegerns(rb, &ib) {
                            pc += 1
                            setivalue(reg(R, GETARG_A(i)), luaV_shiftl(ib, -cast[lua_Integer](ic)))
                        }
                    case .OP_ADD:
                        // op_arith(L, l_addi, luai_numadd)
                        v1 := reg(R, GETARG_B(i))
                        v2 := reg(R, GETARG_C(i))
                        if ttisinteger(v1) && ttisinteger(v2) {
                            pc += 1
                            setivalue(reg(R, GETARG_A(i)), l_castU2S(l_castS2U(ivalue(v1)) + l_castS2U(ivalue(v2))))
                        }
                        else {
                            n1 : lua_Number
                            n2 : lua_Number
                            if tonumberns(v1, &n1) && tonumberns(v2, &n2) {
                                pc += 1
                                setfltvalue(reg(R, GETARG_A(i)), luai_numadd(L, n1, n2))
                            }
                        }
                    case .OP_SUB:
                        // op_arith(L, l_subi, luai_numsub)
                        v1 := reg(R, GETARG_B(i))
                        v2 := reg(R, GETARG_C(i))
                        if ttisinteger(v1) && ttisinteger(v2) {
                            pc += 1
                            setivalue(reg(R, GETARG_A(i)), l_castU2S(l_castS2U(ivalue(v1)) - l_castS2U(ivalue(v2))))
                        }
                        else {
                            n1 : lua_Number
                            n2 : lua_Number
                            if tonumberns(v1, &n1) && tonumberns(v2, &n2) {
                                pc += 1
                                setfltvalue(reg(R, GETARG_A(i)), luai_numsub(L, n1, n2))
                            }
                        }
                    case .OP_MUL:
                        // op_arith(L, l_muli, luai_nummul)
                        v1 := reg(R, GETARG_B(i))
                        v2 := reg(R, GETARG_C(i))
                        if ttisinteger(v1) && ttisinteger(v2) {
                            pc += 1
                            setivalue(reg(R, GETARG_A(i)), l_castU2S(l_castS2U(ivalue(v1)) * l_castS2U(ivalue(v2))))
                        }
                        else {
                            n1 : lua_Number
                            n2 : lua_Number
                            if tonumberns(v1, &n1) && tonumberns(v2, &n2) {
                                pc += 1
                                setfltvalue(reg(R, GETARG_A(i)), luai_nummul(L, n1, n2))
                            }
                        }
                    case .OP_MOD:
                        // op_arith(L, luaV_mod, luaV_modf)
                        ci.u.l.savedpc = pc // savestate
                        L.top.p = ci.top.p // in case of division by 0
                        v1 := reg(R, GETARG_B(i))
                        v2 := reg(R, GETARG_C(i))
                        if ttisinteger(v1) && ttisinteger(v2) {
                            pc += 1
                            setivalue(reg(R, GETARG_A(i)), luaV_mod(L, ivalue(v1), ivalue(v2))?)
                        }
                        else {
                            n1 : lua_Number
                            n2 : lua_Number
                            if tonumberns(v1, &n1) && tonumberns(v2, &n2) {
                                pc += 1
                                setfltvalue(reg(R, GETARG_A(i)), luaV_modf(L, n1, n2))
                            }
                        }
                    case .OP_POW:
                        // op_arithf(L, luai_numpow)
                        v1 := reg(R, GETARG_B(i))
                        v2 := reg(R, GETARG_C(i))
                        n1 : lua_Number
                        n2 : lua_Number
                        if tonumberns(v1, &n1) && tonumberns(v2, &n2) {
                            pc += 1
                            setfltvalue(reg(R, GETARG_A(i)), luai_numpow(L, n1, n2))
                        }
                    case .OP_DIV:
                        // float division (always with floats): op_arithf(L, luai_numdiv)
                        v1 := reg(R, GETARG_B(i))
                        v2 := reg(R, GETARG_C(i))
                        n1 : lua_Number
                        n2 : lua_Number
                        if tonumberns(v1, &n1) && tonumberns(v2, &n2) {
                            pc += 1
                            setfltvalue(reg(R, GETARG_A(i)), luai_numdiv(L, n1, n2))
                        }
                    case .OP_IDIV:
                        // floor division: op_arith(L, luaV_idiv, luai_numidiv)
                        ci.u.l.savedpc = pc // savestate
                        L.top.p = ci.top.p // in case of division by 0
                        v1 := reg(R, GETARG_B(i))
                        v2 := reg(R, GETARG_C(i))
                        if ttisinteger(v1) && ttisinteger(v2) {
                            pc += 1
                            setivalue(reg(R, GETARG_A(i)), luaV_idiv(L, ivalue(v1), ivalue(v2))?)
                        }
                        else {
                            n1 : lua_Number
                            n2 : lua_Number
                            if tonumberns(v1, &n1) && tonumberns(v2, &n2) {
                                pc += 1
                                setfltvalue(reg(R, GETARG_A(i)), luai_numidiv(L, n1, n2))
                            }
                        }
                    case .OP_BAND:
                        // op_bitwise(L, l_band)
                        v1 := reg(R, GETARG_B(i))
                        v2 := reg(R, GETARG_C(i))
                        i1 : lua_Integer
                        i2 : lua_Integer
                        if tointegerns(v1, &i1) && tointegerns(v2, &i2) {
                            pc += 1
                            setivalue(reg(R, GETARG_A(i)), l_castU2S(l_castS2U(i1) & l_castS2U(i2)))
                        }
                    case .OP_BOR:
                        // op_bitwise(L, l_bor)
                        v1 := reg(R, GETARG_B(i))
                        v2 := reg(R, GETARG_C(i))
                        i1 : lua_Integer
                        i2 : lua_Integer
                        if tointegerns(v1, &i1) && tointegerns(v2, &i2) {
                            pc += 1
                            setivalue(reg(R, GETARG_A(i)), l_castU2S(l_castS2U(i1) | l_castS2U(i2)))
                        }
                    case .OP_BXOR:
                        // op_bitwise(L, l_bxor)
                        v1 := reg(R, GETARG_B(i))
                        v2 := reg(R, GETARG_C(i))
                        i1 : lua_Integer
                        i2 : lua_Integer
                        if tointegerns(v1, &i1) && tointegerns(v2, &i2) {
                            pc += 1
                            setivalue(reg(R, GETARG_A(i)), l_castU2S(l_castS2U(i1) ~ l_castS2U(i2)))
                        }
                    case .OP_SHL:
                        // op_bitwise(L, luaV_shiftl)
                        v1 := reg(R, GETARG_B(i))
                        v2 := reg(R, GETARG_C(i))
                        i1 : lua_Integer
                        i2 : lua_Integer
                        if tointegerns(v1, &i1) && tointegerns(v2, &i2) {
                            pc += 1
                            setivalue(reg(R, GETARG_A(i)), luaV_shiftl(i1, i2))
                        }
                    case .OP_SHR:
                        // op_bitwise(L, luaV_shiftr)
                        v1 := reg(R, GETARG_B(i))
                        v2 := reg(R, GETARG_C(i))
                        i1 : lua_Integer
                        i2 : lua_Integer
                        if tointegerns(v1, &i1) && tointegerns(v2, &i2) {
                            pc += 1
                            setivalue(reg(R, GETARG_A(i)), luaV_shiftr(i1, i2))
                        }
                    case .OP_MMBIN:
                        vra := reg(R, GETARG_A(i))
                        pi := instat(code, pc - 2) // original arith. expression
                        rb := reg(R, GETARG_B(i))
                        tm := cast[TMS](cast[u8](GETARG_C(i)))
                        result := base + cast[StkId](GETARG_A(pi))
                        lua_assert(OpCode.OP_ADD <= GET_OPCODE(pi) && GET_OPCODE(pi) <= OpCode.OP_SHR)
                        ci.u.l.savedpc = pc // savestate
                        L.top.p = ci.top.p
                        luaT_trybinTM(L, vra, rb, result, tm)?
                        trap = ci.u.l.trap // updatetrap
                    case .OP_MMBINI:
                        vra := reg(R, GETARG_A(i))
                        pi := instat(code, pc - 2) // original arith. expression
                        imm := GETARG_sB(i)
                        tm := cast[TMS](cast[u8](GETARG_C(i)))
                        flip := GETARG_k(i)
                        result := base + cast[StkId](GETARG_A(pi))
                        ci.u.l.savedpc = pc // savestate
                        L.top.p = ci.top.p
                        luaT_trybiniTM(L, vra, cast[lua_Integer](imm), flip, result, tm)?
                        trap = ci.u.l.trap // updatetrap
                    case .OP_MMBINK:
                        vra := reg(R, GETARG_A(i))
                        pi := instat(code, pc - 2) // original arith. expression
                        imm := kvalue(k, GETARG_B(i))
                        tm := cast[TMS](cast[u8](GETARG_C(i)))
                        flip := GETARG_k(i)
                        result := base + cast[StkId](GETARG_A(pi))
                        ci.u.l.savedpc = pc // savestate
                        L.top.p = ci.top.p
                        luaT_trybinassocTM(L, vra, imm, flip, result, tm)?
                        trap = ci.u.l.trap // updatetrap
                    case .OP_UNM:
                        ra := base + cast[StkId](GETARG_A(i))
                        rb := reg(R, GETARG_B(i))
                        nb : lua_Number
                        if ttisinteger(rb) {
                            ib := ivalue(rb)
                            setivalue(reg(R, GETARG_A(i)), l_castU2S(l_castS2U(0) - l_castS2U(ib)))
                        }
                        else if tonumberns(rb, &nb) {
                            setfltvalue(reg(R, GETARG_A(i)), luai_numunm(L, nb))
                        }
                        else {
                            ci.u.l.savedpc = pc // savestate
                            L.top.p = ci.top.p
                            luaT_trybinTM(L, rb, rb, ra, .TM_UNM)?
                            trap = ci.u.l.trap // updatetrap
                        }
                    case .OP_BNOT:
                        ra := base + cast[StkId](GETARG_A(i))
                        rb := reg(R, GETARG_B(i))
                        ib : lua_Integer
                        if tointegerns(rb, &ib) {
                            setivalue(reg(R, GETARG_A(i)), l_castU2S(~l_castS2U(0) ~ l_castS2U(ib)))
                        }
                        else {
                            ci.u.l.savedpc = pc // savestate
                            L.top.p = ci.top.p
                            luaT_trybinTM(L, rb, rb, ra, .TM_BNOT)?
                            trap = ci.u.l.trap // updatetrap
                        }
                    case .OP_NOT:
                        rb := reg(R, GETARG_B(i))
                        if l_isfalse(rb) {
                            setbtvalue(reg(R, GETARG_A(i)))
                        }
                        else {
                            setbfvalue(reg(R, GETARG_A(i)))
                        }
                    case .OP_LEN:
                        ra := base + cast[StkId](GETARG_A(i))
                        ci.u.l.savedpc = pc // savestate
                        L.top.p = ci.top.p
                        luaV_objlen(L, ra, reg(R, GETARG_B(i)))?
                        trap = ci.u.l.trap // updatetrap
                    case .OP_CONCAT:
                        ra := base + cast[StkId](GETARG_A(i))
                        n := GETARG_B(i) // number of elements to concatenate
                        L.top.p = ra + cast[StkId](n) // mark the end of concat operands
                        ci.u.l.savedpc = pc // ProtectNT
                        luaV_concat(L, n)?
                        trap = ci.u.l.trap
                        if G(L).GCdebt <= 0 {
                            // checkGC(L, L.top.p): luaC_condGC
                            ci.u.l.savedpc = pc // Upstream: and L->top.p = L->top.p, which does nothing
                            luaC_step(L)?
                            trap = ci.u.l.trap // updatetrap
                        } // 'luaV_concat' ensures correct top
                        if LUA_HARDMEMTESTS && gcrunning(G(L)) {
                            // condchangemem
                            ci.u.l.savedpc = pc
                            luaC_fullgc(L, 0)?
                            trap = ci.u.l.trap // updatetrap
                        }
                        luai_threadyield(L)
                    case .OP_CLOSE:
                        ra := base + cast[StkId](GETARG_A(i))
                        /*
                         * Upstream: lua_assert(!GETARG_B(i)), 'close must be alive; the parser's dead placeholder
                         * (B 1) is never reached in its code, but a binary chunk may jump to one, which closes as any
                         * CLOSE does, so it's not asserted here (lverify.hsc doesn't follow the flow to rule it out)
                         */
                        ci.u.l.savedpc = pc // savestate
                        L.top.p = ci.top.p
                        luaF_close(L, ra, LUA_OK, 1)?
                        trap = ci.u.l.trap // updatetrap
                    case .OP_TBC:
                        ra := base + cast[StkId](GETARG_A(i))
                        // create new to-be-closed upvalue
                        ci.u.l.savedpc = pc // halfProtect
                        L.top.p = ci.top.p
                        luaF_newtbcupval(L, ra)?
                    case .OP_JMP:
                        pc = cast[u32](cast[i32](pc) + GETARG_sJ(i)) // dojump(ci, i, 0)
                        trap = ci.u.l.trap // updatetrap
                    case .OP_EQ:
                        vra := reg(R, GETARG_A(i))
                        rb := reg(R, GETARG_B(i))
                        ci.u.l.savedpc = pc // savestate
                        L.top.p = ci.top.p // Protect
                        cond := luaV_equalobj(L, vra, rb)?
                        trap = ci.u.l.trap // updatetrap
                        if cond != GETARG_k(i) {
                            pc += 1
                        }
                        else {
                            // donextjump
                            ni := instat(code, pc)
                            pc = cast[u32](cast[i32](pc) + GETARG_sJ(ni) + 1) // dojump
                            trap = ci.u.l.trap // updatetrap
                        }
                    case .OP_LT:
                        // op_order(L, l_lti, LTnum, lessthanothers)
                        vra := reg(R, GETARG_A(i))
                        cond : i32
                        rb := reg(R, GETARG_B(i))
                        if ttisinteger(vra) && ttisinteger(rb) {
                            ia := ivalue(vra)
                            ib := ivalue(rb)
                            cond = if ia < ib { 1 } else { 0 }
                        }
                        else if ttisnumber(vra) && ttisnumber(rb) {
                            cond = LTnum(vra, rb)
                        }
                        else {
                            ci.u.l.savedpc = pc // savestate
                            L.top.p = ci.top.p
                            cond = lessthanothers(L, vra, rb)?
                            trap = ci.u.l.trap // updatetrap
                        }
                        if cond != GETARG_k(i) {
                            pc += 1
                        }
                        else {
                            // donextjump
                            ni := instat(code, pc)
                            pc = cast[u32](cast[i32](pc) + GETARG_sJ(ni) + 1) // dojump
                            trap = ci.u.l.trap // updatetrap
                        }
                    case .OP_LE:
                        // op_order(L, l_lei, LEnum, lessequalothers)
                        vra := reg(R, GETARG_A(i))
                        cond : i32
                        rb := reg(R, GETARG_B(i))
                        if ttisinteger(vra) && ttisinteger(rb) {
                            ia := ivalue(vra)
                            ib := ivalue(rb)
                            cond = if ia <= ib { 1 } else { 0 }
                        }
                        else if ttisnumber(vra) && ttisnumber(rb) {
                            cond = LEnum(vra, rb)
                        }
                        else {
                            ci.u.l.savedpc = pc // savestate
                            L.top.p = ci.top.p
                            cond = lessequalothers(L, vra, rb)?
                            trap = ci.u.l.trap // updatetrap
                        }
                        if cond != GETARG_k(i) {
                            pc += 1
                        }
                        else {
                            // donextjump
                            ni := instat(code, pc)
                            pc = cast[u32](cast[i32](pc) + GETARG_sJ(ni) + 1) // dojump
                            trap = ci.u.l.trap // updatetrap
                        }
                    case .OP_EQK:
                        vra := reg(R, GETARG_A(i))
                        rb := kvalue(k, GETARG_B(i))
                        // basic types do not use '__eq'; we can use raw equality
                        cond := luaV_rawequalobj(vra, rb)
                        if cond != GETARG_k(i) {
                            pc += 1
                        }
                        else {
                            // donextjump
                            ni := instat(code, pc)
                            pc = cast[u32](cast[i32](pc) + GETARG_sJ(ni) + 1) // dojump
                            trap = ci.u.l.trap // updatetrap
                        }
                    case .OP_EQI:
                        vra := reg(R, GETARG_A(i))
                        cond : i32
                        im := GETARG_sB(i)
                        if ttisinteger(vra) {
                            cond = if ivalue(vra) == cast[lua_Integer](im) { 1 } else { 0 }
                        }
                        else if ttisfloat(vra) {
                            cond = if fltvalue(vra) == cast[lua_Number](im) { 1 } else { 0 }
                        }
                        else {
                            cond = 0 // other types cannot be equal to a number
                        }
                        if cond != GETARG_k(i) {
                            pc += 1
                        }
                        else {
                            // donextjump
                            ni := instat(code, pc)
                            pc = cast[u32](cast[i32](pc) + GETARG_sJ(ni) + 1) // dojump
                            trap = ci.u.l.trap // updatetrap
                        }
                    case .OP_LTI:
                        // op_orderI(L, l_lti, luai_numlt, 0, TM_LT)
                        vra := reg(R, GETARG_A(i))
                        cond : i32
                        im := GETARG_sB(i)
                        if ttisinteger(vra) {
                            cond = if ivalue(vra) < cast[lua_Integer](im) { 1 } else { 0 }
                        }
                        else if ttisfloat(vra) {
                            fa := fltvalue(vra)
                            fim := cast[lua_Number](im)
                            cond = if fa < fim { 1 } else { 0 }
                        }
                        else {
                            isf := GETARG_C(i)
                            ci.u.l.savedpc = pc // savestate
                            L.top.p = ci.top.p
                            cond = luaT_callorderiTM(L, vra, im, 0, isf, .TM_LT)?
                            trap = ci.u.l.trap // updatetrap
                        }
                        if cond != GETARG_k(i) {
                            pc += 1
                        }
                        else {
                            // donextjump
                            ni := instat(code, pc)
                            pc = cast[u32](cast[i32](pc) + GETARG_sJ(ni) + 1) // dojump
                            trap = ci.u.l.trap // updatetrap
                        }
                    case .OP_LEI:
                        // op_orderI(L, l_lei, luai_numle, 0, TM_LE)
                        vra := reg(R, GETARG_A(i))
                        cond : i32
                        im := GETARG_sB(i)
                        if ttisinteger(vra) {
                            cond = if ivalue(vra) <= cast[lua_Integer](im) { 1 } else { 0 }
                        }
                        else if ttisfloat(vra) {
                            fa := fltvalue(vra)
                            fim := cast[lua_Number](im)
                            cond = if fa <= fim { 1 } else { 0 }
                        }
                        else {
                            isf := GETARG_C(i)
                            ci.u.l.savedpc = pc // savestate
                            L.top.p = ci.top.p
                            cond = luaT_callorderiTM(L, vra, im, 0, isf, .TM_LE)?
                            trap = ci.u.l.trap // updatetrap
                        }
                        if cond != GETARG_k(i) {
                            pc += 1
                        }
                        else {
                            // donextjump
                            ni := instat(code, pc)
                            pc = cast[u32](cast[i32](pc) + GETARG_sJ(ni) + 1) // dojump
                            trap = ci.u.l.trap // updatetrap
                        }
                    case .OP_GTI:
                        // op_orderI(L, l_gti, luai_numgt, 1, TM_LT)
                        vra := reg(R, GETARG_A(i))
                        cond : i32
                        im := GETARG_sB(i)
                        if ttisinteger(vra) {
                            cond = if ivalue(vra) > cast[lua_Integer](im) { 1 } else { 0 }
                        }
                        else if ttisfloat(vra) {
                            fa := fltvalue(vra)
                            fim := cast[lua_Number](im)
                            cond = if fa > fim { 1 } else { 0 }
                        }
                        else {
                            isf := GETARG_C(i)
                            ci.u.l.savedpc = pc // savestate
                            L.top.p = ci.top.p
                            cond = luaT_callorderiTM(L, vra, im, 1, isf, .TM_LT)?
                            trap = ci.u.l.trap // updatetrap
                        }
                        if cond != GETARG_k(i) {
                            pc += 1
                        }
                        else {
                            // donextjump
                            ni := instat(code, pc)
                            pc = cast[u32](cast[i32](pc) + GETARG_sJ(ni) + 1) // dojump
                            trap = ci.u.l.trap // updatetrap
                        }
                    case .OP_GEI:
                        // op_orderI(L, l_gei, luai_numge, 1, TM_LE)
                        vra := reg(R, GETARG_A(i))
                        cond : i32
                        im := GETARG_sB(i)
                        if ttisinteger(vra) {
                            cond = if ivalue(vra) >= cast[lua_Integer](im) { 1 } else { 0 }
                        }
                        else if ttisfloat(vra) {
                            fa := fltvalue(vra)
                            fim := cast[lua_Number](im)
                            cond = if fa >= fim { 1 } else { 0 }
                        }
                        else {
                            isf := GETARG_C(i)
                            ci.u.l.savedpc = pc // savestate
                            L.top.p = ci.top.p
                            cond = luaT_callorderiTM(L, vra, im, 1, isf, .TM_LE)?
                            trap = ci.u.l.trap // updatetrap
                        }
                        if cond != GETARG_k(i) {
                            pc += 1
                        }
                        else {
                            // donextjump
                            ni := instat(code, pc)
                            pc = cast[u32](cast[i32](pc) + GETARG_sJ(ni) + 1) // dojump
                            trap = ci.u.l.trap // updatetrap
                        }
                    case .OP_TEST:
                        cond : i32 = if !l_isfalse(reg(R, GETARG_A(i))) { 1 } else { 0 }
                        if cond != GETARG_k(i) {
                            pc += 1
                        }
                        else {
                            // donextjump
                            ni := instat(code, pc)
                            pc = cast[u32](cast[i32](pc) + GETARG_sJ(ni) + 1) // dojump
                            trap = ci.u.l.trap // updatetrap
                        }
                    case .OP_TESTSET:
                        rb := reg(R, GETARG_B(i))
                        if (if l_isfalse(rb) { 1 } else { 0 }) == GETARG_k(i) {
                            pc += 1
                        }
                        else {
                            setobj(L, reg(R, GETARG_A(i)), rb)
                            // donextjump
                            ni := instat(code, pc)
                            pc = cast[u32](cast[i32](pc) + GETARG_sJ(ni) + 1) // dojump
                            trap = ci.u.l.trap // updatetrap
                        }
                    case .OP_CALL:
                        ra := base + cast[StkId](GETARG_A(i))
                        b := GETARG_B(i)
                        nresults := GETARG_C(i) - 1
                        if b != 0 {
                            // fixed number of arguments?
                            L.top.p = ra + cast[StkId](b) // top signals number of arguments
                        }
                        // else previous instruction set top
                        ci.u.l.savedpc = pc // in case of errors
                        newci := luaD_precall(L, ra, nresults)?
                        if newci is_none {
                            trap = ci.u.l.trap // C call; nothing else to be done
                        }
                        else {
                            // Lua call: run function in this same C frame
                            ci = bit_cast[ptr[mut CallInfo]](newci)
                            break 3 // Upstream: goto startfunc
                        }
                    case .OP_TAILCALL:
                        ra := base + cast[StkId](GETARG_A(i))
                        b := GETARG_B(i) // number of arguments + 1 (function)
                        nparams1 := GETARG_C(i)
                        // delta is virtual 'func' - real 'func' (vararg functions)
                        delta := if nparams1 != 0 { ci.u.l.nextraargs + nparams1 } else { 0 }
                        if b != 0 {
                            L.top.p = ra + cast[StkId](b)
                        }
                        else {
                            // previous instruction set top
                            b = cast[i32](L.top.p - ra)
                        }
                        ci.u.l.savedpc = pc // several calls here can raise errors
                        if TESTARG_k(i) != 0 {
                            luaF_closeupval(L, base) // close upvalues from current call
                            if intrinsics.unlikely(L.tbclist.p >= base) {
                                // Upstream: lua_assert(L->tbclist.p < base), no pending tbc variables (calloverclose)
                                return .Error(calloverclose(L, ci, true))
                            }
                            lua_assert(base == ci.func.p + 1)
                        }
                        n := luaD_pretailcall(L, ci, ra, b, delta)? // number of results when calling a C function
                        if n < 0 {
                            // Lua function?
                            break 3 // Upstream: goto startfunc; execute the callee
                        }
                        else {
                            // C function?
                            restorevafunc(L, ci, delta) // restore 'func' (if vararg)
                            luaD_poscall(L, ci, n)? // finish caller
                            trap = ci.u.l.trap // 'luaD_poscall' can change hooks
                            break 2 // Upstream: goto ret; caller returns after the tail call
                        }
                    case .OP_RETURN:
                        ra := base + cast[StkId](GETARG_A(i))
                        n := GETARG_B(i) - 1 // number of results
                        nparams1 := GETARG_C(i)
                        if n < 0 {
                            // not fixed?
                            n = cast[i32](L.top.p - ra) // get what is available
                        }
                        ci.u.l.savedpc = pc
                        if TESTARG_k(i) != 0 {
                            // may there be open upvalues?
                            ci.u2.nres = n // save number of returns
                            if L.top.p < ci.top.p {
                                L.top.p = ci.top.p
                            }
                            luaF_close(L, base, CLOSEKTOP, 1)?
                            trap = ci.u.l.trap // updatetrap
                            if intrinsics.unlikely(trap != 0) {
                                // updatestack
                                base = ci.func.p + 1 // updatebase
                                R = frameregs(L, base)
                                ra = base + cast[StkId](GETARG_A(i))
                            }
                        }
                        if nparams1 != 0 {
                            // vararg function?
                            restorevafunc(L, ci, ci.u.l.nextraargs + nparams1)
                        }
                        L.top.p = ra + cast[StkId](n) // set call for 'luaD_poscall'
                        luaD_poscall(L, ci, n)?
                        trap = ci.u.l.trap // 'luaD_poscall' can change hooks
                        break 2 // Upstream: goto ret
                    case .OP_RETURN0:
                        if intrinsics.unlikely(L.hookmask != 0) {
                            ra := base + cast[StkId](GETARG_A(i))
                            L.top.p = ra
                            ci.u.l.savedpc = pc
                            luaD_poscall(L, ci, 0)? // no hurry...
                            trap = 1
                        }
                        else {
                            // do the 'poscall' here
                            nres := get_nresults(ci.callstatus)
                            L.ci = ci.previous // back to caller
                            L.top.p = base - 1
                            loop {
                                if intrinsics.likely(!(nres > 0)) {
                                    break
                                }
                                setnilvalue(s2v(L, L.top.p)) // all results are nil
                                L.top.p += 1
                                nres -= 1
                            }
                        }
                        break 2 // Upstream: goto ret
                    case .OP_RETURN1:
                        if intrinsics.unlikely(L.hookmask != 0) {
                            ra := base + cast[StkId](GETARG_A(i))
                            L.top.p = ra + 1
                            ci.u.l.savedpc = pc
                            luaD_poscall(L, ci, 1)? // no hurry...
                            trap = 1
                        }
                        else {
                            // do the 'poscall' here
                            nres := get_nresults(ci.callstatus)
                            L.ci = ci.previous // back to caller
                            if nres == 0 {
                                L.top.p = base - 1 // asked for no results
                            }
                            else {
                                setobj2s(L, base - 1, reg(R, GETARG_A(i))) // at least this result
                                L.top.p = base
                                loop {
                                    if intrinsics.likely(!(nres > 1)) {
                                        break
                                    }
                                    setnilvalue(s2v(L, L.top.p)) // complete missing results
                                    L.top.p += 1
                                    nres -= 1
                                }
                            }
                        }
                        break 2 // Upstream: the label ret follows, after the dispatch loop here
                    case .OP_FORLOOP:
                        // Upstream: ra and s2v(ra + n); through the frame view here
                        a := GETARG_A(i)
                        if ttisinteger(reg(R, a + 1)) {
                            // integer loop?
                            /*
                             * Upstream: ivalue and chgivalue on A and A + 2, which forprep left integers; but the
                             * loop's body may have changed them (debug.setlocal), so the counter and the control
                             * variable are read as integers whatever they hold, and set with their tag
                             * (lverify.hsc's header)
                             */
                            count := l_castS2U(reg(R, a).value_.i)
                            if count > 0 {
                                // still more iterations?
                                step := ivalue(reg(R, a + 1))
                                idx := reg(R, a + 2).value_.i // control variable
                                setivalue(reg(R, a), l_castU2S(count - 1)) // update counter
                                idx = l_castU2S(l_castS2U(idx) + l_castS2U(step)) // add step to index
                                setivalue(reg(R, a + 2), idx) // update control variable
                                pc -= cast[u32](GETARG_Bx(i)) // jump back
                            }
                        }
                        else if floatforloop(L, R, i) != 0 {
                            // float loop
                            pc -= cast[u32](GETARG_Bx(i)) // jump back
                        }
                        trap = ci.u.l.trap // allows a signal to break the loop
                    case .OP_FORPREP:
                        ci.u.l.savedpc = pc // savestate
                        L.top.p = ci.top.p // in case of errors
                        if forprep(L, R, i)? != 0 {
                            pc += cast[u32](GETARG_Bx(i)) + 1 // skip the loop
                        }
                    case .OP_TFORPREP:
                        ra := base + cast[StkId](GETARG_A(i))
                        ci.u.l.savedpc = pc // halfProtect
                        L.top.p = ci.top.p
                        tforprep(L, R, i, ra)?
                        pc += cast[u32](GETARG_Bx(i)) // go to end of the loop
                        i = instat(code, pc) // fetch next instruction
                        pc += 1
                        lua_assert(GET_OPCODE(i) == .OP_TFORCALL && ra == base + cast[StkId](GETARG_A(i)))
                        /*
                         * Upstream: goto l_tforcall, and from there goto l_tforloop, which run the next instructions
                         * without vmfetch's hook check. Their code is repeated here, its calls in tforprep and
                         * tforcall, so that each opcode keeps a case of its own and the switch stays one jump table.
                         */
                        {
                            ra := base + cast[StkId](GETARG_A(i))
                            ci.u.l.savedpc = pc // ProtectNT
                            tforcall(L, R, i, ra, GETARG_C(i))? // do the call
                            trap = ci.u.l.trap
                            if intrinsics.unlikely(trap != 0) {
                                // updatestack: stack may have changed
                                base = ci.func.p + 1 // updatebase
                                R = frameregs(L, base)
                                ra = base + cast[StkId](GETARG_A(i))
                            }
                            i = instat(code, pc) // go to next instruction
                            pc += 1
                            lua_assert(GET_OPCODE(i) == .OP_TFORLOOP && ra == base + cast[StkId](GETARG_A(i)))
                        }
                        {
                            // Upstream: s2v(ra + 3); through the frame view here
                            if !ttisnil(reg(R, GETARG_A(i) + 3)) {
                                // continue loop?
                                pc -= cast[u32](GETARG_Bx(i)) // jump back
                            }
                        }
                    case .OP_TFORCALL:
                        {
                            ra := base + cast[StkId](GETARG_A(i))
                            ci.u.l.savedpc = pc // ProtectNT
                            tforcall(L, R, i, ra, GETARG_C(i))? // do the call
                            trap = ci.u.l.trap
                            if intrinsics.unlikely(trap != 0) {
                                // updatestack: stack may have changed
                                base = ci.func.p + 1 // updatebase
                                R = frameregs(L, base)
                                ra = base + cast[StkId](GETARG_A(i))
                            }
                            i = instat(code, pc) // go to next instruction
                            pc += 1
                            lua_assert(GET_OPCODE(i) == .OP_TFORLOOP && ra == base + cast[StkId](GETARG_A(i)))
                        }
                        // Upstream: goto l_tforloop
                        {
                            // Upstream: s2v(ra + 3); through the frame view here
                            if !ttisnil(reg(R, GETARG_A(i) + 3)) {
                                // continue loop?
                                pc -= cast[u32](GETARG_Bx(i)) // jump back
                            }
                        }
                    case .OP_TFORLOOP:
                        // Upstream: s2v(ra + 3); through the frame view here
                        if !ttisnil(reg(R, GETARG_A(i) + 3)) {
                            // continue loop?
                            pc -= cast[u32](GETARG_Bx(i)) // jump back
                        }
                    case .OP_SETLIST:
                        ra := base + cast[StkId](GETARG_A(i))
                        n := cast[u32](GETARG_vB(i))
                        last := cast[u32](GETARG_vC(i))
                        vra := reg(R, GETARG_A(i))
                        if intrinsics.unlikely(!ttistable(vra)) {
                            /*
                             * Upstream: no check (hvalue's lua_assert only); the register's type is decided at run
                             * time, as debug.setlocal or a binary chunk may leave anything there, so a value that
                             * isn't a table raises the error indexing it would (lverify.hsc's header)
                             */
                            ci.u.l.savedpc = pc // savestate
                            L.top.p = ci.top.p
                            return .Error(luaG_typeerror(L, vra, "index"))
                        }
                        h := hvalue(vra)
                        if n == 0 {
                            n = cast[u32](L.top.p - ra) - 1 // get up to the top
                        }
                        else {
                            L.top.p = ci.top.p // correct top in case of emergency GC
                        }
                        last += n
                        if TESTARG_k(i) != 0 {
                            last += cast[u32](GETARG_Ax(instat(code, pc))) * (MAXARG_vC + 1)
                            pc += 1
                        }
                        // when 'n' is known, table should have proper size
                        if last > h.asize {
                            /*
                             * needs more space?
                             * fixed-size sets should have space preallocated
                             * Upstream: lua_assert(GETARG_vB(i) == 0); not here, as the table may not be the one the
                             * constructor's NEWTABLE sized (debug.setlocal, or a binary chunk), which the resize
                             * serves as well
                             */
                            luaH_resizearray(L, h, last)? // preallocate it at once
                        }
                        loop {
                            if !(n > 0) {
                                break
                            }
                            /*
                             * Upstream: s2v(ra + n), as here; not through R, as n may reach past the frame (up to
                             * the top, after a call's or a vararg's results)
                             */
                            val := s2v(L, ra + n)
                            obj2arr(h, last - 1, val)
                            last -= 1
                            luaC_barrierback(L, obj2gco(h), val)
                            n -= 1
                        }
                    case .OP_CLOSURE:
                        ra := base + cast[StkId](GETARG_A(i))
                        np := protoat(p, GETARG_Bx(i))
                        ci.u.l.savedpc = pc // halfProtect
                        L.top.p = ci.top.p
                        pushclosure(L, np, lclosure_upvals(cl), base, ra)?
                        if G(L).GCdebt <= 0 {
                            // checkGC(L, ra + 1): luaC_condGC
                            ci.u.l.savedpc = pc
                            L.top.p = ra + 1
                            luaC_step(L)?
                            trap = ci.u.l.trap // updatetrap
                        }
                        if LUA_HARDMEMTESTS && gcrunning(G(L)) {
                            // condchangemem
                            ci.u.l.savedpc = pc
                            L.top.p = ra + 1
                            luaC_fullgc(L, 0)?
                            trap = ci.u.l.trap // updatetrap
                        }
                        luai_threadyield(L)
                    case .OP_VARARG:
                        ra := base + cast[StkId](GETARG_A(i))
                        n := GETARG_C(i) - 1 // required results (-1 means all)
                        vatab := if GETARG_k(i) != 0 { GETARG_B(i) } else { -1 }
                        ci.u.l.savedpc = pc // savestate
                        L.top.p = ci.top.p
                        luaT_getvarargs(L, ci, ra, n, vatab)?
                        trap = ci.u.l.trap // updatetrap
                    case .OP_GETVARG:
                        ra := base + cast[StkId](GETARG_A(i))
                        rc := reg(R, GETARG_C(i))
                        luaT_getvararg(L, ci, ra, rc)
                    case .OP_ERRNNIL:
                        vra := reg(R, GETARG_A(i))
                        if !ttisnil(vra) {
                            ci.u.l.savedpc = pc // halfProtect
                            L.top.p = ci.top.p
                            return .Error(luaG_errnnil(L, cl, GETARG_Bx(i)))
                        }
                    case .OP_VARARGPREP:
                        ci.u.l.savedpc = pc // ProtectNT
                        luaT_adjustvarargs(L, ci, p)?
                        trap = ci.u.l.trap
                        if intrinsics.unlikely(trap != 0) {
                            // previous "Protect" updated trap
                            luaD_hookcall(L, ci)?
                            L.oldpc = 1 // next opcode will be seen as a "new" line
                        }
                        base = ci.func.p + 1 // updatebase: function has new base after adjustment
                        R = frameregs(L, base)
                    case .OP_EXTRAARG: lua_assert(false)
                }
            }
            // Upstream: the label ret, return from a Lua function
            if (ci.callstatus & CIST_FRESH) != 0 {
                return .Ok // end this frame
            }
            else {
                ci = bit_cast[ptr[mut CallInfo]](ci.previous)
                // Upstream: goto returning; continue running caller in this frame
            }
        }
    }
}

/* }================================================================== */
