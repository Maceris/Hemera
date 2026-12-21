package lua

import compiler from "base:compiler"
import intrinsics from "base:intrinsics"
import math from "std:math"
import reflection from "std:reflection"
import text_buffer from "std:text_buffer"

/*
 * lobject.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Some generic functions over Lua objects
 *
 * A const char * walked by pointer is an index into a string here (README, Types), read with cstr_at, which gives
 * the '\0' C would find at its end; a function upstream returns NULL from returns -1 for it.
 */

/** Whether all of lobject.c is ported. */
LOBJECT_PORTED :: true

/*
 * -------------------------------------------------------------------------------------------------
 * luaconf.h's conversions between numbers and text, which only this file uses (luaconf.hsc)
 */

/**
 * Upstream's lua_str2number, C's strtod: reads the longest number at the start of s, after spaces, as strtod does in
 * the "C" locale: a decimal numeral, a hexadecimal one ("0x"), or inf, infinity or nan, any case, each with an
 * optional sign. "0x" with no hexadecimal digit after it reads as the 0 alone, as strtod does.
 *
 * A hexadecimal numeral goes through lua_strx2number (lobject.c's fallback), not strtod, and the two differ on a 'p'
 * with no exponent digits after it: for "0x1p" strtod gives 1 and ends before the 'p', while this gives 0 and ends
 * there too. Lua never sees the difference, since l_str2d rejects a numeral that doesn't end at the text's end.
 *
 * @param s The text; its first '\0', if any, ends it, as in C.
 * @param endptr Where the index after the number goes: 0 when there's none, as strtod sets its endptr to s.
 * @return The number: a decimal one correctly rounded (std:math's parse_64), a hexadecimal one as lua_strx2number
 *     reads it; 0 when there's none.
 */
// Upstream: C's strtod; std:math's parser here, over the numeral strtod would take (plan.md 2.7)
lua_str2number :: fn(s : string, endptr : ptr[mut int]) -> lua_Number {
    endptr^ = 0
    i : int = 0
    loop {
        if !lisspace(cstr_at(s, i)) {
            break
        }
        i += 1
    }
    start := i
    if cstr_at(s, i) == cast[i32]('-') || cstr_at(s, i) == cast[i32]('+') {
        i += 1
    }
    if cstr_at(s, i) == cast[i32]('0') && (cstr_at(s, i + 1) == cast[i32]('x') || cstr_at(s, i + 1) == cast[i32]('X')) {
        // strtod reads hexadecimal as lua_strx2number does
        hexend : int = 0
        n := lua_strx2number(s, &hexend)
        endptr^ = hexend
        if hexend != 0 {
            return n
        }
        // "0x" with no digits after it: just the 0
        endptr^ = i + 1
        return if cstr_at(s, start) == cast[i32]('-') { -0.0 } else { 0.0 }
    }
    lower := ltolower_any(cstr_at(s, i))
    if lower == cast[i32]('i') || lower == cast[i32]('n') {
        return str2special(s, start, i, endptr)
    }
    digits := 0
    loop {
        if !lisdigit(cstr_at(s, i)) {
            break
        }
        i += 1
        digits += 1
    }
    if cstr_at(s, i) == cast[i32]('.') {
        i += 1
        loop {
            if !lisdigit(cstr_at(s, i)) {
                break
            }
            i += 1
            digits += 1
        }
    }
    if digits == 0 {
        return 0.0 // no number
    }
    if cstr_at(s, i) == cast[i32]('e') || cstr_at(s, i) == cast[i32]('E') {
        // an exponent, only if it has digits
        j := i + 1
        if cstr_at(s, j) == cast[i32]('-') || cstr_at(s, j) == cast[i32]('+') {
            j += 1
        }
        if lisdigit(cstr_at(s, j)) {
            loop {
                if !lisdigit(cstr_at(s, j)) {
                    break
                }
                j += 1
            }
            i = j
        }
    }
    endptr^ = i
    bytes :: string_bytes(s)
    if start < 0 || i < start || cast[usize](i) > bytes.count {
        // Bounds: cstr_at gives 0 past s's end, so the walk never goes past it
        abort_state("lua_str2number read past its text")
    }
    return math.parse_64(bytes_string(bytes[cast[usize](start)..<cast[usize](i)])) or_else 0.0
}

/** c in lower case if it's an ASCII letter, as it is otherwise: C's tolower, for lua_str2number. */
ltolower_any :: fn(c : i32) -> i32 {
    return if c >= cast[i32]('A') && c <= cast[i32]('Z') { c | (cast[i32]('A') ~ cast[i32]('a')) } else { c }
}

/** Whether s, from index i, starts with word, any case (word in lower case). */
str_startsci :: fn(s : string, i : int, word : string) -> bool {
    bytes :: string_bytes(word)
    for k in 0..<bytes.count {
        if ltolower_any(cstr_at(s, i + cast[int](k))) != cast[i32](bytes[k]) {
            return false
        }
    }
    return true
}

/**
 * strtod's inf, infinity, nan and nan(chars), any case, for lua_str2number.
 *
 * @param s The text.
 * @param start Where the sign is, if any.
 * @param i Where the word starts, after the sign.
 * @param endptr Where the index after what's read goes; 0 when it's no such word.
 * @return ±infinity or NaN, with the sign's sign; 0 when it's no such word.
 */
str2special :: fn(s : string, start : int, i : int, endptr : ptr[mut int]) -> lua_Number {
    negative := cstr_at(s, start) == cast[i32]('-')
    if str_startsci(s, i, "inf") {
        endptr^ = if str_startsci(s, i + 3, "inity") { i + 8 } else { i + 3 }
        return if negative { -math.infinity_64() } else { math.infinity_64() }
    }
    if str_startsci(s, i, "nan") {
        endptr^ = i + 3
        if cstr_at(s, i + 3) == cast[i32]('(') {
            // nan(n-char-sequence)
            j := i + 4
            loop {
                if !lislalnum(cstr_at(s, j)) {
                    break
                }
                j += 1
            }
            if cstr_at(s, j) == cast[i32](')') {
                endptr^ = j + 1
            }
        }
        return if negative { -math.nan_64() } else { math.nan_64() }
    }
    return 0.0
}

/**
 * Writes float n as C's printf "%.15g" (LUA_NUMBER_FMT) or "%.17g" (LUA_NUMBER_FMT_N) does, into buff (upstream's
 * lua_number2str and l_sprintf).
 *
 * @param buff Where the text goes, with no '\0' after it; it needs 24 bytes (LUA_N2SBUFFSZ is plenty).
 * @param digits 15 or 17, the significant digits.
 * @return How many bytes were written.
 */
// Upstream: C's snprintf; Hemera's %{.15g}, which writes as printf does (plan.md 2.7)
lua_number2str :: fn(buff : mut u8[], digits : i32, n : lua_Number) -> i32 {
    text := text_buffer.make(buff)
    if n != n && math.sign_bit(n) {
        // Upstream: C libraries differ for NaN; glibc writes a negative one as -nan, Hemera without the sign
        text_buffer.append(&text, "-")
    }
    if digits == 15 {
        text_buffer.append_format(&text, "%{.15g}", n)
    }
    else {
        text_buffer.append_format(&text, "%{.17g}", n)
    }
    lua_assert(!text.truncated)
    return cast[i32](text.count)
}

/**
 * Writes integer n in decimal into buff, as C's "%lld" (upstream's lua_integer2str, LUA_INTEGER_FMT).
 *
 * @param buff Where the text goes, with no '\0' after it; it needs 20 bytes.
 * @return How many bytes were written.
 */
lua_integer2str :: fn(buff : mut u8[], n : lua_Integer) -> i32 {
    text := text_buffer.make(buff)
    text_buffer.append_format(&text, "%", n)
    lua_assert(!text.truncated)
    return cast[i32](text.count)
}

