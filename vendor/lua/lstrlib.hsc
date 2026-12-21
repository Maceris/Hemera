package lua

import intrinsics from "base:intrinsics"
import runtime from "base:runtime"
import math from "std:math"
import text_buffer from "std:text_buffer"

/*
 * lstrlib.c from Lua 5.5.1, translated to Hemera (README.md). Under LICENSE.txt, as upstream is.
 * Standard library for string operations and pattern-matching
 */

/*
 * Whether all of lstrlib.c is ported: it is.
 */
LSTRLIB_PORTED :: true

/*
 ** maximum number of captures that a pattern can do during
 ** pattern-matching. This limit is arbitrary, but must fit in
 ** an unsigned char.
 */
LUA_MAXCAPTURES :: 32

str_Writer :: struct {
    init : i32,
    B : luaL_Buffer,
}

MatchState_capture :: struct {
    init : int, // Upstream: a pointer into the subject; its index here
    len : int, // length or special value (CAP_*)
}

/*
 * Upstream: src_init, src_end and p_end are pointers, and the pattern is reached only through them; here the
 * subject's and the pattern's bytes, and their counts (the indexes of upstream's '\0' ends)
 */
MatchState :: struct #scoped {
    src_init   : u8[], // init of source string
    src_end    : int, // end ('\0') of source string
    pattern    : u8[], // Upstream: an addition, the pattern's bytes (after a '^' anchor)
    p_end      : int, // end ('\0') of pattern
    L          : ptr[mut lua_State]?, // as a handle (onheap)
    matchdepth : i32, // control for recursive depth (to avoid C stack overflow)
    level      : i32, // total number of captures (finished or unfinished)
    // Upstream: plan 9.5, an addition: steps left before the next luai_budgetcheck
    budgetsteps : int,
    capture : MatchState_capture[LUA_MAXCAPTURES],
}

/* state for 'gmatch' */
// Upstream: its MatchState isn't kept: gmatch_aux makes it again from the closure's strings at each call
GMatchState :: struct {
    src : int, // current position
    p : int, // pattern; Upstream: a pointer; the index where the pattern starts, 0
    lastmatch : int, // end of last match, -1 for none
    // Upstream: plan 9.5, an addition: the match state's budget count, kept between calls
    budgetsteps : int,
}

Header :: struct {
    L : ptr[mut lua_State]?,
    islittle : i32,
    maxalign : u32,
}

KOption :: enum #backed_by(u8) {
    Kint,
    Kuint,
    Kfloat,
    Knumber,
    Kdouble,
    Kchar,
    Kstring,
    Kzstr,
    Kpadding,
    Kpaddalign,
    Knop,
}

/** Upstream's stringmetamethods: the string metatable's arithmetic, and __index's placeholder for the library. */
stringmetamethods :: luaL_Reg.[
    .{name = "__add", func = arith_add},
    .{name = "__sub", func = arith_sub},
    .{name = "__mul", func = arith_mul},
    .{name = "__mod", func = arith_mod},
    .{name = "__pow", func = arith_pow},
    .{name = "__div", func = arith_div},
    .{name = "__idiv", func = arith_idiv},
    .{name = "__unm", func = arith_unm},
    .{name = "__index", func = null} // placeholder
]

/** Upstream's strlib: the string library's functions. */
strlib :: luaL_Reg.[
    .{name = "byte", func = str_byte},
    .{name = "char", func = str_char},
    .{name = "dump", func = str_dump},
    .{name = "find", func = str_find},
    .{name = "format", func = str_format},
    .{name = "gmatch", func = gmatch},
    .{name = "gsub", func = str_gsub},
    .{name = "len", func = str_len},
    .{name = "lower", func = str_lower},
    .{name = "match", func = str_match},
    .{name = "rep", func = str_rep},
    .{name = "reverse", func = str_reverse},
    .{name = "sub", func = str_sub},
    .{name = "upper", func = str_upper},
    .{name = "pack", func = str_pack},
    .{name = "packsize", func = str_packsize},
    .{name = "unpack", func = str_unpack}
]

/*
 * The C library's <ctype.h> in the C locale, which lstrlib calls (lctype's are Lua's own and differ: '_' is alpha).
 * Each takes a byte, 0 to 255.
 */

/** C's isdigit: '0' to '9'. */
c_isdigit :: fn(c : i32) -> bool {
    return c >= cast[i32]('0') && c <= cast[i32]('9')
}

/** C's isalpha: 'A' to 'Z' and 'a' to 'z'. */
c_isalpha :: fn(c : i32) -> bool {
    return (c >= cast[i32]('a') && c <= cast[i32]('z')) || (c >= cast[i32]('A') && c <= cast[i32]('Z'))
}

/** C's iscntrl: 0 to 31 and 127. */
c_iscntrl :: fn(c : i32) -> bool {
    return (c >= 0 && c < 32) || c == 127
}

/** C's tolower: 'A' to 'Z' as 'a' to 'z', every other byte as it is. */
c_tolower :: fn(c : u8) -> u8 {
    return if c >= cast[u8]('A') && c <= cast[u8]('Z') { c + 32 } else { c }
}

/** C's toupper: 'a' to 'z' as 'A' to 'Z', every other byte as it is. */
c_toupper :: fn(c : u8) -> u8 {
    return if c >= cast[u8]('a') && c <= cast[u8]('z') { c - 32 } else { c }
}

/**
 * C's strspn: how many bytes from index at of s, before any '\0', are each one of set's.
 *
 * @param at An index into s; at or past its end gives 0, as C's terminator would.
 */
c_strspn :: fn(s : string, at : usize, set : string) -> usize {
    n : usize = 0
    loop {
        c :: cstr_at(s, cast[int](at + n))
        if c == 0 || cstr_chr(set, cast[u8](c)) == -1 {
            return n
        }
        n += 1
    }
}

/** string.len(s): s's length in bytes. */
// Upstream: a lua_CFunction; its type is that function type's
str_len :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    l : usize = 0
    luaL_checklstring(L, 1, &l)?
    lua_pushinteger(L, cast[lua_Integer](l))
    return .Ok(1)
}

/*
 ** translate a relative initial string position
 ** (negative means back from end): clip result to [1, inf).
 ** The length of any string in Lua must fit in a lua_Integer,
 ** so there are no overflows in the casts.
 ** The inverted comparison avoids a possible overflow
 ** computing '-pos'.
 */
/**
 * A start position given to a string function, as a position from 1.
 *
 * @param pos From 1 up, or 0 for 1, or negative for back from the end (-1 is the last byte).
 * @param len The string's length in bytes.
 * @return From 1 up: may be past len (callers check); a negative pos past the start clips to 1.
 */
posrelatI :: fn(pos : lua_Integer, len : usize) -> usize {
    if pos > 0 {
        return cast[usize](pos)
    }
    else if pos == 0 {
        return 1
    }
    else if pos < -cast[lua_Integer](len) {
        // inverted comparison
        return 1 // clip to 1
    }
    else {
        return len + cast[usize](pos) + 1
    }
}

/*
 ** Gets an optional ending string position from argument 'arg',
 ** with default value 'def'.
 ** Negative means back from end: clip result to [0, len]
 */
/**
 * An optional end position, argument arg, as a position from 1.
 *
 * @param def The position when the argument is none or nil, read as the argument would be.
 * @param len The string's length in bytes.
 * @return From 0 to len: past the end clips to len, negative counts back from the end and clips to 0.
 */
getendpos :: fn(L : ptr[mut lua_State], arg : i32, def : lua_Integer, len : usize) -> Result[usize, Thrown] {
    pos :: luaL_optinteger(L, arg, def)?
    if pos > cast[lua_Integer](len) {
        return .Ok(len)
    }
    else if pos >= 0 {
        return .Ok(cast[usize](pos))
    }
    else if pos < -cast[lua_Integer](len) {
        return .Ok(0)
    }
    else {
        return .Ok(len + cast[usize](pos) + 1)
    }
}

/** string.sub(s, i [, j]): the bytes of s from position i to j (-1 by default), clipped to s. */
// Upstream: a lua_CFunction; its type is that function type's
str_sub :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    l : usize = 0
    s :: luaL_checklstring(L, 1, &l)?
    start :: posrelatI(luaL_checkinteger(L, 2)?, l)
    end :: getendpos(L, 3, -1, l)?
    if start <= end {
        bytes :: string_bytes(s)
        // Bounds: getendpos gives at most l, s's length, and posrelatI at least 1
        runtime.assert(start >= 1 && end <= bytes.count, "a bound upstream's callers keep")
        lua_pushlstring(L, bytes_string(bytes[start - 1..<end]), (end - start) + 1)?
    }
    else {
        lua_pushliteral(L, "")?
    }
    return .Ok(1)
}

/** string.reverse(s): s's bytes in reverse order. */
// Upstream: a lua_CFunction; its type is that function type's
str_reverse :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    l : usize = 0
    b : luaL_Buffer = ---
    s :: string_bytes(luaL_checklstring(L, 1, &l)?)
    p :: luaL_buffinitsize(L, &b, l)?
    // Bounds: the free area has at least l bytes, and l is s's length
    runtime.assert(p.count >= l && s.count == l, "a bound upstream's callers keep")
    for i in 0..<l {
        p[i] = s[l - 1 - i] // Hemera: upstream's l - i - 1 isn't proven in bounds, l - 1 - i is (hemera_issues)
    }
    luaL_pushresultsize(&b, l)?
    return .Ok(1)
}

/** string.lower(s): s with 'A' to 'Z' as 'a' to 'z' (the C locale's tolower). */
// Upstream: a lua_CFunction; its type is that function type's
str_lower :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    l : usize = 0
    b : luaL_Buffer = ---
    s :: string_bytes(luaL_checklstring(L, 1, &l)?)
    p :: luaL_buffinitsize(L, &b, l)?
    // Bounds: the free area has at least l bytes, and l is s's length
    runtime.assert(p.count >= l && s.count == l, "a bound upstream's callers keep")
    for i in 0..<l {
        p[i] = c_tolower(s[i])
    }
    luaL_pushresultsize(&b, l)?
    return .Ok(1)
}

/** string.upper(s): s with 'a' to 'z' as 'A' to 'Z' (the C locale's toupper). */
// Upstream: a lua_CFunction; its type is that function type's
str_upper :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    l : usize = 0
    b : luaL_Buffer = ---
    s :: string_bytes(luaL_checklstring(L, 1, &l)?)
    p :: luaL_buffinitsize(L, &b, l)?
    // Bounds: the free area has at least l bytes, and l is s's length
    runtime.assert(p.count >= l && s.count == l, "a bound upstream's callers keep")
    for i in 0..<l {
        p[i] = c_toupper(s[i])
    }
    luaL_pushresultsize(&b, l)?
    return .Ok(1)
}

/*
 ** MAX_SIZE is limited both by size_t and lua_Integer.
 ** When x <= MAX_SIZE, x can be safely cast to size_t or lua_Integer.
 */
/**
 * string.rep(s, n [, sep]): n copies of s with sep (empty by default) between them; "" for n at most 0. Raises
 * "resulting string too large" when the result's length would pass MAX_SIZE, and "budget exceeded" before copying
 * when the state's budget hasn't a step left for each copy, the separators' included (LIBCOPY_STEPS).
 */
// Upstream: a lua_CFunction; its type is that function type's
str_rep :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    len : usize = 0
    lsep : usize = 0
    s :: luaL_checklstring(L, 1, &len)?
    n := luaL_checkinteger(L, 2)?
    sep :: luaL_optlstring(L, 3, "", &lsep)? or_else "" // never null: it has a default
    if n <= 0 || (len | lsep) == 0 {
        lua_pushliteral(L, "")? // no repetitions or both strings empty
    }
    else if len > MAX_SIZE - lsep || cast[lua_Integer](len + lsep) > cast[lua_Integer](MAX_SIZE) / n {
        return luaL_error(L, "resulting string too large")
    }
    else {
        totallen :: (cast[usize](n) * (len + lsep)) - lsep
        // Upstream: plan 9.5, a step per copy, the bytes' own allocation charged apart (luai_budgetbytes)
        luai_budgetcharge(L, cast[u64](n) * (if lsep > 0 { 2 } else { 1 }) * LIBCOPY_STEPS)?
        b : luaL_Buffer = ---
        p :: luaL_buffinitsize(L, &b, totallen)?
        // Upstream: the pointer p, moved along; an index here
        at : usize = 0
        loop {
            // first n-1 copies (followed by separator)
            n -= 1
            copybytes(p, at, string_bytes(s), len)
            at += len
            if lsep > 0 {
                // empty 'memcpy' is not that cheap
                copybytes(p, at, string_bytes(sep), lsep)
                at += lsep
            }
        }
        while n > 1
        copybytes(p, at, string_bytes(s), len) // last copy without separator
        luaL_pushresultsize(&b, totallen)?
    }
    return .Ok(1)
}

/**
 * string.byte(s [, i [, j]]): the bytes of s from position i (1 by default) to j (i by default), as integers 0 to 255;
 * none for an empty range. Raises "string slice too long" past INT_MAX bytes or the stack's room, and "budget exceeded"
 * when the state's budget hasn't a step left for each value (LIBCOPY_STEPS).
 */
// Upstream: a lua_CFunction; its type is that function type's
str_byte :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    l : usize = 0
    s :: string_bytes(luaL_checklstring(L, 1, &l)?)
    pi :: luaL_optinteger(L, 2, 1)?
    posi :: posrelatI(pi, l)
    pose :: getendpos(L, 3, pi, l)?
    if posi > pose {
        return .Ok(0) // empty interval; return no values
    }
    if pose - posi >= cast[usize](INT_MAX) {
        // arithmetic overflow?
        return luaL_error(L, "string slice too long")
    }
    n :: cast[i32](pose - posi) + 1
    luaL_checkstack(L, n, "string slice too long")?
    luai_budgetcharge(L, cast[u64](n) * LIBCOPY_STEPS)? // Upstream: plan 9.5, a step per value pushed
    for i in 0..<n {
        at :: posi + cast[usize](i) - 1
        // Bounds: posi is at least 1 and pose at most l, s's length
        runtime.assert(at < s.count, "a bound upstream's callers keep")
        lua_pushinteger(L, cast[lua_Integer](s[at]))
    }
    return .Ok(n)
}

/**
 * string.char(...): a string of its arguments as bytes, each an integer 0 to 255 ("value out of range" else). Raises
 * "budget exceeded" when the state's budget hasn't a step left for each argument (LIBCOPY_STEPS).
 */
// Upstream: a lua_CFunction; its type is that function type's
str_char :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    n :: lua_gettop(L) // number of arguments
    luai_budgetcharge(L, cast[u64](n) * LIBCOPY_STEPS)? // Upstream: plan 9.5, a step per argument
    b : luaL_Buffer = ---
    p :: luaL_buffinitsize(L, &b, cast[usize](n))?
    for i in 1..=n {
        c :: cast[lua_Unsigned](luaL_checkinteger(L, i)?)
        luaL_argcheck(L, c <= cast[lua_Unsigned](UCHAR_MAX), i, "value out of range")?
        // Bounds: the free area has at least n bytes
        runtime.assert(cast[usize](i - 1) < p.count, "a bound upstream's callers keep")
        p[cast[usize](i - 1)] = cast[u8](c)
    }
    luaL_pushresultsize(&b, cast[usize](n))?
    return .Ok(1)
}

/*
 ** Buffer to store the result of 'string.dump'. It must be initialized
 ** after the call to 'lua_dump', to ensure that the function is on the
 ** top of the stack when 'lua_dump' is called. ('luaL_buffinit' might
 ** push stuff.)
 */

/**
 * string.dump's lua_Writer: adds size bytes at b to the str_Writer at ud's buffer, starting it on the first call; with
 * b null, the dump is done: pushes the result and moves it to slot 1.
 */
// Upstream: a lua_Writer; its type is that function type's
writer :: fn(L : ptr[mut lua_State], b : rawptr, size : usize, ud : rawptr) -> Result[i32, Thrown] {
    state :: cast[ptr[mut str_Writer]](ud)
    if state.init == 0 {
        state.init = 1
        luaL_buffinit(L, &state.B)
    }
    if b == null {
        // finishing dump?
        luaL_pushresult(&state.B)? // push result
        lua_replace(L, 1)? // move it to reserved slot
    }
    else {
        luaL_addlstring(&state.B, string_of(cast[ptr[u8]](b), size), size)?
    }
    return .Ok(0)
}

