package lua

import intrinsics from "base:intrinsics"

/*
 * lutf8lib.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Standard library for UTF-8 manipulation
 *
 * Upstream walks the strings by pointer; here by index into the string's bytes (README, Types), NULL for "invalid"
 * being -1. Upstream may read the '\0' after a Lua string's bytes, which the port's views leave out: utf8_byte gives
 * it as 0 there.
 */

/** Whether all of lutf8lib.c is ported. */
LUTF8LIB_PORTED :: true

MAXUNICODE : l_uint32 : 0x10FFFF

MAXUTF : l_uint32 : 0x7FFFFFFF

MSGInvalid :: "invalid UTF-8 code"

/** Whether byte c is a continuation byte, 10xxxxxx (iscont). */
iscont :: fn(c : u32) -> bool {
    return (c & 0xC0) == 0x80
}

/**
 * s's byte at i, or 0 at or past its end, the '\0' upstream finds after a Lua string's bytes, and before its start
 * (never read there by upstream).
 */
utf8_byte :: fn(s : u8[], i : lua_Integer) -> u32 {
    if i >= 0 && cast[u64](i) < cast[u64](s.count) {
        return cast[u32](s[cast[usize](i)])
    }
    return 0
}

/** Whether s's byte at i is a continuation byte (iscontp(s + i)); false at the '\0' after the string. */
iscontp :: fn(s : u8[], i : lua_Integer) -> bool {
    return iscont(utf8_byte(s, i))
}

/* from strlib */
/* translate a relative string position: negative means back from end */
/** pos as a position from 1: pos itself when not negative, len + pos + 1 when negative, 0 when that's before 1. */
u_posrelat :: fn(pos : lua_Integer, len : usize) -> lua_Integer {
    if pos >= 0 {
        return pos
    }
    else if 0 - cast[usize](pos) > len {
        return 0
    }
    else {
        return cast[lua_Integer](len) + pos + 1
    }
}

/*
 ** Decode one UTF-8 sequence, returning NULL if byte sequence is
 ** invalid.  The array 'limits' stores the minimum value for each
 ** sequence length, to check for overlong representations. Its first
 ** entry forces an error for non-ASCII bytes with no continuation
 ** bytes (count == 0).
 */
/**
 * Decodes the sequence at s[i].
 *
 * Upstream: takes and gives pointers; here an index into s, and -1 for NULL.
 *
 * @param val Set to the code point when the sequence is valid; null when not wanted.
 * @param strict Nonzero to reject code points past MAXUNICODE and surrogates too.
 * @return The index after the sequence, or -1 when it's invalid: a bad lead or continuation byte, overlong, past
 *     MAXUTF, or (strict) not a Unicode scalar value.
 */
utf8_decode :: fn(s : u8[], i : lua_Integer, val : ptr[mut l_uint32]?, strict : i32) -> lua_Integer {
    limits :: l_uint32.[0xFFFF_FFFF, 0x80, 0x800, 0x10000, 0x200000, 0x4000000]
    c := utf8_byte(s, i)
    res : l_uint32 = 0 // final result
    next := i
    if c < 0x80 {
        // ASCII?
        res = c
    }
    else if c >= 0xfe {
        // c >= 1111 1110b ?
        return -1 // would need six or more continuation bytes
    }
    else {
        count : i32 = 0 // to count number of continuation bytes
        loop {
            // while it needs continuation bytes...
            count += 1
            cc := utf8_byte(s, i + cast[lua_Integer](count)) // read next byte
            if !iscont(cc) {
                // not a continuation byte?
                return -1 // invalid byte sequence
            }
            res = (res << 6) | (cc & 0x3F) // add lower 6 bits from cont. byte
            c <<= 1
        }
        while (c & 0x40) != 0
        lua_assert(count <= 5)
        res |= (c & 0x7F) << cast[u32](count * 5) // add first byte
        // Bounds: count is at most 5, as a lead byte below 0xfe has at most five 1 bits after its first
        k := cast[usize](count)
        if k >= limits.count || res > MAXUTF || res < limits[k] {
            return -1 // invalid byte sequence
        }
        next += cast[lua_Integer](count) // skip continuation bytes read
    }
    if strict != 0 {
        // check for invalid code points; too large or surrogates
        if res > MAXUNICODE || (0xD800 <= res && res <= 0xDFFF) {
            return -1
        }
    }
    if val is_some {
        bit_cast[ptr[mut l_uint32]](val)^ = res
    }
    return next + 1 // +1 to include first byte
}