/**
 * Writes pointer p into buff, as C's "%p" (upstream's lua_pointer2str).
 *
 * @param buff Where the text goes, with no '\0' after it; it needs 18 bytes.
 * @return How many bytes were written.
 */
// Upstream: C's "%p", which each C library writes its own way; Hemera's 0x and hexadecimal, or null
lua_pointer2str :: fn(buff : mut u8[], p : rawptr) -> i32 {
    text := text_buffer.make(buff)
    text_buffer.append_format(&text, "%", p)
    lua_assert(!text.truncated)
    return cast[i32](text.count)
}

/*
 * -------------------------------------------------------------------------------------------------
 * lobject.c
 */

/** log_2[i - 1] = ceil(log2(i)), for luaO_ceillog2. */
log_2 :: lu_byte.[
    0, 1, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 4, 4, 4, 4, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5, 5,
    6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6, 6,
    7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7,
    7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7, 7,
    8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8,
    8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8,
    8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8,
    8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8, 8
]

/*
 ** Computes ceil(log2(x)), which is the smallest integer n such that
 ** x <= (1 << n).
 */
/**
 * ceil(log2(x)).
 *
 * @param x Any u32 from 1; 0 gives 32, as upstream (x - 1 wraps).
 * @return The smallest n with x <= 2^n: 0 for 1, 1 for 2, 2 for 3 and 4, 32 for anything past 2^31.
 */
luaO_ceillog2 :: fn(x : u32) -> lu_byte {
    l : i32 = 0
    v := x - 1
    loop {
        if v < 256 {
            break
        }
        l += 8
        v >>= 8
    }
    return cast[lu_byte](l + cast[i32](log_2[v]))
}

/*
 ** Encodes 'p'% as a floating-point byte, represented as (eeeexxxx).
 ** The exponent is represented using excess-7. Mimicking IEEE 754, the
 ** representation normalizes the number when possible, assuming an extra
 ** 1 before the mantissa (xxxx) and adding one to the exponent (eeee)
 ** to signal that. So, the real value is (1xxxx) * 2^(eeee - 7 - 1) if
 ** eeee != 0, and (xxxx) * 2^-7 otherwise (subnormal numbers).
 */
/**
 * p percent as a floating-point byte (eeeexxxx), rounded up, for the collector's parameters.
 *
 * @param p A percentage, any u32; from 396800 (0x1F << 7 times 100) up, the largest byte, 0xFF.
 * @return The byte; luaO_applyparam reads it back.
 */
luaO_codeparam :: fn(p : u32) -> lu_byte {
    if cast[lu_mem](p) >= (cast[lu_mem](0x1F) << (0xF - 7 - 1)) * 100 {
        // overflow?
        return 0xFF // return maximum value
    }
    else {
        q := (cast[l_uint32](p) * 128 + 99) / 100 // round up the division
        if q < 0x10 {
            /*
             * subnormal number?
             * exponent bits are already zero; nothing else to do
             */
            return cast[lu_byte](q)
        }
        else {
            /*
             * p >= 0x10 implies ceil(log2(p + 1)) >= 5
             * preserve 5 bits in 'p'
             */
            log := cast[u32](luaO_ceillog2(q + 1)) - 5
            return cast[lu_byte](((q >> log) - 0x10) | ((log + 1) << 4))
        }
    }
}

/*
 ** Computes 'p' times 'x', where 'p' is a floating-point byte. Roughly,
 ** we have to multiply 'x' by the mantissa and then shift accordingly to
 ** the exponent.  If the exponent is positive, both the multiplication
 ** and the shift increase 'x', so we have to care only about overflows.
 ** For negative exponents, however, multiplying before the shift keeps
 ** more significant bits, as long as the multiplication does not
 ** overflow, so we check which order is best.
 */
/**
 * x times floating-point byte p (luaO_codeparam's).
 *
 * @param p The byte.
 * @param x A non-negative count, like bytes; a negative one is a caller's error (asserted).
 * @return x times p's value, rounded down; MAX_LMEM where it would overflow.
 */
luaO_applyparam :: fn(p : lu_byte, x : l_mem) -> l_mem {
    m := cast[l_mem](p & 0xF) // mantissa
    e := cast[i32](p >> 4) // exponent
    lua_assert(x >= 0) // Upstream: 5.5.1 bug 1 (commit 0b29f40843)
    if e > 0 {
        // normalized?
        e -= 1 // correct exponent
        m += 0x10 // correct mantissa; maximum value is 0x1F
    }
    e -= 7 // correct excess-7
    if e >= 0 {
        if x < (MAX_LMEM / 0x1F) >> cast[u32](e) {
            // no overflow?
            return (x * m) << cast[u32](e) // order doesn't matter here
        }
        else {
            // real overflow
            return MAX_LMEM
        }
    }
    else {
        // negative exponent
        e = -e
        if x < MAX_LMEM / 0x1F {
            // multiplication cannot overflow?
            return (x * m) >> cast[u32](e) // multiplying first gives more precision
        }
        else if (x >> cast[u32](e)) < MAX_LMEM / 0x1F {
            // cannot overflow after shift?
            return (x >> cast[u32](e)) * m
        }
        else {
            // real overflow
            return MAX_LMEM
        }
    }
}

/**
 * Integer arithmetic op (a LUA_OP constant other than LUA_OPPOW and LUA_OPDIV) on v1 and v2; v2 is ignored for the
 * unary ones. +, -, * and the bit operations wrap; shifts past 63 bits give 0.
 *
 * @return The result; raises for // or % by 0 (luaV_idiv, luaV_mod).
 */
intarith :: fn(L : ptr[mut lua_State], op : i32, v1 : lua_Integer, v2 : lua_Integer) -> Result[lua_Integer, Thrown] {
    // Upstream: a switch; an if chain here, since a switch's cases can't be plain constants
    if op == LUA_OPADD {
        return .Ok(l_castU2S(l_castS2U(v1) + l_castS2U(v2)))
    }
    else if op == LUA_OPSUB {
        return .Ok(l_castU2S(l_castS2U(v1) - l_castS2U(v2)))
    }
    else if op == LUA_OPMUL {
        return .Ok(l_castU2S(l_castS2U(v1) * l_castS2U(v2)))
    }
    else if op == LUA_OPMOD {
        return luaV_mod(L, v1, v2)
    }
    else if op == LUA_OPIDIV {
        return luaV_idiv(L, v1, v2)
    }
    else if op == LUA_OPBAND {
        return .Ok(l_castU2S(l_castS2U(v1) & l_castS2U(v2)))
    }
    else if op == LUA_OPBOR {
        return .Ok(l_castU2S(l_castS2U(v1) | l_castS2U(v2)))
    }
    else if op == LUA_OPBXOR {
        return .Ok(l_castU2S(l_castS2U(v1) ~ l_castS2U(v2)))
    }
    else if op == LUA_OPSHL {
        return .Ok(luaV_shiftl(v1, v2))
    }
    else if op == LUA_OPSHR {
        return .Ok(luaV_shiftr(v1, v2))
    }
    else if op == LUA_OPUNM {
        return .Ok(l_castU2S(0 - l_castS2U(v1)))
    }
    else if op == LUA_OPBNOT {
        return .Ok(l_castU2S(~l_castS2U(0) ~ l_castS2U(v1)))
    }
    else {
        lua_assert(false)
        return .Ok(0)
    }
}

/**
 * Float arithmetic op (LUA_OPADD, SUB, MUL, DIV, POW, IDIV, UNM or MOD) on v1 and v2, as IEEE 754 gives it; v2 is
 * ignored for LUA_OPUNM. Never raises: / and // by 0 give ±inf or NaN, % by 0 NaN.
 */