/**
 * string.dump(f [, strip]): Lua function f as a binary chunk, its debug information left out when strip is true;
 * raises "Lua function expected" (argument 1) for anything else.
 */
// Upstream: a lua_CFunction; its type is that function type's
str_dump :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    state : str_Writer = --- // init set below; B by the writer's luaL_buffinit
    strip :: lua_toboolean(L, 2)
    luaL_argcheck(L, lua_type(L, 1) == LUA_TFUNCTION && lua_iscfunction(L, 1) == 0, 1, "Lua function expected")?
    // ensure function is on the top of the stack and vacate slot 1
    lua_pushvalue(L, 1)
    state.init = 0
    lua_dump(L, writer, cast[rawptr](&state), strip)?
    lua_settop(L, 1)? // leave final result on top
    return .Ok(1)
}

/*
 ** {======================================================
 ** METAMETHODS
 ** =======================================================
 */

/**
 * Pushes argument arg as a number, if it is one or a string that reads whole as one.
 *
 * @return 1 when a number was pushed; 0, pushing nothing, otherwise.
 */
tonum :: fn(L : ptr[mut lua_State], arg : i32) -> Result[i32, Thrown] {
    if lua_type(L, arg) == LUA_TNUMBER {
        // already a number?
        lua_pushvalue(L, arg)
        return .Ok(1)
    }
    else {
        // check whether it is a numerical string
        len : usize = 0
        s :: lua_tolstring(L, arg, &len)?
        if s is_none {
            return .Ok(0)
        }
        luai_strtoncharge(L, arg)? // Upstream: plan 9.5, an addition
        return .Ok(if lua_stringtonumber(L, s or_else "") == len + 1 { 1 } else { 0 })
    }
}

/*
 ** To be here, either the first operand was a string or the first
 ** operand didn't have a corresponding metamethod. (Otherwise, that
 ** other metamethod would have been called.) So, if this metamethod
 ** doesn't work, the only other option would be for the second
 ** operand to have a different metamethod.
 */
/**
 * Calls the second operand's metamethod mtkey on the two operands, leaving its result on top; raises "attempt to
 * <opname> a '<type>' with a '<type>'" when it's a string or has none.
 */
trymt :: fn(L : ptr[mut lua_State], mtkey : string, opname : string) -> Result[void, Thrown] {
    lua_settop(L, 2)? // back to the original arguments
    if lua_type(L, 2) == LUA_TSTRING || luaL_getmetafield(L, 2, mtkey)? == LUA_TNIL {
        luaL_error(L, "attempt to %s a '%s' with a '%s'", opname, luaL_typename(L, -2), luaL_typename(L, -1))?
    }
    lua_insert(L, -3) // put metamethod before arguments
    lua_call(L, 2, 1)? // call metamethod
    return .Ok
}

/**
 * The string metatable's arithmetic metamethod for op (a LUA_OP*): the operation on the operands converted to numbers,
 * or else the second operand's metamethod mtname. Leaves the result on top.
 *
 * @return 1, the result's count.
 */
arith :: fn(L : ptr[mut lua_State], op : i32, mtname : string) -> Result[i32, Thrown] {
    if tonum(L, 1)? != 0 && tonum(L, 2)? != 0 {
        lua_arith(L, op)? // result will be on the top
    }
    else {
        trymt(L, mtname, bytes_string(bytes_from(string_bytes(mtname), 2)))?
    }
    return .Ok(1)
}

/** The string metatable's __add. */
// Upstream: a lua_CFunction; its type is that function type's
arith_add :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    return arith(L, LUA_OPADD, "__add")
}

/** The string metatable's __sub. */
// Upstream: a lua_CFunction; its type is that function type's
arith_sub :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    return arith(L, LUA_OPSUB, "__sub")
}

/** The string metatable's __mul. */
// Upstream: a lua_CFunction; its type is that function type's
arith_mul :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    return arith(L, LUA_OPMUL, "__mul")
}

/** The string metatable's __mod. */
// Upstream: a lua_CFunction; its type is that function type's
arith_mod :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    return arith(L, LUA_OPMOD, "__mod")
}

/** The string metatable's __pow. */
// Upstream: a lua_CFunction; its type is that function type's
arith_pow :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    return arith(L, LUA_OPPOW, "__pow")
}

/** The string metatable's __div. */
// Upstream: a lua_CFunction; its type is that function type's
arith_div :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    return arith(L, LUA_OPDIV, "__div")
}

/** The string metatable's __idiv. */
// Upstream: a lua_CFunction; its type is that function type's
arith_idiv :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    return arith(L, LUA_OPIDIV, "__idiv")
}

/** The string metatable's __unm. */
// Upstream: a lua_CFunction; its type is that function type's
arith_unm :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    return arith(L, LUA_OPUNM, "__unm")
}

/* }====================================================== */

/*
 ** {======================================================
 ** PATTERN MATCHING
 ** =======================================================
 */

CAP_UNFINISHED :: -1
CAP_POSITION :: -2

/* maximum recursion depth for 'match' */
MAXCCALLS :: 200

/** limits.h's UCHAR_MAX: the largest byte. */
UCHAR_MAX :: 255

L_ESC :: '%'
SPECIALS :: "^$*+?.([%-"

/*
 * Upstream: the matcher walks the subject and the pattern by pointer, NULL for "no match"; here by index into
 * ms.src_init and ms.pattern, -1 for "no match". src_at and pat_at read a byte as upstream's *s and *p do, the '\0'
 * after the string (at src_end, p_end) as 0.
 */

/** The byte at index i of ms's subject, 0 to 255, or 0 outside it (at src_end, the '\0' upstream reads there). */
src_at :: fn(ms : ptr[mut MatchState], i : int) -> i32 {
    if i < 0 || cast[usize](i) >= ms.src_init.count {
        return 0
    }
    return cast[i32](ms.src_init[cast[usize](i)])
}

/** The byte at index i of ms's pattern, 0 to 255, or 0 outside it (at p_end, the '\0' upstream reads there). */
pat_at :: fn(ms : ptr[mut MatchState], i : int) -> i32 {
    if i < 0 || cast[usize](i) >= ms.pattern.count {
        return 0
    }
    return cast[i32](ms.pattern[cast[usize](i)])
}

/** ms's subject from index s, l bytes, as a string over the same memory; s and l within the subject. */
src_string :: fn(ms : ptr[mut MatchState], s : int, l : int) -> string {
    // Bounds: callers give a range of the subject (a capture, or a match's start and end)
    bytes :: ms.src_init
    from :: cast[usize](s)
    to :: cast[usize](s + l)
    if s < 0 || l < 0 || from > to || to > bytes.count {
        abort_state("a range past the subject")
    }
    return bytes_string(bytes[from..<to])
}

/** Capture l of ms. */
capture_at :: fn(ms : ptr[mut MatchState], l : i32) -> ptr[mut MatchState_capture] {
    // Bounds: l is below ms.level, which start_capture keeps at most LUA_MAXCAPTURES
    runtime.assert(l >= 0 && l < LUA_MAXCAPTURES, "a capture's level")
    return &ms.capture[cast[usize](l)]
}

/** The thread ms matches for. */
msL :: fn(ms : ptr[mut MatchState]) -> ptr[mut lua_State] {
    return bit_cast[ptr[mut lua_State]](ms.L)
}

/**
 * Charges n steps of the matcher's work to its budget count, calling luai_budgetcheck once for each LUAI_BUDGETSTEP
 * steps spent; raises "budget exceeded" as luai_budgetcheck does.
 *
 * @param n The steps, 0 or more: bytes a loop scanned without calling match.
 */
// Upstream: plan 9.5
matchcharge :: fn(ms : ptr[mut MatchState], n : int) -> Result[void, Thrown] {
    return budgetcharge(msL(ms), &ms.budgetsteps, n)
}

/*
 * What the library's loops that write one piece at a time charge the budget (plan 9.5), as steps, a step being about
 * an instruction's time (2 to 2.5 ns, lstate.hsc's LUAI_BUDGETBYTES), measured on the port (-O2, lua_assert off,
 * x86-64, Windows). The bytes they allocate are charged apart, a step per LUAI_BUDGETBYTES (8), which covers a copy
 * by mem_copy (string.rep of 8 bytes and more, sub, upper, lower, reverse: 0.06 to 0.5 ns a byte) but not a loop that
 * goes round once for each byte or value: string.rep of one byte took 3.2 ns a copy, charged 1/8 of a step.
 */

/**
 * Steps for one piece a library loop copies or pushes in turn: a copy of string.rep's (3.2 ns for one byte), a value
 * string.byte pushes or string.char reads (2.7 ns), a byte of string.format's format (copied or parsed one at a time).
 */
LIBCOPY_STEPS : u64 : 1

/** Steps for each byte string.format's %q quotes: 5.3 ns a byte of binary text (addquoted), 2.2 steps. */
QUOTE_STEPS : u64 : 2

/**
 * Steps for each conversion string.format makes, on top of its format's bytes: %d took 36 ns, about 15 steps; a width
 * adds its bytes, charged as they're allocated. A float's %f, %e or %g takes far longer, and is charged on top by its
 * digits and exponent (floatcharge, lobject.hsc's luaO_floatsteps).
 */
FORMAT_ITEM_STEPS : int : 16

/** Steps for each option string.pack packs or string.unpack unpacks: 19.5 ns and 11.7 ns an "i4", 8 and 5 steps. */
PACK_ITEM_STEPS : int : 8

/**
 * Steps for each position string.gsub tries, on top of what the matcher charges: a position with no match took 7.8 ns,
 * about 3 steps, of which the matcher charges 1.
 */
GSUB_STEPS : int : 2

/** Steps for each replacement string.gsub makes, on top of GSUB_STEPS: one took 19 to 22 ns, about 8 steps. */
GSUB_MATCH_STEPS : int : 5

/**
 * Charges n steps of a library loop's work to a count of steps left (steps^, at most LUAI_BUDGETSTEP), calling
 * luai_budgetcheck on L once for each LUAI_BUDGETSTEP steps spent, which raises "budget exceeded" once the state's
 * budget is spent; with no budget (LUA_NOBUDGET) nothing raises.
 *
 * @param n The steps, 0 or more: bytes a loop scanned or compared.
 * @param steps Left above 0 and at most LUAI_BUDGETSTEP when it returns .Ok.
 */
// Upstream: an addition (plan 9.5)
budgetcharge :: fn(L : ptr[mut lua_State], steps : ptr[mut int], n : int) -> Result[void, Thrown] {
    steps^ -= n
    loop {
        if steps^ > 0 {
            break
        }
        steps^ += cast[int](LUAI_BUDGETSTEP)
        luai_budgetcheck(L)?
    }
    return .Ok
}

/**
 * Charges what's left uncharged of a count budgetcharge keeps (the steps spent since its last luai_budgetcheck:
 * LUAI_BUDGETSTEP less steps^) and sets it back to LUAI_BUDGETSTEP: called when a library call's loop is done, so that
 * every step is charged, a call's first LUAI_BUDGETSTEP included (otherwise each call would have them free). With no
 * budget it charges nothing.
 *
 * @param steps A count budgetcharge keeps, above 0 and at most LUAI_BUDGETSTEP.
 * @return Raises "budget exceeded" (luai_budgetcharge) when the budget hasn't the steps left.
 */
// Upstream: an addition (plan 9.5)
budgetsettle :: fn(L : ptr[mut lua_State], steps : ptr[mut int]) -> Result[void, Thrown] {
    spent :: cast[int](LUAI_BUDGETSTEP) - steps^
    steps^ = cast[int](LUAI_BUDGETSTEP)
    if spent > 0 {
        luai_budgetcharge(L, cast[u64](spent))?
    }
    return .Ok
}

/**
 * Charges the budget of L's state for string.format's float conversion form of n (plan 9.5): luaO_floatsteps for the
 * digits its precision asks for (6 when it has none): that many after the point for %f, that many significant ones
 * for %g (at least 1), one more for %e.
 *
 * @param form The conversion, '%' to its specifier ('f', 'e', 'E', 'g' or 'G', conversion), as checkformat passed it.
 * @return Raises "budget exceeded" (luai_budgetcharge) when the budget hasn't the steps left, before the conversion.
 */
// Upstream: an addition (plan 9.5)
floatcharge :: fn(L : ptr[mut lua_State], form : string, conversion : char, n : lua_Number) -> Result[void, Thrown] {
    if G(L).budget < 0 {
        return .Ok
    }
    cf :: parse_cformat(form)
    precision :: cast[i64](if cf.precision < 0 { 6 } else { cf.precision })
    if conversion == 'f' {
        return luai_budgetcharge(L, luaO_floatsteps(n, precision, true))
    }
    if conversion == 'e' || conversion == 'E' {
        return luai_budgetcharge(L, luaO_floatsteps(n, precision + 1, false))
    }
    return luai_budgetcharge(L, luaO_floatsteps(n, max(precision, 1), false))
}

/**
 * The capture a back reference names: l is the digit's byte, '1' to '9'.
 *
 * @return The capture's level, 0 to ms.level - 1; raises "invalid capture index %<l>" when there's no such capture or
 *     it isn't closed yet.
 */
check_capture :: fn(ms : ptr[mut MatchState], l : i32) -> Result[i32, Thrown] {
    l2 :: l - cast[i32]('1')
    if intrinsics.unlikely(l2 < 0 || l2 >= ms.level || capture_at(ms, l2).len == CAP_UNFINISHED) {
        luaL_error(msL(ms), "invalid capture index %%%d", l2 + 1)?
    }
    return .Ok(l2)
}

/**
 * The innermost capture still open.
 *
 * @return Its level; raises "invalid pattern capture" when none is open (a ')' with no '(').
 */
capture_to_close :: fn(ms : ptr[mut MatchState]) -> Result[i32, Thrown] {
    level := ms.level
    level -= 1
    loop {
        if level < 0 {
            break
        }
        if capture_at(ms, level).len == CAP_UNFINISHED {
            return .Ok(level)
        }
        level -= 1
    }
    return luaL_error(msL(ms), "invalid pattern capture")
}

/**
 * The end of the single-character class at index p of the pattern: past "%x", a "[...]" set, or one byte.
 *
 * @return The index just past the class, where an optional suffix would be; raises "malformed pattern (ends with
 *     '%')" or "malformed pattern (missing ']')".
 */
classend :: fn(ms : ptr[mut MatchState], p_in : int) -> Result[int, Thrown] {
    p := p_in
    c :: pat_at(ms, p)
    p += 1
    if c == cast[i32](L_ESC) {
        if intrinsics.unlikely(p == ms.p_end) {
            luaL_error(msL(ms), "malformed pattern (ends with '%%')")?
        }
        return .Ok(p + 1)
    }
    else if c == cast[i32]('[') {
        if pat_at(ms, p) == cast[i32]('^') {
            p += 1
        }
        loop #at_least_once {
            // look for a ']'
            if intrinsics.unlikely(p == ms.p_end) {
                luaL_error(msL(ms), "malformed pattern (missing ']')")?
            }
            cc :: pat_at(ms, p)
            p += 1
            if cc == cast[i32](L_ESC) && p < ms.p_end {
                p += 1 // skip escapes (e.g. '%]')
            }
        }
        while pat_at(ms, p) != cast[i32](']')
        return .Ok(p + 1)
    }
    else {
        return .Ok(p)
    }
}

/* C's <ctype.h> classes the matcher uses besides those above, in the C locale; each takes a byte, 0 to 255 */

/** C's islower: 'a' to 'z'. */
c_islower :: fn(c : i32) -> bool {
    return c >= cast[i32]('a') && c <= cast[i32]('z')
}

/** C's isupper: 'A' to 'Z'. */
c_isupper :: fn(c : i32) -> bool {
    return c >= cast[i32]('A') && c <= cast[i32]('Z')
}

/** C's isalnum: a letter or a digit. */
c_isalnum :: fn(c : i32) -> bool {
    return c_isalpha(c) || c_isdigit(c)
}