/*
 ** utf8len(s [, i [, j [, lax]]]) --> number of characters that
 ** start in the range [i,j], or nil + current position if 's' is not
 ** well formed in that interval
 */
/*
 * Upstream: plan 9.5, an addition. What the utf8 library's loops over a string's bytes charge the budget: a step for
 * each byte (UTF8_BYTE_STEPS), a step being about an instruction's time (lstrlib.hsc's LIBCOPY_STEPS). Measured on the
 * port (-O2, lua_assert off, x86-64): utf8.len of one-byte characters 3.2 ns a byte, utf8.codepoint 3.5 ns a
 * character, utf8.offset 1.2 ns a byte, utf8.codes's step over continuation bytes about 1 ns a byte.
 */

/** Steps for each byte utf8.len, codepoint, offset and codes's step go over. */
UTF8_BYTE_STEPS : u64 : 1

/**
 * Counts a byte a utf8 loop moves over in steps, a count for budgetcharge, which charges the budget every
 * LUAI_BUDGETSTEP of them.
 *
 * @return Raises "budget exceeded" once the state's budget is spent.
 */
// Upstream: an addition (plan 9.5)
utf8step :: fn(L : ptr[mut lua_State], steps : ptr[mut int]) -> Result[void, Thrown] {
    steps^ -= cast[int](UTF8_BYTE_STEPS)
    if intrinsics.unlikely(steps^ <= 0) {
        budgetcharge(L, steps, 0)?
    }
    return .Ok
}

/**
 * utf8.len(s [, i [, j [, lax]]]): how many characters start in s[i..j] (1 and -1 by default).
 *
 * @return 1 result, the count; or fail (nil) and the position of the first invalid byte. Raises "bad argument #2 to
 *     'len' (initial position out of bounds)", "bad argument #3 to 'len' (final position out of bounds)", or "budget
 *     exceeded" when the state's budget hasn't UTF8_BYTE_STEPS for each byte of s[i..j], before counting.
 */
// Upstream: a lua_CFunction; its type is that function type's
utflen :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    n : lua_Integer = 0 // counter for the number of characters
    len : usize = 0 // string length in bytes
    s :: string_bytes(luaL_checklstring(L, 1, &len)?)
    posi := u_posrelat(luaL_optinteger(L, 2, 1)?, len)
    posj := u_posrelat(luaL_optinteger(L, 3, -1)?, len)
    lax := lua_toboolean(L, 4)
    // Upstream: 1 <= posi && --posi <= len, the decrement only when the first holds
    ok := 1 <= posi
    if ok {
        posi -= 1
        ok = posi <= cast[lua_Integer](len)
    }
    luaL_argcheck(L, ok, 2, "initial position out of bounds")?
    posj -= 1
    luaL_argcheck(L, posj < cast[lua_Integer](len), 3, "final position out of bounds")?
    if posj >= posi {
        luai_budgetcharge(L, cast[u64](posj - posi + 1) * UTF8_BYTE_STEPS)? // Upstream: an addition (plan 9.5)
    }
    loop {
        s1 := utf8_decode(s, posi, null, if lax != 0 { 0 } else { 1 })
        if s1 == -1 {
            // conversion error?
            luaL_pushfail(L) // return fail ...
            lua_pushinteger(L, posi + 1) // ... and current position
            return .Ok(2)
        }
        posi = s1
        n += 1
    }
    while posi <= posj
    lua_pushinteger(L, n)
    return .Ok(1)
}