numarith :: fn(L : ptr[mut lua_State], op : i32, v1 : lua_Number, v2 : lua_Number) -> lua_Number {
    // Upstream: a switch, as in intarith
    if op == LUA_OPADD {
        return luai_numadd(L, v1, v2)
    }
    else if op == LUA_OPSUB {
        return luai_numsub(L, v1, v2)
    }
    else if op == LUA_OPMUL {
        return luai_nummul(L, v1, v2)
    }
    else if op == LUA_OPDIV {
        return luai_numdiv(L, v1, v2)
    }
    else if op == LUA_OPPOW {
        return luai_numpow(L, v1, v2)
    }
    else if op == LUA_OPIDIV {
        return luai_numidiv(L, v1, v2)
    }
    else if op == LUA_OPUNM {
        return luai_numunm(L, v1)
    }
    else if op == LUA_OPMOD {
        return luaV_modf(L, v1, v2)
    }
    else {
        lua_assert(false)
        return 0
    }
}

/**
 * Arithmetic op (a LUA_OP constant) on numbers p1 and p2, without metamethods or string coercion: bit operations on
 * integers (floats with integral values converted), / and ^ on floats, the others on integers when both are, floats
 * otherwise. For a unary op, p2 is a dummy copy of p1, as upstream passes it.
 *
 * @param res Where the result goes; untouched on failure. May be p1 or p2.
 * @return 1 on success; 0 when an operand isn't a number, or for a bit operation one that has no integer value.
 *     Raises for integer // or % by 0.
 */
luaO_rawarith :: fn(
    L : ptr[mut lua_State],
    op : i32,
    p1 : ptr[TValue],
    p2 : ptr[TValue],
    res : ptr[mut TValue]
) -> Result[i32, Thrown] {
    // Upstream: a switch, as in intarith
    if op == LUA_OPBAND
        || op == LUA_OPBOR
        || op == LUA_OPBXOR
        || op == LUA_OPSHL
        || op == LUA_OPSHR
        || op == LUA_OPBNOT {
        // operate only on integers
        i1 : lua_Integer
        i2 : lua_Integer
        if tointegerns(p1, &i1) && tointegerns(p2, &i2) {
            setivalue(res, intarith(L, op, i1, i2)?)
            return .Ok(1)
        }
        else {
            return .Ok(0) // fail
        }
    }
    else if op == LUA_OPDIV || op == LUA_OPPOW {
        // operate only on floats
        n1 : lua_Number
        n2 : lua_Number
        if tonumberns(p1, &n1) && tonumberns(p2, &n2) {
            setfltvalue(res, numarith(L, op, n1, n2))
            return .Ok(1)
        }
        else {
            return .Ok(0) // fail
        }
    }
    else {
        // other operations
        n1 : lua_Number
        n2 : lua_Number
        if ttisinteger(p1) && ttisinteger(p2) {
            setivalue(res, intarith(L, op, ivalue(p1), ivalue(p2))?)
            return .Ok(1)
        }
        else if tonumberns(p1, &n1) && tonumberns(p2, &n2) {
            setfltvalue(res, numarith(L, op, n1, n2))
            return .Ok(1)
        }
        else {
            return .Ok(0) // fail
        }
    }
}

/**
 * Arithmetic op on p1 and p2 into stack slot res: luaO_rawarith, or the operation's metamethod when that fails
 * (luaT_trybinTM).
 *
 * @return Raises what the metamethod raises, or an error when there's none, or for integer // or % by 0.
 */
luaO_arith :: fn(
    L : ptr[mut lua_State],
    op : i32,
    p1 : ptr[TValue],
    p2 : ptr[TValue],
    res : StkId
) -> Result[void, Thrown] {
    if luaO_rawarith(L, op, p1, p2, s2v(L, res))? == 0 {
        // could not perform raw operation; try metamethod
        event := cast[TMS](cast[u8]((op - LUA_OPADD) + cast[i32](TMS.TM_ADD)))
        luaT_trybinTM(L, p1, p2, res, event)?
    }
    return .Ok
}

/**
 * The value of hexadecimal digit c.
 *
 * @param c '0' to '9', 'a' to 'f' or 'A' to 'F'; anything else fails lua_assert.
 * @return 0 to 15.
 */
luaO_hexavalue :: fn(c : i32) -> lu_byte {
    lua_assert(lisxdigit(c))
    if lisdigit(c) {
        return cast[lu_byte](c - cast[i32]('0'))
    }
    else {
        return cast[lu_byte]((ltolower(c) - cast[i32]('a')) + 10)
    }
}

/**
 * Reads an optional sign at index s^ of str, moving s^ past it.
 *
 * @return 1 for '-', 0 for '+' or none.
 */
// Upstream: takes const char **s; the string and an index into it here
isneg :: fn(str : string, s : ptr[mut int]) -> i32 {
    if cstr_at(str, s^) == cast[i32]('-') {
        s^ += 1
        return 1
    }
    else if cstr_at(str, s^) == cast[i32]('+') {
        s^ += 1
    }
    return 0
}

/*
 ** {==================================================================
 ** Lua's implementation for 'lua_strx2number'
 ** ===================================================================
 */

/*
 * maximum number of significant digits to read (to avoid overflows
 * even with single floats)
 */
MAXSIGDIG :: 30

/*
 ** convert a hexadecimal numeric string to a number, following
 ** C99 specification for 'strtod'
 */
/**
 * Reads a hexadecimal numeral at the start of s, after spaces, as C99's strtod does: a sign, "0x" or "0X", hexadecimal
 * digits with an optional point, and an optional binary exponent, 'p' or 'P' and a signed decimal number.
 *
 * @param s The text; its first '\0', if any, ends it.
 * @param endptr Where the index after the numeral goes: 0 when there's none.
 * @return The number, ±0 when there's none. Digits past the 30th only scale it, so it can be inexact past 2^53.
 */
// Upstream: char **endptr; an index into s here
lua_strx2number :: fn(s : string, endptr : ptr[mut int]) -> lua_Number {
    dot := cast[i32](lua_getlocaledecpoint())
    r : lua_Number = 0.0 // result (accumulator)
    sigdig := 0 // number of significant digits
    nosigdig := 0 // number of non-significant digits
    e : i32 = 0 // exponent correction
    neg : i32 // 1 if number is negative
    hasdot := false // true after seen a dot
    i : int = 0
    endptr^ = 0 // nothing is valid yet
    loop {
        if !lisspace(cstr_at(s, i)) {
            break
        }
        i += 1 // skip initial spaces
    }
    neg = isneg(s, &i) // check sign
    if !(cstr_at(s, i) == cast[i32]('0')
        && (cstr_at(s, i + 1) == cast[i32]('x') || cstr_at(s, i + 1) == cast[i32]('X'))) {
        // check '0x'
        return 0.0 // invalid format (no '0x')
    }
    i += 2 // skip '0x' and read numeral
    loop {
        c := cstr_at(s, i)
        if c == dot {
            if hasdot {
                break // second dot? stop loop
            }
            else {
                hasdot = true
            }
        }
        else if lisxdigit(c) {
            if sigdig == 0 && c == cast[i32]('0') {
                // non-significant digit (zero)?
                nosigdig += 1
            }
            else {
                sigdig += 1
                if sigdig <= MAXSIGDIG {
                    // can read it without overflow?
                    r = (r * 16.0) + cast[lua_Number](luaO_hexavalue(c))
                }
                else {
                    e += 1 // too many digits; ignore, but still count for exponent
                }
            }
            if hasdot {
                e -= 1 // decimal digit? correct exponent
            }
        }
        else {
            break // neither a dot nor a digit
        }
        i += 1
    }
    if nosigdig + sigdig == 0 {
        // no digits?
        return 0.0 // invalid format
    }
    endptr^ = i // valid up to here
    e *= 4 // each digit multiplies/divides value by 2^4
    if cstr_at(s, i) == cast[i32]('p') || cstr_at(s, i) == cast[i32]('P') {
        /*
         * exponent part?
         * Upstream: 5.5.1 bug 11 (commit 750892d825), the exponent read without overflows
         */
        exp1 : u32 = 0 // exponent value
        i += 1 // skip 'p'
        neg1 := isneg(s, &i) // sign
        if !lisdigit(cstr_at(s, i)) {
            return 0.0 // invalid; must have at least one digit
        }
        loop {
            if !lisdigit(cstr_at(s, i)) {
                break
            }
            // read exponent
            if exp1 < (0xFFFF_FFFF - 9) / 10 {
                // avoid overflows; Upstream: (UINT_MAX - 9) / 10
                exp1 = exp1 * 10 + cast[u32](cstr_at(s, i) - cast[i32]('0'))
            }
            i += 1
        }
        /*
         * Upstream: compares e with cast_int(exp1 - cast_uint(INT_MAX)) and cast_int(cast_uint(INT_MAX) - exp1), which
         * wrap around; the same bounds are computed in i64 here, where nothing wraps
         */
        if neg1 != 0 {
            if cast[i64](e) < cast[i64](exp1) - cast[i64](INT_MAX) {
                e = -INT_MAX - 1 // Upstream: INT_MIN
            }
            else {
                e = cast[i32](cast[i64](e) - cast[i64](exp1))
            }
        }
        else {
            if cast[i64](e) > cast[i64](INT_MAX) - cast[i64](exp1) {
                e = INT_MAX
            }
            else {
                e = cast[i32](cast[i64](e) + cast[i64](exp1))
            }
        }
        endptr^ = i // valid up to here
    }
    if neg != 0 {
        r = -r
    }
    return math.scale_by_power_of_two(r, e)
}