/** C's isgraph: a printing byte other than space, 33 to 126. */
c_isgraph :: fn(c : i32) -> bool {
    return c > 32 && c < 127
}

/** C's ispunct: a printing byte that's neither space nor a letter or digit. */
c_ispunct :: fn(c : i32) -> bool {
    return c_isgraph(c) && !c_isalnum(c)
}

/** C's isspace: ' ', '\t', '\n', '\v', '\f' and '\r'. */
c_isspace :: fn(c : i32) -> bool {
    return c == 32 || (c >= 9 && c <= 13)
}

/** C's isxdigit: '0' to '9', 'a' to 'f' and 'A' to 'F'. */
c_isxdigit :: fn(c : i32) -> bool {
    return c_isdigit(c) || (c >= cast[i32]('a') && c <= cast[i32]('f')) || (c >= cast[i32]('A') && c <= cast[i32]('F'))
}

/**
 * Whether byte c is in class cl, the byte after a '%': a letter of a class (%a, %d...), its complement in uppercase,
 * or any other byte for itself.
 */
// Upstream: gives an int, 0 or not; a bool here
match_class :: fn(c : i32, cl : i32) -> bool {
    res := false
    lower :: cast[char](c_tolower(cast[u8](cl)))
    switch lower {
        case 'a': res = c_isalpha(c)
        case 'c': res = c_iscntrl(c)
        case 'd': res = c_isdigit(c)
        case 'g': res = c_isgraph(c)
        case 'l': res = c_islower(c)
        case 'p': res = c_ispunct(c)
        case 's': res = c_isspace(c)
        case 'u': res = c_isupper(c)
        case 'w': res = c_isalnum(c)
        case 'x': res = c_isxdigit(c)
        case 'z': res = c == 0 // deprecated option
        case _: return cl == c
    }
    return if c_islower(cl) { res } else { !res }
}

/**
 * Whether byte c is in the set "[...]" starting at index p of the pattern, its ']' at index ec.
 */
// Upstream: takes the pattern by pointer and gives an int; ms for its bytes, and a bool, here
matchbracketclass :: fn(ms : ptr[mut MatchState], c : i32, p_in : int, ec : int) -> bool {
    p := p_in
    sig := true
    if pat_at(ms, p + 1) == cast[i32]('^') {
        sig = false
        p += 1 // skip the '^'
    }
    loop {
        p += 1
        if p >= ec {
            break
        }
        if pat_at(ms, p) == cast[i32](L_ESC) {
            p += 1
            if match_class(c, pat_at(ms, p)) {
                return sig
            }
        }
        else if pat_at(ms, p + 1) == cast[i32]('-') && p + 2 < ec {
            p += 2
            if pat_at(ms, p - 2) <= c && c <= pat_at(ms, p) {
                return sig
            }
        }
        else if pat_at(ms, p) == c {
            return sig
        }
    }
    return !sig
}

/**
 * Whether the subject's byte at index s matches the single-character class from index p to ep (classend's) of the
 * pattern; false at the subject's end.
 */
// Upstream: gives an int; a bool here
singlematch :: fn(ms : ptr[mut MatchState], s : int, p : int, ep : int) -> bool {
    if s >= ms.src_end {
        return false
    }
    else {
        c :: src_at(ms, s)
        pc :: cast[char](pat_at(ms, p))
        switch pc {
            case '.': return true // matches any char
            case '%':
                // Upstream: L_ESC
                return match_class(c, pat_at(ms, p + 1))
            case '[': return matchbracketclass(ms, c, p, ep - 1)
            case _: return pat_at(ms, p) == c
        }
    }
}

/**
 * Matches "%bxy" (p is the index of x) at index s of the subject: an x, then up to the y that balances it.
 *
 * @return The index past that y, or -1; raises "malformed pattern (missing arguments to '%b')".
 */
matchbalance :: fn(ms : ptr[mut MatchState], s_in : int, p : int) -> Result[int, Thrown] {
    s := s_in
    if intrinsics.unlikely(p >= ms.p_end - 1) {
        luaL_error(msL(ms), "malformed pattern (missing arguments to '%%b')")?
    }
    if src_at(ms, s) != pat_at(ms, p) {
        return .Ok(-1)
    }
    else {
        b :: pat_at(ms, p)
        e :: pat_at(ms, p + 1)
        cont := 1
        loop {
            s += 1
            if s >= ms.src_end {
                break
            }
            c :: src_at(ms, s)
            if c == e {
                cont -= 1
                if cont == 0 {
                    matchcharge(ms, s - s_in)? // Upstream: plan 9.5
                    return .Ok(s + 1)
                }
            }
            else if c == b {
                cont += 1
            }
        }
    }
    matchcharge(ms, s - s_in)? // Upstream: plan 9.5
    return .Ok(-1) // string ends out of balance
}

/**
 * Matches the class from p to ep repeated as many times as it matches at index s ("*", or "+" after one), then the
 * rest of the pattern, with fewer repetitions till it does.
 *
 * @return The index past the whole match, or -1.
 */
max_expand :: fn(ms : ptr[mut MatchState], s : int, p : int, ep : int) -> Result[int, Thrown] {
    i : int = 0 // counts maximum expand for item
    loop {
        if !singlematch(ms, s + i, p, ep) {
            break
        }
        i += 1
    }
    matchcharge(ms, i)? // Upstream: plan 9.5
    // keeps trying to match with the maximum repetitions
    loop {
        res :: match_(ms, s + i, ep + 1)?
        if res != -1 {
            return .Ok(res)
        }
        i -= 1 // else didn't match; reduce 1 repetition to try again
    }
    while i >= 0
    return .Ok(-1)
}

/**
 * Matches the class from p to ep repeated as few times as the rest of the pattern allows ("-"), from index s.
 *
 * @return The index past the whole match, or -1.
 */
min_expand :: fn(ms : ptr[mut MatchState], s_in : int, p : int, ep : int) -> Result[int, Thrown] {
    s := s_in
    loop {
        res :: match_(ms, s, ep + 1)?
        if res != -1 {
            return .Ok(res)
        }
        else if singlematch(ms, s, p, ep) {
            s += 1 // try with one more repetition
        }
        else {
            return .Ok(-1)
        }
    }
}

/**
 * Opens a capture at index s of the subject, CAP_UNFINISHED or CAP_POSITION (what), and matches the rest of the pattern
 * from index p; the capture is undone if that fails.
 *
 * @return The index past the whole match, or -1; raises "too many captures" past LUA_MAXCAPTURES.
 */
start_capture :: fn(ms : ptr[mut MatchState], s : int, p : int, what : int) -> Result[int, Thrown] {
    level :: ms.level
    if level >= LUA_MAXCAPTURES {
        luaL_error(msL(ms), "too many captures")?
    }
    capture_at(ms, level).init = s
    capture_at(ms, level).len = what
    ms.level = level + 1
    res :: match_(ms, s, p)?
    if res == -1 {
        // match failed?
        ms.level -= 1 // undo capture
    }
    return .Ok(res)
}

/**
 * Closes the innermost open capture at index s of the subject and matches the rest of the pattern from index p; the
 * capture is opened again if that fails.
 *
 * @return The index past the whole match, or -1; raises "invalid pattern capture" when none is open.
 */
end_capture :: fn(ms : ptr[mut MatchState], s : int, p : int) -> Result[int, Thrown] {
    l :: capture_to_close(ms)?
    capture_at(ms, l).len = s - capture_at(ms, l).init // close capture
    res :: match_(ms, s, p)?
    if res == -1 {
        // match failed?
        capture_at(ms, l).len = CAP_UNFINISHED // undo capture
    }
    return .Ok(res)
}

/**
 * Matches a back reference "%1"-"%9" (l the digit's byte) at index s: the same bytes as that capture.
 *
 * @return The index past them, or -1; raises "invalid capture index %<n>" as check_capture does, and "budget
 *     exceeded" when the capture's length, charged as that many steps, spends the state's budget.
 */
match_capture :: fn(ms : ptr[mut MatchState], s : int, l_in : i32) -> Result[int, Thrown] {
    l :: check_capture(ms, l_in)?
    len :: capture_at(ms, l).len
    // Upstream: a position capture's len (-2) is a huge size_t there, which never fits; the same here
    if len < 0 || ms.src_end - s < len {
        return .Ok(-1)
    }
    init :: capture_at(ms, l).init
    matchcharge(ms, len)? // Upstream: an addition (plan 9.5): a step for each byte memcmp may compare
    // Upstream: memcmp
    for k in 0..<len {
        if src_at(ms, init + k) != src_at(ms, s + k) {
            return .Ok(-1)
        }
    }
    return .Ok(s + len)
}

/**
 * Matches the pattern from index p at index s of the subject, recursively for captures, '?' and repetitions.
 *
 * @return The index past the match, or -1 for none; raises the pattern's errors, "pattern too complex" past
 *     MAXCCALLS nested calls, and "budget exceeded" (luai_budgetcheck) once the state's budget is spent.
 */
// Upstream: match, renamed: it's one of Hemera's keywords
match_ :: fn(ms : ptr[mut MatchState], s_in : int, p_in : int) -> Result[int, Thrown] {
    s := s_in
    p := p_in
    if intrinsics.unlikely(ms.matchdepth == 0) {
        luaL_error(msL(ms), "pattern too complex")?
    }
    ms.matchdepth -= 1
    loop {
        /*
         * Upstream: init, the target of the gotos that optimize tail recursion; each is a continue
         * Upstream: plan 9.5, a step of the budget for each pattern item tried
         */
        ms.budgetsteps -= 1
        if intrinsics.unlikely(ms.budgetsteps <= 0) {
            ms.budgetsteps = cast[int](LUAI_BUDGETSTEP)
            luai_budgetcheck(msL(ms))?
        }
        if p == ms.p_end {
            break // end of pattern
        }
        dflt := false // Upstream: goto dflt
        pc :: cast[char](pat_at(ms, p))
        switch pc {
            case '(':
                // start capture
                if pat_at(ms, p + 1) == cast[i32](')') {
                    // position capture?
                    s = start_capture(ms, s, p + 2, CAP_POSITION)?
                }
                else {
                    s = start_capture(ms, s, p + 1, CAP_UNFINISHED)?
                }
            case ')':
                // end capture
                s = end_capture(ms, s, p + 1)?
            case '$':
                if p + 1 != ms.p_end {
                    // is the '$' the last char in pattern?
                    dflt = true // no; go to default
                }
                else {
                    s = if s == ms.src_end { s } else { -1 } // check end of string
                }
            case '%':
                // Upstream: L_ESC; escaped sequences not in the format class[*+?-]?
                nc :: cast[char](pat_at(ms, p + 1))
                switch nc {
                    case 'b':
                        // balanced string?
                        s = matchbalance(ms, s, p + 2)?
                        if s != -1 {
                            p += 4
                            continue // return match(ms, s, p + 4);
                        } // else fail (s == NULL)
                    case 'f':
                        // frontier?
                        p += 2
                        if intrinsics.unlikely(pat_at(ms, p) != cast[i32]('[')) {
                            luaL_error(msL(ms), "missing '[' after '%%f' in pattern")?
                        }
                        ep :: classend(ms, p)? // points to what is next
                        previous :: if s == 0 { 0 } else { src_at(ms, s - 1) }
                        if !matchbracketclass(ms, previous, p, ep - 1)
                            && matchbracketclass(ms, src_at(ms, s), p, ep - 1) {
                            p = ep
                            continue // return match(ms, s, ep);
                        }
                        s = -1 // match failed
                    case '0', '1', '2', '3', '4', '5', '6', '7', '8', '9':
                        // capture results (%0-%9)?
                        s = match_capture(ms, s, pat_at(ms, p + 1))?
                        if s != -1 {
                            p += 2
                            continue // return match(ms, s, p + 2)
                        }
                    case _: dflt = true
                }
            case _: dflt = true
        }
        if !dflt {
            break
        }
        // Upstream: dflt; pattern class plus optional suffix
        ep :: classend(ms, p)? // points to optional suffix
        epc :: cast[char](pat_at(ms, ep))
        // does not match at least once?
        if !singlematch(ms, s, p, ep) {
            if epc == '*' || epc == '?' || epc == '-' {
                // accept empty?
                p = ep + 1
                continue // return match(ms, s, ep + 1);
            }
            else {
                // '+' or no suffix
                s = -1 // fail
            }
        }
        else {
            // matched once
            switch epc {
                // handle optional suffix
                case '?':
                    // optional
                    res :: match_(ms, s + 1, ep + 1)?
                    if res != -1 {
                        s = res
                    }
                    else {
                        p = ep + 1
                        continue // else return match(ms, s, ep + 1);
                    }
                case '+':
                    // 1 or more repetitions; Upstream: s++ then falls through to '*'
                    s = max_expand(ms, s + 1, p, ep)? // 1 match already done
                case '*':
                    // 0 or more repetitions
                    s = max_expand(ms, s, p, ep)?
                case '-':
                    // 0 or more repetitions (minimum)
                    s = min_expand(ms, s, p, ep)?
                case _:
                    // no suffix
                    s += 1
                    p = ep
                    continue // return match(ms, s + 1, ep);
            }
        }
        break
    }
    ms.matchdepth += 1
    return .Ok(s)
}

/**
 * Where s2's first l2 bytes first appear in s1's first l1 bytes. Each byte scanned for s2's first byte and each byte
 * compared after it is a step charged to the state's budget, as the matcher charges its steps.
 *
 * @param l1 At most s1's count; l2 at most s2's.
 * @return The index in s1 where they start: 0 for l2 0 (empty strings are everywhere), -1 when they don't appear;
 *     raises "budget exceeded" (luai_budgetcheck) once the state's budget is spent.
 */
/*
 * Upstream: gives a pointer into s1, or NULL; an index or -1 here. Takes L and raises: an addition (plan 9.5), so a
 * long plain find is charged to the budget
 */
lmemfind :: fn(L : ptr[mut lua_State], s1 : string, l1 : usize, s2 : string, l2 : usize) -> Result[int, Thrown] {
    if l2 == 0 {
        return .Ok(0) // empty strings are everywhere
    }
    else if l2 > l1 {
        return .Ok(-1) // avoids a negative 'l1'
    }
    else {
        hay :: string_bytes(s1)
        needle :: string_bytes(s2)
        // Bounds: callers pass s1's and s2's lengths, or less
        runtime.assert(l1 <= hay.count && l2 <= needle.count, "a bound upstream's callers keep")
        // Upstream: memchr and memcmp over pointers; the same steps by index
        first :: needle[0]
        rest := l2 - 1 // 1st char will be checked by 'memchr'
        start : usize = 0 // where the search goes on in 's1'
        left := l1 - rest // 's2' cannot be found after that
        steps : int = cast[int](LUAI_BUDGETSTEP) // Upstream: an addition (plan 9.5): steps left before a budget check
        loop {
            if left == 0 {
                break
            }
            // memchr: the first byte, in s1's next 'left' bytes
            init : usize = start
            end :: start + left
            loop {
                // Bounds: end is at most l1, within hay
                if init >= end || init >= hay.count || hay[init] == first {
                    break
                }
                init += 1
            }
            if init >= end {
                budgetcharge(L, &steps, cast[int](end - start))? // Upstream: an addition (plan 9.5)
                break // no first byte left
            }
            // memcmp: the rest, after the first byte
            same := true
            compared : usize = rest // Upstream: an addition (plan 9.5): the bytes memcmp compared
            for j in 1..<l2 {
                // Bounds: init + rest < l1 <= hay.count, as init < start + left = l1 - rest
                if init + j >= hay.count || hay[init + j] != needle[j] {
                    same = false
                    compared = j
                    break
                }
            }
            budgetcharge(L, &steps, cast[int](init + 1 - start + compared))? // Upstream: an addition (plan 9.5)
            if same {
                budgetsettle(L, &steps)? // Upstream: an addition (plan 9.5)
                return .Ok(cast[int](init))
            }
            // correct 'l1' and 's1' to try again
            left -= init + 1 - start
            start = init + 1
        }
        budgetsettle(L, &steps)? // Upstream: an addition (plan 9.5)
        return .Ok(-1) // not found
    }
}

