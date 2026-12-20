package lua

/*
 * lvm.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Lua virtual machine
 */

/** Whether all of lvm.c is ported. */
LVM_PORTED :: false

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
    if ttisinteger(o) {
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
    if ttisinteger(o) {
        i^ = ivalue(o)
        return true
    }
    return luaV_tointegerns(o, i, LUA_FLOORN2I) != 0
}

/** x shifted right by y bits, logically; a negative y shifts left (luaV_shiftr). See luaV_shiftl. */
luaV_shiftr :: fn(x : lua_Integer, y : lua_Integer) -> lua_Integer {
    return luaV_shiftl(x, l_castU2S(0 - l_castS2U(y)))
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
    not_ported("lvm.c's forlimit isn't ported")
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
forprep :: fn(L : ptr[mut lua_State], ra : StkId) -> Result[i32, Thrown] {
    not_ported("lvm.c's forprep isn't ported")
}

/*
 ** Execute a step of a float numerical for loop, returning
 ** true iff the loop must continue. (The integer case is
 ** written inline with opcode OP_FORLOOP, for performance.)
 */
floatforloop :: fn(L : ptr[mut lua_State], ra : StkId) -> i32 {
    not_ported("lvm.c's floatforloop isn't ported")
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
    not_ported("lvm.c's luaV_finishget isn't ported")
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
    not_ported("lvm.c's luaV_finishset isn't ported")
}

/*
 ** Compare two strings 'ts1' x 'ts2', returning an integer less-equal-
 ** -greater than zero if 'ts1' is less-equal-greater than 'ts2'.
 ** The code is a little tricky because it allows '\0' in the strings
 ** and it uses 'strcoll' (to respect locales) for each segment
 ** of the strings. Note that segments can compare equal but still
 ** have different lengths.
 */
l_strcmp :: fn(ts1 : ptr[TString], ts2 : ptr[TString]) -> i32 {
    not_ported("lvm.c's l_strcmp isn't ported")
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
LTintfloat :: fn(i : lua_Integer, f : lua_Number) -> i32 {
    not_ported("lvm.c's LTintfloat isn't ported")
}

/*
 ** Check whether integer 'i' is less than or equal to float 'f'.
 ** See comments on previous function.
 */
LEintfloat :: fn(i : lua_Integer, f : lua_Number) -> i32 {
    not_ported("lvm.c's LEintfloat isn't ported")
}

/*
 ** Check whether float 'f' is less than integer 'i'.
 ** See comments on previous function.
 */
LTfloatint :: fn(f : lua_Number, i : lua_Integer) -> i32 {
    not_ported("lvm.c's LTfloatint isn't ported")
}

/*
 ** Check whether float 'f' is less than or equal to integer 'i'.
 ** See comments on previous function.
 */
LEfloatint :: fn(f : lua_Number, i : lua_Integer) -> i32 {
    not_ported("lvm.c's LEfloatint isn't ported")
}

/*
 ** Return 'l < r', for numbers.
 */
LTnum :: fn(l : ptr[TValue], r : ptr[TValue]) -> i32 {
    not_ported("lvm.c's LTnum isn't ported")
}

/*
 ** Return 'l <= r', for numbers.
 */
LEnum :: fn(l : ptr[TValue], r : ptr[TValue]) -> i32 {
    not_ported("lvm.c's LEnum isn't ported")
}

/*
 ** return 'l < r' for non-numbers.
 */
lessthanothers :: fn(L : ptr[mut lua_State], l : ptr[TValue], r : ptr[TValue]) -> Result[i32, Thrown] {
    not_ported("lvm.c's lessthanothers isn't ported")
}

/*
 ** Main operation less than; return 'l < r'.
 */
luaV_lessthan :: fn(L : ptr[mut lua_State], l : ptr[TValue], r : ptr[TValue]) -> Result[i32, Thrown] {
    not_ported("lvm.c's luaV_lessthan isn't ported")
}

/*
 ** return 'l <= r' for non-numbers.
 */
lessequalothers :: fn(L : ptr[mut lua_State], l : ptr[TValue], r : ptr[TValue]) -> Result[i32, Thrown] {
    not_ported("lvm.c's lessequalothers isn't ported")
}

/*
 ** Main operation less than or equal to; return 'l <= r'.
 */
luaV_lessequal :: fn(L : ptr[mut lua_State], l : ptr[TValue], r : ptr[TValue]) -> Result[i32, Thrown] {
    not_ported("lvm.c's luaV_lessequal isn't ported")
}

/*
 ** Main operation for equality of Lua values; return 't1 == t2'.
 ** L == NULL means raw equality (no metamethods)
 */
/**
 * Whether t1 == t2: an integer and a float equal when the float has the integer's value, strings by their bytes,
 * tables and full userdata by identity or else, when L is given, by their __eq metamethod.
 *
 * @param L The thread to call __eq on; null for raw equality, which never raises.
 * @return 1 if equal, 0 if not; raises what __eq raises.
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

/* copy strings in stack from top - n up to top - 1 to buffer */
copy2buff :: fn(top : StkId, n : i32, buff : mut u8[]) {
    not_ported("lvm.c's copy2buff isn't ported")
}

/*
 ** Main operation for concatenation: concat 'total' values in the stack,
 ** from 'L->top.p - total' up to 'L->top.p - 1'.
 */
luaV_concat :: fn(L : ptr[mut lua_State], total : i32) -> Result[void, Thrown] {
    not_ported("lvm.c's luaV_concat isn't ported")
}

/*
 ** Main operation 'ra = #rb'.
 */
luaV_objlen :: fn(L : ptr[mut lua_State], ra : StkId, rb : ptr[TValue]) -> Result[void, Thrown] {
    not_ported("lvm.c's luaV_objlen isn't ported")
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
    if l_castS2U(n) + 1 <= 1 {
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
    if l_castS2U(n) + 1 <= 1 {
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
/** m % n on floats: the remainder with n's sign (luai_nummod); NaN for n 0, m for an infinite n of m's sign. */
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
pushclosure :: fn(
    L : ptr[mut lua_State],
    p : ptr[mut Proto],
    encup : ptr[mut ptr[mut UpVal]],
    base : StkId,
    ra : StkId
) -> Result[void, Thrown] {
    not_ported("lvm.c's pushclosure isn't ported")
}

/*
 ** finish execution of an opcode interrupted by a yield
 */
luaV_finishOp :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    not_ported("lvm.c's luaV_finishOp isn't ported")
}

luaV_execute :: fn(L : ptr[mut lua_State], ci : ptr[mut CallInfo]) -> Result[void, Thrown] {
    not_ported("lvm.c's luaV_execute isn't ported")
}