/* }====================================================== */

/* maximum length of a numeral to be converted to a number */
// Upstream: 5.5.1 bug 11 (commit 750892d825); 1024 >= l_floatatt(MAX_10_EXP), 308 for a double, so 1024
L_MAXLENNUM :: 1024

/*
 ** Convert string 's' to a Lua number (put in 'result'). Return NULL on
 ** fail or the address of the ending '\0' on success. ('mode' == 'x')
 ** means a hexadecimal numeral.
 */
/**
 * Reads s as a float numeral, spaces around it allowed.
 *
 * @param s The text; its first '\0', if any, ends it.
 * @param result Where the number goes; set even on failure.
 * @param mode 'x' for a hexadecimal numeral, anything else for a decimal one.
 * @return The index of s's end (its length, or its first '\0'); -1 when s isn't one numeral.
 */
l_str2dloc :: fn(s : string, result : ptr[mut lua_Number], mode : i32) -> int {
    endptr : int = 0
    result^ = if mode == cast[i32]('x') { lua_strx2number(s, &endptr) } else { lua_str2number(s, &endptr) } // try to convert
    if endptr == 0 {
        return -1 // nothing recognized?
    }
    loop {
        if !lisspace(cstr_at(s, endptr)) {
            break
        }
        endptr += 1 // skip trailing spaces
    }
    return if cstr_at(s, endptr) == 0 { endptr } else { -1 } // OK iff no trailing chars
}

/*
 ** Convert string 's' to a Lua number (put in 'result') handling the
 ** current locale.
 ** This function accepts both the current locale or a dot as the radix
 ** mark. If the conversion fails, it may mean number has a dot but
 ** locale accepts something else. In that case, the code copies 's'
 ** to a buffer (because 's' is read-only), changes the dot to the
 ** current locale radix mark, and tries to convert again.
 ** The variable 'mode' checks for special characters in the string:
 ** - 'n' means 'inf' or 'nan' (which should be rejected)
 ** - 'x' means a hexadecimal numeral
 ** - '.' just optimizes the search for the common case (no special chars)
 */
/**
 * Reads s as a float numeral, decimal or hexadecimal, spaces around it allowed; inf and nan are refused, and so is a
 * text longer than L_MAXLENNUM (1024) bytes.
 *
 * @param s The text; its first '\0', if any, ends it.
 * @param result Where the number goes; may be set even on failure.
 * @return The index of s's end (its length, or its first '\0'); -1 when s isn't one numeral.
 */
l_str2d :: fn(s : string, result : ptr[mut lua_Number]) -> int {
    pmode := cstr_pbrk(s, ".xXnN") // look for special chars
    mode := if pmode >= 0 { ltolower(cstr_at(s, pmode)) } else { 0 }
    if mode == cast[i32]('n') {
        // reject 'inf' and 'nan'
        return -1
    }
    len := cstr_len(s)
    if len > L_MAXLENNUM {
        return -1 // string too long; fail; Upstream: 5.5.1 bug 11 (commit 750892d825)
    }
    endptr := l_str2dloc(s, result, mode) // try to convert
    if endptr == -1 {
        // failed? may be a different locale
        buff : u8[L_MAXLENNUM + 1]
        pdot := cstr_chr(s, cast[u8]('.'))
        if pdot == -1 {
            return -1 // no dot; fail
        }
        src :: string_bytes(s)
        for c, k in src {
            // copy string to buffer
            if k >= len {
                break // Upstream: copies len bytes, which cstr_len keeps within the string's
            }
            buff[k] = c
        }
        at := cast[usize](pdot)
        if at < buff.count {
            // Bounds: the dot is before the '\0', within L_MAXLENNUM
            buff[at] = lua_getlocaledecpoint() // correct decimal point
        }
        endptr = l_str2dloc(bytes_string(buff[..<len]), result, mode) // try again
        // Upstream: makes endptr relative to 's'; an index is the same in both
    }
    return endptr
}

MAXBY10 : lua_Unsigned : cast[lua_Unsigned](LUA_MAXINTEGER / 10)
MAXLASTD : i32 : cast[i32](LUA_MAXINTEGER % 10)

/**
 * Reads s as an integer numeral, spaces around it allowed: decimal, or hexadecimal ("0x"), which wraps around.
 *
 * @param s The text; its first '\0', if any, ends it.
 * @param result Where the integer goes; untouched on failure.
 * @return The index of s's end (its length, or its first '\0'); -1 when s isn't one integer numeral, or a decimal one
 *     doesn't fit a lua_Integer (it's then read as a float).
 */
l_str2int :: fn(s : string, result : ptr[mut lua_Integer]) -> int {
    a : lua_Unsigned = 0
    empty := true
    i : int = 0
    loop {
        if !lisspace(cstr_at(s, i)) {
            break
        }
        i += 1 // skip initial spaces
    }
    neg := isneg(s, &i)
    if cstr_at(s, i) == cast[i32]('0') && (cstr_at(s, i + 1) == cast[i32]('x') || cstr_at(s, i + 1) == cast[i32]('X')) {
        // hex?
        i += 2 // skip '0x'
        loop {
            if !lisxdigit(cstr_at(s, i)) {
                break
            }
            a = a * 16 + cast[lua_Unsigned](luaO_hexavalue(cstr_at(s, i)))
            empty = false
            i += 1
        }
    }
    else {
        // decimal
        loop {
            if !lisdigit(cstr_at(s, i)) {
                break
            }
            d := cstr_at(s, i) - cast[i32]('0')
            if a >= MAXBY10 && (a > MAXBY10 || d > MAXLASTD + neg) {
                // overflow?
                return -1 // do not accept it (as integer)
            }
            a = a * 10 + cast[lua_Unsigned](d)
            empty = false
            i += 1
        }
    }
    loop {
        if !lisspace(cstr_at(s, i)) {
            break
        }
        i += 1 // skip trailing spaces
    }
    if empty || cstr_at(s, i) != 0 {
        return -1 // something wrong in the numeral
    }
    else {
        result^ = l_castU2S(if neg != 0 { 0 - a } else { a })
        return i
    }
}

/**
 * Reads s as a numeral into o: an integer if it's one that fits, a float otherwise.
 *
 * @param s The text, with spaces around the numeral allowed; its first '\0', if any, ends it, as in C.
 * @param o Where the number goes; untouched on failure.
 * @return s's length up to its first '\0', plus 1 (upstream's size of the string with its '\0'); 0 when s isn't a
 *     numeral. A caller tells a '\0' inside s by comparing with its whole length plus 1.
 */