/*
 ** get information about the i-th capture. If there are no captures
 ** and 'i==0', return information about the whole match, which
 ** is the range 's'..'e'. If the capture is a string, return
 ** its length and put its address in '*cap'. If it is an integer
 ** (a position), push it on the stack and return CAP_POSITION.
 */
/**
 * Capture i, or the whole match from index s to e when there are no captures and i is 0.
 *
 * @param cap Set to the index in the subject where a string capture starts.
 * @return Its length, or CAP_POSITION for a position capture, whose position (from 1) is pushed; raises "invalid
 *     capture index %<i+1>" for a capture that doesn't exist, "unfinished capture" for one still open.
 */
get_onecapture :: fn(ms : ptr[mut MatchState], i : i32, s : int, e : int, cap : ptr[mut int]) -> Result[int, Thrown] {
    if i >= ms.level {
        if intrinsics.unlikely(i != 0) {
            luaL_error(msL(ms), "invalid capture index %%%d", i + 1)?
        }
        cap^ = s
        return .Ok(e - s)
    }
    else {
        capl :: capture_at(ms, i).len
        cap^ = capture_at(ms, i).init
        if intrinsics.unlikely(capl == CAP_UNFINISHED) {
            luaL_error(msL(ms), "unfinished capture")?
        }
        else if capl == CAP_POSITION {
            lua_pushinteger(msL(ms), cast[lua_Integer](capture_at(ms, i).init) + 1)
        }
        return .Ok(capl)
    }
}

/*
 ** Push the i-th capture on the stack.
 */
/** Pushes capture i as get_onecapture gives it: a string, or a position. */
push_onecapture :: fn(ms : ptr[mut MatchState], i : i32, s : int, e : int) -> Result[void, Thrown] {
    cap : int = 0
    l :: get_onecapture(ms, i, s, e, &cap)?
    if l != CAP_POSITION {
        lua_pushlstring(msL(ms), src_string(ms, cap, l), cast[usize](l))?
    } // else position was already pushed
    return .Ok
}

/**
 * Pushes every capture, or the whole match from index s to e when there are none (and s isn't -1, upstream's NULL).
 *
 * @return How many values were pushed; raises "too many captures" when the stack can't grow for them.
 */
push_captures :: fn(ms : ptr[mut MatchState], s : int, e : int) -> Result[i32, Thrown] {
    nlevels :: if ms.level == 0 && s != -1 { 1 } else { ms.level }
    luaL_checkstack(msL(ms), nlevels, "too many captures")?
    for i in 0..<nlevels {
        push_onecapture(ms, i, s, e)?
    }
    return .Ok(nlevels) // number of strings pushed
}

/* check whether pattern has no special characters */
/**
 * Whether pattern p, l bytes, has none of SPECIALS, its '\0's included (strpbrk stops at each).
 *
 * @return 1 when it has none, 0 otherwise.
 */
nospecials :: fn(p : string, l : usize) -> i32 {
    upto : usize = 0
    bytes :: string_bytes(p)
    loop {
        if cstr_pbrk(bytes_string(bytes_from(bytes, upto)), SPECIALS) != -1 {
            return 0 // pattern has a special character
        }
        upto += cstr_len(bytes_string(bytes_from(bytes, upto))) + 1 // may have more after \0
    }
    while upto <= l
    return 1 // no special chars found
}

/*
 ** Prepare state for matches. These fields are not affected by each match.
 */
/**
 * A match state for matching pattern p, lp bytes, in subject s, ls bytes, on thread L, its budget count afresh;
 * reprepstate sets the rest before each match.
 *
 * @param ls At most s's count; lp at most p's.
 */
/*
 * Upstream: fills in the caller's MatchState; gives it here, since a #scoped struct can't be given views through a
 * pointer
 */
prepstate :: fn(L : ptr[mut lua_State], s : string, ls : usize, p : string, lp : usize) -> MatchState {
    sb :: string_bytes(s)
    pb :: string_bytes(p)
    // Bounds: callers give the strings' lengths
    if ls > sb.count || lp > pb.count {
        abort_state("a subject or pattern longer than its bytes")
    }
    // Upstream: src_init and src_end are pointers; the bytes and their count here
    return MatchState.{
        src_init = sb[..<ls],
        src_end = cast[int](ls),
        pattern = pb[..<lp],
        p_end = cast[int](lp),
        L = cast[ptr[mut lua_State]](onheap(L)),
        budgetsteps = cast[int](LUAI_BUDGETSTEP), // Upstream: plan 9.5
    }
}

/*
 ** (Re)prepare state for a match, setting fields that change during
 ** each match.
 */
/** Resets ms's depth count and captures for a new match. */
reprepstate :: fn(ms : ptr[mut MatchState]) {
    ms.matchdepth = MAXCCALLS
    ms.level = 0
}

/**
 * string.find (find 1) and string.match (find 0) of argument 2 in argument 1 from position argument 3 (1 by default).
 * A find that's plain (argument 4 true) or has no special characters searches for the bytes; otherwise the pattern is
 * matched at each position in turn (only the first for a '^' anchor). find pushes the match's start and end positions
 * then the captures; match pushes the captures, or the whole match when there are none. Either pushes fail when
 * nothing matches.
 *
 * @return How many values were pushed.
 */
str_find_aux :: fn(L : ptr[mut lua_State], find : i32) -> Result[i32, Thrown] {
    ls : usize = 0
    lp : usize = 0
    s :: luaL_checklstring(L, 1, &ls)?
    p := luaL_checklstring(L, 2, &lp)?
    init :: posrelatI(luaL_optinteger(L, 3, 1)?, ls) - 1
    if init > ls {
        // start after string's end?
        luaL_pushfail(L) // cannot find anything
        return .Ok(1)
    }
    // explicit request or no special characters?
    if find != 0 && (lua_toboolean(L, 4) != 0 || nospecials(p, lp) != 0) {
        // do a plain search
        s2 :: lmemfind(L, bytes_string(bytes_from(string_bytes(s), init)), ls - init, p, lp)?
        if s2 != -1 {
            // Upstream: s2 - s, s2 being a pointer into s past init
            at :: init + cast[usize](s2)
            lua_pushinteger(L, cast[lua_Integer](at) + 1)
            lua_pushinteger(L, cast[lua_Integer](at + lp))
            return .Ok(2)
        }
    }
    else {
        s1 := cast[int](init)
        anchor :: cstr_at(p, 0) == cast[i32]('^')
        if anchor {
            p = bytes_string(bytes_from(string_bytes(p), 1))
            lp -= 1 // skip anchor character
        }
        ms := prepstate(L, s, ls, p, lp)
        more := true
        loop #at_least_once {
            reprepstate(&ms)
            res :: match_(&ms, s1, 0)?
            if res != -1 {
                budgetsettle(L, &ms.budgetsteps)? // Upstream: an addition (plan 9.5)
                if find != 0 {
                    lua_pushinteger(L, cast[lua_Integer](s1) + 1) // start
                    lua_pushinteger(L, cast[lua_Integer](res)) // end
                    return .Ok(push_captures(&ms, -1, 0)? + 2)
                }
                else {
                    return push_captures(&ms, s1, res)
                }
            }
            // Upstream: while (s1++ < ms.src_end && !anchor)
            more = s1 < ms.src_end && !anchor
            s1 += 1
        }
        while more
        budgetsettle(L, &ms.budgetsteps)? // Upstream: an addition (plan 9.5)
    }
    luaL_pushfail(L) // not found
    return .Ok(1)
}

/** string.find(s, pattern [, init [, plain]]): str_find_aux's find. */
// Upstream: a lua_CFunction; its type is that function type's
str_find :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    return str_find_aux(L, 1)
}

/** string.match(s, pattern [, init]): str_find_aux's match. */
// Upstream: a lua_CFunction; its type is that function type's
str_match :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    return str_find_aux(L, 0)
}

/**
 * gmatch's iterator: the next match of the pattern (upvalue 2) in the subject (upvalue 1) from the position its state
 * (upvalue 3, a GMatchState) keeps, skipping an empty match where the last one ended.
 *
 * @return How many captures were pushed, or 0 when there's no match left.
 */
// Upstream: a lua_CFunction; its type is that function type's
gmatch_aux :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    gm := cast[ptr[mut GMatchState]](lua_touserdata(L, lua_upvalueindex(3)))
    // Upstream: gm->ms kept the strings' pointers; the match state is made again from the upvalues here
    ls : usize = 0
    lp : usize = 0
    s :: lua_tolstring(L, lua_upvalueindex(1), &ls)? or_else ""
    p :: lua_tolstring(L, lua_upvalueindex(2), &lp)? or_else ""
    ms := prepstate(L, s, ls, p, lp)
    ms.budgetsteps = gm.budgetsteps // Upstream: plan 9.5
    src := gm.src
    loop {
        if src > ms.src_end {
            break
        }
        reprepstate(&ms)
        e :: match_(&ms, src, gm.p)?
        if e != -1 && e != gm.lastmatch {
            gm.src = e
            gm.lastmatch = e
            budgetsettle(L, &ms.budgetsteps)? // Upstream: an addition (plan 9.5)
            gm.budgetsteps = ms.budgetsteps
            return push_captures(&ms, src, e)
        }
        src += 1
    }
    budgetsettle(L, &ms.budgetsteps)? // Upstream: an addition (plan 9.5)
    gm.budgetsteps = ms.budgetsteps
    return .Ok(0) // not found
}

/**
 * string.gmatch(s, pattern [, init]): an iterator over the pattern's matches in s from position init (1 by default),
 * each call giving the next match's captures.
 *
 * @return 1, the iterator.
 */
// Upstream: a lua_CFunction; its type is that function type's
gmatch :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    ls : usize = 0
    lp : usize = 0
    luaL_checklstring(L, 1, &ls)?
    luaL_checklstring(L, 2, &lp)?
    init := posrelatI(luaL_optinteger(L, 3, 1)?, ls) - 1
    lua_settop(L, 2)? // keep strings on closure to avoid being collected
    gm := cast[ptr[mut GMatchState]]((lua_newuserdatauv(L, size_of(GMatchState), 0)?).data)
    if init > ls {
        // start after string's end?
        init = ls + 1 // avoid overflows in 's + init'
    }
    // Upstream: prepstate(&gm->ms, ...); gmatch_aux prepares the state at each call here
    gm.src = cast[int](init)
    gm.p = 0
    gm.lastmatch = -1
    gm.budgetsteps = cast[int](LUAI_BUDGETSTEP) // Upstream: plan 9.5
    lua_pushcclosure(L, gmatch_aux, 3)?
    return .Ok(1)
}

/**
 * Adds the replacement string (argument 3) to b for the match from index s to e, with "%0"-"%9" replaced by the
 * captures and "%%" by '%'; raises "invalid use of '%' in replacement string" for any other '%'.
 */
add_s :: fn(ms : ptr[mut MatchState], b : ptr[mut luaL_Buffer], s : int, e : int) -> Result[void, Thrown] {
    l : usize = 0
    L :: msL(ms)
    news :: lua_tolstring(L, 3, &l)? or_else ""
    bytes :: string_bytes(news)
    // Upstream: the pointer news, moved along; an index here
    at : usize = 0
    loop {
        // Upstream: memchr(news, L_ESC, l)
        p := at
        end :: at + l
        loop {
            if p >= end || p >= bytes.count || bytes[p] == cast[u8](L_ESC) {
                break
            }
            p += 1
        }
        if p >= end || p >= bytes.count || at > p {
            break // Bounds: p < bytes.count and at <= p, which the search loop keeps
        }
        luaL_addlstring(b, bytes_string(bytes[at..<p]), p - at)?
        p += 1 // skip ESC
        c :: cstr_at(news, cast[int](p))
        if c == cast[i32](L_ESC) {
            // '%%'
            luaL_addchar(b, cast[u8](c))?
        }
        else if c == cast[i32]('0') {
            // '%0'
            luaL_addlstring(b, src_string(ms, s, e - s), cast[usize](e - s))?
        }
        else if c_isdigit(c) {
            // '%n'
            cap : int = 0
            resl :: get_onecapture(ms, c - cast[i32]('1'), s, e, &cap)?
            if resl == CAP_POSITION {
                luaL_addvalue(b)? // add position to accumulated result
            }
            else {
                luaL_addlstring(b, src_string(ms, cap, resl), cast[usize](resl))?
            }
        }
        else {
            luaL_error(L, "invalid use of '%c' in replacement string", cast[i32](L_ESC))?
        }
        l -= p + 1 - at
        at = p + 1
    }
    luaL_addlstring(b, bytes_string(bytes_from(bytes, at)), l)?
    return .Ok
}

/*
 ** Add the replacement value to the string buffer 'b'.
 ** Return true if the original string was changed. (Function calls and
 ** table indexing resulting in nil or false do not change the subject.)
 */
/**
 * Adds the replacement for the match from index s to e to b: the replacement string's (add_s), the function's result
 * called with the captures, or the table's value at the first capture. A nil or false result keeps the match's text.
 *
 * @param tr The replacement's type: LUA_TNUMBER, LUA_TSTRING, LUA_TFUNCTION or LUA_TTABLE.
 * @return 1 if the subject changed, 0 if not; raises "invalid replacement value (a <type>)" for a result that's
 *     neither a string, a number, nil nor false.
 */
add_value :: fn(ms : ptr[mut MatchState], b : ptr[mut luaL_Buffer], s : int, e : int, tr : i32) -> Result[i32, Thrown] {
    L :: msL(ms)
    // Upstream: a switch on tr
    if tr == LUA_TFUNCTION {
        // call the function
        lua_pushvalue(L, 3) // push the function
        n :: push_captures(ms, s, e)? // all captures as arguments
        lua_call(L, n, 1)? // call it
    }
    else if tr == LUA_TTABLE {
        // index the table
        push_onecapture(ms, 0, s, e)? // first capture is the index
        lua_gettable(L, 3)?
    }
    else {
        // LUA_TNUMBER or LUA_TSTRING
        add_s(ms, b, s, e)? // add value to the buffer
        return .Ok(1) // something changed
    }
    if lua_toboolean(L, -1) == 0 {
        // nil or false?
        lua_pop(L, 1)? // remove value
        luaL_addlstring(b, src_string(ms, s, e - s), cast[usize](e - s))? // keep original text
        return .Ok(0) // no changes
    }
    else if intrinsics.unlikely(lua_isstring(L, -1) == 0) {
        return luaL_error(L, "invalid replacement value (a %s)", luaL_typename(L, -1))
    }
    else {
        luaL_addvalue(b)? // add result to accumulator
        return .Ok(1) // something changed
    }
}

/**
 * string.gsub(s, pattern, repl [, n]): s with each of the first n (all by default) matches of pattern replaced by repl,
 * a string, a table or a function (add_value), and how many matches there were. Charges the budget (plan 9.5) what
 * the matcher does, GSUB_STEPS for each position tried and GSUB_MATCH_STEPS for each replacement, raising "budget
 * exceeded" once it's spent.
 *
 * @return 2: the result (s itself when nothing changed) and the count.
 */