/*
 ** codepoint(s, [i, [j [, lax]]]) -> returns codepoints for all
 ** characters that start in the range [i,j]
 */
/**
 * utf8.codepoint(s [, i [, j [, lax]]]): the code points of the characters starting in s[i..j] (i 1, j i).
 *
 * @return One result per character, none for an empty range. Raises "bad argument #2 to 'codepoint' (out of
 *     bounds)", "bad argument #3 ...", "string slice too long", "invalid UTF-8 code", or "budget exceeded" when the
 *     state's budget hasn't UTF8_BYTE_STEPS for each byte of s[i..j], before decoding.
 */
// Upstream: a lua_CFunction; its type is that function type's
codepoint :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    len : usize = 0
    s :: string_bytes(luaL_checklstring(L, 1, &len)?)
    posi := u_posrelat(luaL_optinteger(L, 2, 1)?, len)
    pose := u_posrelat(luaL_optinteger(L, 3, posi)?, len)
    lax := lua_toboolean(L, 4)
    luaL_argcheck(L, posi >= 1, 2, "out of bounds")?
    luaL_argcheck(L, pose <= cast[lua_Integer](len), 3, "out of bounds")?
    if posi > pose {
        return .Ok(0) // empty interval; return no values
    }
    if pose - posi >= cast[lua_Integer](INT_MAX) {
        // (lua_Integer -> int) overflow?
        return luaL_error(L, "string slice too long")
    }
    n := cast[i32](pose - posi) + 1 // upper bound for number of returns
    luai_budgetcharge(L, cast[u64](n) * UTF8_BYTE_STEPS)? // Upstream: an addition (plan 9.5), steps for each byte
    luaL_checkstack(L, n, "string slice too long")?
    n = 0 // count the number of returns
    se := pose // string end
    p := posi - 1
    loop {
        code : l_uint32 = 0
        p = utf8_decode(s, p, &code, if lax != 0 { 0 } else { 1 })
        if p == -1 {
            return luaL_error(L, MSGInvalid)
        }
        lua_pushinteger(L, l_castU2S(cast[lua_Unsigned](code)))
        n += 1
    }
    while p < se
    return .Ok(n)
}

/**
 * Pushes integer argument arg's UTF-8 sequence (up to 6 bytes, as upstream's extended UTF-8 allows).
 *
 * @return Raises "bad argument #arg to 'char' (value out of range)" past MAXUTF or below 0, or a type error.
 */
pushutfchar :: fn(L : ptr[mut lua_State], arg : i32) -> Result[void, Thrown] {
    code := cast[lua_Unsigned](luaL_checkinteger(L, arg)?)
    luaL_argcheck(L, code <= cast[lua_Unsigned](MAXUTF), arg, "value out of range")?
    lua_pushfstring(L, "%U", cast[lua_Integer](code))?
    return .Ok
}

/**
 * Steps of the budget (plan 9.5) utf8.char charges for each argument, a step being about an instruction's time
 * (lstrlib.hsc's LIBCOPY_STEPS): each makes a string through lua_pushfstring and adds it to the buffer, 37 ns
 * measured (-O2, x86-64), about 15 steps, of which its string's allocation is charged about 4.
 */
UTFCHAR_STEPS : u64 : 10

/*
 ** utfchar(n1, n2, ...)  -> char(n1)..char(n2)...
 */
/**
 * utf8.char(...): the arguments' UTF-8 sequences, concatenated. @return 1 result. Raises as pushutfchar, and "budget
 * exceeded" when the state's budget hasn't UTFCHAR_STEPS steps left for each argument.
 */
// Upstream: a lua_CFunction; its type is that function type's
utfchar :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    n := lua_gettop(L) // number of arguments
    luai_budgetcharge(L, cast[u64](n) * UTFCHAR_STEPS)? // Upstream: plan 9.5, steps for each argument
    if n == 1 {
        // optimize common case of single char
        pushutfchar(L, 1)?
    }
    else {
        b : luaL_Buffer = ---
        luaL_buffinit(L, &b)
        for i in 1..=n {
            pushutfchar(L, i)?
            luaL_addvalue(&b)?
        }
        luaL_pushresult(&b)?
    }
    return .Ok(1)
}