luaO_str2num :: fn(s : string, o : ptr[mut TValue]) -> usize {
    i : lua_Integer
    n : lua_Number
    e := l_str2int(s, &i)
    if e != -1 {
        // try as an integer
        setivalue(o, i)
    }
    else {
        e = l_str2d(s, &n)
        if e != -1 {
            // else try as a float
            setfltvalue(o, n)
        }
        else {
            return 0 // conversion failed
        }
    }
    return cast[usize](e) + 1 // success; return string size
}

/**
 * Writes code point x in UTF-8 at the end of buff, backwards, as upstream's extended UTF-8 allows up to 2^31 - 1.
 *
 * @param buff At least UTF8BUFFSZ bytes; the sequence ends at index UTF8BUFFSZ - 1.
 * @param x At most 0x7FFFFFFF (lua_assert).
 * @return The sequence's length, 1 to 6: it's buff[UTF8BUFFSZ - n ..< UTF8BUFFSZ].
 */
luaO_utf8esc :: fn(buff : mut u8[], x : l_uint32) -> i32 {
    if buff.count < UTF8BUFFSZ {
        // Bounds: upstream's buffers are always UTF8BUFFSZ bytes
        abort_state("luaO_utf8esc's buffer is shorter than UTF8BUFFSZ")
    }
    n : usize = 1 // number of bytes put in buffer (backwards)
    v := x
    lua_assert(v <= 0x7FFFFFFF)
    if v < 0x80 {
        // ASCII?
        buff[UTF8BUFFSZ - 1] = cast[u8](v)
    }
    else {
        // need continuation bytes
        mfb : u32 = 0x3f // maximum that fits in first byte
        loop {
            // add continuation bytes
            at := UTF8BUFFSZ - n
            if n >= UTF8BUFFSZ || at >= buff.count {
                break // Bounds: at most 5 continuation bytes, for x below 2^31
            }
            buff[at] = cast[u8](0x80 | (v & 0x3f))
            n += 1
            v >>= 6 // remove added bits
            mfb >>= 1 // now there is one less bit available in first byte
            if v <= mfb {
                break // still needs continuation byte?
            }
        }
        at := UTF8BUFFSZ - n
        if n < UTF8BUFFSZ && at < buff.count {
            // Bounds: as above
            buff[at] = cast[u8](((~mfb) << 1) | v) // add first byte
        }
    }
    return cast[i32](n)
}

/*
 ** The size of the buffer for the conversion of a number to a string
 ** 'LUA_N2SBUFFSZ' must be enough to accommodate both LUA_INTEGER_FMT
 ** and LUA_NUMBER_FMT.  For a long long int, this is 19 digits plus a
 ** sign and a final '\0', adding to 21. For a long double, it can go to
 ** a sign, the dot, an exponent letter, an exponent sign, 4 exponent
 ** digits, the final '\0', plus the significant digits, which are
 ** approximately the *_DIG attribute.
 */
#assert (LUA_N2SBUFFSZ >= 20 + 15)

/*
 ** Convert a float to a string, adding it to a buffer. First try with
 ** a not too large number of digits, to avoid noise (for instance,
 ** 1.1 going to "1.1000000000000001"). If that lose precision, so
 ** that reading the result back gives a different number, then do the
 ** conversion again with extra precision. Moreover, if the numeral looks
 ** like an integer (without a decimal point or an exponent), add ".0" to
 ** its end.
 */
/**
 * Writes float n into buff as Lua writes floats: "%.15g", or "%.17g" when that doesn't read back as n, with ".0"
 * added to what looks like an integer. inf, -inf, nan and -nan (a NaN with its sign bit) as C's printf writes them.
 *
 * @param buff At least LUA_N2SBUFFSZ bytes; no '\0' is written after the text.
 * @return The text's length.
 */
tostringbuffFloat :: fn(n : lua_Number, buff : mut u8[]) -> i32 {
    // first conversion
    len := lua_number2str(buff, 15, n)
    endptr : int = 0
    check := lua_str2number(buffstring(buff, len), &endptr) // read it back
    if check != n {
        /*
         * not enough precision?
         * convert again with more precision
         */
        len = lua_number2str(buff, 17, n)
    }
    // looks like an integer?
    integral := true
    for b in string_bytes(buffstring(buff, len)) {
        c := cast[i32](b)
        if c != cast[i32]('-') && (c < cast[i32]('0') || c > cast[i32]('9')) {
            integral = false
            break
        }
    }
    if integral {
        text := text_buffer.make(buff)
        text.count = cast[usize](len)
        text_buffer.append_byte(&text, lua_getlocaledecpoint())
        text_buffer.append_byte(&text, cast[u8]('0')) // adds '.0' to result
        len = cast[i32](text.count)
    }
    return len
}

/** The first len bytes of buff, as a string; ends the program past buff's end (`// Bounds:`). */
buffstring :: fn(buff : u8[], len : i32) -> string {
    if len < 0 || cast[usize](len) > buff.count {
        abort_state("a length past a buffer's end")
    }
    return bytes_string(buff[..<cast[usize](len)])
}

/*
 ** Convert a number object to a string, adding it to a buffer.
 */
/**
 * Writes number obj into buff: an integer in decimal, a float as tostringbuffFloat writes it.
 *
 * @param obj A number (lua_assert).
 * @param buff At least LUA_N2SBUFFSZ bytes; no '\0' is written after the text.
 * @return The text's length, below LUA_N2SBUFFSZ.
 */
luaO_tostringbuff :: fn(obj : ptr[TValue], buff : mut u8[]) -> u32 {
    len : i32
    lua_assert(ttisnumber(obj))
    if buff.count < LUA_N2SBUFFSZ {
        // Bounds: upstream's buffers are always LUA_N2SBUFFSZ bytes
        abort_state("luaO_tostringbuff's buffer is shorter than LUA_N2SBUFFSZ")
    }
    if ttisinteger(obj) {
        len = lua_integer2str(buff, ivalue(obj))
    }
    else {
        len = tostringbuffFloat(fltvalue(obj), buff)
    }
    lua_assert(len < LUA_N2SBUFFSZ)
    return cast[u32](len)
}

/*
 * Upstream: plan 9.5, an addition. What writing a float in decimal costs the budget: a stopgap tied to the speed of
 * base's float formatting (runtime/format.hsc's format_float_digits), which works the digits out exactly in 1280-bit
 * integers, at microseconds a float where C's printf takes a fraction of one. Its time grows with the float's binary
 * exponent (scaling the value into range: a doubling and a tenfold of the wide integers for each) and with the digits
 * it works out (a tenfold and up to nine subtractions each), which stop at the digits asked for or once the value is
 * exact. Measured on the port (-O2, lua_assert off, x86-64, Windows): 38 ns for each unit of the exponent and 500 ns
 * for each digit, so %.6g of 1e-300 took 45 us, %.0f of 1e300 141 us, %.15g of 1.234567 9.8 us, %.0f of 1.5 1.9 us.
 * Once base writes floats at C's speed, these steps should drop to a flat charge like FORMAT_ITEM_STEPS (lstrlib.hsc).
 */

/** Budget steps for each unit of a float's binary exponent that luaO_floatsteps counts: 38 ns, about 16 steps. */
FLOAT_EXPONENT_STEPS : u64 : 16

/** Budget steps for each decimal digit luaO_floatsteps counts: 500 ns, about 200 steps. */
FLOAT_DIGIT_STEPS : u64 : 200

/** The most digits base works out for a float (runtime/format.hsc's FORMAT_FLOAT_DIGITS); past them it writes zeros. */
FLOAT_DIGITS_MAX : i64 : 1100