// Upstream: a lua_CFunction; its type is that function type's
str_gsub :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    srcl : usize = 0
    lp : usize = 0
    src :: luaL_checklstring(L, 1, &srcl)? // subject
    p := luaL_checklstring(L, 2, &lp)? // pattern
    lastmatch : int = -1 // end of last match
    tr :: lua_type(L, 3) // replacement type
    // max replacements
    max_s :: luaL_optinteger(L, 4, cast[lua_Integer](srcl) + 1)?
    anchor :: cstr_at(p, 0) == cast[i32]('^')
    n : lua_Integer = 0 // replacement count
    changed : i32 = 0 // change flag
    b : luaL_Buffer = ---
    luaL_argexpected(
        L,
        tr == LUA_TNUMBER || tr == LUA_TSTRING || tr == LUA_TFUNCTION || tr == LUA_TTABLE,
        3,
        "string/function/table"
    )?
    luaL_buffinit(L, &b)
    if anchor {
        p = bytes_string(bytes_from(string_bytes(p), 1))
        lp -= 1 // skip anchor character
    }
    ms := prepstate(L, src, srcl, p, lp)
    // Upstream: the pointer src, moved along; an index here
    s : int = 0
    loop {
        if n >= max_s {
            break
        }
        reprepstate(&ms) // (re)prepare state for new match
        e :: match_(&ms, s, 0)?
        matchcharge(&ms, GSUB_STEPS)? // Upstream: plan 9.5, an addition
        if e != -1 && e != lastmatch {
            // match?
            n += 1
            matchcharge(&ms, GSUB_MATCH_STEPS)? // Upstream: plan 9.5, an addition
            changed = if add_value(&ms, &b, s, e, tr)? != 0 || changed != 0 { 1 } else { 0 }
            s = e
            lastmatch = e
        }
        else if s < ms.src_end {
            // otherwise, skip one character
            luaL_addchar(&b, cast[u8](src_at(&ms, s)))?
            s += 1
        }
        else {
            break // end of subject
        }
        if anchor {
            break
        }
    }
    budgetsettle(L, &ms.budgetsteps)? // Upstream: an addition (plan 9.5)
    if changed == 0 {
        // no changes?
        lua_pushvalue(L, 1) // return original string
    }
    else {
        // something changed
        luaL_addlstring(&b, src_string(&ms, s, ms.src_end - s), cast[usize](ms.src_end - s))?
        luaL_pushresult(&b)? // create and return new string
    }
    lua_pushinteger(L, n) // number of substitutions
    return .Ok(2)
}

/* }====================================================== */

/*
 ** {======================================================
 ** STRING FORMAT
 ** =======================================================
 */

/*
 ** Hexadecimal floating-point formatter
 */

/* Upstream: sizeof(LUA_NUMBER_FRMLEN)/sizeof(char), LUA_NUMBER_FRMLEN being "" */
SIZELENMOD :: 1

/*
 ** Number of bits that goes into the first digit. It can be any value
 ** between 1 and 4; the following definition tries to align the number
 ** to nibble boundaries by making what is left after that first digit a
 ** multiple of 4.
 */
L_NBFD :: (53 - 1) % 4 + 1 // Upstream: l_floatatt(MANT_DIG), 53 for a double

/*
 ** Add integer part of 'x' to buffer and return new 'x'
 */
/**
 * Appends x's integer part, 0 to 15, as one lowercase hexadecimal digit.
 *
 * @param x From 0 to below 16.
 * @return What's left of x past its integer part, from 0 to below 1.
 */
// Upstream: writes buff[n]; appends to text here
adddigit :: fn(text : ptr[mut text_buffer.TextBuffer], x : lua_Number) -> lua_Number {
    dd :: l_floor(x) // get integer part from 'x'
    d :: cast[i32](dd)
    text_buffer.append_byte(text, cast[u8](if d < 10 { d + cast[i32]('0') } else { d - 10 + cast[i32]('a') })) // add to buffer
    return x - dd // return what is left
}

/**
 * Writes x as C's "%a" does, in lowercase: "0x1.8p+0", with as many hexadecimal digits as x needs; infinities and NaN
 * as "%.15g" writes them, zero as "0x0p+0" or "-0x0p+0".
 *
 * @param buff Where the text goes, with no '\0' after it; MAX_ITEM bytes are plenty.
 * @return How many bytes were written.
 */
num2straux :: fn(buff : mut u8[], x : lua_Number) -> i32 {
    // if 'inf' or 'NaN', format it like '%g'
    if x != x || x == math.infinity_64() || x == -math.infinity_64() {
        return lua_number2str(buff, 15, x)
    }
    else if x == 0 {
        /*
         * can be -0...
         * create "0" or "-0" followed by exponent
         */
        n :: lua_number2str(buff, 15, x)
        text := text_buffer.make(buff)
        text.count = cast[usize](n)
        text_buffer.append(&text, "x0p+0")
        lua_assert(!text.truncated)
        return cast[i32](text.count)
    }
    else {
        m, e := math.fraction_and_exponent(x) // 'x' fraction and exponent
        text := text_buffer.make(buff) // Upstream: n, the character count, is text.count
        if m < 0 {
            // is number negative?
            text_buffer.append_byte(&text, cast[u8]('-')) // add sign
            m = -m // make it positive
        }
        text_buffer.append(&text, "0x") // add "0x"
        m = adddigit(&text, m * cast[lua_Number](1 << L_NBFD)) // add first digit
        e -= L_NBFD // this digit goes before the radix point
        if m > 0 {
            // more digits?
            text_buffer.append_byte(&text, lua_getlocaledecpoint()) // add radix point
            loop {
                // add as many digits as needed
                m = adddigit(&text, m * 16)
            }
            while m > 0
        }
        // add exponent, as "p%+d"
        text_buffer.append_byte(&text, cast[u8]('p'))
        if e >= 0 {
            text_buffer.append_byte(&text, cast[u8]('+'))
        }
        text_buffer.append_signed(&text, cast[i64](e))
        lua_assert(!text.truncated)
        return cast[i32](text.count)
    }
}

/**
 * Writes x as hexadecimal for format fmt (string.format's %a and %A, and %q of a float). In the default build, as
 * luaconf's lua_number2strx does with C99, through printf: lua_hexfloat_format, any flags, width and precision. In the
 * test build (`lua_tests`), as with ltests.h, upstream's own writer below (num2straux): fmt must then be "%a" or "%A",
 * with no flags, width or precision.
 *
 * @param buff Where the text goes, with no '\0' after it; sz (MAX_ITEM) bytes are plenty.
 * @param fmt The conversion, '%', flags, width, precision and the specifier, as checkformat passes them,
 *     '\0'-terminated if it's shorter than its bytes.
 * @return How many bytes were written; in the test build, raises "modifiers for format '%a'/'%A' not implemented" for
 *     any fmt but "%a" and "%A".
 */
lua_number2strx :: fn(
    L : ptr[mut lua_State],
    buff : mut u8[],
    sz : u32,
    fmt : string,
    x : lua_Number
) -> Result[i32, Thrown] {
    if !LUA_TESTS {
        /*
         * Upstream: luaconf.h's lua_number2strx, C99's printf over fmt, which ltests.h undefines so the test build
         * uses the writer below; lua_hexfloat_format stands for printf, as glibc writes it
         */
        return .Ok(lua_hexfloat_format(buff, fmt, x))
    }
    n :: num2straux(buff, x)
    if cstr_at(fmt, SIZELENMOD) == cast[i32]('A') {
        // Bounds: num2straux wrote n bytes of buff
        runtime.assert(cast[usize](n) <= buff.count, "a bound upstream's callers keep")
        for i in 0..<cast[usize](n) {
            buff[i] = c_toupper(buff[i])
        }
    }
    else if cstr_at(fmt, SIZELENMOD) != cast[i32]('a') {
        return luaL_error(L, "modifiers for format '%%a'/'%%A' not implemented")
    }
    return .Ok(n)
}

/*
 ** Maximum size for items formatted with '%f'. This size is produced
 ** by format('%.99f', -maxfloat), and is equal to 99 + 3 ('-', '.',
 ** and '\0') + number of decimal digits to represent maxfloat (which
 ** is maximum exponent + 1). (99+3+1, adding some extra, 110)
 */
MAX_ITEMF :: 110 + 308 // Upstream: l_floatatt(MAX_10_EXP), 308 for a double

/*
 ** All formats except '%f' do not need that large limit.  The other
 ** float formats use exponents, so that they fit in the 99 limit for
 ** significant digits; 's' for large strings and 'q' add items directly
 ** to the buffer; all integer formats also fit in the 99 limit.  The
 ** worst case are floats: they may need 99 significant digits, plus
 ** '0x', '-', '.', 'e+XXXX', and '\0'. Adding some extra, 120.
 */
MAX_ITEM :: 120

/* valid flags in a format specification */

/* valid flags for a, A, e, E, f, F, g, and G conversions */
L_FMTFLAGSF :: "-+#0 "

/* valid flags for o, x, and X conversions */
L_FMTFLAGSX :: "-#0"

/* valid flags for d and i conversions */
L_FMTFLAGSI :: "-+0 "

/* valid flags for u conversions */
L_FMTFLAGSU :: "-0"

/* valid flags for c, p, and s conversions */
L_FMTFLAGSC :: "-"

/*
 ** Maximum size of each format specification (such as "%-099.99d"):
 ** Initial '%', flags (up to 5), width (2), period, precision (2),
 ** length modifier (8), conversion specifier, and final '\0', plus some
 ** extra.
 */
MAX_FORMAT :: 32

/*
 * The port's own l_sprintf for the conversions str_format makes: C's printf over one checked conversion specification
 * (checkformat has passed it), written with Hemera's formatting where it matches printf (floats' digits) and by hand
 * where it doesn't (flags, widths, integers' precision).
 */

/** A conversion specification, as C's printf reads it: "%[flags][width][.precision][length]conversion". */
CFormat :: struct {
    /** '-': pad on the right. */
    left : bool,
    /** '+': a sign on numbers either way. */
    plus : bool,
    /** ' ': a space where a non-negative number's sign would go, unless plus. */
    space : bool,
    /** '#': the alternate form (0x, 0X, a leading 0, the point, g's trailing zeros). */
    alt : bool,
    /** '0': pad numbers with zeros after their sign and prefix, unless left (and for integers, a precision). */
    zero : bool,
    /** The least number of bytes written, 0 when none is given. */
    width : usize,
    /** The precision, -1 when none is given. */
    precision : i32,
    /** The conversion specifier, its last byte. */
    conversion : u8,
}

/**
 * Reads a conversion specification.
 *
 * @param form '%' then flags, width, precision, a length modifier and the specifier, '\0'-terminated if it's shorter
 *     than its bytes; width and precision have at most 2 digits each (checkformat).
 */
parse_cformat :: fn(form : string) -> CFormat {
    cf : CFormat
    cf.precision = -1
    at : int = 1 // skip '%'
    loop {
        c :: cstr_at(form, at)
        if c == cast[i32]('-') {
            cf.left = true
        }
        else if c == cast[i32]('+') {
            cf.plus = true
        }
        else if c == cast[i32](' ') {
            cf.space = true
        }
        else if c == cast[i32]('#') {
            cf.alt = true
        }
        else if c == cast[i32]('0') {
            cf.zero = true
        }
        else {
            break
        }
        at += 1
    }
    loop {
        cf.width = cf.width * 10 + cast[usize](cstr_at(form, at) - cast[i32]('0'))
        at += 1
    }
    while c_isdigit(cstr_at(form, at))
    if cstr_at(form, at) == cast[i32]('.') {
        at += 1
        cf.precision = 0
        loop {
            cf.precision = cf.precision * 10 + (cstr_at(form, at) - cast[i32]('0'))
            at += 1
        }
        while c_isdigit(cstr_at(form, at))
    }
    // skip a length modifier ("ll" for integers)
    loop {
        at += 1
    }
    while c_isalpha(cstr_at(form, at)) && cstr_at(form, at + 1) != 0
    cf.conversion = cast[u8](cstr_at(form, at))
    return cf
}

/**
 * Appends prefix, zeros '0's, then body, padded to cf's width: with spaces after it for '-', with more zeros after the
 * prefix when zeropad, and with spaces before it otherwise.
 */
pad_item :: fn(
    text : ptr[mut text_buffer.TextBuffer],
    cf : ptr[CFormat],
    prefix : string,
    zeros : usize,
    body : string,
    zeropad : bool
) {
    length :: prefix.count + zeros + body.count
    padding :: if cf.width > length { cf.width - length } else { 0 }
    if !cf.left && !zeropad {
        for k in 0..<padding {
            text_buffer.append_byte(text, cast[u8](' '))
        }
    }
    text_buffer.append(text, prefix)
    if zeropad && !cf.left {
        for k in 0..<padding {
            text_buffer.append_byte(text, cast[u8]('0'))
        }
    }
    for k in 0..<zeros {
        text_buffer.append_byte(text, cast[u8]('0'))
    }
    text_buffer.append(text, body)
    if cf.left {
        for k in 0..<padding {
            text_buffer.append_byte(text, cast[u8](' '))
        }
    }
}

/**
 * Writes integer n as printf does for form's d, i, u, o, x or X conversion (with "ll", as a long long).
 *
 * @param buff Where the text goes, with no '\0' after it; MAX_ITEM bytes are enough for any width and precision.
 * @return How many bytes were written.
 */
// Upstream: C's snprintf
l_sprintf_integer :: fn(buff : mut u8[], form : string, n : lua_Integer) -> i32 {
    cf := parse_cformat(form)
    conversion :: cf.conversion
    signed :: conversion == cast[u8]('d') || conversion == cast[u8]('i')
    negative :: signed && n < 0
    magnitude :: if negative { 0 - cast[u64](n) } else { cast[u64](n) }
    base : u64 = 10
    if conversion == cast[u8]('o') {
        base = 8
    }
    else if conversion == cast[u8]('x') || conversion == cast[u8]('X') {
        base = 16
    }
    digits_bytes : u8[24]
    digits := text_buffer.make(digits_bytes)
    if !(cf.precision == 0 && magnitude == 0) {
        // a precision of 0 writes no digits for 0
        text_buffer.append_unsigned(&digits, magnitude, base)
    }
    if conversion == cast[u8]('X') {
        for i in 0..<min(digits.count, digits_bytes.count) {
            digits_bytes[i] = c_toupper(digits_bytes[i])
        }
    }
    ndigits :: digits.count
    zeros : usize = 0
    if cf.precision > 0 && cast[usize](cf.precision) > ndigits {
        zeros = cast[usize](cf.precision) - ndigits
    }
    prefix := ""
    if negative {
        prefix = "-"
    }
    else if signed && cf.plus {
        prefix = "+"
    }
    else if signed && cf.space {
        prefix = " "
    }
    else if cf.alt && conversion == cast[u8]('o') {
        if zeros == 0 && (ndigits == 0 || digits_bytes[0] != cast[u8]('0')) {
            zeros = 1 // the alternate form starts with a 0
        }
    }
    else if cf.alt && magnitude != 0 && conversion == cast[u8]('x') {
        prefix = "0x"
    }
    else if cf.alt && magnitude != 0 && conversion == cast[u8]('X') {
        prefix = "0X"
    }
    text := text_buffer.make(buff)
    pad_item(&text, &cf, prefix, zeros, text_buffer.as_string(&digits), cf.zero && cf.precision < 0)
    lua_assert(!text.truncated)
    return cast[i32](text.count)
}

/**
 * Writes float n as printf does for form's e, E, f, g or G conversion: the digits as Hemera's %{...} writes them (as
 * printf does, plan.md 2.7), the sign, flags and width by hand. Infinities are "inf", NaN "nan" ("INF", "NAN" for E
 * and G), padded with spaces even with '0'.
 *
 * @param buff Where the text goes, with no '\0' after it; MAX_ITEMF bytes are enough for any width and precision.
 * @return How many bytes were written.
 */
// Upstream: C's snprintf; C libraries differ for NaN (MSVC's -nan(ind), glibc's -nan): a negative NaN is "-nan" here
l_sprintf_float :: fn(buff : mut u8[], form : string, n : lua_Number) -> i32 {
    cf := parse_cformat(form)
    negative :: math.sign_bit(n)
    magnitude :: if negative { -n } else { n }
    // Hemera's format for the digits: "%{[#].<precision>[kind]}"
    spec_bytes : u8[16]
    spec := text_buffer.make(spec_bytes)
    text_buffer.append(&spec, "%{")
    if cf.alt {
        text_buffer.append(&spec, "#")
    }
    text_buffer.append(&spec, ".")
    text_buffer.append_signed(&spec, cast[i64](if cf.precision < 0 { 6 } else { cf.precision }))
    if cf.conversion != cast[u8]('f') {
        text_buffer.append_byte(&spec, cf.conversion)
    }
    text_buffer.append(&spec, "}")
    body_bytes : u8[MAX_ITEMF]
    body := text_buffer.make(body_bytes)
    text_buffer.append_format(&body, text_buffer.as_string(&spec), magnitude)
    prefix := ""
    if negative {
        prefix = "-"
    }
    else if cf.plus {
        prefix = "+"
    }
    else if cf.space {
        prefix = " "
    }
    finite :: magnitude == magnitude && magnitude != math.infinity_64()
    text := text_buffer.make(buff)
    pad_item(&text, &cf, prefix, 0, text_buffer.as_string(&body), cf.zero && finite)
    lua_assert(!text.truncated && !body.truncated)
    return cast[i32](text.count)
}