/*
 ** offset(s, n, [i])  -> indices where n-th character counting from
 **   position 'i' starts and ends; 0 means character at 'i'.
 */
/**
 * utf8.offset(s, n [, i]): where the n-th character from position i starts and ends (i 1 for n >= 0, else #s + 1);
 * n 0 is the character containing byte i.
 *
 * @return 2 results, its first and last byte; or fail (nil) when there's no such character. Raises "bad argument #3
 *     to 'offset' (position out of bounds)", "initial position is a continuation byte", or "budget exceeded" once the
 *     state's budget is spent, UTF8_BYTE_STEPS charged for each byte moved over (a check every LUAI_BUDGETSTEP).
 */
// Upstream: a lua_CFunction; its type is that function type's
byteoffset :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    len : usize = 0
    s :: string_bytes(luaL_checklstring(L, 1, &len)?)
    n := luaL_checkinteger(L, 2)?
    posi : lua_Integer = if n >= 0 { 1 } else { cast[lua_Integer](len) + 1 }
    posi = u_posrelat(luaL_optinteger(L, 3, posi)?, len)
    // Upstream: 1 <= posi && --posi <= len, the decrement only when the first holds
    ok := 1 <= posi
    if ok {
        posi -= 1
        ok = posi <= cast[lua_Integer](len)
    }
    luaL_argcheck(L, ok, 3, "position out of bounds")?
    steps : int = cast[int](LUAI_BUDGETSTEP) // Upstream: an addition (plan 9.5): steps left before a budget check
    if n == 0 {
        // find beginning of current byte sequence
        loop {
            posi -= 1
            utf8step(L, &steps)? // Upstream: an addition (plan 9.5)
        }
        while posi > 0 && iscontp(s, posi)
    }
    else {
        if iscontp(s, posi) {
            return luaL_error(L, "initial position is a continuation byte")
        }
        if n < 0 {
            loop {
                // move back
                loop #at_least_once {
                    // find beginning of previous character
                    posi -= 1
                    utf8step(L, &steps)? // Upstream: an addition (plan 9.5)
                }
                while posi > 0 && iscontp(s, posi)
                n += 1
            }
            while n < 0 && posi > 0
        }
        else {
            n -= 1 // do not move for 1st character
            loop {
                loop #at_least_once {
                    // find beginning of next character
                    posi += 1
                    utf8step(L, &steps)? // Upstream: an addition (plan 9.5)
                }
                while iscontp(s, posi) // (cannot pass final '\0')
                n -= 1
            }
            while n > 0 && posi < cast[lua_Integer](len)
        }
    }
    if n != 0 {
        // did not find given character?
        budgetsettle(L, &steps)? // Upstream: an addition (plan 9.5)
        luaL_pushfail(L)
        return .Ok(1)
    }
    lua_pushinteger(L, posi + 1) // initial position
    if (utf8_byte(s, posi) & 0x80) != 0 {
        // multi-byte character?
        if iscontp(s, posi) {
            return luaL_error(L, "initial position is a continuation byte")
        }
        loop {
            posi += 1 // skip to last continuation byte
            utf8step(L, &steps)? // Upstream: an addition (plan 9.5)
        }
        while iscontp(s, posi + 1)
    }
    budgetsettle(L, &steps)? // Upstream: an addition (plan 9.5)
    // else one-byte character: final position is the initial one
    lua_pushinteger(L, posi + 1) // 'posi' now is the final position
    return .Ok(2)
}

/**
 * The step of the iteration utf8.codes gives: the character after the one at control value n (a byte position, 0 to
 * start), skipping its continuation bytes.
 *
 * @param strict Nonzero to reject code points past MAXUNICODE and surrogates.
 * @return 2 results, the character's position and code point; none at the end. Raises "invalid UTF-8 code", or
 *     "budget exceeded" once the state's budget is spent, UTF8_BYTE_STEPS charged for each continuation byte skipped.
 */