/**
 * The budget steps writing float n in decimal takes, as base formats it: steps for the magnitude of its binary
 * exponent (FLOAT_EXPONENT_STEPS each) and for the digits worked out (FLOAT_DIGIT_STEPS each): those asked for, but no
 * more than n's exact value has, nor FLOAT_DIGITS_MAX. Infinities, NaN and zero cost FLOAT_DIGIT_STEPS.
 *
 * @param wanted The digits asked for, 0 or more: significant ones ("%.<wanted>g", or the precision plus one for %e),
 *     or with fixed, digits after the point ("%.<wanted>f").
 * @param fixed Whether wanted counts digits after the point (%f) rather than significant ones.
 * @return The steps, at least FLOAT_DIGIT_STEPS and at most about 70,000 (%.99f of the largest float).
 */
// Upstream: plan 9.5, an addition
luaO_floatsteps :: fn(n : lua_Number, wanted : i64, fixed : bool) -> u64 {
    bits :: bit_cast[u64](n)
    biased :: cast[i64]((bits >> 52) & 0x7FF)
    fraction :: bits & 0xF_FFFF_FFFF_FFFF
    if biased == 0x7FF || (biased == 0 && fraction == 0) {
        return FLOAT_DIGIT_STEPS // infinity, NaN or zero: no digits to work out
    }
    // n's magnitude is mantissa * 2^exponent, as base takes it
    mantissa :: if biased == 0 { fraction } else { fraction | 0x10_0000_0000_0000 }
    exponent :: (if biased == 0 { 1 } else { biased }) - 1075
    // The decimal exponent k, 10^(k - 1) <= |n| < 10^k, give or take one: floor(log10(2) * floor(log2 |n|)) + 1
    top :: exponent + 63 - cast[i64](intrinsics.leading_zeros(mantissa))
    k :: ((top * 78913) >> 18) + 1
    // The significant digits n's exact value has: those before the point and the binary places after it
    places :: -(exponent + cast[i64](intrinsics.trailing_zeros(mantissa)))
    exact :: k + max(places, 0)
    asked :: if fixed { k + wanted } else { wanted }
    digits :: max(min(min(asked, exact), FLOAT_DIGITS_MAX), 0)
    magnitude :: if exponent < 0 { -exponent } else { exponent }
    return FLOAT_DIGIT_STEPS * (cast[u64](digits) + 1) + FLOAT_EXPONENT_STEPS * cast[u64](magnitude)
}

/**
 * Charges the budget of L's state luaO_floatsteps(n, wanted, fixed), for writing float n in decimal (plan 9.5);
 * nothing with no budget. Writing a float as luaO_tostringbuff does is charged with wanted 17, as many digits as its
 * second conversion works out (its first, of 15, is about as long, and needs a second only when it doesn't read back).
 *
 * @return Raises "budget exceeded" (luaE_budgetcharge: L is in the core) when the budget hasn't the steps left, before
 *     any of the work.
 */
// Upstream: plan 9.5, an addition
luaO_floatcharge :: fn(L : ptr[mut lua_State], n : lua_Number, wanted : i64, fixed : bool) -> Result[void, Thrown] {
    if G(L).budget >= 0 {
        luaE_budgetcharge(L, luaO_floatsteps(n, wanted, fixed))?
    }
    return .Ok
}

/*
 ** Convert a number object to a Lua string, replacing the value at 'obj'
 */
/**
 * Replaces number obj with its text, as luaO_tostringbuff writes it, as a Lua string.
 *
 * @param obj A number (lua_assert); a string after.
 * @return Raises a memory error, or for a float "budget exceeded" (luaO_floatcharge) before the conversion.
 */
luaO_tostring :: fn(L : ptr[mut lua_State], obj : ptr[mut TValue]) -> Result[void, Thrown] {
    if ttisfloat(obj) {
        luaO_floatcharge(L, fltvalue(obj), 17, false)? // Upstream: plan 9.5, an addition
    }
    buff : u8[LUA_N2SBUFFSZ]
    len := luaO_tostringbuff(obj, buff)
    ts := luaS_newlstr(L, buffstring(buff, cast[i32](len)), cast[usize](len))?
    setsvalue(L, obj, ts)
    return .Ok
}

/*
 ** {==================================================================
 ** 'luaO_pushvfstring'
 ** ===================================================================
 */

/*
 ** Size for buffer space used by 'luaO_pushvfstring'. It should be
 ** (LUA_IDSIZE + LUA_N2SBUFFSZ) + a minimal space for basic messages,
 ** so that 'luaG_addinfo' can work directly on the static buffer.
 */
BUFVFS :: LUA_IDSIZE + LUA_N2SBUFFSZ + 95

/*
 ** Buffer used by 'luaO_pushvfstring'. 'err' signals an error while
 ** building result (memory error [1] or buffer overflow [2]).
 */
BuffFS :: struct #scoped {
    L : ptr[mut lua_State]?,
    // Upstream: points at space or at a block of its own; that block here, empty while space is used
    b        : mut u8[],
    buffsize : usize,
    blen     : usize, // length of string in 'buff'
    err      : i32,
    space    : u8[BUFVFS], // initial buffer
}

/** The bytes buff builds in: its space, or the block it grew into (upstream's buff->b). */
buffbytes :: fn(buff : ptr[mut BuffFS]) -> mut u8[] {
    if buff.b.count == 0 {
        return buff.space
    }
    return buff.b
}

/** No bytes: BuffFS.b while the space is used. */
empty_bytes :: fn() -> mut u8[] {
    none : mut u8[]
    return none
}

/** Starts buff empty, building in its space; its L is set by the caller. */
initbuff :: fn(L : ptr[mut lua_State], buff : ptr[mut BuffFS]) {
    // Upstream: buff->L = L; a parameter can't be stored through a pointer, so luaO_pushvfstring sets it
    buff.b = empty_bytes() // Upstream: buff->b = buff->space
    buff.buffsize = size_of(type_of(buff.space))
    buff.blen = 0
    buff.err = 0
}

/*
 ** Push final result from 'luaO_pushvfstring'. This function may raise
 ** errors explicitly or through allocation errors, so it must run
 ** protected.
 */
// Upstream: a Pfunc; its type is that function type's
/**
 * Pushes the text BuffFS ud built as a new string on L's stack; with err 2, "..." ends it.
 *
 * @param ud The BuffFS.
 * @return Raises a memory error, when err is 1 or the string can't be made.
 */
pushbuff :: fn(L : ptr[mut lua_State], ud : rawptr) -> Result[void, Thrown] {
    buff := cast[ptr[mut BuffFS]](ud)
    bytes := buffbytes(buff)
    switch buff.err {
        case 1:
            // memory error
            return .Error(luaD_throw(L, LUA_ERRMEM))
        case 2:
            // length overflow: Add "..." at the end of result
            if buff.buffsize - buff.blen < 3 {
                // 'blen' must be > 3
                for k in 0..<3 {
                    at := buff.blen - 3 + cast[usize](k)
                    if at < bytes.count {
                        bytes[at] = cast[u8]('.') // Bounds: blen is at most the buffer's size
                    }
                }
            }
            else {
                // there is enough space left for the "..."
                for k in 0..<3 {
                    at := buff.blen + cast[usize](k)
                    if at < bytes.count {
                        bytes[at] = cast[u8]('.') // Bounds: as above
                    }
                }
                buff.blen += 3
            }
        #fall_through
        case _:
            // no errors, but it can raise one creating the new string
            if buff.blen > bytes.count {
                abort_state("a BuffFS longer than its buffer") // Bounds: blen never passes buffsize
            }
            ts := luaS_newlstr(L, bytes_string(bytes[..<buff.blen]), buff.blen)?
            setsvalue2s(L, L.top.p, ts)
            L.top.p += 1
    }
    return .Ok
}

/**
 * Ends building in buff: pushes its text as a string (pushbuff, protected) and frees the block it grew into.
 *
 * @return The pushed string's text, a view of its bytes, as long as the string lives; null on error (pushbuff can
 *     only fail for memory), when "not enough memory" (LUA_ERRMEM's message) is pushed instead.
 */