/** Hexadecimal digit d, 0 to 15, as its byte: '0' to '9', then 'a' to 'f', or 'A' to 'F' when upper. */
hexdigit :: fn(d : i32, upper : bool) -> u8 {
    if d < 10 {
        return cast[u8](d + cast[i32]('0'))
    }
    base :: if upper { cast[i32]('A') } else { cast[i32]('a') }
    return cast[u8](d - 10 + base)
}

/**
 * Writes float x as glibc's printf does for form's a or A conversion (C99's %a): "0x1.8p+0", a leading hexadecimal
 * digit, 1 for a normal number and 0 for zero or a subnormal (whose exponent is then -1022, zero's +0); with no
 * precision as many fraction digits as x needs, with one the fraction rounded to that many digits to nearest, ties to
 * even, a carry going into the leading digit ("%.0a" of 1.5 is "0x2p+0"). '#' always writes the point; '+' and ' '
 * the sign of a non-negative number; '0' pads with zeros after the "0x", '-' with spaces after; infinities are "inf",
 * NaN "nan" (a negative one "-nan"), padded with spaces even with '0'. A gives the same in uppercase.
 *
 * @param buff Where the text goes, with no '\0' after it; MAX_ITEM bytes are enough for any width and precision
 *     checkformat allows (2 digits each).
 * @param form '%' then flags, width, precision and the specifier, '\0'-terminated if it's shorter than its bytes.
 * @return How many bytes were written.
 */
// Upstream: C's snprintf (luaconf's lua_number2strx); glibc's output is the expectation, since the UCRT's has none
lua_hexfloat_format :: fn(buff : mut u8[], form : string, x : lua_Number) -> i32 {
    cf := parse_cformat(form)
    upper :: cf.conversion == cast[u8]('A')
    bits :: bit_cast[u64](x)
    negative :: (bits >> 63) != 0
    expbits :: cast[i32]((bits >> 52) & 0x7FF)
    frac :: bits & ((cast[u64](1) << 52) - 1)
    sign := ""
    if negative {
        sign = "-"
    }
    else if cf.plus {
        sign = "+"
    }
    else if cf.space {
        sign = " "
    }
    text := text_buffer.make(buff)
    if expbits == 0x7FF {
        // an infinity or NaN
        body := if frac != 0 { "nan" } else { "inf" }
        if upper {
            body = if frac != 0 { "NAN" } else { "INF" }
        }
        pad_item(&text, &cf, sign, 0, body, false)
        lua_assert(!text.truncated)
        return cast[i32](text.count)
    }
    leading : u64 = 1
    exponent : i32 = expbits - 1023
    if expbits == 0 {
        // zero or a subnormal
        leading = 0
        exponent = if frac == 0 { 0 } else { -1022 }
    }
    // the fraction's 13 hexadecimal digits, as many as are written, and the zeros past them
    digits : u64 = frac
    ndigits : u32 = 13
    zeros : usize = 0
    if cf.precision < 0 {
        loop {
            if ndigits == 0 || (digits & 0xF) != 0 {
                break
            }
            digits = digits >> 4
            ndigits -= 1
        }
    }
    else if cf.precision >= 13 {
        zeros = cast[usize](cf.precision - 13)
    }
    else {
        ndigits = cast[u32](cf.precision)
        drop :: 52 - 4 * ndigits // the bits rounded off
        digits = frac >> drop
        rest :: frac & ((cast[u64](1) << drop) - 1)
        half :: cast[u64](1) << (drop - 1)
        odd :: if ndigits == 0 { (leading & 1) != 0 } else { (digits & 1) != 0 }
        if rest > half || (rest == half && odd) {
            digits += 1
            if digits == cast[u64](1) << (4 * ndigits) {
                // the carry goes into the leading digit
                digits = 0
                leading += 1
            }
        }
    }
    body_bytes : u8[MAX_ITEM]
    body := text_buffer.make(body_bytes)
    text_buffer.append_byte(&body, hexdigit(cast[i32](leading & 0xF), upper))
    if ndigits > 0 || zeros > 0 || cf.alt {
        text_buffer.append_byte(&body, lua_getlocaledecpoint())
    }
    for i in 0..<ndigits {
        shift :: 4 * (ndigits - 1 - i)
        text_buffer.append_byte(&body, hexdigit(cast[i32]((digits >> shift) & 0xF), upper))
    }
    for k in 0..<zeros {
        text_buffer.append_byte(&body, cast[u8]('0'))
    }
    text_buffer.append_byte(&body, if upper { cast[u8]('P') } else { cast[u8]('p') })
    text_buffer.append_byte(&body, if exponent < 0 { cast[u8]('-') } else { cast[u8]('+') })
    text_buffer.append_signed(&body, cast[i64](if exponent < 0 { -exponent } else { exponent }))
    prefix_bytes : u8[4]
    prefix := text_buffer.make(prefix_bytes)
    text_buffer.append(&prefix, sign)
    text_buffer.append(&prefix, if upper { "0X" } else { "0x" })
    pad_item(&text, &cf, text_buffer.as_string(&prefix), 0, text_buffer.as_string(&body), cf.zero)
    lua_assert(!text.truncated && !body.truncated)
    return cast[i32](text.count)
}

/**
 * Writes s as printf does for form's s conversion (or c, with s its one byte): at most precision bytes of it, padded to
 * the width with spaces, on the right for '-'.
 *
 * @param s The text, all of it written (up to the precision), '\0's included: a %c of 0 gives one byte 0, which C's
 *     snprintf writes too; a %s text never has one (str_format raises "string contains zeros" first).
 * @return How many bytes were written.
 */
// Upstream: C's snprintf
l_sprintf_string :: fn(buff : mut u8[], form : string, s : string) -> i32 {
    cf := parse_cformat(form)
    body := s
    bytes :: string_bytes(s)
    if cf.precision >= 0 {
        keep :: cast[usize](cf.precision)
        if keep < bytes.count {
            body = bytes_string(bytes[..<keep])
        }
    }
    text := text_buffer.make(buff)
    pad_item(&text, &cf, "", 0, body, false)
    lua_assert(!text.truncated)
    return cast[i32](text.count)
}

/**
 * Adds s, len bytes, to b as a Lua string literal: in double quotes, with '"', '\\' and newline escaped by a '\\', and
 * other control characters as decimal escapes ("\9", or "\009" before a digit).
 */
addquoted :: fn(b : ptr[mut luaL_Buffer], s : string, len : usize) -> Result[void, Thrown] {
    luaL_addchar(b, cast[u8]('"'))?
    // Upstream: the pointer s, moved along; an index here
    for i in 0..<len {
        c :: cstr_at(s, cast[int](i))
        if c == cast[i32]('"') || c == cast[i32]('\\') || c == cast[i32]('\n') {
            luaL_addchar(b, cast[u8]('\\'))?
            luaL_addchar(b, cast[u8](c))?
        }
        else if c_iscntrl(c) {
            buff_bytes : u8[10]
            buff := text_buffer.make(buff_bytes)
            text_buffer.append_byte(&buff, cast[u8]('\\'))
            if !c_isdigit(cstr_at(s, cast[int](i) + 1)) {
                text_buffer.append_signed(&buff, cast[i64](c)) // "\\%d"
            }
            else {
                text_buffer.append_signed(&buff, cast[i64](c), 10, 3) // "\\%03d"
            }
            luaL_addstring(b, text_buffer.as_string(&buff))?
        }
        else {
            luaL_addchar(b, cast[u8](c))?
        }
    }
    luaL_addchar(b, cast[u8]('"'))?
    return .Ok
}

/*
 ** Serialize a floating-point number in such a way that it can be
 ** scanned back by Lua. Use hexadecimal format for "common" numbers
 ** (to preserve precision); inf, -inf, and NaN are handled separately.
 ** (NaN cannot be expressed as a numeral, so we write '(0/0)' for it.)
 */
/**
 * Writes float n so Lua reads it back as the same value: hexadecimal ("0x1.8p+0"), or "1e9999", "-1e9999", "(0/0)".
 *
 * @param buff Where the text goes, with no '\0' after it; MAX_ITEM bytes.
 * @return How many bytes were written.
 */
quotefloat :: fn(L : ptr[mut lua_State], buff : mut u8[], n : lua_Number) -> Result[i32, Thrown] {
    s := "" // for the fixed representations
    if n == math.infinity_64() {
        // inf?
        s = "1e9999"
    }
    else if n == -math.infinity_64() {
        // -inf?
        s = "-1e9999"
    }
    else if n != n {
        // NaN?
        s = "(0/0)"
    }
    else {
        // format number as hexadecimal
        nb :: lua_number2strx(L, buff, MAX_ITEM, "%a", n)?
        /*
         * ensures that 'buff' string uses a dot as the radix character
         * Upstream: no C locale, so the point is always '.' already (lua_getlocaledecpoint)
         */
        return .Ok(nb)
    }
    // for the fixed representations
    text := text_buffer.make(buff)
    text_buffer.append(&text, s)
    return .Ok(cast[i32](text.count))
}

/**
 * Adds argument arg to b as a literal Lua reads back as the same value (string.format's %q): a quoted string, an
 * integer (math.mininteger in hexadecimal), a float as quotefloat writes it, nil, true or false. Raises "value has no
 * literal form" for any other type.
 */
addliteral :: fn(L : ptr[mut lua_State], b : ptr[mut luaL_Buffer], arg : i32) -> Result[void, Thrown] {
    t :: lua_type(L, arg)
    // Upstream: a switch on lua_type
    if t == LUA_TSTRING {
        len : usize = 0
        s :: lua_tolstring(L, arg, &len)? or_else ""
        luai_budgetcharge(L, cast[u64](len) * QUOTE_STEPS)? // Upstream: plan 9.5, steps for each byte quoted
        addquoted(b, s, len)?
    }
    else if t == LUA_TNUMBER {
        buff :: luaL_prepbuffsize(b, MAX_ITEM)?
        nb : i32 = 0
        if lua_isinteger(L, arg) == 0 {
            // float?
            nb = quotefloat(L, buff, lua_tonumber(L, arg))?
        }
        else {
            // integers
            n :: lua_tointeger(L, arg)
            text := text_buffer.make(buff)
            if n == LUA_MININTEGER {
                // corner case?
                text_buffer.append(&text, "0x") // use hex
                text_buffer.append_unsigned(&text, cast[u64](n), 16)
            }
            else {
                text_buffer.append_signed(&text, n) // else use default format
            }
            nb = cast[i32](text.count)
        }
        luaL_addsize(b, cast[usize](nb))
    }
    else if t == LUA_TNIL || t == LUA_TBOOLEAN {
        len : usize = 0
        luaL_tolstring(L, arg, &len)?
        luaL_addvalue(b)?
    }
    else {
        luaL_argerror(L, arg, "value has no literal form")?
    }
    return .Ok
}

/**
 * The index past at most 2 digits starting at index at of s.
 */
// Upstream: takes and gives pointers; indexes here
get2digits :: fn(s : string, at : int) -> int {
    i := at
    if c_isdigit(cstr_at(s, i)) {
        i += 1
        if c_isdigit(cstr_at(s, i)) {
            i += 1 // (2 digits at most)
        }
    }
    return i
}

/*
 ** Check whether a conversion specification is valid. When called,
 ** first character in 'form' must be '%' and last character must
 ** be a valid conversion specifier. 'flags' are the accepted flags;
 ** 'precision' signals whether to accept a precision.
 */
/**
 * Raises "invalid conversion specification: '<form>'" unless form is '%', flags from flags, a width of at most 2 digits
 * not starting with '0', when precision is 1 a '.' and at most 2 digits, then a letter.
 *
 * @param form '\0'-terminated if it's shorter than its bytes.
 */
checkformat :: fn(L : ptr[mut lua_State], form : string, flags : string, precision : i32) -> Result[void, Thrown] {
    spec : int = 1 // skip '%'
    spec += cast[int](c_strspn(form, cast[usize](spec), flags)) // skip flags
    if cstr_at(form, spec) != cast[i32]('0') {
        // a width cannot start with '0'
        spec = get2digits(form, spec) // skip width
        if cstr_at(form, spec) == cast[i32]('.') && precision != 0 {
            spec += 1
            spec = get2digits(form, spec) // skip precision
        }
    }
    if !c_isalpha(cstr_at(form, spec)) {
        // did not go to the end?
        luaL_error(L, "invalid conversion specification: '%s'", form)?
    }
    return .Ok
}

/*
 ** Get a conversion specification and copy it to 'form'.
 ** Return the address of its last character.
 */
/**
 * Copies the conversion specification at index at of strfrmt (just past its '%') into form, as '%' and the
 * specification, '\0'-terminated. Raises "invalid format (too long)" when it doesn't fit.
 *
 * @return The index of its last byte, the specifier, in strfrmt (strfrmt's count for a '%' at its end).
 */
// Upstream: takes and gives pointers into the format; indexes here
getformat :: fn(
    L : ptr[mut lua_State],
    strfrmt : string,
    at : usize,
    form : ptr[mut u8[MAX_FORMAT]]
) -> Result[usize, Thrown] {
    // spans flags, width, and precision ('0' is included as a flag)
    len := c_strspn(strfrmt, at, "-+#0 123456789.") // L_FMTFLAGSF "123456789."
    len += 1 // adds following character (should be the specifier)
    // still needs space for '%', '\0', plus a length modifier
    if len >= MAX_FORMAT - 10 {
        luaL_error(L, "invalid format (too long)")?
        return .Ok(0) // never reached (luaL_error always raises), but it shows the prover len's bound below
    }
    form[0] = cast[u8]('%')
    for i in 0..<len {
        form[i + 1] = cast[u8](cstr_at(strfrmt, cast[int](at + i)))
    }
    form[len + 1] = 0
    return .Ok(at + len - 1)
}

/*
 ** add length modifier into formats
 */
/** Puts lenmod before form's last byte, the specifier, keeping form '\0'-terminated. */
addlenmod :: fn(form : ptr[mut u8[MAX_FORMAT]], lenmod : string) {
    l :: cstr_len(bytes_string(form^[..]))
    lm :: lenmod.count
    // Bounds: getformat leaves room for a length modifier
    if l < 1 || l >= MAX_FORMAT || lm >= MAX_FORMAT - l {
        abort_state("a format specification past its buffer")
    }
    spec :: form[l - 1]
    // Upstream: strcpy(form + l - 1, lenmod), then the specifier and '\0' after it
    mod :: string_bytes(lenmod)
    for i in 0..<mod.count {
        at :: l - 1 + i
        if at < MAX_FORMAT {
            form[at] = mod[i]
        }
    }
    end :: l + lm
    if end >= 1 && end < MAX_FORMAT {
        form[end - 1] = spec
        form[end] = 0
    }
}

/**
 * string.format(fmt, ...): fmt with each conversion replaced by the next argument formatted as C's printf would,
 * plus %q (a Lua literal) and %s of any value (through __tostring). Raises upstream's errors for bad conversions,
 * missing arguments, and arguments of the wrong type, and "budget exceeded" when the state's budget hasn't the steps
 * for the format's bytes (LIBCOPY_STEPS each), its conversions (FORMAT_ITEM_STEPS) and %q's bytes (QUOTE_STEPS).
 */