iter_aux :: fn(L : ptr[mut lua_State], strict : i32) -> Result[i32, Thrown] {
    len : usize = 0
    s :: string_bytes(luaL_checklstring(L, 1, &len)?)
    luai_strtoncharge(L, 2)? // Upstream: plan 9.5, an addition
    n := cast[lua_Unsigned](lua_tointeger(L, 2))
    if n < cast[lua_Unsigned](len) {
        steps : int = cast[int](LUAI_BUDGETSTEP) // Upstream: an addition (plan 9.5): steps left before a budget check
        loop {
            n += 1 // go to next character
            utf8step(L, &steps)? // Upstream: an addition (plan 9.5)
        }
        while iscontp(s, l_castU2S(n))
        budgetsettle(L, &steps)? // Upstream: an addition (plan 9.5)
    }
    if n >= cast[lua_Unsigned](len) {
        // (also handles original 'n' being negative)
        return .Ok(0) // no more codepoints
    }
    else {
        code : l_uint32 = 0
        next := utf8_decode(s, l_castU2S(n), &code, strict)
        if next == -1 || iscontp(s, next) {
            return luaL_error(L, MSGInvalid)
        }
        lua_pushinteger(L, l_castU2S(n + 1))
        lua_pushinteger(L, l_castU2S(cast[lua_Unsigned](code)))
        return .Ok(2)
    }
}

/** iter_aux, strict. */
// Upstream: a lua_CFunction; its type is that function type's
iter_auxstrict :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    return iter_aux(L, 1)
}

/** iter_aux, lax. */
// Upstream: a lua_CFunction; its type is that function type's
iter_auxlax :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    return iter_aux(L, 0)
}

/**
 * utf8.codes(s [, lax]): the generic for's triple over s's characters: the step (strict or lax), s, and 0.
 *
 * @return 3 results. Raises "bad argument #1 to 'codes' (invalid UTF-8 code)" when s starts with a continuation byte.
 */
// Upstream: a lua_CFunction; its type is that function type's
iter_codes :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    lax := lua_toboolean(L, 2)
    s :: string_bytes(luaL_checkstring(L, 1)?)
    luaL_argcheck(L, !iscontp(s, 0), 1, MSGInvalid)?
    lua_pushcfunction(L, if lax != 0 { iter_auxlax } else { iter_auxstrict })
    lua_pushvalue(L, 1)
    lua_pushinteger(L, 0)
    return .Ok(3)
}

/* pattern to match a single UTF-8 character */
// Upstream: "[\0-\x7F\xC2-\xFD][\x80-\xBF]*"; Hemera's strings have no \x escape, so its bytes
UTF8PATT_BYTES :: u8.[0x5B, 0x00, 0x2D, 0x7F, 0xC2, 0x2D, 0xFD, 0x5D, 0x5B, 0x80, 0x2D, 0xBF, 0x5D, 0x2A]

/** The utf8 library's functions, then a placeholder for charpattern, which luaopen_utf8 sets. */
funcs :: luaL_Reg.[
    .{name = "offset", func = byteoffset},
    .{name = "codepoint", func = codepoint},
    .{name = "char", func = utfchar},
    .{name = "len", func = utflen},
    .{name = "codes", func = iter_codes},
    // placeholders
    .{name = "charpattern", func = null}
    // Upstream: ends in {NULL, NULL}; the view's count ends it here
]

/**
 * Opens the utf8 library: funcs and charpattern.
 *
 * @return 1 result, the library's table. Raises a memory error.
 */
// Upstream: a lua_CFunction; its type is that function type's
luaopen_utf8 :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    luaL_newlib(L, funcs)?
    lua_pushlstring(L, bytes_string(UTF8PATT_BYTES), UTF8PATT_BYTES.count)?
    lua_setfield(L, -2, "charpattern")?
    return .Ok(1)
}
