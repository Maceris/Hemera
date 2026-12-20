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
 * lvm.h's macros, to port as functions or constants (README, Names):
 *
 * #define cvt2str(o) ttisnumber(o)  (defined more than once, under #if)
 * #define cvt2num(o) ttisstring(o)  (defined more than once, under #if)
 * #define tonumber(o,n) \
 * 	(ttisfloat(o) ? (*(n) = fltvalue(o), 1) : luaV_tonumber_(o,n))
 * #define tointeger(o,i) \
 *   (l_likely(ttisinteger(o)) ? (*(i) = ivalue(o), 1) \
 *                           : luaV_tointeger(o,i,LUA_FLOORN2I))
 * #define luaV_rawequalobj(t1,t2) luaV_equalobj(NULL,t1,t2)
 * #define luaV_fastget(t,k,res,f, tag) \
 *   (tag = (!ttistable(t) ? LUA_VNOTABLE : f(hvalue(t), k, res)))
 * #define luaV_fastgeti(t,k,res,tag) \
 *   if (!ttistable(t)) tag = LUA_VNOTABLE; \
 *   else { luaH_fastgeti(hvalue(t), k, res, tag); }
 * #define luaV_fastset(t,k,val,hres,f) \
 *   (hres = (!ttistable(t) ? HNOTATABLE : f(hvalue(t), k, val)))
 * #define luaV_fastseti(t,k,val,hres) \
 *   if (!ttistable(t)) hres = HNOTATABLE; \
 *   else { luaH_fastseti(hvalue(t), k, val, hres); }
 * #define luaV_finishfastset(L,t,v) luaC_barrierback(L, gcvalue(t), v)
 *
 * intop(op, v1, v2), l_castU2S(l_castS2U(v1) op l_castS2U(v2)), is written out where it's used.
 */

/** How floats with a fraction are rounded to integers by default (LUA_FLOORN2I): they aren't, they fail. */
LUA_FLOORN2I :: F2Imod.F2Ieq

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
l_strton :: fn(obj : ptr[TValue], result : ptr[mut TValue]) -> i32 {
    not_ported("lvm.c's l_strton isn't ported")
}

/*
 ** Try to convert a value to a float. The float case is already handled
 ** by the macro 'tonumber'.
 */
luaV_tonumber_ :: fn(obj : ptr[TValue], n : ptr[mut lua_Number]) -> i32 {
    not_ported("lvm.c's luaV_tonumber_ isn't ported")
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
luaV_tointeger :: fn(obj : ptr[TValue], p : ptr[mut lua_Integer], mode : F2Imod) -> i32 {
    not_ported("lvm.c's luaV_tointeger isn't ported")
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
luaV_equalobj :: fn(L : ptr[mut lua_State], t1 : ptr[TValue], t2 : ptr[TValue]) -> Result[i32, Thrown] {
    not_ported("lvm.c's luaV_equalobj isn't ported")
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