// Upstream: a lua_CFunction; its type is that function type's
str_format :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    top :: lua_gettop(L)
    arg : i32 = 1
    sfl : usize = 0
    strfrmt :: luaL_checklstring(L, arg, &sfl)?
    // Upstream: plan 9.5, a step for each byte of the format, copied or read one at a time
    luai_budgetcharge(L, cast[u64](sfl) * LIBCOPY_STEPS)?
    steps : int = cast[int](LUAI_BUDGETSTEP) // Upstream: plan 9.5, steps left before a budget check
    // Upstream: the pointer strfrmt, moved along to strfrmt_end; an index from 0 to sfl here
    at : usize = 0
    flags := ""
    b : luaL_Buffer = ---
    luaL_buffinit(L, &b)
    loop {
        if cstr_at(strfrmt, cast[int](at)) != cast[i32](L_ESC) {
            luaL_addchar(&b, cast[u8](cstr_at(strfrmt, cast[int](at))))?
            at += 1
        }
        else if cstr_at(strfrmt, cast[int](at + 1)) == cast[i32](L_ESC) {
            at += 1
            luaL_addchar(&b, cast[u8](L_ESC))? // %%
            at += 1
        }
        else {
            // format item
            budgetcharge(L, &steps, FORMAT_ITEM_STEPS)? // Upstream: plan 9.5, steps for each item
            at += 1
            form : u8[MAX_FORMAT] // to store the format ('%...')
            maxitem : u32 = MAX_ITEM // maximum length for the result
            buff := luaL_prepbuffsize(&b, cast[usize](maxitem))? // to put result
            nb : i32 = 0 // number of bytes in result
            arg += 1
            if arg > top {
                return luaL_argerror(L, arg, "no value")
            }
            at = getformat(L, strfrmt, at, &form)?
            conversion :: cast[char](cstr_at(strfrmt, cast[int](at)))
            at += 1
            switch conversion {
                case 'c':
                    checkformat(L, cstr_string(form), L_FMTFLAGSC, 0)?
                    c : u8[1]
                    c[0] = cast[u8](cast[i32](luaL_checkinteger(L, arg)?) & 0xFF)
                    nb = l_sprintf_string(buff, cstr_string(form), bytes_string(c))
                case 'd', 'i', 'u', 'o', 'x', 'X':
                    // Upstream: the flags set in each case, then goto intcase
                    if conversion == 'd' || conversion == 'i' {
                        flags = L_FMTFLAGSI
                    }
                    else if conversion == 'u' {
                        flags = L_FMTFLAGSU
                    }
                    else {
                        flags = L_FMTFLAGSX
                    }
                    n :: luaL_checkinteger(L, arg)?
                    checkformat(L, cstr_string(form), flags, 1)?
                    addlenmod(&form, "ll") // LUA_INTEGER_FRMLEN
                    nb = l_sprintf_integer(buff, cstr_string(form), n)
                case 'a', 'A':
                    checkformat(L, cstr_string(form), L_FMTFLAGSF, 1)?
                    addlenmod(&form, "") // LUA_NUMBER_FRMLEN
                    nb = lua_number2strx(L, buff, maxitem, cstr_string(form), luaL_checknumber(L, arg)?)?
                case 'f', 'e', 'E', 'g', 'G':
                    if conversion == 'f' {
                        maxitem = MAX_ITEMF // extra space for '%f'
                        buff = luaL_prepbuffsize(&b, cast[usize](maxitem))?
                    }
                    n :: luaL_checknumber(L, arg)?
                    checkformat(L, cstr_string(form), L_FMTFLAGSF, 1)?
                    addlenmod(&form, "") // LUA_NUMBER_FRMLEN
                    floatcharge(L, cstr_string(form), conversion, n)? // Upstream: plan 9.5, an addition
                    nb = l_sprintf_float(buff, cstr_string(form), n)
                case 'p':
                    p :: lua_topointer(L, arg)
                    checkformat(L, cstr_string(form), L_FMTFLAGSC, 0)?
                    if p == null {
                        // avoid calling 'printf' with argument NULL
                        nb = l_sprintf_string(buff, cstr_string(form), "(null)") // format it as a string
                    }
                    else {
                        // Upstream: C's "%p", which each C library writes its own way; lua_pointer2str's, as tostring
                        pbuff : u8[LUA_N2SBUFFSZ]
                        len :: lua_pointer2str(pbuff, p)
                        nb = l_sprintf_string(buff, cstr_string(form), buffstring(pbuff, len))
                    }
                case 'q':
                    if form[2] != 0 {
                        // modifiers?
                        return luaL_error(L, "specifier '%%q' cannot have modifiers")
                    }
                    addliteral(L, &b, arg)?
                case 's':
                    l : usize = 0
                    s :: luaL_tolstring(L, arg, &l)?
                    if form[2] == 0 {
                        // no modifiers?
                        luaL_addvalue(&b)? // keep entire string
                    }
                    else {
                        luaL_argcheck(L, l == cstr_len(s), arg, "string contains zeros")?
                        checkformat(L, cstr_string(form), L_FMTFLAGSC, 1)?
                        if cstr_chr(cstr_string(form), cast[u8]('.')) == -1 && l >= 100 {
                            // no precision and string is too long to be formatted
                            luaL_addvalue(&b)? // keep entire string
                        }
                        else {
                            // format the string into 'buff'
                            nb = l_sprintf_string(buff, cstr_string(form), s)
                            lua_pop(L, 1)? // remove result from 'luaL_tolstring'
                        }
                    }
                case _:
                    // also treat cases 'pnLlh'
                    return luaL_error(L, "invalid conversion '%s' to 'format'", cstr_string(form))
            }
            lua_assert(cast[u32](nb) < maxitem)
            luaL_addsize(&b, cast[usize](nb))
        }
    }
    while at < sfl
    budgetsettle(L, &steps)? // Upstream: an addition (plan 9.5)
    luaL_pushresult(&b)?
    return .Ok(1)
}

/* }====================================================== */

/*
 ** {======================================================
 ** PACK/UNPACK
 ** =======================================================
 */

/* value used for padding */
LUAL_PACKPADBYTE : u8 : 0x00

/* maximum size for the binary representation of an integer */
MAXINTSIZE :: 16

/* number of bits in a character */
NB :: 8 // Upstream: CHAR_BIT

/* mask for one character (NB 1's) */
MC :: (1 << NB) - 1

/* size of a lua_Integer */
SZINT :: 8 // Upstream: (int)sizeof(lua_Integer)

/*
 * dummy union to get native endianness
 * Upstream: nativeendian.little, read from a union; every target Hemera builds for (x86-64, AArch64, RISC-V) is
 * little endian
 */
nativeendian_little : i32 : 1

/*
 * Upstream: LUAI_MAXALIGN's offsetof(struct cD, u) in getoption, the alignment of the strictest of lua_Number, double,
 * void *, lua_Integer and long: 8 on every target Hemera builds for
 */
NATIVE_MAXALIGN : usize : 8

/**
 * C's sizeof(long) on the target, the size of pack's 'l' and 'L': 4 on Windows (LLP64), 8 on Linux, macOS and
 * freestanding targets (LP64), as C Lua on each. Hemera has no C long, so it's chosen by OS.
 */
SIZEOF_LONG : usize : #run (if OS == .Windows { 4 } else { 8 })

/*
 ** Read an integer numeral from string 'fmt' or return 'df' if
 ** there is no numeral
 */
/** C's isdigit, for a format's byte: '0' to '9'. */
// Upstream: gives an int; a bool here
digit :: fn(c : i32) -> bool {
    return cast[i32]('0') <= c && c <= cast[i32]('9')
}

/**
 * Reads the decimal numeral at index at^ of fmt, moving at^ past it; it stops before a digit that could take it past
 * MAX_SIZE.
 *
 * @return Its value, or df when there's no digit there.
 */
// Upstream: takes a pointer to the format's pointer; the format and a pointer to the index here
getnum :: fn(fmt : string, at : ptr[mut usize], df : usize) -> usize {
    if !digit(cstr_at(fmt, cast[int](at^))) {
        // no number?
        return df // return default value
    }
    else {
        a : usize = 0
        loop #at_least_once {
            a = a * 10 + cast[usize](cstr_at(fmt, cast[int](at^)) - cast[i32]('0'))
            at^ += 1
        }
        while digit(cstr_at(fmt, cast[int](at^))) && a <= (MAX_SIZE - 9) / 10
        return a
    }
}

/*
 ** Read an integer numeral and raises an error if it is larger
 ** than the maximum size of integers.
 */
/**
 * getnum, then raises "integral size (<n>) out of limits [1,16]" unless the size is 1 to MAXINTSIZE.
 */
getnumlimit :: fn(h : ptr[mut Header], fmt : string, at : ptr[mut usize], df : usize) -> Result[u32, Thrown] {
    sz :: getnum(fmt, at, df)
    if intrinsics.unlikely(sz == 0 || sz > MAXINTSIZE) {
        /*
         * Upstream: (sz - 1u) >= MAXINTSIZE, the same test without the wraparound
         * Upstream: sz, a size_t, passed for %d, which reads an int: its low 32 bits, as here
         */
        luaL_error(
            bit_cast[ptr[mut lua_State]](h.L),
            "integral size (%d) out of limits [1,%d]",
            cast[i64](sz),
            MAXINTSIZE
        )?
    }
    return .Ok(cast[u32](sz))
}

/*
 ** Initialize Header
 */
/** h for thread L: native endianness, no alignment. */
initheader :: fn(L : ptr[mut lua_State], h : ptr[mut Header]) {
    h.L = cast[ptr[mut lua_State]](onheap(L))
    h.islittle = nativeendian_little
    h.maxalign = 1
}

/*
 ** Read and classify next option. 'size' is filled with option's size.
 */
/**
 * Reads the option at index at^ of fmt (and its numeral), moving at^ past it; an endianness or alignment option sets
 * h. Raises "invalid format option '<c>'", "missing size for format option 'c'", or getnumlimit's error.
 *
 * @param size Set to the option's size in bytes, 0 for those with none.
 */
getoption :: fn(
    h : ptr[mut Header],
    fmt : string,
    at : ptr[mut usize],
    size : ptr[mut usize]
) -> Result[KOption, Thrown] {
    opt :: cstr_at(fmt, cast[int](at^))
    at^ += 1
    size^ = 0 // default
    c :: cast[char](opt)
    switch c {
        case 'b':
            size^ = 1 // Upstream: sizeof(char)
            return .Ok(.Kint)
        case 'B':
            size^ = 1
            return .Ok(.Kuint)
        case 'h':
            size^ = 2 // Upstream: sizeof(short)
            return .Ok(.Kint)
        case 'H':
            size^ = 2
            return .Ok(.Kuint)
        case 'l':
            size^ = SIZEOF_LONG // Upstream: sizeof(long)
            return .Ok(.Kint)
        case 'L':
            size^ = SIZEOF_LONG
            return .Ok(.Kuint)
        case 'j':
            size^ = size_of(lua_Integer)
            return .Ok(.Kint)
        case 'J':
            size^ = size_of(lua_Integer)
            return .Ok(.Kuint)
        case 'T':
            size^ = size_of(usize)
            return .Ok(.Kuint)
        case 'f':
            size^ = size_of(f32)
            return .Ok(.Kfloat)
        case 'n':
            size^ = size_of(lua_Number)
            return .Ok(.Knumber)
        case 'd':
            size^ = size_of(f64)
            return .Ok(.Kdouble)
        case 'i':
            size^ = cast[usize](getnumlimit(h, fmt, at, size_of(i32))?)
            return .Ok(.Kint)
        case 'I':
            size^ = cast[usize](getnumlimit(h, fmt, at, size_of(i32))?)
            return .Ok(.Kuint)
        case 's':
            size^ = cast[usize](getnumlimit(h, fmt, at, size_of(usize))?)
            return .Ok(.Kstring)
        case 'c':
            size^ = getnum(fmt, at, MAX_SIZET)
            if intrinsics.unlikely(size^ == MAX_SIZET) {
                luaL_error(bit_cast[ptr[mut lua_State]](h.L), "missing size for format option 'c'")?
            }
            return .Ok(.Kchar)
        case 'z': return .Ok(.Kzstr)
        case 'x':
            size^ = 1
            return .Ok(.Kpadding)
        case 'X': return .Ok(.Kpaddalign)
        case ' ': {}
        case '<': h.islittle = 1
        case '>': h.islittle = 0
        case '=': h.islittle = nativeendian_little
        case '!':
            maxalign :: NATIVE_MAXALIGN
            h.maxalign = getnumlimit(h, fmt, at, maxalign)?
        case _: luaL_error(bit_cast[ptr[mut lua_State]](h.L), "invalid format option '%c'", opt)?
    }
    return .Ok(.Knop)
}

/*
 ** Read, classify, and fill other details about the next option.
 ** 'psize' is filled with option's size, 'notoalign' with its
 ** alignment requirements.
 ** Local variable 'size' gets the size to be aligned. (Kpadal option
 ** always gets its full alignment, other options are limited by
 ** the maximum alignment ('maxalign'). Kchar option needs no alignment
 ** despite its size.
 */
/**
 * getoption, then the padding the option needs before it at offset totalsize. Raises "invalid next option for option
 * 'X'" and "format asks for alignment not power of 2" (argument 1's errors) besides getoption's.
 *
 * @param psize Set to the option's size in bytes.
 * @param ntoalign Set to the padding bytes before it.
 */
getdetails :: fn(
    h : ptr[mut Header],
    totalsize : usize,
    fmt : string,
    at : ptr[mut usize],
    psize : ptr[mut usize],
    ntoalign : ptr[mut u32]
) -> Result[KOption, Thrown] {
    L :: bit_cast[ptr[mut lua_State]](h.L)
    opt :: getoption(h, fmt, at, psize)?
    align := psize^ // usually, alignment follows size
    if opt == .Kpaddalign {
        // 'X' gets alignment from following option
        if cstr_at(fmt, cast[int](at^)) == 0 || getoption(h, fmt, at, &align)? == .Kchar || align == 0 {
            luaL_argerror(L, 1, "invalid next option for option 'X'")?
        }
    }
    if align <= 1 || opt == .Kchar {
        // need no alignment?
        ntoalign^ = 0
    }
    else {
        if align > cast[usize](h.maxalign) {
            // enforce maximum alignment
            align = cast[usize](h.maxalign)
        }
        if intrinsics.unlikely((align & (align - 1)) != 0) {
            // not a power of 2?
            ntoalign^ = 0 // to avoid warnings
            luaL_argerror(L, 1, "format asks for alignment not power of 2")?
        }
        else {
            // 'szmoda' = totalsize % align
            szmoda :: cast[u32](totalsize & (align - 1))
            ntoalign^ = cast[u32]((cast[u32](align) - szmoda) & cast[u32](align - 1))
        }
    }
    return .Ok(opt)
}

/*
 ** Pack integer 'n' with 'size' bytes and 'islittle' endianness.
 ** The final 'if' handles the case when 'size' is larger than
 ** the size of a Lua integer, correcting the extra sign-extension
 ** bytes if necessary (by default they would be zeros).
 */
/** Adds n to b as size bytes (1 to MAXINTSIZE), little endian when islittle, sign-extended past 8 bytes when neg. */
packint :: fn(
    b : ptr[mut luaL_Buffer],
    n_in : lua_Unsigned,
    islittle : i32,
    size : u32,
    neg : i32
) -> Result[void, Thrown] {
    n := n_in
    buff :: luaL_prepbuffsize(b, cast[usize](size))?
    // Bounds: luaL_prepbuffsize gives at least size bytes
    if buff.count < cast[usize](size) || size == 0 {
        abort_state("a buffer smaller than asked for")
    }
    buff[if islittle != 0 { 0 } else { cast[usize](size) - 1 }] = cast[u8](n & MC) // first byte
    for i in 1..<cast[usize](size) {
        n = n >> NB
        buff[if islittle != 0 { i } else { cast[usize](size) - 1 - i }] = cast[u8](n & MC)
    }
    if neg != 0 && cast[usize](size) > SZINT {
        // negative number need sign extension?
        for i in SZINT..<cast[usize](size) {
            // correct extra bytes
            buff[if islittle != 0 { i } else { cast[usize](size) - 1 - i }] = cast[u8](MC)
        }
    }
    luaL_addsize(b, cast[usize](size)) // add result to buffer
    return .Ok
}

/*
 ** Copy 'size' bytes from 'src' to 'dest', correcting endianness if
 ** given 'islittle' is different from native endianness.
 */
/** Copies size bytes of src (in native order) to dest, reversed when islittle isn't the native order. */
// Upstream: src is a char pointer; its bytes here
copywithendian :: fn(dest : mut u8[], src : u8[], size : u32, islittle : i32) {
    n :: cast[usize](size)
    // Bounds: callers give views of at least size bytes
    if dest.count < n || src.count < n {
        abort_state("a copy past its views")
    }
    if islittle == nativeendian_little {
        for i in 0..<n {
            dest[i] = src[i]
        }
    }
    else {
        for i in 0..<n {
            dest[n - 1 - i] = src[i]
        }
    }
}