clearbuff :: fn(buff : ptr[mut BuffFS]) -> string? {
    L := bit_cast[ptr[mut lua_State]](buff.L)
    res : string?
    if luaD_rawrunprotected(L, pushbuff, cast[rawptr](buff)) != LUA_OK {
        /*
         * errors?
         * Upstream: 5.5.1 bug 9 (commit cd5e9cb4bc), the memory error's message pushed, as the result promises
         */
        luaD_seterrorobj(L, LUA_ERRMEM, L.top.p)
        res = null
    }
    else {
        res = bytes_string(getstr(tsvalue(s2v(L, L.top.p - 1))))
    }
    if buff.b.count != 0 {
        // using dynamic buffer?
        luaM_freearray(L, buff.b) // free it
        buff.b = empty_bytes()
    }
    return res
}

/**
 * Adds slen bytes of str to buff, growing it as needed. After an error, does nothing: a failed allocation sets err to
 * 1, a total past MAX_SIZE/2 bytes keeps what fits and sets err to 2.
 *
 * @param str At least slen bytes.
 * @return Raises only what an emergency collection raises, as upstream's luaM_reallocvector.
 */
addstr2buff :: fn(buff : ptr[mut BuffFS], str : string, slen : usize) -> Result[void, Thrown] {
    left := buff.buffsize - buff.blen // space left in the buffer
    if buff.err != 0 {
        // do nothing else after an error
        return .Ok
    }
    src :: string_bytes(str)
    if slen > left {
        // new string doesn't fit into current buffer?
        if slen > ((MAX_SIZE / 2) - buff.blen) {
            // overflow?
            copybytes(buffbytes(buff), buff.blen, src, left) // copy what it can
            buff.blen = buff.buffsize
            buff.err = 2 // doesn't add anything else
            return .Ok
        }
        else {
            newsize := buff.buffsize + slen // limited to MAX_SIZE/2
            L := bit_cast[ptr[mut lua_State]](buff.L)
            // Upstream: luaM_reallocvector, which gives NULL on failure; luaM_realloc_ is that here
            newb := if buff.b.count == 0 {
                luaM_realloc_(L, null, 0, newsize)? // still using static space?
            }
            else {
                luaM_realloc_(L, view_block(buff.b), buff.buffsize, newsize)?
            }
            if newb == null {
                // allocation error?
                buff.err = 1 // signal a memory error
                return .Ok
            }
            newbytes := lua_view[u8](newb, newsize)
            if buff.b.count == 0 {
                // new buffer (not reallocated)?
                copybytes(newbytes, 0, buff.space, buff.blen) // copy previous content
            }
            buff.b = newbytes // set new (larger) buffer...
            buff.buffsize = newsize // ...and its new size
        }
    }
    copybytes(buffbytes(buff), buff.blen, src, slen) // copy new content
    buff.blen += slen
    return .Ok
}

/**
 * Copies n bytes from the start of src to dst at index at (memcpy(dst + at, src, n)).
 *
 * @param dst At least at + n bytes, src at least n (ends the program otherwise).
 */
copybytes :: fn(dst : mut u8[], at : usize, src : u8[], n : usize) {
    if n == 0 {
        return void
    }
    if src.count == 0 || n > src.count || at >= dst.count || n > dst.count - at {
        abort_state("a copy past a buffer's end") // Bounds: upstream's callers size both first
    }
    intrinsics.mem_copy(cast[mut rawptr](&dst[at]), cast[rawptr](&src[0]), n)
}

/*
 ** Add a numeral to the buffer.
 */
/** Adds number num's text, as luaO_tostringbuff writes it, to buff. */
addnum2buff :: fn(buff : ptr[mut BuffFS], num : ptr[mut TValue]) -> Result[void, Thrown] {
    numbuff : u8[LUA_N2SBUFFSZ]
    len := luaO_tostringbuff(num, numbuff)
    addstr2buff(buff, buffstring(numbuff, cast[i32](len)), cast[usize](len))?
    return .Ok
}

/*
 * The port's own: reading luaO_pushvfstring's arguments, which upstream reads from a va_list with va_arg, each as the
 * type its conversion says. Any value of a type that fits is taken; anything else ends the program, where C's va_arg
 * would be undefined.
 */

/** The next argument, moving next past it; ends the program when there are no more. */
fmtarg :: fn(argp : any[], next : ptr[mut usize]) -> any {
    if next^ >= argp.count {
        abort_state("luaO_pushvfstring: a conversion with no argument left")
    }
    value := argp[next^]
    next^ += 1
    return value
}

/** An integer argument, of any integer type, a char or a bool, as a lua_Integer (va_arg of int, l_uacInt...). */
fmtarg_integer :: fn(value : any) -> lua_Integer {
    info := reflection.unaliased(type_info_of(value.type))
    if info.variant == .INTEGER {
        if cast[ptr[compiler.TypeInfoInteger]](info).is_signed {
            switch info.size {
                case 1: return cast[lua_Integer](cast[ptr[i8]](value.data)^)
                case 2: return cast[lua_Integer](cast[ptr[i16]](value.data)^)
                case 4: return cast[lua_Integer](cast[ptr[i32]](value.data)^)
                case 8: return cast[ptr[i64]](value.data)^
                case _: {}
            }
        }
        else if info.size <= 8 {
            return l_castU2S(cast[lua_Unsigned](reflection.read_unsigned(value.data, info.size)))
        }
    }
    else if info.variant == .CHAR || info.variant == .BOOLEAN || info.variant == .ENUM {
        return l_castU2S(cast[lua_Unsigned](reflection.read_unsigned(value.data, info.size)))
    }
    abort_state("luaO_pushvfstring: %d, %c, %I or %U given something that isn't an integer")
}

/** A float argument, of any float or integer type, as a lua_Number (va_arg of l_uacNumber). */
fmtarg_number :: fn(value : any) -> lua_Number {
    info := reflection.unaliased(type_info_of(value.type))
    if info.variant == .FLOAT {
        switch info.size {
            case 4: return cast[lua_Number](cast[ptr[f32]](value.data)^)
            case 8: return cast[ptr[f64]](value.data)^
            case _: {}
        }
    }
    else if info.variant == .INTEGER {
        return cast[lua_Number](fmtarg_integer(value))
    }
    abort_state("luaO_pushvfstring: %f given something that isn't a number")
}

/** A text argument: a string, or a string? whose null upstream writes as "(null)" (va_arg of char *). */
fmtarg_string :: fn(value : any) -> string? {
    if value.type == string {
        return cast[ptr[string]](value.data)^
    }
    if value.type == Optional[string] {
        return cast[ptr[Optional[string]]](value.data)^
    }
    abort_state("luaO_pushvfstring: %s given something that isn't a string")
}

/** A pointer argument, of any pointer or function type (va_arg of void *). */
fmtarg_pointer :: fn(value : any) -> rawptr {
    info := reflection.unaliased(type_info_of(value.type))
    if info.variant == .POINTER || info.variant == .FUNCTION || info.variant == .UNION && info.size == size_of(rawptr) {
        return cast[ptr[rawptr]](value.data)^
    }
    abort_state("luaO_pushvfstring: %p given something that isn't a pointer")
}

/*
 ** this function handles only '%d', '%c', '%f', '%p', '%s', and '%%'
 * conventional formats, plus Lua-specific '%I' and '%U'
 */
/**
 * Pushes on L's stack a new string: fmt with each conversion replaced by the next of argp. %s a string (a string?'s
 * null as "(null)"), %c an integer as a byte, %d and %I an integer, %f a float, as Lua writes numbers, %p a pointer,
 * %U an integer as a UTF-8 sequence, %% a '%'; any other % and the byte after it are kept as they are. L's stack must
 * have room for the string (EXTRA_STACK), as upstream assumes.
 *
 * @param argp The values; a conversion with none left, or with one of a type it doesn't take, ends the program.
 * @return The new string's text (a view of its bytes); null on an error, a memory error, whose error object is then
 *     pushed instead. Raises only what an emergency collection raises.
 */