/** bits's 8 bytes in native (little endian) order, as a float's or an integer's memory holds them. */
// Upstream: the memory of a float or double, which copywithendian reads through a char pointer
native_bytes :: fn(bits : u64) -> u8[8] {
    bytes : u8[8]
    for i in 0..<8 {
        bytes[i] = cast[u8]((bits >> cast[u32](8 * i)) & 0xFF)
    }
    return bytes
}

/** The u64 whose native (little endian) bytes are bytes's first 8, or 4 for a float. */
from_native_bytes :: fn(bytes : u8[8]) -> u64 {
    bits : u64 = 0
    for i in 0..<8 {
        bits = bits | (cast[u64](bytes[i]) << cast[u32](8 * i))
    }
    return bits
}

/**
 * string.pack(fmt, v1, v2, ...): the values packed as fmt's options say. Raises upstream's errors for bad options and
 * for values that don't fit ("integer overflow", "unsigned overflow", "string longer than given size", "string length
 * does not fit in given size", "string contains zeros", "result too long"), and "budget exceeded" once the state's
 * budget is spent, charged PACK_ITEM_STEPS for each option (plan 9.5).
 *
 * @return 1, the packed string.
 */
// Upstream: a lua_CFunction; its type is that function type's
str_pack :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    b : luaL_Buffer = ---
    h : Header
    fmt :: luaL_checkstring(L, 1)? // format string
    // Upstream: the pointer fmt, moved along; an index here
    at : usize = 0
    arg : i32 = 1 // current argument to pack
    totalsize : usize = 0 // accumulate total size of result
    initheader(L, &h)
    lua_pushnil(L) // mark to separate arguments from string buffer
    luaL_buffinit(L, &b)
    steps : int = cast[int](LUAI_BUDGETSTEP) // Upstream: plan 9.5, an addition: steps left before a check
    loop {
        if cstr_at(fmt, cast[int](at)) == 0 {
            break
        }
        ntoalign : u32 = 0
        size : usize = 0
        opt :: getdetails(&h, totalsize, fmt, &at, &size, &ntoalign)?
        budgetcharge(L, &steps, PACK_ITEM_STEPS)? // Upstream: plan 9.5, an addition
        luaL_argcheck(L, size + cast[usize](ntoalign) <= MAX_SIZE - totalsize, arg, "result too long")?
        totalsize += cast[usize](ntoalign) + size
        loop {
            if ntoalign == 0 {
                break
            }
            ntoalign -= 1
            luaL_addchar(&b, LUAL_PACKPADBYTE)? // fill alignment
        }
        arg += 1
        switch opt {
            case .Kint:
                // signed integers
                n :: luaL_checkinteger(L, arg)?
                if size < SZINT {
                    // need overflow check?
                    lim :: cast[lua_Integer](1) << cast[u32]((size * NB) - 1)
                    luaL_argcheck(L, -lim <= n && n < lim, arg, "integer overflow")?
                }
                packint(&b, cast[lua_Unsigned](n), h.islittle, cast[u32](size), if n < 0 { 1 } else { 0 })?
            case .Kuint:
                // unsigned integers
                n :: luaL_checkinteger(L, arg)?
                if size < SZINT {
                    // need overflow check?
                    luaL_argcheck(
                        L,
                        cast[lua_Unsigned](n) < (cast[lua_Unsigned](1) << cast[u32](size * NB)),
                        arg,
                        "unsigned overflow"
                    )?
                }
                packint(&b, cast[lua_Unsigned](n), h.islittle, cast[u32](size), 0)?
            case .Kfloat:
                // C float
                f :: cast[f32](luaL_checknumber(L, arg)?) // get argument
                buff :: luaL_prepbuffsize(&b, size_of(f32))?
                // move 'f' to final result, correcting endianness if needed
                src :: native_bytes(cast[u64](bit_cast[u32](f)))
                copywithendian(buff, src[..], cast[u32](size_of(f32)), h.islittle)
                luaL_addsize(&b, size)
            case .Knumber, .Kdouble:
                // Lua float; C double (Upstream: two cases, the same for a lua_Number that's a double)
                f :: luaL_checknumber(L, arg)? // get argument
                buff :: luaL_prepbuffsize(&b, size_of(f64))?
                // move 'f' to final result, correcting endianness if needed
                src :: native_bytes(bit_cast[u64](f))
                copywithendian(buff, src[..], cast[u32](size_of(f64)), h.islittle)
                luaL_addsize(&b, size)
            case .Kchar:
                // fixed-size string
                len : usize = 0
                s :: luaL_checklstring(L, arg, &len)?
                luaL_argcheck(L, len <= size, arg, "string longer than given size")?
                luaL_addlstring(&b, s, len)? // add string
                if len < size {
                    // does it need padding?
                    psize :: size - len // pad size
                    buff :: luaL_prepbuffsize(&b, psize)?
                    // Bounds: luaL_prepbuffsize gives at least psize bytes
                    for i in 0..<min(psize, buff.count) {
                        buff[i] = LUAL_PACKPADBYTE
                    }
                    luaL_addsize(&b, psize)
                }
            case .Kstring:
                // strings with length count
                len : usize = 0
                s :: luaL_checklstring(L, arg, &len)?
                luaL_argcheck(
                    L,
                    size >= size_of(lua_Unsigned)
                        || cast[lua_Unsigned](len) < (cast[lua_Unsigned](1) << cast[u32](size * NB)),
                    arg,
                    "string length does not fit in given size"
                )?
                // pack length
                packint(&b, cast[lua_Unsigned](len), h.islittle, cast[u32](size), 0)?
                luaL_addlstring(&b, s, len)?
                totalsize += len
            case .Kzstr:
                // zero-terminated string
                len : usize = 0
                s :: luaL_checklstring(L, arg, &len)?
                budgetcharge(L, &steps, cast[int](cast[u64](len) / LUAI_SCANBYTES))? // Upstream: an addition (plan 9.5)
                luaL_argcheck(L, cstr_len(s) == len, arg, "string contains zeros")?
                luaL_addlstring(&b, s, len)?
                luaL_addchar(&b, 0)? // add zero at the end
                totalsize += len + 1
            case .Kpadding:
                luaL_addchar(&b, LUAL_PACKPADBYTE)?
                arg -= 1 // Upstream: falls through to the next case's
            case .Kpaddalign, .Knop: arg -= 1 // undo increment
        }
    }
    budgetsettle(L, &steps)? // Upstream: an addition (plan 9.5)
    luaL_pushresult(&b)?
    return .Ok(1)
}

/**
 * string.packsize(fmt): the size of what string.pack(fmt, ...) gives. Raises "variable-length format" for 's' and 'z',
 * "format result too large", and getdetails's errors.
 *
 * @return 1, the size.
 */
// Upstream: a lua_CFunction; its type is that function type's
str_packsize :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    h : Header
    fmt :: luaL_checkstring(L, 1)? // format string
    at : usize = 0
    totalsize : usize = 0 // accumulate total size of result
    initheader(L, &h)
    loop {
        if cstr_at(fmt, cast[int](at)) == 0 {
            break
        }
        ntoalign : u32 = 0
        size : usize = 0
        opt :: getdetails(&h, totalsize, fmt, &at, &size, &ntoalign)?
        luaL_argcheck(L, opt != .Kstring && opt != .Kzstr, 1, "variable-length format")?
        size += cast[usize](ntoalign) // total space used by option
        luaL_argcheck(L, totalsize <= MAX_SIZE - size, 1, "format result too large")?
        totalsize += size
    }
    lua_pushinteger(L, cast[lua_Integer](totalsize))
    return .Ok(1)
}

/*
 ** Unpack an integer with 'size' bytes and 'islittle' endianness.
 ** If size is smaller than the size of a Lua integer and integer
 ** is signed, must do sign extension (propagating the sign to the
 ** higher bits); if size is larger than the size of a Lua integer,
 ** it must check the unread bytes to see whether they do not cause an
 ** overflow.
 */
/**
 * The integer in str's first size bytes (1 to MAXINTSIZE). Raises "<size>-byte integer does not fit into Lua Integer"
 * when bytes past the 8th aren't the sign extension.
 *
 * @param str At least size bytes.
 */
// Upstream: str is a pointer into the data; a view from there here
unpackint :: fn(
    L : ptr[mut lua_State],
    str : u8[],
    islittle : i32,
    size : i32,
    issigned : i32
) -> Result[lua_Integer, Thrown] {
    // Bounds: callers check the data holds size bytes
    if size < 1 || str.count < cast[usize](size) {
        abort_state("an integer past the data")
    }
    res : lua_Unsigned = 0
    limit :: if size <= SZINT { size } else { SZINT }
    i := limit - 1
    loop {
        if i < 0 {
            break
        }
        res = res << NB
        res = res | cast[lua_Unsigned](str[cast[usize](if islittle != 0 { i } else { size - 1 - i })])
        i -= 1
    }
    if size < SZINT {
        // real size smaller than lua_Integer?
        if issigned != 0 {
            // needs sign extension?
            mask :: cast[lua_Unsigned](1) << cast[u32](size * NB - 1)
            res = ((res ~ mask) - mask) // do sign extension
        }
    }
    else if size > SZINT {
        // must check unread bytes
        mask :: if issigned == 0 || cast[lua_Integer](res) >= 0 { 0 } else { MC }
        for k in limit..<size {
            if intrinsics.unlikely(cast[i32](str[cast[usize](if islittle != 0 { k } else { size - 1 - k })]) != mask) {
                luaL_error(L, "%d-byte integer does not fit into Lua Integer", size)?
            }
        }
    }
    return .Ok(cast[lua_Integer](res))
}

/** How many bytes zscan scans between two charges. */
ZSCAN_PIECE : usize : 4096

/**
 * The length of the '\0'-terminated string at pos in data (cstr_len), scanned ZSCAN_PIECE bytes at a time, each piece
 * charged to the budget count steps (budgetcharge) before it's scanned, a step per LUAI_SCANBYTES.
 *
 * @param pos At most data's count.
 * @return The bytes before the first '\0' from pos, or up to data's end when there's none; raises "budget exceeded".
 */
// Upstream: an addition (plan 9.5)
zscan :: fn(L : ptr[mut lua_State], steps : ptr[mut int], data : u8[], pos : usize) -> Result[usize, Thrown] {
    len : usize = 0
    loop {
        // Bounds: pos + len never passes data's count
        at :: pos + len
        if at >= data.count {
            break
        }
        rest :: data[at..]
        piece :: rest[..<min(rest.count, ZSCAN_PIECE)]
        budgetcharge(L, steps, cast[int](cast[u64](piece.count) / LUAI_SCANBYTES))?
        found :: cstr_len(bytes_string(piece))
        len += found
        if found < piece.count {
            break
        }
    }
    return .Ok(len)
}

/**
 * string.unpack(fmt, s [, pos]): the values packed in s from position pos (1 by default) as fmt's options say, then
 * the position after them. Raises "initial position out of string", "data string too short", "unfinished string for
 * format 'z'", "too many results", the options' errors, and "budget exceeded" once the state's budget is spent,
 * charged PACK_ITEM_STEPS for each option and a step for each LUAI_SCANBYTES bytes "z" scans (plan 9.5).
 *
 * @return How many values were pushed: the values and the next position.
 */
// Upstream: a lua_CFunction; its type is that function type's
str_unpack :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    h : Header
    fmt :: luaL_checkstring(L, 1)?
    at : usize = 0
    ld : usize = 0
    data :: luaL_checklstring(L, 2, &ld)?
    bytes :: string_bytes(data)
    pos := posrelatI(luaL_optinteger(L, 3, 1)?, ld) - 1
    n : i32 = 0 // number of results
    luaL_argcheck(L, pos <= ld, 3, "initial position out of string")?
    initheader(L, &h)
    steps : int = cast[int](LUAI_BUDGETSTEP) // Upstream: plan 9.5, an addition: steps left before a check
    loop {
        if cstr_at(fmt, cast[int](at)) == 0 {
            break
        }
        ntoalign : u32 = 0
        size : usize = 0
        opt :: getdetails(&h, pos, fmt, &at, &size, &ntoalign)?
        budgetcharge(L, &steps, PACK_ITEM_STEPS)? // Upstream: plan 9.5, an addition
        luaL_argcheck(L, cast[usize](ntoalign) + size <= ld - pos, 2, "data string too short")?
        pos += cast[usize](ntoalign) // skip alignment
        // stack space for item + next position
        luaL_checkstack(L, 2, "too many results")?
        n += 1
        // Bounds: the check above keeps pos + size within the data
        from :: pos
        to :: pos + size
        if from > to || to > bytes.count {
            abort_state("an option past the data")
        }
        item :: bytes[from..<to]
        switch opt {
            case .Kint, .Kuint:
                res :: unpackint(L, item, h.islittle, cast[i32](size), if opt == .Kint { 1 } else { 0 })?
                lua_pushinteger(L, res)
            case .Kfloat:
                f : u8[8]
                copywithendian(f, item, cast[u32](size_of(f32)), h.islittle)
                lua_pushnumber(L, cast[lua_Number](bit_cast[f32](cast[u32](from_native_bytes(f)))))
            case .Knumber, .Kdouble:
                // Upstream: two cases, the same for a lua_Number that's a double
                f : u8[8]
                copywithendian(f, item, cast[u32](size_of(f64)), h.islittle)
                lua_pushnumber(L, bit_cast[f64](from_native_bytes(f)))
            case .Kchar: lua_pushlstring(L, bytes_string(item), size)?
            case .Kstring:
                len :: cast[lua_Unsigned](unpackint(L, item, h.islittle, cast[i32](size), 0)?)
                luaL_argcheck(L, len <= cast[lua_Unsigned](ld - pos - size), 2, "data string too short")?
                sfrom :: pos + size
                sto :: sfrom + cast[usize](len)
                // Bounds: the check above keeps the string within the data
                if sto > bytes.count || sfrom > sto {
                    abort_state("a string past the data")
                }
                lua_pushlstring(L, bytes_string(bytes[sfrom..<sto]), cast[usize](len))?
                pos += cast[usize](len) // skip string
            case .Kzstr:
                len :: zscan(L, &steps, bytes, pos)? // Upstream: cstr_len, charged as it goes (plan 9.5)
                luaL_argcheck(L, pos + len < ld, 2, "unfinished string for format 'z'")?
                lua_pushlstring(L, bytes_string(bytes_from(bytes, pos)), len)?
                pos += len + 1 // skip string plus final '\0'
            case .Kpaddalign, .Kpadding, .Knop: n -= 1 // undo increment
        }
        pos += size
    }
    budgetsettle(L, &steps)? // Upstream: an addition (plan 9.5)
    lua_pushinteger(L, cast[lua_Integer](pos) + 1) // next position
    return .Ok(n + 1)
}

/* }====================================================== */

/**
 * Makes the metatable every string shares: stringmetamethods, with __index the string library, which is on top and
 * stays there.
 */
createmetatable :: fn(L : ptr[mut lua_State]) -> Result[void, Thrown] {
    // table to be metatable for strings
    luaL_newlibtable(L, stringmetamethods)?
    luaL_setfuncs(L, stringmetamethods, 0)?
    lua_pushliteral(L, "")? // dummy string
    lua_pushvalue(L, -2) // copy table
    lua_setmetatable(L, -2)? // set table as metatable for strings
    lua_pop(L, 1)? // pop dummy string
    lua_pushvalue(L, -2) // get string library
    lua_setfield(L, -2, "__index")? // metatable.__index = string
    lua_pop(L, 1)? // pop metatable
    return .Ok
}

/*
 ** Open string library
 */
/** Opens the string library: pushes its table, and makes it strings' metatable's __index. */
// Upstream: a lua_CFunction; its type is that function type's
luaopen_string :: fn(L : ptr[mut lua_State]) -> Result[i32, Thrown] {
    luaL_newlib(L, strlib)?
    createmetatable(L)?
    return .Ok(1)
}