// Upstream: returns NULL on error; null here, and Thrown only for a raise in an emergency collection
luaO_pushvfstring :: fn(L : ptr[mut lua_State], fmt : string, argp : any[]) -> Result[string?, Thrown] {
    buff : BuffFS // holds last part of the result
    next : usize = 0 // Upstream: the va_list's place
    initbuff(L, &buff)
    buff.L = L // Upstream: in initbuff
    bytes :: string_bytes(fmt)
    f : usize = 0 // Upstream: fmt itself, moved along
    loop {
        rest :: bytes[f..]
        e := cstr_chr(bytes_string(rest), cast[u8]('%')) // points to next '%'
        if e == -1 {
            break
        }
        addstr2buff(&buff, bytes_string(rest), cast[usize](e))? // add 'fmt' up to '%'
        spec := cstr_at(bytes_string(rest), e + 1)
        specifier := cast[char](spec)
        switch specifier {
            // conversion specifier
            case 's':
                // zero-terminated string
                s := fmtarg_string(fmtarg(argp, &next)) or_else "(null)"
                addstr2buff(&buff, s, cstr_len(s))? // up to its first '\0', as strlen
            case 'c':
                // an 'int' as a character
                c : u8[1]
                c[0] = cast[u8](fmtarg_integer(fmtarg(argp, &next)) & 0xFF)
                addstr2buff(&buff, bytes_string(c), 1)?
            case 'd':
                // an 'int'
                num : TValue
                setivalue(&num, cast[lua_Integer](cast[i32](fmtarg_integer(fmtarg(argp, &next)))))
                addnum2buff(&buff, &num)?
            case 'I':
                // a 'lua_Integer'
                num : TValue
                setivalue(&num, fmtarg_integer(fmtarg(argp, &next)))
                addnum2buff(&buff, &num)?
            case 'f':
                // a 'lua_Number'
                num : TValue
                setfltvalue(&num, fmtarg_number(fmtarg(argp, &next)))
                addnum2buff(&buff, &num)?
            case 'p':
                // a pointer
                bf : u8[LUA_N2SBUFFSZ] // enough space for '%p'
                p := fmtarg_pointer(fmtarg(argp, &next))
                len := lua_pointer2str(bf, p)
                addstr2buff(&buff, buffstring(bf, len), cast[usize](len))?
            case 'U':
                // an 'unsigned long' as a UTF-8 sequence
                bf : u8[UTF8BUFFSZ]
                arg := fmtarg_integer(fmtarg(argp, &next))
                len := luaO_utf8esc(bf, cast[l_uint32](arg))
                addstr2buff(&buff, bytes_string(bytes_from(bf, UTF8BUFFSZ - cast[usize](len))), cast[usize](len))?
            case '%': addstr2buff(&buff, "%", 1)?
            case _:
                /*
                 * keep unknown format in the result
                 * Upstream: adds 2 bytes, the '\0' too for a '%' at fmt's end, and reads on past it
                 */
                kept := if spec == 0 { 1 } else { 2 }
                addstr2buff(&buff, bytes_string(bytes_from(rest, cast[usize](e))), cast[usize](kept))?
                if spec == 0 {
                    f = bytes.count
                    break
                }
        }
        f += cast[usize](e) + 2 // skip '%' and the specifier
        if f > bytes.count {
            f = bytes.count // Bounds: the specifier is a byte of fmt
            break
        }
    }
    rest :: bytes_from(bytes, f)
    addstr2buff(&buff, bytes_string(rest), cstr_len(bytes_string(rest)))? // rest of 'fmt'
    return .Ok(clearbuff(&buff)) // empty buffer into a new string
}

/**
 * luaO_pushvfstring over args, raising a memory error where that gives null.
 *
 * @return The new string's text, a view of its bytes, as long as the string lives.
 */
luaO_pushfstring :: fn(L : ptr[mut lua_State], fmt : string, args : any...) -> Result[string, Thrown] {
    msg := luaO_pushvfstring(L, fmt, args)?
    if msg is_none {
        // error?
        return .Error(luaD_throw(L, LUA_ERRMEM))
    }
    return .Ok(msg or_else "")
}

/* }================================================================== */

RETS :: "..."
PRE :: "[string \""
POS :: "\"]"

/**
 * Writes into out a chunk's name for messages, from its source, '\0'-terminated, in at most LUA_IDSIZE bytes: "=name"
 * as name, "@file" as file, keeping its end ("...end") when too long, and other source as [string "source"], up to its
 * first newline and cut short with "..." when too long.
 *
 * @param out At least LUA_IDSIZE bytes (ends the program otherwise); read it with cstr_string.
 * @param source The source; srclen of its bytes are read.
 * @param srclen source's length.
 */
luaO_chunkid :: fn(out : mut u8[], source : string, srclen : usize) {
    if out.count < LUA_IDSIZE {
        // Bounds: upstream's buffers are always LUA_IDSIZE bytes
        abort_state("luaO_chunkid's buffer is shorter than LUA_IDSIZE")
    }
    src :: string_bytes(source)
    if srclen > src.count {
        abort_state("luaO_chunkid: srclen past the source's end") // Bounds: srclen is source's length
    }
    bufflen : usize = LUA_IDSIZE // free space in buffer
    o : usize = 0 // Upstream: out itself, moved along by addstr
    if cstr_at(source, 0) == cast[i32]('=') {
        // 'literal' source
        if srclen <= bufflen {
            /*
             * small enough?
             * Upstream: copies srclen bytes from source + 1, the '\0' after it the last
             */
            copybytes(out, 0, bytes_from(src, 1), srclen - 1)
            putbyte(out, srclen - 1, 0)
        }
        else {
            // truncate it
            copybytes(out, o, bytes_from(src, 1), bufflen - 1)
            o += bufflen - 1
            putbyte(out, o, 0)
        }
    }
    else if cstr_at(source, 0) == cast[i32]('@') {
        // file name
        if srclen <= bufflen {
            // small enough?
            copybytes(out, 0, bytes_from(src, 1), srclen - 1)
            putbyte(out, srclen - 1, 0)
        }
        else {
            // add '...' before rest of name
            copybytes(out, o, string_bytes(RETS), RETS.count)
            o += RETS.count
            bufflen -= RETS.count
            // Upstream: copies bufflen bytes ending with source's '\0'
            copybytes(out, o, bytes_from(src, 1 + srclen - bufflen), bufflen - 1)
            putbyte(out, o + bufflen - 1, 0)
        }
    }
    else {
        // string; format as [string "source"]
        nl := cstr_chr(source, cast[u8]('\n')) // find first new line (if any)
        copybytes(out, o, string_bytes(PRE), PRE.count) // add prefix
        o += PRE.count
        bufflen -= PRE.count + RETS.count + POS.count + 1 // save space for prefix+suffix+'\0'
        if srclen < bufflen && nl == -1 {
            // small one-line source?
            copybytes(out, o, src, srclen) // keep it
            o += srclen
        }
        else {
            len := srclen // Upstream: srclen itself
            if nl != -1 {
                len = cast[usize](nl) // stop at first newline
            }
            if len > bufflen {
                len = bufflen
            }
            copybytes(out, o, src, len)
            o += len
            copybytes(out, o, string_bytes(RETS), RETS.count)
            o += RETS.count
        }
        copybytes(out, o, string_bytes(POS), POS.count)
        o += POS.count
        putbyte(out, o, 0)
    }
}

/** bytes from index from on; ends the program past their end (`// Bounds:`, for luaO_chunkid's pointer moves). */
bytes_from :: fn(bytes : u8[], from : usize) -> u8[] {
    if from > bytes.count {
        abort_state("an index past a buffer's end")
    }
    return bytes[from..]
}

/** Sets out[i] to b; ends the program past out's end (`// Bounds:`, for luaO_chunkid's stores). */
putbyte :: fn(out : mut u8[], i : usize, b : u8) {
    if i >= out.count {
        abort_state("a store past a buffer's end")
    }
    out[i] = b
}
